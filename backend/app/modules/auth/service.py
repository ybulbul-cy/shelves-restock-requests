"""Login, logout, password change and account bootstrap rules."""

from __future__ import annotations

import logging
import re
import uuid
from datetime import UTC, datetime

from sqlalchemy import delete, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.common import USERNAME_PATTERN, clean_text, has_control_chars
from app.core.errors import Conflict, InvalidCredentials, ValidationFailed
from app.core.security import (
    burn_password_check,
    hash_password,
    issue_token,
    password_problem,
    verify_password,
)
from app.db.base import Role
from app.modules.auth import ratelimit
from app.modules.users.models import RevokedToken, User

audit = logging.getLogger("shelves.audit")


def normalize_username(raw: str) -> str:
    return raw.strip().lower()


def check_new_password(password: str, field: str) -> None:
    reason = password_problem(password)
    if reason:
        raise ValidationFailed(details=[{"field": field, "reason": reason}])


def login(db: Session, username: str, password: str, ip: str) -> tuple[str, int, User]:
    uname = normalize_username(username)
    ratelimit.reserve_attempt(db, uname, ip)
    user = db.scalar(select(User).where(User.username == uname))
    ok = False
    if user is None:
        burn_password_check(password)
    else:
        ok = verify_password(password, user.password_hash)
    if not ok or user is None or not user.is_active:
        db.rollback()
        audit.info("login_failed", extra={"event": "auth.login_failed"})
        raise InvalidCredentials()
    ratelimit.settle_success(db, uname, ip)
    token, ttl, _ = issue_token(user.id, user.role.value, user.token_version)
    db.commit()
    audit.info("login_ok", extra={"event": "auth.login", "actor_id": str(user.id)})
    return token, ttl, user


def logout(db: Session, user: User, jti: uuid.UUID, expires_at: datetime) -> None:
    stmt = (
        insert(RevokedToken)
        .values(jti=jti, user_id=user.id, expires_at=expires_at, revoked_at=datetime.now(UTC))
        .on_conflict_do_nothing(index_elements=["jti"])
    )
    db.execute(stmt)
    db.commit()
    audit.info("logout", extra={"event": "auth.logout", "actor_id": str(user.id)})


def change_password(db: Session, user: User, current: str, new: str) -> None:
    locked = db.scalar(select(User).where(User.id == user.id).with_for_update())
    if locked is None or not verify_password(current, locked.password_hash):
        db.rollback()
        raise ValidationFailed(
            "Current password is incorrect", details=[{"field": "current_password", "reason": "incorrect"}]
        )
    check_new_password(new, "new_password")
    if verify_password(new, locked.password_hash):
        db.rollback()
        raise ValidationFailed(details=[{"field": "new_password", "reason": "same_as_current"}])
    locked.password_hash = hash_password(new)
    locked.must_change_password = False
    locked.token_version += 1
    db.commit()
    audit.info("password_changed", extra={"event": "auth.password_changed", "actor_id": str(user.id)})


def create_account(
    db: Session, username: str, display_name: str, password: str, role: Role, must_change: bool
) -> User:
    """Used by the manager CLI (any role) and the workers API (WORKER only)."""
    uname = normalize_username(username)
    if not re.fullmatch(USERNAME_PATTERN, uname):
        raise ValidationFailed(details=[{"field": "username", "reason": "invalid_format"}])
    name = clean_text(display_name)
    if not name or len(name) > 120 or has_control_chars(name):
        raise ValidationFailed(details=[{"field": "display_name", "reason": "invalid_length"}])
    check_new_password(password, "password")
    user = User(
        id=uuid.uuid4(),
        username=uname,
        display_name=name,
        password_hash=hash_password(password),
        role=role,
        is_active=True,
        must_change_password=must_change,
        token_version=1,
    )
    db.add(user)
    try:
        db.flush()
    except IntegrityError:
        db.rollback()
        raise Conflict(
            "Username already exists", details=[{"field": "username", "reason": "duplicate"}]
        ) from None
    return user


def cleanup_revoked(db: Session, now: datetime | None = None) -> int:
    now = now or datetime.now(UTC)
    result = db.execute(delete(RevokedToken).where(RevokedToken.expires_at <= now))
    return result.rowcount or 0
