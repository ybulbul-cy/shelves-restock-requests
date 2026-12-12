"""Durable login rate limiting in PostgreSQL (NFR-06).

Every login attempt first *reserves* a slot in two counters with one atomic upsert each:
username+IP (default 5 per window) and IP (default 30 per window). The reservation is
committed before the password is checked, so concurrent attempts cannot all slip past the
limit (TC-37). A failed attempt keeps its slot; a successful one clears the username+IP
counter and gives its IP slot back. Keys are HMAC-SHA256, so the table never stores a
username or an address.
"""

from __future__ import annotations

import math
from datetime import UTC, datetime, timedelta

from sqlalchemy import delete, text, update
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.errors import TooManyAttempts
from app.core.security import hmac_key
from app.modules.users.models import LoginRateLimit

_RESERVE = text(
    """
    INSERT INTO login_rate_limits (key_hash, window_started_at, attempts, blocked_until, updated_at)
    VALUES (:key, now(), 1, NULL, now())
    ON CONFLICT (key_hash) DO UPDATE SET
        attempts = CASE
            WHEN login_rate_limits.window_started_at <= now() - make_interval(secs => :window) THEN 1
            ELSE login_rate_limits.attempts + 1 END,
        window_started_at = CASE
            WHEN login_rate_limits.window_started_at <= now() - make_interval(secs => :window) THEN now()
            ELSE login_rate_limits.window_started_at END,
        blocked_until = CASE
            WHEN login_rate_limits.window_started_at <= now() - make_interval(secs => :window) THEN NULL
            WHEN login_rate_limits.attempts + 1 > :limit
                THEN login_rate_limits.window_started_at + make_interval(secs => :window)
            ELSE login_rate_limits.blocked_until END,
        updated_at = now()
    RETURNING attempts, window_started_at
    """
)


def keys_for(username: str, ip: str) -> tuple[str, str]:
    return hmac_key("user-ip", username, ip), hmac_key("ip", ip)


def reserve_attempt(db: Session, username: str, ip: str) -> None:
    """Count this attempt for both keys and commit; raise 429 when either limit is exceeded."""
    s = get_settings()
    user_key, ip_key = keys_for(username, ip)
    window = s.LOGIN_WINDOW_SECONDS
    retry_at: datetime | None = None
    for key, limit in ((user_key, s.LOGIN_USER_IP_LIMIT), (ip_key, s.LOGIN_IP_LIMIT)):
        attempts, started = db.execute(_RESERVE, {"key": key, "limit": limit, "window": window}).one()
        if attempts > limit:
            ends = started + timedelta(seconds=window)
            retry_at = ends if retry_at is None else max(retry_at, ends)
    db.commit()
    if retry_at is not None:
        retry = max(1, math.ceil((retry_at - datetime.now(UTC)).total_seconds()))
        raise TooManyAttempts(headers={"Retry-After": str(retry)})


def settle_success(db: Session, username: str, ip: str) -> None:
    """A correct password clears the user+IP counter and returns its IP slot."""
    user_key, ip_key = keys_for(username, ip)
    db.execute(delete(LoginRateLimit).where(LoginRateLimit.key_hash == user_key))
    db.execute(
        update(LoginRateLimit)
        .where(LoginRateLimit.key_hash == ip_key, LoginRateLimit.attempts > 0)
        .values(attempts=LoginRateLimit.attempts - 1)
    )


def cleanup_expired(db: Session, now: datetime | None = None) -> int:
    """Delete counters whose window and block have both ended (NFR-18)."""
    now = now or datetime.now(UTC)
    cutoff = now - timedelta(seconds=get_settings().LOGIN_WINDOW_SECONDS)
    result = db.execute(
        delete(LoginRateLimit).where(
            LoginRateLimit.window_started_at <= cutoff,
            (LoginRateLimit.blocked_until.is_(None)) | (LoginRateLimit.blocked_until <= now),
        )
    )
    return result.rowcount or 0
