"""Database-level guarantees: append-only history, immutable requests, least privilege, TC-22, TC-47."""

import os
from datetime import UTC, datetime, timedelta

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, func, select, text
from sqlalchemy.exc import DBAPIError, ProgrammingError

from app.cli import cleanup, dev_seed
from app.core.config import get_settings
from app.modules.auth.ratelimit import cleanup_expired
from app.modules.auth.service import cleanup_revoked
from app.modules.requests import service
from app.modules.requests.models import ReplenishmentRequest, RequestItem, RequestStatusHistory
from tests.conftest import create_request

API = "/api/v1"


@pytest.fixture
def runtime_engine():
    eng = create_engine(os.environ["DATABASE_URL"])
    yield eng
    eng.dispose()


def _one_request(client, worker, catalog):
    r = create_request(client, worker, catalog)
    assert r.status_code == 201
    return r.json()["id"]


@pytest.mark.parametrize(
    "sql",
    [
        "UPDATE request_status_history SET note = 'x'",
        "DELETE FROM request_status_history",
        "UPDATE request_items SET quantity = 5",
        "DELETE FROM request_items",
        "DELETE FROM requests",
        "UPDATE requests SET worker_id = worker_id, version = version + 1, shelf_name_snapshot = 'changed'",
        "UPDATE requests SET status = 'COMPLETED'",
    ],
)
def test_history_items_and_request_facts_are_immutable(client, worker, catalog, runtime_engine, sql):
    _one_request(client, worker, catalog)
    with pytest.raises(DBAPIError) as exc, runtime_engine.begin() as conn:
        conn.execute(text(sql))
    assert "42501" in str(exc.value.orig.sqlstate)


def test_runtime_role_cannot_change_schema(runtime_engine):
    for sql in (
        "CREATE TABLE intruder (id int)",
        "DROP TABLE users",
        "ALTER TABLE users ADD COLUMN x int",
        "TRUNCATE users",
    ):
        with pytest.raises((ProgrammingError, DBAPIError)), runtime_engine.begin() as conn:
            conn.execute(text(sql))


def test_runtime_role_is_not_superuser_or_owner(runtime_engine):
    with runtime_engine.connect() as conn:
        su = conn.execute(
            text("SELECT rolsuper, rolcreatedb, rolcreaterole FROM pg_roles WHERE rolname = current_user")
        )
        assert su.one() == (False, False, False)
        owner = conn.execute(text("SELECT tableowner FROM pg_tables WHERE tablename = 'users'")).scalar()
        assert owner != conn.execute(text("SELECT current_user")).scalar()


def test_tc22_failure_mid_transaction_leaves_nothing(app, worker, catalog, monkeypatch, db):
    real = service.RequestItem

    def broken(**kw):
        if kw["product_on_shelf_id"] == __import__("uuid").UUID(catalog["links"][1]):
            kw["quantity"] = 0  # violates the DB CHECK, fails at commit
        return real(**kw)

    monkeypatch.setattr(service, "RequestItem", broken)
    items = [
        {"product_on_shelf_id": catalog["links"][0], "quantity": 1},
        {"product_on_shelf_id": catalog["links"][1], "quantity": 1},
    ]
    with TestClient(app, raise_server_exceptions=False) as c:
        r = create_request(c, worker, catalog, items=items)
    assert r.status_code == 500
    counts = [
        db.scalar(select(func.count()).select_from(m))
        for m in (ReplenishmentRequest, RequestItem, RequestStatusHistory)
    ]
    assert counts == [0, 0, 0]


def test_tc47_cleanup_only_removes_expired(client, worker, catalog, owner_engine, db, capsys):
    _one_request(client, worker, catalog)
    client.post(f"{API}/auth/logout", headers=worker["h"])  # live revoked token
    with owner_engine.begin() as conn:
        uid = conn.execute(text("SELECT id FROM users LIMIT 1")).scalar()
        conn.execute(
            text(
                "INSERT INTO revoked_tokens (jti, user_id, expires_at) VALUES "
                "(gen_random_uuid(), :u, now() - interval '1 minute')"
            ),
            {"u": uid},
        )
        conn.execute(
            text(
                "INSERT INTO login_rate_limits (key_hash, window_started_at, attempts, updated_at) VALUES "
                "('old', now() - interval '2 hours', 3, now() - interval '2 hours'), "
                "('fresh', now(), 1, now())"
            )
        )
    assert cleanup.main() == 0
    assert "revoked_tokens=1 login_rate_limits=1" in capsys.readouterr().out
    with owner_engine.connect() as conn:
        assert conn.execute(text("SELECT count(*) FROM revoked_tokens")).scalar() == 1
        keys = {r[0] for r in conn.execute(text("SELECT key_hash FROM login_rate_limits"))}
        assert "fresh" in keys and "old" not in keys
        assert conn.execute(text("SELECT count(*) FROM requests")).scalar() == 1
    assert cleanup_revoked(db, datetime.now(UTC) + timedelta(hours=2)) == 1
    assert cleanup_expired(db, datetime.now(UTC) + timedelta(hours=2)) == len(keys)
    db.rollback()


def test_dev_seed_and_refusal(client, monkeypatch, capsys):
    assert dev_seed.main() == 0
    out = capsys.readouterr().out
    username = out.split("username: ")[1].split()[0]
    password = out.split("(shown once): ")[1].split()[0]
    r = client.post(f"{API}/auth/login", json={"username": username, "password": password})
    assert r.status_code == 200 and r.json()["user"]["must_change_password"] is True
    assert dev_seed.main() == 0 and "already has data" in capsys.readouterr().out
    monkeypatch.setattr(get_settings(), "APP_ENV", "production")
    assert dev_seed.main() == 3
