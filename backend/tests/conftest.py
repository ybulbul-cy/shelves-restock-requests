"""Test harness: real PostgreSQL (APP_ENV=test), migrated with Alembic, tables truncated per test.

Settings come from the environment, or from ../var/.env.test written by scripts/devstack.py.
The schema owner (MIGRATION_DATABASE_URL) is used only for migration and TRUNCATE; the app runs as
the least-privilege runtime role exactly as in production.
"""

from __future__ import annotations

import logging
import os
import secrets
import subprocess
import sys
import uuid
from collections.abc import Iterator
from pathlib import Path

import pytest

BACKEND = Path(__file__).resolve().parents[1]
ENV_FILE = BACKEND.parent / "var" / ".env.test"

if "DATABASE_URL" not in os.environ and ENV_FILE.exists():
    for line in ENV_FILE.read_text().splitlines():
        if line and not line.startswith("#") and "=" in line:
            k, v = line.split("=", 1)
            os.environ.setdefault(k, v)

if os.environ.get("APP_ENV") != "test":
    raise RuntimeError("Tests refuse to run unless APP_ENV=test")

from fastapi.testclient import TestClient  # noqa: E402
from sqlalchemy import create_engine, text  # noqa: E402

from app.db.base import Role  # noqa: E402
from app.db.session import get_sessionmaker  # noqa: E402
from app.main import create_app  # noqa: E402
from app.modules.auth.service import create_account  # noqa: E402

logging.getLogger("httpx2").setLevel(logging.WARNING)
logging.getLogger("httpx").setLevel(logging.WARNING)

TABLES = (
    "request_status_history, request_items, requests, product_on_shelves, products, shelves, "
    "revoked_tokens, login_rate_limits, users"
)


@pytest.fixture(scope="session")
def owner_engine():
    url = os.environ["MIGRATION_DATABASE_URL"]
    subprocess.run(
        [sys.executable, "-m", "alembic", "upgrade", "head"], cwd=BACKEND, check=True, capture_output=True
    )
    engine = create_engine(url, future=True)
    yield engine
    engine.dispose()


@pytest.fixture(autouse=True)
def clean_db(owner_engine) -> Iterator[None]:
    with owner_engine.begin() as conn:
        conn.execute(text(f"TRUNCATE {TABLES} RESTART IDENTITY CASCADE"))
    yield


@pytest.fixture(scope="session")
def app():
    return create_app()


@pytest.fixture
def client(app) -> Iterator[TestClient]:
    with TestClient(app, client=("198.51.100.7", 50000)) as c:
        yield c


@pytest.fixture
def db():
    with get_sessionmaker()() as session:
        yield session


def new_password() -> str:
    return "Pw-" + secrets.token_urlsafe(15)


def make_user(role: Role = Role.WORKER, *, must_change: bool = False, name: str | None = None):
    password = new_password()
    username = f"{role.value[0].lower()}{secrets.token_hex(5)}"
    with get_sessionmaker()() as s:
        user = create_account(s, username, name or f"User {username}", password, role, must_change)
        s.commit()
        return user.id, username, password


def login(client: TestClient, username: str, password: str) -> dict[str, str]:
    r = client.post("/api/v1/auth/login", json={"username": username, "password": password})
    assert r.status_code == 200, r.text
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


@pytest.fixture
def manager(client):
    uid, username, password = make_user(Role.MANAGER, name="Manager One")
    return {"id": uid, "username": username, "password": password, "h": login(client, username, password)}


@pytest.fixture
def worker(client):
    uid, username, password = make_user(Role.WORKER, name="Worker One")
    return {"id": uid, "username": username, "password": password, "h": login(client, username, password)}


@pytest.fixture
def worker2(client):
    uid, username, password = make_user(Role.WORKER, name="Worker Two")
    return {"id": uid, "username": username, "password": password, "h": login(client, username, password)}


@pytest.fixture
def catalog(client, manager):
    """Two shelves; shelf A holds three products, shelf B one. Returns ids."""
    h = manager["h"]
    out: dict[str, object] = {"products": [], "links": []}
    for i in range(4):
        r = client.post(
            "/api/v1/products",
            headers=h,
            json={"sku": f"sku-{i}-{uuid.uuid4().hex[:6]}", "name": f"Product {i}", "unit": "box"},
        )
        assert r.status_code == 201, r.text
        out["products"].append(r.json()["id"])
    shelves = []
    for code in ("a-01", "b-02"):
        r = client.post("/api/v1/shelves", headers=h, json={"code": code, "name": f"Shelf {code}"})
        assert r.status_code == 201, r.text
        shelves.append(r.json()["id"])
    out["shelf_a"], out["shelf_b"] = shelves
    for pid in out["products"][:3]:
        r = client.post(
            f"/api/v1/shelves/{shelves[0]}/products",
            headers=h,
            json={"product_id": pid, "current_quantity": 5, "critical_threshold": 2, "low_threshold": 8},
        )
        assert r.status_code == 201, r.text
        out["links"].append(r.json()["id"])
    r = client.post(
        f"/api/v1/shelves/{shelves[1]}/products",
        headers=h,
        json={
            "product_id": out["products"][3],
            "current_quantity": 1,
            "critical_threshold": 2,
            "low_threshold": 8,
        },
    )
    assert r.status_code == 201, r.text
    out["link_b"] = r.json()["id"]
    return out


def new_key() -> str:
    return str(uuid.uuid4())


def create_request(client, worker, catalog, *, key: str | None = None, items=None, note=None):
    body = {
        "shelf_id": catalog["shelf_a"],
        "items": items or [{"product_on_shelf_id": catalog["links"][0], "quantity": 3}],
    }
    if note is not None:
        body["note"] = note
    return client.post(
        "/api/v1/requests", headers={**worker["h"], "Idempotency-Key": key or new_key()}, json=body
    )
