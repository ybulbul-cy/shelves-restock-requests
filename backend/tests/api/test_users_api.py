"""TC-06, TC-09, TC-11, TC-12: worker accounts and the manager CLI."""

import io
import uuid

from app.cli import create_manager
from app.db.base import Role
from tests.conftest import login, make_user, new_password

API = "/api/v1"


def _new_worker(client, manager, username=None, name="Worker X"):
    return client.post(
        f"{API}/users",
        headers=manager["h"],
        json={
            "username": username or "w-" + uuid.uuid4().hex[:8],
            "display_name": name,
            "temporary_password": new_password(),
        },
    )


def test_tc11_worker_lifecycle(client, manager):
    r = _new_worker(client, manager, name="  سامي  ")
    assert r.status_code == 201
    w = r.json()
    assert (
        w["role"] == "WORKER"
        and w["display_name"] == "سامي"
        and '"password"' not in r.text
        and "hash" not in r.text
    )
    wid = w["id"]
    assert client.get(f"{API}/users/{wid}", headers=manager["h"]).json()["id"] == wid
    found = client.get(f"{API}/users", headers=manager["h"], params={"q": "سام"}).json()
    assert found["total"] == 1 and found["items"][0]["id"] == wid
    r = client.patch(f"{API}/users/{wid}", headers=manager["h"], json={"display_name": "Sami K"})
    assert r.status_code == 200 and r.json()["display_name"] == "Sami K"
    # reset password: forces change and invalidates tokens
    temp = new_password()
    r = client.post(
        f"{API}/users/{wid}/reset-password", headers=manager["h"], json={"temporary_password": temp}
    )
    assert r.status_code == 200 and r.json()["must_change_password"] is True
    h = login(client, w["username"], temp)
    assert client.get(f"{API}/auth/me", headers=h).status_code == 200
    r = client.patch(f"{API}/users/{wid}", headers=manager["h"], json={"is_active": False})
    assert r.json()["is_active"] is False
    assert client.get(f"{API}/auth/me", headers=h).status_code == 401
    inactive = client.get(f"{API}/users", headers=manager["h"], params={"is_active": False}).json()
    assert [u["id"] for u in inactive["items"]] == [wid]
    r = client.patch(f"{API}/users/{wid}", headers=manager["h"], json={"is_active": True})
    assert r.json()["is_active"] is True


def test_users_list_excludes_managers_and_paginates(client, manager):
    for _ in range(3):
        assert _new_worker(client, manager).status_code == 201
    page = client.get(f"{API}/users", headers=manager["h"], params={"page": 2, "page_size": 2}).json()
    assert page["total"] == 3 and page["page"] == 2 and len(page["items"]) == 1
    assert all(u["role"] == "WORKER" for u in page["items"])
    assert client.get(f"{API}/users/{manager['id']}", headers=manager["h"]).status_code == 404
    assert client.get(f"{API}/users/{uuid.uuid4()}", headers=manager["h"]).status_code == 404
    assert client.get(f"{API}/users", headers=manager["h"], params={"page_size": 101}).status_code == 422
    assert client.get(f"{API}/users", headers=manager["h"], params={"page": 0}).status_code == 422


def test_users_patch_rules(client, manager):
    wid = _new_worker(client, manager).json()["id"]
    for body in (
        {},
        {"display_name": None},
        {"role": "MANAGER"},
        {"username": "x123"},
        {"password": "y" * 12},
        {"is_active": "yes"},
        {"display_name": "   "},
    ):
        r = client.patch(f"{API}/users/{wid}", headers=manager["h"], json=body)
        assert r.status_code == 422, (body, r.text)


def test_tc12_duplicate_username_after_normalisation(client, manager):
    assert _new_worker(client, manager, username="Dup.User").status_code == 201
    r = _new_worker(client, manager, username="  dup.user ")
    assert r.status_code == 409 and r.json()["error"]["code"] == "CONFLICT"
    assert _new_worker(client, manager, username="bad name!").status_code == 422
    r = client.post(
        f"{API}/users",
        headers=manager["h"],
        json={"username": "ok-user-1", "display_name": "x", "temporary_password": "short"},
    )
    assert r.status_code == 422


