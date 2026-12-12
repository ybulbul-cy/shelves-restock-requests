"""TC-03..TC-10, TC-37: authentication, sessions, temporary passwords, rate limiting."""

import uuid
from datetime import UTC, datetime, timedelta

import jwt
from fastapi.testclient import TestClient

from app.core.config import get_settings
from app.db.base import Role
from tests.conftest import login, make_user, new_password

API = "/api/v1"


def _err(r, status, code):
    assert r.status_code == status, r.text
    body = r.json()["error"]
    assert body["code"] == code and body["request_id"]
    return body


def test_tc03_login_each_role_and_me(client):
    for role in (Role.MANAGER, Role.WORKER):
        uid, username, pw = make_user(role)
        r = client.post(f"{API}/auth/login", json={"username": f"  {username.upper()} ", "password": pw})
        assert r.status_code == 200
        body = r.json()
        assert body["token_type"] == "bearer" and body["expires_in"] == 3600
        assert body["user"] == {
            "id": str(uid),
            "username": username,
            "display_name": f"User {username}",
            "role": role.value,
            "is_active": True,
            "must_change_password": False,
        }
        claims = jwt.decode(body["access_token"], options={"verify_signature": False})
        assert set(claims) >= {"sub", "role", "iat", "exp", "jti", "iss", "aud", "tv"}
        assert claims["exp"] - claims["iat"] == 3600 and claims["role"] == role.value
        me = client.get(f"{API}/auth/me", headers={"Authorization": f"Bearer {body['access_token']}"})
        assert me.status_code == 200 and me.json()["role"] == role.value
        assert "password_hash" not in me.text and "token_version" not in me.text


def test_tc04_generic_401_for_wrong_password_unknown_and_disabled(client, manager):
    uid, username, pw = make_user()
    wrong = client.post(f"{API}/auth/login", json={"username": username, "password": "Wrong-password-1"})
    unknown = client.post(
        f"{API}/auth/login", json={"username": "nobody-" + uuid.uuid4().hex[:6], "password": pw}
    )
    r = client.patch(f"{API}/users/{uid}", headers=manager["h"], json={"is_active": False})
    assert r.status_code == 200
    disabled = client.post(f"{API}/auth/login", json={"username": username, "password": pw})
    bodies = [_err(x, 401, "INVALID_CREDENTIALS") for x in (wrong, unknown, disabled)]
    assert len({b["message"] for b in bodies}) == 1


def test_login_validation(client):
    r = client.post(f"{API}/auth/login", json={"username": "ab", "password": "x" * 12, "role": "MANAGER"})
    _err(r, 422, "VALIDATION_ERROR")
    r = client.post(f"{API}/auth/login", json={"username": "abc"})
    _err(r, 422, "VALIDATION_ERROR")


def _token(**over):
    s = get_settings()
    now = datetime.now(UTC)
    p = {
        "sub": str(uuid.uuid4()),
        "role": "MANAGER",
        "iat": int(now.timestamp()),
        "exp": int((now + timedelta(minutes=5)).timestamp()),
        "jti": str(uuid.uuid4()),
        "iss": s.JWT_ISSUER,
        "aud": s.JWT_AUDIENCE,
        "tv": 1,
    }
    p.update(over)
    return jwt.encode(p, s.JWT_SECRET, algorithm="HS256")


def test_tc05_missing_forged_expired_bad_issuer(client, manager):
    me = f"{API}/auth/me"
    _err(client.get(me), 401, "UNAUTHORIZED")
    _err(client.get(me, headers={"Authorization": "Basic abc"}), 401, "UNAUTHORIZED")
    _err(client.get(me, headers={"Authorization": "Bearer a b"}), 401, "UNAUTHORIZED")
    good = manager["h"]["Authorization"].split()[1]
    head, payload, sig = good.split(".")
    forged = f"{head}.{payload}.{sig[:-3]}AAA"
    _err(client.get(me, headers={"Authorization": f"Bearer {forged}"}), 401, "UNAUTHORIZED")
    claims = jwt.decode(good, options={"verify_signature": False})
    for over in (
        {"exp": int((datetime.now(UTC) - timedelta(minutes=1)).timestamp())},
        {"iss": "evil"},
        {"aud": "evil"},
        {"role": "WORKER"},
        {"tv": 2},
    ):
        t = _token(sub=claims["sub"], **over)
        _err(client.get(me, headers={"Authorization": f"Bearer {t}"}), 401, "UNAUTHORIZED")
    t = _token()  # valid signature, user does not exist
    _err(client.get(me, headers={"Authorization": f"Bearer {t}"}), 401, "UNAUTHORIZED")


