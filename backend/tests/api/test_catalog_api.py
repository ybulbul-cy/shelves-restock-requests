"""TC-12..TC-18: products, shelves, product-on-shelf links and stock status."""

import uuid

from tests.conftest import create_request

API = "/api/v1"


def test_tc13_product_crud_search_archive_restore(client, manager, worker, catalog):
    h = manager["h"]
    r = client.post(
        f"{API}/products", headers=h, json={"sku": " MILK-1L ", "name": " حليب كامل ", "unit": "علبة"}
    )
    assert r.status_code == 201
    p = r.json()
    assert p["sku"] == "milk-1l" and p["name"] == "حليب كامل" and p["is_active"] is True
    assert client.get(f"{API}/products/{p['id']}", headers=h).json()["id"] == p["id"]
    for q in ("milk", "حليب", "MILK"):
        res = client.get(f"{API}/products", headers=h, params={"q": q}).json()
        assert [x["id"] for x in res["items"]] == [p["id"]], q
    assert client.get(f"{API}/products", headers=h, params={"q": "%"}).json()["total"] == 0
    # snapshot: a request taken before the rename keeps the old name/sku
    req = create_request(client, worker, catalog).json()
    pid = catalog["products"][0]
    r = client.patch(
        f"{API}/products/{pid}", headers=h, json={"name": "Renamed", "sku": "new-sku", "unit": "kg"}
    )
    assert r.status_code == 200 and r.json()["sku"] == "new-sku"
    item = client.get(f"{API}/requests/{req['id']}", headers=worker["h"]).json()["items"][0]
    assert item["name"] == "Product 0" and item["sku"].startswith("sku-0-") and item["unit"] == "box"
    # archive and restore
    assert (
        client.patch(f"{API}/products/{pid}", headers=h, json={"is_active": False}).json()["is_active"]
        is False
    )
    archived = client.get(f"{API}/products", headers=h, params={"is_active": False}).json()
    assert [x["id"] for x in archived["items"]] == [pid]
    assert (
        client.patch(f"{API}/products/{pid}", headers=h, json={"is_active": True}).json()["is_active"] is True
    )
    assert client.get(f"{API}/products/{uuid.uuid4()}", headers=h).status_code == 404


def test_product_validation(client, manager):
    h = manager["h"]
    for body in (
        {"sku": "bad sku", "name": "x", "unit": "u"},
        {"sku": "a" * 65, "name": "x", "unit": "u"},
        {"sku": "ok", "name": "", "unit": "u"},
        {"sku": "ok", "name": "x" * 121, "unit": "u"},
        {"sku": "ok", "name": "x", "unit": "u" * 31},
        {"sku": "ok", "name": "x\x07", "unit": "u"},
        {"sku": "ok", "name": "x", "unit": "u", "id": str(uuid.uuid4())},
    ):
        assert client.post(f"{API}/products", headers=h, json=body).status_code == 422, body
    pid = client.post(f"{API}/products", headers=h, json={"sku": "ok", "name": "x", "unit": "u"}).json()["id"]
    for body in ({}, {"name": None}, {"sku": None}, {"is_active": None}, {"is_active": 1}):
        assert client.patch(f"{API}/products/{pid}", headers=h, json=body).status_code == 422, body


def test_tc12_duplicate_sku_and_shelf_code_after_normalisation(client, manager):
    h = manager["h"]
    assert (
        client.post(f"{API}/products", headers=h, json={"sku": "Dup-1", "name": "x", "unit": "u"}).status_code
        == 201
    )
    r = client.post(f"{API}/products", headers=h, json={"sku": " dup-1", "name": "y", "unit": "u"})
    assert r.status_code == 409 and r.json()["error"]["details"][0]["field"] == "sku"
    other = client.post(f"{API}/products", headers=h, json={"sku": "other", "name": "y", "unit": "u"}).json()
    assert client.patch(f"{API}/products/{other['id']}", headers=h, json={"sku": "DUP-1"}).status_code == 409
    assert client.post(f"{API}/shelves", headers=h, json={"code": "S-1", "name": "x"}).status_code == 201
    assert client.post(f"{API}/shelves", headers=h, json={"code": "s-1", "name": "y"}).status_code == 409


