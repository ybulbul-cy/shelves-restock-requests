"""TC-19..TC-32, TC-34, TC-35: replenishment requests, lifecycle and dashboard."""

import uuid
from datetime import UTC, datetime, timedelta

from sqlalchemy import func, select

from app.modules.requests.models import ReplenishmentRequest, RequestItem, RequestStatusHistory
from tests.conftest import create_request, new_key

API = "/api/v1"


def _counts(db):
    return tuple(
        db.scalar(select(func.count()).select_from(m))
        for m in (ReplenishmentRequest, RequestItem, RequestStatusHistory)
    )


def _patch(client, manager, rid, status, version, note=None):
    body = {"status": status, "expected_version": version}
    if note is not None:
        body["note"] = note
    return client.patch(f"{API}/requests/{rid}/status", headers=manager["h"], json=body)


def test_tc19_valid_multi_item_request(client, worker, catalog):
    items = [
        {"product_on_shelf_id": catalog["links"][2], "quantity": 9999},
        {"product_on_shelf_id": catalog["links"][0], "quantity": 1},
    ]
    r = create_request(client, worker, catalog, items=items, note="  تزويد  ")
    assert r.status_code == 201
    d = r.json()
    assert d["status"] == "PENDING" and d["version"] == 1 and d["note"] == "تزويد"
    assert d["request_number"].startswith("SH-") and len(d["request_number"]) == 11
    assert d["worker_id"] == str(worker["id"]) and d["worker_name"] == "Worker One"
    assert d["shelf_code"] == "a-01" and d["shelf_name"] == "Shelf a-01"
    assert d["item_count"] == 2 and d["total_quantity"] == 10000
    assert {i["name"] for i in d["items"]} == {"Product 0", "Product 2"}
    assert d["history"] == [
        {
            "sequence": 1,
            "from_status": None,
            "to_status": "PENDING",
            "actor_name": "Worker One",
            "note": None,
            "created_at": d["history"][0]["created_at"],
        }
    ]
    second = create_request(client, worker, catalog).json()
    assert int(second["request_number"][3:]) == int(d["request_number"][3:]) + 1


def test_tc20_invalid_quantities_and_item_counts(client, worker, catalog, db):
    link = catalog["links"][0]
    bad_items = [
        [{"product_on_shelf_id": link, "quantity": 0}],
        [{"product_on_shelf_id": link, "quantity": -1}],
        [{"product_on_shelf_id": link, "quantity": 1.5}],
        [{"product_on_shelf_id": link, "quantity": "2"}],
        [{"product_on_shelf_id": link, "quantity": 10000}],
        [{"product_on_shelf_id": link, "quantity": True}],
        [],
        [{"product_on_shelf_id": str(uuid.uuid4()), "quantity": 1} for _ in range(101)],
        [{"product_on_shelf_id": link, "quantity": 1}, {"product_on_shelf_id": link, "quantity": 2}],
        [{"product_on_shelf_id": link, "quantity": 1, "price": 0}],
    ]
    for items in bad_items:
        r = client.post(
            f"{API}/requests",
            headers={**worker["h"], "Idempotency-Key": new_key()},
            json={"shelf_id": catalog["shelf_a"], "items": items},
        )
        assert r.status_code == 422, (items[:2], r.text)
        assert r.json()["error"]["code"] == "VALIDATION_ERROR"
    for extra in ({"status": "COMPLETED"}, {"worker_id": str(uuid.uuid4())}, {"request_number": "SH-1"}):
        r = client.post(
            f"{API}/requests",
            headers={**worker["h"], "Idempotency-Key": new_key()},
            json={
                "shelf_id": catalog["shelf_a"],
                "items": [{"product_on_shelf_id": link, "quantity": 1}],
                **extra,
            },
        )
        assert r.status_code == 422
    assert _counts(db) == (0, 0, 0)


def test_idempotency_key_required_and_uuid(client, worker, catalog):
    body = {
        "shelf_id": catalog["shelf_a"],
        "items": [{"product_on_shelf_id": catalog["links"][0], "quantity": 1}],
    }
    assert client.post(f"{API}/requests", headers=worker["h"], json=body).status_code == 422
    r = client.post(f"{API}/requests", headers={**worker["h"], "Idempotency-Key": "abc"}, json=body)
    assert r.status_code == 422 and r.json()["error"]["details"][0]["field"] == "Idempotency-Key"


