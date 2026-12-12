"""TC-23, TC-31, TC-37 under real concurrency: several threads, separate DB connections."""

import threading
from concurrent.futures import ThreadPoolExecutor

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select

from app.modules.requests.models import ReplenishmentRequest, RequestStatusHistory
from tests.conftest import create_request, make_user, new_key

API = "/api/v1"
pytestmark = pytest.mark.concurrency


def _parallel(app, n, fn):
    barrier = threading.Barrier(n)

    def run(i):
        with TestClient(app, client=("198.51.100.7", 40000 + i)) as c:
            barrier.wait()
            return fn(c, i)

    with ThreadPoolExecutor(max_workers=n) as pool:
        return list(pool.map(run, range(n)))


def test_tc23_same_key_concurrently_creates_one(app, worker, catalog, db):
    key = new_key()
    results = _parallel(app, 8, lambda c, i: create_request(c, worker, catalog, key=key))
    codes = sorted(r.status_code for r in results)
    assert codes.count(201) == 1 and codes.count(200) == 7, codes
    assert len({r.json()["id"] for r in results}) == 1
    assert db.scalar(select(func.count()).select_from(ReplenishmentRequest)) == 1
    assert db.scalar(select(func.count()).select_from(RequestStatusHistory)) == 1


def test_parallel_creates_get_unique_numbers(app, worker, catalog, manager):
    results = _parallel(app, 8, lambda c, i: create_request(c, worker, catalog))
    assert all(r.status_code == 201 for r in results)
    numbers = {r.json()["request_number"] for r in results}
    assert len(numbers) == 8


def test_creates_race_with_link_deactivation(app, manager, worker, catalog, db):
    def act(c, i):
        if i == 0:
            return c.patch(
                f"{API}/shelves/{catalog['shelf_a']}/products/{catalog['links'][0]}",
                headers=manager["h"],
                json={"is_active": False},
            )
        return create_request(c, worker, catalog)

    results = _parallel(app, 6, act)
    assert results[0].status_code == 200
    assert all(r.status_code in (201, 422) for r in results[1:])
    created = sum(r.status_code == 201 for r in results[1:])
    assert db.scalar(select(func.count()).select_from(ReplenishmentRequest)) == created


def test_tc31_concurrent_status_changes_one_wins(app, client, manager, worker, catalog):
    rid = create_request(client, worker, catalog).json()["id"]
    targets = ["PROCESSING", "CANCELLED"] * 4

    def act(c, i):
        body = {"status": targets[i], "expected_version": 1}
        if targets[i] == "CANCELLED":
            body["note"] = "race"
        return c.patch(f"{API}/requests/{rid}/status", headers=manager["h"], json=body)

    results = _parallel(app, 8, act)
    codes = sorted(r.status_code for r in results)
    assert codes.count(200) == 1 and codes.count(409) == 7, codes
    d = client.get(f"{API}/requests/{rid}", headers=manager["h"]).json()
    assert d["version"] == 2 and len(d["history"]) == 2


def test_tc37_concurrent_failed_logins_are_all_counted(app):
    _, username, pw = make_user()
    results = _parallel(
        app,
        10,
        lambda c, i: c.post(f"{API}/auth/login", json={"username": username, "password": "Bad-password-00"}),
    )
    # each thread uses a different source port but the same IP, so the user+IP counter is shared
    codes = sorted(r.status_code for r in results)
    assert set(codes) <= {401, 429} and codes.count(401) <= 5
    with TestClient(app, client=("198.51.100.7", 1)) as c:
        assert c.post(f"{API}/auth/login", json={"username": username, "password": pw}).status_code == 429