def test_tc14_shelf_crud_and_worker_visibility(client, manager, worker):
    h = manager["h"]
    r = client.post(
        f"{API}/shelves", headers=h, json={"code": "D-9", "name": "الألبان", "location": " الممر D "}
    )
    assert r.status_code == 201
    s = r.json()
    assert s["code"] == "d-9" and s["location"] == "الممر D"
    assert client.get(f"{API}/shelves", headers=worker["h"], params={"q": "ألبان"}).json()["total"] == 1
    r = client.patch(f"{API}/shelves/{s['id']}", headers=h, json={"location": None, "name": "Dairy"})
    assert r.json()["location"] is None and r.json()["name"] == "Dairy"
    client.patch(f"{API}/shelves/{s['id']}", headers=h, json={"is_active": False})
    assert client.get(f"{API}/shelves", headers=worker["h"]).json()["total"] == 0
    assert client.get(f"{API}/shelves/{s['id']}", headers=worker["h"]).status_code == 404
    assert client.get(f"{API}/shelves/{s['id']}/products", headers=worker["h"]).status_code == 404
    assert client.get(f"{API}/shelves", headers=worker["h"], params={"is_active": False}).status_code == 403
    assert client.get(f"{API}/shelves", headers=h, params={"is_active": False}).json()["total"] == 1
    assert client.get(f"{API}/shelves/{s['id']}", headers=h).status_code == 200
    client.patch(f"{API}/shelves/{s['id']}", headers=h, json={"is_active": True})
    assert client.get(f"{API}/shelves/{s['id']}", headers=worker["h"]).status_code == 200
    for body in ({}, {"name": None}, {"code": "bad code"}, {"location": "x" * 201}):
        assert client.patch(f"{API}/shelves/{s['id']}", headers=h, json=body).status_code == 422, body
    assert client.patch(f"{API}/shelves/{uuid.uuid4()}", headers=h, json={"name": "x"}).status_code == 404


def test_shelves_pagination_order(client, manager, worker):
    h = manager["h"]
    for code in ("c-3", "a-1", "b-2"):
        client.post(f"{API}/shelves", headers=h, json={"code": code, "name": code})
    p1 = client.get(f"{API}/shelves", headers=worker["h"], params={"page_size": 2}).json()
    p2 = client.get(f"{API}/shelves", headers=worker["h"], params={"page_size": 2, "page": 2}).json()
    assert [s["code"] for s in p1["items"] + p2["items"]] == ["a-1", "b-2", "c-3"] and p1["total"] == 3


def test_tc15_link_duplicates_and_invalid_targets(client, manager, catalog):
    h = manager["h"]
    shelf = catalog["shelf_a"]
    body = {
        "product_id": catalog["products"][0],
        "current_quantity": 1,
        "critical_threshold": 0,
        "low_threshold": 1,
    }
    assert client.post(f"{API}/shelves/{shelf}/products", headers=h, json=body).status_code == 409
    assert (
        client.post(
            f"{API}/shelves/{shelf}/products", headers=h, json={**body, "product_id": str(uuid.uuid4())}
        ).status_code
        == 404
    )
    assert client.post(f"{API}/shelves/{uuid.uuid4()}/products", headers=h, json=body).status_code == 404
    pid = catalog["products"][3]
    client.patch(f"{API}/products/{pid}", headers=h, json={"is_active": False})
    r = client.post(f"{API}/shelves/{shelf}/products", headers=h, json={**body, "product_id": pid})
    assert r.status_code == 422
    client.patch(f"{API}/products/{pid}", headers=h, json={"is_active": True})
    client.patch(f"{API}/shelves/{shelf}", headers=h, json={"is_active": False})
    assert (
        client.post(
            f"{API}/shelves/{shelf}/products", headers=h, json={**body, "product_id": pid}
        ).status_code
        == 422
    )
    assert (
        client.post(
            f"{API}/shelves/{shelf}/products", headers=h, json={**body, "product_id": pid, "shelf_id": shelf}
        ).status_code
        == 422
    )
    # a product may be on several shelves
    client.patch(f"{API}/shelves/{shelf}", headers=h, json={"is_active": True})
    assert (
        client.post(
            f"{API}/shelves/{catalog['shelf_b']}/products",
            headers=h,
            json={**body, "product_id": catalog["products"][0]},
        ).status_code
        == 201
    )


