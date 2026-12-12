"""Password hashing (bcrypt) and JWT handling (HS256, strict validation)."""

from __future__ import annotations

import hashlib
import hmac
import uuid
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from functools import lru_cache

import bcrypt
import jwt

from app.core.config import get_settings

PASSWORD_MIN_CHARS = 12
PASSWORD_MAX_CHARS = 64
PASSWORD_MAX_BYTES = 72
ALGORITHM = "HS256"
REQUIRED_CLAIMS = ["sub", "role", "iat", "exp", "jti", "iss", "aud", "tv"]


def password_problem(password: str) -> str | None:
    """Return a reason code when the password breaks BR-08, else None."""
    if not isinstance(password, str):
        return "not_a_string"
    if len(password) < PASSWORD_MIN_CHARS:
        return "too_short"
    if len(password) > PASSWORD_MAX_CHARS:
        return "too_long"
    if len(password.encode("utf-8")) > PASSWORD_MAX_BYTES:
        return "too_many_bytes"
    if "\x00" in password:
        return "invalid_character"
    return None


def hash_password(password: str) -> str:
    if password_problem(password):
        raise ValueError("password does not meet the policy")
    rounds = get_settings().BCRYPT_ROUNDS
    return bcrypt.hashpw(password.encode("utf-8"), bcrypt.gensalt(rounds=rounds)).decode("ascii")


def verify_password(password: str, password_hash: str) -> bool:
    raw = password.encode("utf-8")
    if len(raw) > PASSWORD_MAX_BYTES:
        # Never truncate silently: an over-long password can never match.
        bcrypt.checkpw(b"x", _dummy_hash().encode("ascii"))
        return False
    try:
        return bcrypt.checkpw(raw, password_hash.encode("ascii"))
    except ValueError:
        return False


@lru_cache
def _dummy_hash() -> str:
    rounds = get_settings().BCRYPT_ROUNDS
    return bcrypt.hashpw(uuid.uuid4().hex.encode(), bcrypt.gensalt(rounds=rounds)).decode("ascii")


def burn_password_check(password: str) -> None:
    """Spend the same time as a real check for unknown users (anti-enumeration)."""
    raw = password.encode("utf-8")[:PASSWORD_MAX_BYTES] or b"x"
    bcrypt.checkpw(raw, _dummy_hash().encode("ascii"))


@dataclass(frozen=True)
class TokenClaims:
    user_id: uuid.UUID
    role: str
    jti: uuid.UUID
    token_version: int
    expires_at: datetime


def issue_token(user_id: uuid.UUID, role: str, token_version: int) -> tuple[str, int, uuid.UUID]:
    s = get_settings()
    now = datetime.now(UTC)
    ttl = timedelta(minutes=s.JWT_EXP_MINUTES)
    jti = uuid.uuid4()
    payload = {
        "sub": str(user_id),
        "role": role,
        "iat": int(now.timestamp()),
        "nbf": int(now.timestamp()),
        "exp": int((now + ttl).timestamp()),
        "jti": str(jti),
        "iss": s.JWT_ISSUER,
        "aud": s.JWT_AUDIENCE,
        "tv": token_version,
    }
    token = jwt.encode(payload, s.JWT_SECRET, algorithm=ALGORITHM)
    return token, int(ttl.total_seconds()), jti


def decode_token(token: str) -> TokenClaims:
    """Raise jwt.PyJWTError / ValueError on any problem."""
    s = get_settings()
    header = jwt.get_unverified_header(token)
    if header.get("alg") != ALGORITHM:
        raise jwt.InvalidAlgorithmError("algorithm not allowed")
    data = jwt.decode(
        token,
        s.JWT_SECRET,
        algorithms=[ALGORITHM],
        audience=s.JWT_AUDIENCE,
        issuer=s.JWT_ISSUER,
        options={"require": REQUIRED_CLAIMS, "verify_signature": True},
        leeway=5,
    )
    tv = data["tv"]
    if not isinstance(tv, int) or isinstance(tv, bool) or tv < 1:
        raise ValueError("bad token version")
    if data["role"] not in ("WORKER", "MANAGER"):
        raise ValueError("bad role")
    return TokenClaims(
        user_id=uuid.UUID(data["sub"]),
        role=data["role"],
        jti=uuid.UUID(data["jti"]),
        token_version=tv,
        expires_at=datetime.fromtimestamp(data["exp"], UTC),
    )


def hmac_key(*parts: str) -> str:
    """Keyed hash for rate-limit keys so raw usernames/IPs are never stored."""
    key = get_settings().RATE_LIMIT_HMAC_KEY.encode("utf-8")
    msg = "\x1f".join(parts).encode("utf-8")
    return hmac.new(key, msg, hashlib.sha256).hexdigest()