def test_tc21_foreign_or_inactive_items_roll_back_everything(client, manager, worker, catalog, db):
    good = {"product_on_shelf_id": catalog["links"][0], "quantity": 1}
    foreign = {"product_on_shelf_id": catalog["link_b"], "quantity": 1}
    r = create_request(client, worker, catalog, items=[good, foreign])
    assert r.status_code == 422 and r.json()["error"]["details"][0]["reason"] == "not_on_shelf"
    r = create_request(
        client, worker, catalog, items=[good, {"product_on_shelf_id": str(uuid.uuid4()), "quantity": 1}]
    )
    assert r.status_code == 422
    client.patch(
        f"{API}/shelves/{catalog['shelf_a']}/products/{catalog['links'][1]}",
        headers=manager["h"],
        json={"is_active": False},
    )
    r = create_request(
        client, worker, catalog, items=[good, {"product_on_shelf_id": catalog["links"][1], "quantity": 2}]
    )
    assert r.status_code == 422 and r.json()["error"]["details"][0]["reason"] == "inactive"
    client.patch(f"{API}/products/{catalog['products'][2]}", headers=manager["h"], json={"is_active": False})
    r = create_request(
        client, worker, catalog, items=[{"product_on_shelf_id": catalog["links"][2], "quantity": 1}]
    )
    assert r.status_code == 422
    client.patch(f"{API}/shelves/{catalog['shelf_a']}", headers=manager["h"], json={"is_active": False})
    r = create_request(client, worker, catalog, items=[good])
    assert r.status_code == 422 and r.json()["error"]["details"][0]["field"] == "shelf_id"
    r = client.post(
        f"{API}/requests",
        headers={**worker["h"], "Idempotency-Key": new_key()},
        json={"shelf_id": str(uuid.uuid4()), "items": [good]},
    )
    assert r.status_code == 422
    assert _counts(db) == (0, 0, 0)


def test_tc23_tc34_idempotent_retry_returns_original(client, worker, catalog, db):
    key = new_key()
    first = create_request(client, worker, catalog, key=key, note="x")
    assert first.status_code == 201
    again = create_request(client, worker, catalog, key=key, note=" x ")  # same after normalisation
    assert again.status_code == 200 and again.json()["id"] == first.json()["id"]
    assert _counts(db) == (1, 1, 1)


def test_idempotent_retry_ignores_item_order(client, worker, catalog):
    key = new_key()
    a = [
        {"product_on_shelf_id": catalog["links"][0], "quantity": 1},
        {"product_on_shelf_id": catalog["links"][1], "quantity": 2},
    ]
    first = create_request(client, worker, catalog, key=key, items=a)
    second = create_request(client, worker, catalog, key=key, items=list(reversed(a)))
    assert (first.status_code, second.status_code) == (201, 200)
    assert first.json()["id"] == second.json()["id"]


def test_idempotent_retry_shows_current_state(client, manager, worker, catalog):
    key = new_key()
    rid = create_request(client, worker, catalog, key=key).json()["id"]
    _patch(client, manager, rid, "PROCESSING", 1)
    again = create_request(client, worker, catalog, key=key).json()
    assert again["status"] == "PROCESSING" and again["version"] == 2


def test_tc24_same_key_different_payload_conflicts(client, worker, worker2, catalog, db):
    key = new_key()
    assert create_request(client, worker, catalog, key=key).status_code == 201
    r = create_request(
        client, worker, catalog, key=key, items=[{"product_on_shelf_id": catalog["links"][0], "quantity": 4}]
    )
    assert r.status_code == 409 and r.json()["error"]["details"][0]["reason"] == "payload_mismatch"
    assert create_request(client, worker, catalog, key=key, note="other").status_code == 409
    # keys are scoped per worker
    assert create_request(client, worker2, catalog, key=key).status_code == 201
    assert _counts(db)[0] == 2


def test_tc25_no_api_edits_or_deletes_requests(client, manager, worker, catalog):
    rid = create_request(client, worker, catalog).json()["id"]
    for h in (worker["h"], manager["h"]):
        assert client.delete(f"{API}/requests/{rid}", headers=h).status_code == 405
        assert client.put(f"{API}/requests/{rid}", headers=h, json={}).status_code == 405
        assert client.patch(f"{API}/requests/{rid}", headers=h, json={"note": "x"}).status_code == 405
    r = client.patch(
        f"{API}/requests/{rid}/status",
        headers=manager["h"],
        json={"status": "PROCESSING", "expected_version": 1, "items": []},
    )
    assert r.status_code == 422
    assert client.get(f"{API}/requests/{rid}", headers=worker["h"]).json()["version"] == 1