def test_tc16_stock_status_boundaries(client, manager, catalog):
    h = manager["h"]
    shelf, link = catalog["shelf_a"], catalog["links"][0]
    for q, expected in ((2, "CRITICAL"), (3, "LOW"), (8, "LOW"), (9, "AVAILABLE"), (0, "CRITICAL")):
        r = client.patch(f"{API}/shelves/{shelf}/products/{link}", headers=h, json={"current_quantity": q})
        assert r.status_code == 200 and r.json()["stock_status"] == expected, q
    r = client.get(f"{API}/shelves/{shelf}/products", headers=h, params={"stock_status": "CRITICAL"}).json()
    assert [x["id"] for x in r["items"]] == [link]
    r = client.get(f"{API}/shelves/{shelf}/products", headers=h, params={"stock_status": "LOW"}).json()
    assert r["total"] == 2
    r = client.get(f"{API}/shelves/{shelf}/products", headers=h, params={"stock_status": "BOGUS"})
    assert r.status_code == 422


def test_tc17_invalid_thresholds_rejected_without_change(client, manager, catalog):
    h = manager["h"]
    shelf, link = catalog["shelf_a"], catalog["links"][0]
    for body in (
        {"critical_threshold": -1},
        {"low_threshold": 2},
        {"low_threshold": 1},
        {"current_quantity": -1},
        {"current_quantity": 1_000_000},
        {"current_quantity": 1.5},
        {"current_quantity": "3"},
        {"critical_threshold": 8},
        {"product_id": catalog["products"][3]},
        {},
        {"low_threshold": None},
    ):
        r = client.patch(f"{API}/shelves/{shelf}/products/{link}", headers=h, json=body)
        assert r.status_code == 422, (body, r.text)
    after = client.get(f"{API}/shelves/{shelf}/products", headers=h).json()["items"]
    row = next(x for x in after if x["id"] == link)
    assert (row["current_quantity"], row["critical_threshold"], row["low_threshold"]) == (5, 2, 8)
    body = {
        "product_id": catalog["products"][3],
        "current_quantity": 1,
        "critical_threshold": 5,
        "low_threshold": 5,
    }
    assert client.post(f"{API}/shelves/{shelf}/products", headers=h, json=body).status_code == 422
    assert (
        client.patch(
            f"{API}/shelves/{shelf}/products/{catalog['link_b']}", headers=h, json={"current_quantity": 1}
        ).status_code
        == 404
    )


def test_tc18_disabled_link_or_archived_product_hidden_from_worker(client, manager, worker, catalog):
    h, shelf = manager["h"], catalog["shelf_a"]
    links = catalog["links"]
    client.patch(f"{API}/shelves/{shelf}/products/{links[0]}", headers=h, json={"is_active": False})
    client.patch(f"{API}/products/{catalog['products'][1]}", headers=h, json={"is_active": False})
    seen = client.get(f"{API}/shelves/{shelf}/products", headers=worker["h"]).json()
    assert [x["id"] for x in seen["items"]] == [links[2]]
    assert (
        client.get(
            f"{API}/shelves/{shelf}/products", headers=worker["h"], params={"is_active": True}
        ).status_code
        == 403
    )
    mgr = client.get(f"{API}/shelves/{shelf}/products", headers=h).json()
    flags = {x["id"]: (x["is_active"], x["product_is_active"]) for x in mgr["items"]}
    assert flags[links[0]] == (False, True) and flags[links[1]] == (True, False)
    assert (
        client.get(f"{API}/shelves/{shelf}/products", headers=h, params={"is_active": False}).json()["total"]
        == 1
    )
    r = client.get(f"{API}/shelves/{shelf}/products", headers=worker["h"], params={"q": "Product 2"}).json()
    assert r["total"] == 1