def test_tc07_change_password_invalidates_old_tokens(client):
    _, username, pw = make_user()
    h1 = login(client, username, pw)
    h2 = login(client, username, pw)
    new = new_password()
    r = client.post(
        f"{API}/auth/change-password",
        headers=h1,
        json={"current_password": "Wrong-password-9", "new_password": new},
    )
    assert _err(r, 422, "VALIDATION_ERROR")["details"][0]["field"] == "current_password"
    r = client.post(
        f"{API}/auth/change-password", headers=h1, json={"current_password": pw, "new_password": pw}
    )
    _err(r, 422, "VALIDATION_ERROR")
    r = client.post(
        f"{API}/auth/change-password", headers=h1, json={"current_password": pw, "new_password": "short"}
    )
    _err(r, 422, "VALIDATION_ERROR")
    r = client.post(
        f"{API}/auth/change-password", headers=h1, json={"current_password": pw, "new_password": new}
    )
    assert r.status_code == 200
    for h in (h1, h2):
        _err(client.get(f"{API}/auth/me", headers=h), 401, "UNAUTHORIZED")
    _err(
        client.post(f"{API}/auth/login", json={"username": username, "password": pw}),
        401,
        "INVALID_CREDENTIALS",
    )
    assert client.get(f"{API}/auth/me", headers=login(client, username, new)).status_code == 200


def test_tc08_logout_revokes_only_that_jti(client):
    _, username, pw = make_user()
    h1, h2 = login(client, username, pw), login(client, username, pw)
    assert client.post(f"{API}/auth/logout", headers=h1).status_code == 204
    _err(client.get(f"{API}/auth/me", headers=h1), 401, "UNAUTHORIZED")
    _err(client.post(f"{API}/auth/logout", headers=h1), 401, "UNAUTHORIZED")
    assert client.get(f"{API}/auth/me", headers=h2).status_code == 200


def test_tc10_temporary_password_gate(client, manager):
    temp = new_password()
    r = client.post(
        f"{API}/users",
        headers=manager["h"],
        json={"username": "w-" + uuid.uuid4().hex[:8], "display_name": "Temp", "temporary_password": temp},
    )
    assert r.status_code == 201 and r.json()["must_change_password"] is True
    username = r.json()["username"]
    h = login(client, username, temp)
    _err(client.get(f"{API}/shelves", headers=h), 403, "PASSWORD_CHANGE_REQUIRED")
    _err(client.get(f"{API}/requests", headers=h), 403, "PASSWORD_CHANGE_REQUIRED")
    assert client.get(f"{API}/auth/me", headers=h).json()["must_change_password"] is True
    new = new_password()
    r = client.post(
        f"{API}/auth/change-password", headers=h, json={"current_password": temp, "new_password": new}
    )
    assert r.status_code == 200
    h = login(client, username, new)
    assert client.get(f"{API}/auth/me", headers=h).json()["must_change_password"] is False
    assert client.get(f"{API}/shelves", headers=h).status_code == 200


def test_temp_password_user_can_logout(client, manager):
    temp = new_password()
    username = "w-" + uuid.uuid4().hex[:8]
    client.post(
        f"{API}/users",
        headers=manager["h"],
        json={"username": username, "display_name": "Temp", "temporary_password": temp},
    )
    h = login(client, username, temp)
    assert client.post(f"{API}/auth/logout", headers=h).status_code == 204


def test_tc37_rate_limit_user_ip_then_success_clears(client, app):
    _, username, pw = make_user()
    for _ in range(5):
        _err(
            client.post(f"{API}/auth/login", json={"username": username, "password": "Bad-password-00"}),
            401,
            "INVALID_CREDENTIALS",
        )
    r = client.post(f"{API}/auth/login", json={"username": username, "password": pw})
    body = _err(r, 429, "TOO_MANY_ATTEMPTS")
    assert int(r.headers["Retry-After"]) > 0 and body["message"]
    # a different client address is not blocked for that user
    with TestClient(app, client=("203.0.113.44", 1)) as other:
        assert other.post(f"{API}/auth/login", json={"username": username, "password": pw}).status_code == 200


def test_tc37_rate_limit_per_ip_and_window_expiry(client, app, owner_engine):
    from sqlalchemy import text

    with TestClient(app, client=("203.0.113.90", 1)) as c:
        for i in range(30):
            r = c.post(f"{API}/auth/login", json={"username": f"ghost{i:03d}", "password": "Bad-password-00"})
            assert r.status_code == 401
        _err(
            c.post(f"{API}/auth/login", json={"username": "ghost999", "password": "Bad-password-00"}),
            429,
            "TOO_MANY_ATTEMPTS",
        )
        # simulate the 15-minute window passing
        with owner_engine.begin() as conn:
            conn.execute(
                text(
                    "UPDATE login_rate_limits SET window_started_at = now() - interval '16 minutes', "
                    "blocked_until = now() - interval '1 minute'"
                )
            )
        assert (
            c.post(
                f"{API}/auth/login", json={"username": "ghost999", "password": "Bad-password-00"}
            ).status_code
            == 401
        )


def test_rate_limit_keys_are_hashed(client, owner_engine):
    from sqlalchemy import text

    client.post(f"{API}/auth/login", json={"username": "visible-name", "password": "Bad-password-00"})
    with owner_engine.connect() as conn:
        keys = [r[0] for r in conn.execute(text("SELECT key_hash FROM login_rate_limits"))]
    assert keys and all("visible" not in k and "198.51" not in k for k in keys)