def test_tc26_workers_only_see_their_own(client, worker, worker2, manager, catalog):
    mine = create_request(client, worker, catalog).json()["id"]
    theirs = create_request(client, worker2, catalog).json()["id"]
    r = client.get(f"{API}/requests/{theirs}", headers=worker["h"])
    assert r.status_code == 404 and r.json()["error"]["code"] == "NOT_FOUND"
    assert client.get(f"{API}/requests/{uuid.uuid4()}", headers=worker["h"]).status_code == 404
    listing = client.get(f"{API}/requests", headers=worker["h"]).json()
    assert [x["id"] for x in listing["items"]] == [mine] and listing["total"] == 1
    for params in ({"worker_id": str(worker2["id"])}, {"q": "SH-"}):
        assert client.get(f"{API}/requests", headers=worker["h"], params=params).status_code == 403
    assert client.get(f"{API}/requests", headers=manager["h"]).json()["total"] == 2


def test_tc27_manager_filters_search_and_paging(client, manager, worker, worker2, catalog, owner_engine):
    from sqlalchemy import text

    ids = [create_request(client, worker, catalog).json() for _ in range(3)]
    other = client.post(
        f"{API}/requests",
        headers={**worker2["h"], "Idempotency-Key": new_key()},
        json={
            "shelf_id": catalog["shelf_b"],
            "items": [{"product_on_shelf_id": catalog["link_b"], "quantity": 2}],
        },
    ).json()
    _patch(client, manager, ids[0]["id"], "PROCESSING", 1)
    with owner_engine.begin() as conn:  # spread creation times so the period filter is meaningful
        conn.execute(text("ALTER TABLE requests DISABLE TRIGGER trg_requests_guard"))
        conn.execute(
            text("UPDATE requests SET created_at = now() - interval '3 days' WHERE id = :i"),
            {"i": ids[1]["id"]},
        )
        conn.execute(text("ALTER TABLE requests ENABLE TRIGGER trg_requests_guard"))
    h = manager["h"]

    def ids_of(**params):
        res = client.get(f"{API}/requests", headers=h, params=params)
        assert res.status_code == 200, res.text
        return [x["id"] for x in res.json()["items"]]

    assert ids_of(status="PROCESSING") == [ids[0]["id"]]
    assert ids_of(shelf_id=catalog["shelf_b"]) == [other["id"]]
    assert set(ids_of(worker_id=str(worker["id"]))) == {x["id"] for x in ids}
    assert ids_of(q=ids[2]["request_number"].lower()) == [ids[2]["id"]]
    assert ids_of(q="%") == []
    now = datetime.now(UTC)
    assert ids_of(
        **{"from": (now - timedelta(days=4)).isoformat(), "to": (now - timedelta(days=2)).isoformat()}
    ) == [ids[1]["id"]]
    assert ids[1]["id"] not in ids_of(**{"from": (now - timedelta(days=1)).isoformat()})
    # newest first, stable paging, no overlap
    all_ids = ids_of(page_size=100)
    assert all_ids[-1] == ids[1]["id"] and len(all_ids) == 4
    paged = ids_of(page=1, page_size=3) + ids_of(page=2, page_size=3)
    assert paged == all_ids
    assert (
        client.get(
            f"{API}/requests", headers=h, params={"from": now.isoformat(), "to": now.isoformat()}
        ).status_code
        == 422
    )
    assert client.get(f"{API}/requests", headers=h, params={"from": "2026-01-01T00:00:00"}).status_code == 422
    assert client.get(f"{API}/requests", headers=h, params={"status": "pending"}).status_code == 422
    summary = client.get(f"{API}/requests", headers=h).json()["items"][0]
    assert set(summary) == {
        "id",
        "request_number",
        "worker_name",
        "shelf_name",
        "status",
        "item_count",
        "total_quantity",
        "version",
        "created_at",
        "updated_at",
    }


