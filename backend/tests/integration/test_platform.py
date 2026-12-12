"""TC-01, TC-02, TC-38, TC-39, TC-41: health, error envelope, limits, logs, hardening."""

import json
import logging
import uuid

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, text

from app.core.config import get_settings
from app.main import create_app
from app.modules.health import router as health
from tests.conftest import create_request, login, make_user

API = "/api/v1"


def test_tc01_schema_and_ready(client, owner_engine):
    with owner_engine.connect() as conn:
        tables = {
            r[0] for r in conn.execute(text("SELECT tablename FROM pg_tables WHERE schemaname = 'public'"))
        }
        triggers = {r[0] for r in conn.execute(text("SELECT tgname FROM pg_trigger WHERE NOT tgisinternal"))}
        checks = conn.execute(text("SELECT count(*) FROM pg_constraint WHERE contype = 'c'")).scalar()
    assert tables >= {
        "users",
        "revoked_tokens",
        "login_rate_limits",
        "products",
        "shelves",
        "product_on_shelves",
        "requests",
        "request_items",
        "request_status_history",
        "alembic_version",
    }
    assert triggers >= {
        "trg_requests_guard",
        "trg_request_items_append_only",
        "trg_request_status_history_append_only",
    }
    assert checks >= 15
    r = client.get(f"{API}/health/ready")
    assert r.status_code == 200 and r.json() == {"status": "ready"}
    assert client.get(f"{API}/health/live").json() == {"status": "ok"}


def test_tc02_db_down_ready_503_live_200(client, monkeypatch):
    dead = create_engine(
        "postgresql+psycopg://nobody:nothing@127.0.0.1:9/none", connect_args={"connect_timeout": 1}
    )
    monkeypatch.setattr(health, "get_engine", lambda: dead)
    r = client.get(f"{API}/health/ready")
    assert r.status_code == 503 and r.json()["error"]["code"] == "NOT_READY"
    assert "127.0.0.1" not in r.text and "psycopg" not in r.text
    assert client.get(f"{API}/health/live").status_code == 200


def test_ready_503_when_migrations_behind(client, monkeypatch):
    monkeypatch.setattr(health, "expected_heads", lambda: frozenset({"ffffffffffff"}))
    assert client.get(f"{API}/health/ready").status_code == 503


def test_tc38_injection_strings_are_data(client, manager, worker, catalog):
    payload = "x'); DROP TABLE users; --"
    r = client.get(f"{API}/products", headers=manager["h"], params={"q": payload})
    assert r.status_code == 200 and r.json()["total"] == 0
    r = client.get(f"{API}/shelves", headers=worker["h"], params={"q": "' OR 1=1 --"})
    assert r.status_code == 200 and r.json()["total"] == 0
    r = client.post(
        f"{API}/products", headers=manager["h"], json={"sku": "safe-1", "name": payload, "unit": "u"}
    )
    assert r.status_code == 201 and r.json()["name"] == payload
    r = client.post(f"{API}/auth/login", json={"username": "admin'--", "password": "' OR '1'='1' --"})
    assert r.status_code in (401, 422)
    assert client.get(f"{API}/auth/me", headers=manager["h"]).status_code == 200


def test_tc38_mass_assignment_rejected(client, manager, worker):
    me = client.get(f"{API}/auth/me", headers=worker["h"]).json()
    r = client.post(
        f"{API}/auth/change-password",
        headers=worker["h"],
        json={"current_password": worker["password"], "new_password": "Another-pass-77", "role": "MANAGER"},
    )
    assert r.status_code == 422
    r = client.patch(f"{API}/users/{me['id']}", headers=manager["h"], json={"must_change_password": False})
    assert r.status_code == 422


def test_tc41_body_limit_and_malformed_json(client, manager):
    big = {"sku": "s", "name": "x", "unit": "u", "pad": "y" * (70 * 1024)}
    r = client.post(f"{API}/products", headers=manager["h"], json=big)
    assert r.status_code == 413 and r.json()["error"]["code"] == "PAYLOAD_TOO_LARGE"

    def chunks():
        for _ in range(80):
            yield b"a" * 1024

    r = client.post(
        f"{API}/products", headers={**manager["h"], "Content-Type": "application/json"}, content=chunks()
    )
    assert r.status_code == 413
    r = client.post(
        f"{API}/products", headers={**manager["h"], "Content-Type": "application/json"}, content=b"{not json"
    )
    assert r.status_code == 422 and r.json()["error"]["code"] == "VALIDATION_ERROR"
    r = client.post(
        f"{API}/products",
        headers={**manager["h"], "Content-Length": "abc", "Content-Type": "application/json"},
        content=b"{}",
    )
    assert r.status_code in (400, 413)


