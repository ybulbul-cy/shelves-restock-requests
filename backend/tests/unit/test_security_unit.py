import os
import uuid
from datetime import UTC, datetime, timedelta

import jwt
import pytest

from app.core import security
from app.core.config import Settings, get_settings


def test_password_policy_reasons():
    assert security.password_problem("short") == "too_short"
    assert security.password_problem("a" * 65) == "too_long"
    assert security.password_problem("ض" * 40) == "too_many_bytes"  # 80 bytes, 40 chars
    assert security.password_problem("a" * 11 + "\x00") == "invalid_character"
    assert security.password_problem(12345678901234) == "not_a_string"
    assert security.password_problem("Valid-pass-123") is None


def test_hash_and_verify_roundtrip_and_no_truncation():
    pw = "ض" * 24 + "a" * 24  # 48 chars, exactly 72 bytes
    h = security.hash_password(pw)
    assert h.startswith("$2") and pw not in h
    assert security.verify_password(pw, h)
    assert not security.verify_password(pw + "y", h)  # 73 bytes never matches (no silent truncation)
    assert not security.verify_password("wrong-password-1", h)
    assert not security.verify_password("whatever-pass", "not-a-hash")
    with pytest.raises(ValueError):
        security.hash_password("short")


def test_burn_password_check_runs_for_empty_and_long():
    security.burn_password_check("")
    security.burn_password_check("z" * 300)


def _encode(payload, key=None, alg="HS256", headers=None):
    return jwt.encode(payload, key or get_settings().JWT_SECRET, algorithm=alg, headers=headers)


def _base_payload(**over):
    s = get_settings()
    now = datetime.now(UTC)
    p = {
        "sub": str(uuid.uuid4()),
        "role": "WORKER",
        "iat": int(now.timestamp()),
        "exp": int((now + timedelta(minutes=5)).timestamp()),
        "jti": str(uuid.uuid4()),
        "iss": s.JWT_ISSUER,
        "aud": s.JWT_AUDIENCE,
        "tv": 1,
    }
    p.update(over)
    return p


def test_issue_and_decode():
    uid = uuid.uuid4()
    token, ttl, jti = security.issue_token(uid, "MANAGER", 3)
    assert ttl == 3600
    c = security.decode_token(token)
    assert (c.user_id, c.role, c.jti, c.token_version) == (uid, "MANAGER", jti, 3)


@pytest.mark.parametrize(
    "mutate",
    [
        lambda p: p.update(exp=int((datetime.now(UTC) - timedelta(minutes=2)).timestamp())),
        lambda p: p.update(iss="someone-else"),
        lambda p: p.update(aud="other-audience"),
        lambda p: p.pop("jti"),
        lambda p: p.pop("tv"),
        lambda p: p.update(tv=0),
        lambda p: p.update(tv=True),
        lambda p: p.update(tv="1"),
        lambda p: p.update(role="ADMIN"),
    ],
)
def test_decode_rejects_bad_claims(mutate):
    p = _base_payload()
    mutate(p)
    with pytest.raises((jwt.PyJWTError, ValueError)):
        security.decode_token(_encode(p))


def test_decode_rejects_wrong_key_none_alg_and_other_alg():
    p = _base_payload()
    with pytest.raises(jwt.PyJWTError):
        security.decode_token(_encode(p, key="another-secret-another-secret-0123456789"))
    unsigned = jwt.encode(p, key=None, algorithm="none")
    with pytest.raises(jwt.PyJWTError):
        security.decode_token(unsigned)
    hs512 = jwt.encode(p, get_settings().JWT_SECRET, algorithm="HS512")
    with pytest.raises(jwt.PyJWTError):
        security.decode_token(hs512)


def test_hmac_key_is_stable_and_keyed():
    a = security.hmac_key("user", "1.2.3.4")
    assert a == security.hmac_key("user", "1.2.3.4")
    assert a != security.hmac_key("user", "1.2.3.5")
    assert "user" not in a


def _settings(**over):
    env = {
        k: os.environ[k]
        for k in ("DATABASE_URL", "JWT_SECRET", "RATE_LIMIT_HMAC_KEY", "JWT_ISSUER", "JWT_AUDIENCE")
    }
    env.update(APP_ENV="test", BCRYPT_ROUNDS=4)
    env.update(over)
    return Settings(**env)


def test_settings_accepts_test_profile():
    assert _settings().BCRYPT_ROUNDS == 4


@pytest.mark.parametrize(
    "over",
    [
        {"JWT_SECRET": "short"},
        {"JWT_SECRET": "a" * 40},
        {"JWT_SECRET": "changeme"},
        {"DATABASE_URL": "sqlite:///x.db"},
        {"APP_ENV": "production", "BCRYPT_ROUNDS": 4},
        {"APP_ENV": "development", "BCRYPT_ROUNDS": 10},
        {"APP_ENV": "production", "BCRYPT_ROUNDS": 12, "ENABLE_API_DOCS": True},
        {"JWT_EXP_MINUTES": 61},
        {"TRUSTED_PROXY_IPS": "not-an-ip"},
        {"APP_ENV": "staging"},
    ],
)
def test_settings_rejects_unsafe(over):
    with pytest.raises(ValueError):
        _settings(**over)


def test_settings_rejects_identical_keys():
    key = os.environ["JWT_SECRET"]
    with pytest.raises(ValueError):
        _settings(RATE_LIMIT_HMAC_KEY=key)


def test_trusted_proxies_parsed():
    s = _settings(TRUSTED_PROXY_IPS="10.0.0.0/8, 192.0.2.1")
    assert len(s.trusted_proxies()) == 2