def test_create_worker_rejects_role_injection(client, manager):
    r = client.post(
        f"{API}/users",
        headers=manager["h"],
        json={
            "username": "w-role",
            "display_name": "x",
            "temporary_password": new_password(),
            "role": "MANAGER",
        },
    )
    assert r.status_code == 422


def test_tc06_worker_cannot_use_manager_endpoints(client, worker, manager, catalog):
    h = worker["h"]
    calls = [
        ("get", "/users", None),
        ("post", "/users", {"username": "x-123", "display_name": "x", "temporary_password": new_password()}),
        ("get", "/products", None),
        ("post", "/products", {"sku": "z", "name": "z", "unit": "z"}),
        ("patch", f"/products/{catalog['products'][0]}", {"name": "hacked"}),
        ("post", "/shelves", {"code": "z", "name": "z"}),
        ("patch", f"/shelves/{catalog['shelf_a']}", {"name": "hacked"}),
        (
            "post",
            f"/shelves/{catalog['shelf_a']}/products",
            {
                "product_id": catalog["products"][3],
                "current_quantity": 1,
                "critical_threshold": 0,
                "low_threshold": 1,
            },
        ),
        ("patch", f"/shelves/{catalog['shelf_a']}/products/{catalog['links'][0]}", {"current_quantity": 1}),
        ("get", "/dashboard/summary", None),
        ("patch", f"/requests/{uuid.uuid4()}/status", {"status": "PROCESSING", "expected_version": 1}),
    ]
    for method, path, body in calls:
        r = getattr(client, method)(f"{API}{path}", headers=h, **({"json": body} if body else {}))
        assert r.status_code == 403, (method, path, r.text)
    p = client.get(f"{API}/products/{catalog['products'][0]}", headers=manager["h"]).json()
    assert p["name"] == "Product 0"
    # a manager cannot create replenishment requests
    r = client.post(
        f"{API}/requests",
        headers={**manager["h"], "Idempotency-Key": str(uuid.uuid4())},
        json={
            "shelf_id": catalog["shelf_a"],
            "items": [{"product_on_shelf_id": catalog["links"][0], "quantity": 1}],
        },
    )
    assert r.status_code == 403


def test_tc09_cli_creates_manager_without_defaults(client, monkeypatch, capsys):
    pw = new_password()
    monkeypatch.setattr("sys.stdin", io.StringIO(pw + "\n"))
    username = "m-" + uuid.uuid4().hex[:8]
    rc = create_manager.main(["--username", username, "--display-name", "Boss", "--password-stdin"])
    assert rc == 0 and pw not in capsys.readouterr().out
    me = client.get(f"{API}/auth/me", headers=login(client, username, pw)).json()
    assert me["role"] == "MANAGER" and me["must_change_password"] is False
    monkeypatch.setattr("sys.stdin", io.StringIO("weak\n"))
    assert create_manager.main(["--username", "m-weak-01", "--display-name", "x", "--password-stdin"]) == 2
    monkeypatch.setattr("sys.stdin", io.StringIO(pw))
    assert create_manager.main(["--username", username, "--display-name", "x", "--password-stdin"]) == 2


def test_cli_interactive_password_mismatch(monkeypatch):
    answers = iter(["Interactive-pass-1", "Different-pass-2"])
    monkeypatch.setattr("getpass.getpass", lambda prompt="": next(answers))
    try:
        create_manager.main(["--username", "m-int-01", "--display-name", "x"])
    except SystemExit as exc:
        assert "do not match" in str(exc)
    else:
        raise AssertionError("expected SystemExit")


def test_cli_interactive_ok(monkeypatch, client):
    pw = new_password()
    monkeypatch.setattr("getpass.getpass", lambda prompt="": pw)
    assert create_manager.main(["--username", "m-int-02", "--display-name", "x"]) == 0
    login(client, "m-int-02", pw)


def test_make_user_helper_roles(client):
    _, username, pw = make_user(Role.MANAGER)
    assert client.get(f"{API}/auth/me", headers=login(client, username, pw)).json()["role"] == "MANAGER"