def test_error_envelope_404_405_and_headers(client):
    r = client.get(f"{API}/nope")
    body = r.json()["error"]
    assert (
        r.status_code == 404
        and body["code"] == "NOT_FOUND"
        and body["request_id"] == r.headers["x-request-id"]
    )
    r = client.delete(f"{API}/auth/me")
    assert r.status_code == 405 and r.json()["error"]["code"] == "METHOD_NOT_ALLOWED"
    assert r.headers["x-content-type-options"] == "nosniff" and r.headers["cache-control"] == "no-store"
    r = client.get(f"{API}/health/live", headers={"X-Request-ID": "trace-123"})
    assert r.headers["x-request-id"] == "trace-123"
    r = client.get(f"{API}/health/live", headers={"X-Request-ID": "bad id\nwith newline"[:10]})
    assert r.headers["x-request-id"] != "bad id\nwi"
    assert "access-control-allow-origin" not in r.headers


def test_validation_details_never_echo_input(client, manager):
    r = client.post(
        f"{API}/products", headers=manager["h"], json={"sku": "has space", "name": "secret-value", "unit": 5}
    )
    assert r.status_code == 422
    assert "secret-value" not in r.text and "has space" not in r.text
    assert {d["field"] for d in r.json()["error"]["details"]} >= {"sku", "unit"}


def test_unexpected_error_is_generic_500(app, manager, monkeypatch):
    from app.modules.requests import router as rr

    def boom(*a, **k):
        raise RuntimeError("SELECT secret FROM internal")

    monkeypatch.setattr(rr, "select", boom)
    with TestClient(app, raise_server_exceptions=False) as c:
        r = c.get(f"{API}/dashboard/summary", headers=manager["h"])
    assert r.status_code == 500 and r.json()["error"]["code"] == "INTERNAL_ERROR"
    assert "SELECT" not in r.text and "Traceback" not in r.text


def test_docs_disabled_unless_enabled(monkeypatch):
    s = get_settings()
    monkeypatch.setattr(s, "ENABLE_API_DOCS", False)
    with TestClient(create_app()) as c:
        assert c.get(f"{API}/docs").status_code == 404
        assert c.get(f"{API}/openapi.json").status_code == 404
    monkeypatch.setattr(s, "ENABLE_API_DOCS", True)
    with TestClient(create_app()) as c:
        assert c.get(f"{API}/openapi.json").status_code == 200


def test_tc39_logs_and_responses_hold_no_secrets(client, caplog, catalog, manager):
    caplog.set_level(logging.DEBUG)
    _, username, pw = make_user()
    r = client.post(f"{API}/auth/login", json={"username": username, "password": pw})
    token = r.json()["access_token"]
    client.post(f"{API}/auth/login", json={"username": username, "password": "Wrong-pass-0001"})
    client.get(f"{API}/auth/me", headers={"Authorization": f"Bearer {token}"})
    client.post(
        f"{API}/auth/change-password",
        headers={"Authorization": f"Bearer {token}"},
        json={"current_password": pw, "new_password": "Brand-new-pass-1"},
    )
    text_out = "\n".join(caplog.messages) + "\n".join(
        json.dumps(r.__dict__, default=str) for r in caplog.records
    )
    for secret in (pw, token, "Brand-new-pass-1", "Wrong-pass-0001", get_settings().JWT_SECRET):
        assert secret not in text_out
    access = [r for r in caplog.records if r.name == "shelves.access"]
    assert access and all(hasattr(r, "request_id") and hasattr(r, "duration_ms") for r in access)


def test_password_hash_is_bcrypt_in_db(owner_engine):
    _, username, pw = make_user()
    with owner_engine.connect() as conn:
        h = conn.execute(
            text("SELECT password_hash FROM users WHERE username = :u"), {"u": username}
        ).scalar()
    assert h.startswith("$2b$") and pw not in h


@pytest.mark.parametrize("page_size", [0, 101, -1, "x"])
def test_pagination_bounds(client, manager, page_size):
    for path in ("/products", "/shelves", "/requests", "/users"):
        assert (
            client.get(f"{API}{path}", headers=manager["h"], params={"page_size": page_size}).status_code
            == 422
        )


def test_search_term_length_limit(client, manager):
    assert client.get(f"{API}/products", headers=manager["h"], params={"q": "x" * 121}).status_code == 422


def test_tc48_account_switch_isolated(client, worker, worker2, catalog):
    create_request(client, worker, catalog)
    assert client.post(f"{API}/auth/logout", headers=worker["h"]).status_code == 204
    h2 = login(client, worker2["username"], worker2["password"])
    assert client.get(f"{API}/requests", headers=h2).json()["total"] == 0


def test_uuid_path_validation(client, manager):
    assert client.get(f"{API}/products/not-a-uuid", headers=manager["h"]).status_code == 422
    assert client.get(f"{API}/requests/{uuid.uuid4()}", headers=manager["h"]).status_code == 404