def test_tc28_tc32_full_lifecycle_does_not_touch_stock(client, manager, worker, catalog):
    rid = create_request(client, worker, catalog).json()["id"]
    r = _patch(client, manager, rid, "PROCESSING", 1, note="بدأ التجهيز")
    assert r.status_code == 200 and r.json()["version"] == 2
    r = _patch(client, manager, rid, "COMPLETED", 2)
    d = r.json()
    assert d["status"] == "COMPLETED" and d["version"] == 3
    assert [(x["sequence"], x["from_status"], x["to_status"]) for x in d["history"]] == [
        (1, None, "PENDING"),
        (2, "PENDING", "PROCESSING"),
        (3, "PROCESSING", "COMPLETED"),
    ]
    assert d["history"][1]["note"] == "بدأ التجهيز" and d["history"][1]["actor_name"] == "Manager One"
    links = client.get(f"{API}/shelves/{catalog['shelf_a']}/products", headers=manager["h"]).json()["items"]
    assert all(x["current_quantity"] == 5 for x in links)
    assert client.get(f"{API}/requests/{rid}", headers=worker["h"]).json()["status"] == "COMPLETED"


def test_tc29_illegal_transitions_conflict_without_event(client, manager, worker, catalog):
    rid = create_request(client, worker, catalog).json()["id"]
    for target in ("COMPLETED", "PENDING"):
        r = _patch(client, manager, rid, target, 1)
        assert r.status_code == 409, target
    _patch(client, manager, rid, "PROCESSING", 1)
    assert _patch(client, manager, rid, "PENDING", 2).status_code == 409
    assert _patch(client, manager, rid, "PROCESSING", 2).status_code == 409
    _patch(client, manager, rid, "COMPLETED", 2)
    for target in ("PENDING", "PROCESSING", "CANCELLED", "COMPLETED"):
        assert _patch(client, manager, rid, target, 3, note="x").status_code == 409
    d = client.get(f"{API}/requests/{rid}", headers=manager["h"]).json()
    assert len(d["history"]) == 3 and d["version"] == 3
    assert _patch(client, manager, str(uuid.uuid4()), "PROCESSING", 1).status_code == 404
    assert _patch(client, manager, rid, "DONE", 3).status_code == 422
    assert (
        client.patch(
            f"{API}/requests/{rid}/status",
            headers=manager["h"],
            json={"status": "PROCESSING", "expected_version": "3"},
        ).status_code
        == 422
    )


def test_tc30_cancel_needs_reason(client, manager, worker, catalog):
    a = create_request(client, worker, catalog).json()["id"]
    b = create_request(client, worker, catalog).json()["id"]
    for rid in (a,):
        for note in (None, "   "):
            r = _patch(client, manager, rid, "CANCELLED", 1, note=note)
            assert r.status_code == 422 and r.json()["error"]["details"][0]["reason"] == "required_for_cancel"
    assert _patch(client, manager, a, "CANCELLED", 1, note="الصنف غير متوفر").json()["status"] == "CANCELLED"
    _patch(client, manager, b, "PROCESSING", 1)
    d = _patch(client, manager, b, "CANCELLED", 2, note="تلف").json()
    assert d["history"][-1]["note"] == "تلف" and d["version"] == 3
    assert _patch(client, manager, b, "CANCELLED", 3, note="x" * 501).status_code == 422


def test_tc31_stale_version_conflict(client, manager, worker, catalog):
    rid = create_request(client, worker, catalog).json()["id"]
    assert _patch(client, manager, rid, "PROCESSING", 1).status_code == 200
    r = _patch(client, manager, rid, "CANCELLED", 1, note="late")
    assert r.status_code == 409 and r.json()["error"]["details"][0]["reason"] == "stale"
    assert len(client.get(f"{API}/requests/{rid}", headers=manager["h"]).json()["history"]) == 2


def test_tc35_dashboard_matches_database(client, manager, worker, catalog, db):
    empty = client.get(f"{API}/dashboard/summary", headers=manager["h"]).json()
    assert empty == {"PENDING": 0, "PROCESSING": 0, "COMPLETED": 0, "CANCELLED": 0, "total": 0}
    ids = [create_request(client, worker, catalog).json()["id"] for _ in range(4)]
    _patch(client, manager, ids[0], "PROCESSING", 1)
    _patch(client, manager, ids[1], "CANCELLED", 1, note="x")
    _patch(client, manager, ids[2], "PROCESSING", 1)
    _patch(client, manager, ids[2], "COMPLETED", 2)
    s = client.get(f"{API}/dashboard/summary", headers=manager["h"]).json()
    assert s == {"PENDING": 1, "PROCESSING": 1, "COMPLETED": 1, "CANCELLED": 1, "total": 4}
    db_counts = dict(
        db.execute(
            select(ReplenishmentRequest.status, func.count()).group_by(ReplenishmentRequest.status)
        ).all()
    )
    assert {k.value: v for k, v in db_counts.items()} == {k: v for k, v in s.items() if k != "total"}
