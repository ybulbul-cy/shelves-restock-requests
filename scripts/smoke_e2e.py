#!/usr/bin/env python3
"""End-to-end journey over real HTTP (the backend half of TC-45).

Manager creates a worker and a small catalog; the worker changes the temporary password,
submits a request (and retries it with the same Idempotency-Key); the manager processes and
completes it; the worker sees COMPLETED. Every name is random, nothing is left guessable.

Usage: smoke_e2e.py --base http://127.0.0.1:PORT/api/v1 --manager-file var/dev-manager.json
"""

from __future__ import annotations

import argparse
import json
import secrets
import sys
import urllib.error
import urllib.request
import uuid


class Api:
    def __init__(self, base: str) -> None:
        if not base.startswith(("http://", "https://")):
            raise SystemExit("--base must be an http(s) URL")
        self.base = base.rstrip("/")

    def call(self, method, path, body=None, token=None, headers=None, expect=(200,)):
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(self.base + path, data=data, method=method)  # noqa: S310 - scheme checked in __init__
        req.add_header("Content-Type", "application/json")
        if token:
            req.add_header("Authorization", f"Bearer {token}")
        for k, v in (headers or {}).items():
            req.add_header(k, v)
        try:
            with urllib.request.urlopen(req, timeout=15) as resp:  # noqa: S310 - URL comes from the operator
                status, raw = resp.status, resp.read()
        except urllib.error.HTTPError as err:
            status, raw = err.code, err.read()
        payload = json.loads(raw) if raw else None
        if status not in expect:
            raise SystemExit(f"{method} {path} -> {status}: {payload}")
        return status, payload

    def login(self, username, password):
        return self.call("POST", "/auth/login", {"username": username, "password": password})[1][
            "access_token"
        ]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", required=True)
    ap.add_argument("--manager-file", required=True)
    args = ap.parse_args()
    with open(args.manager_file) as fh:
        creds = json.load(fh)
    api = Api(args.base)
    steps = []

    m = api.login(creds["username"], creds["password"])
    steps.append("manager login")
    w_user, temp = f"w{secrets.token_hex(5)}", secrets.token_urlsafe(16)
    api.call(
        "POST",
        "/users",
        {"username": w_user, "display_name": "عامل الفحص", "temporary_password": temp},
        m,
        expect=(201,),
    )
    steps.append("manager created worker")
    tag = secrets.token_hex(3)
    shelf = api.call(
        "POST",
        "/shelves",
        {"code": f"e2e-{tag}", "name": "رف الفحص", "location": "الممر Z"},
        m,
        expect=(201,),
    )[1]
    links = []
    for i in range(2):
        p = api.call(
            "POST",
            "/products",
            {"sku": f"e2e-{tag}-{i}", "name": f"صنف {i}", "unit": "علبة"},
            m,
            expect=(201,),
        )[1]
        links.append(
            api.call(
                "POST",
                f"/shelves/{shelf['id']}/products",
                {"product_id": p["id"], "current_quantity": 3, "critical_threshold": 2, "low_threshold": 6},
                m,
                expect=(201,),
            )[1]
        )
    steps.append("manager built catalog (1 shelf, 2 links)")

    w = api.login(w_user, temp)
    api.call("GET", "/shelves", token=w, expect=(403,))
    new_pw = secrets.token_urlsafe(16)
    api.call("POST", "/auth/change-password", {"current_password": temp, "new_password": new_pw}, w)
    api.call("GET", "/auth/me", token=w, expect=(401,))
    w = api.login(w_user, new_pw)
    steps.append("worker forced to change temporary password; old token rejected")

    visible = api.call("GET", f"/shelves/{shelf['id']}/products", token=w)[1]
    assert visible["total"] == 2 and visible["items"][0]["stock_status"] == "LOW"
    key = str(uuid.uuid4())
    body = {
        "shelf_id": shelf["id"],
        "items": [
            {"product_on_shelf_id": links[0]["id"], "quantity": 6},
            {"product_on_shelf_id": links[1]["id"], "quantity": 2},
        ],
        "note": "فحص شامل",
    }
    _, r1 = api.call("POST", "/requests", body, w, {"Idempotency-Key": key}, expect=(201,))
    _, r2 = api.call("POST", "/requests", body, w, {"Idempotency-Key": key}, expect=(200,))
    assert r1["id"] == r2["id"] and r1["status"] == "PENDING"
    steps.append(f"worker submitted {r1['request_number']} (retry returned the same request)")

    rid = r1["id"]
    api.call("PATCH", f"/requests/{rid}/status", {"status": "PROCESSING", "expected_version": 1}, m)
    api.call(
        "PATCH",
        f"/requests/{rid}/status",
        {"status": "CANCELLED", "expected_version": 1, "note": "x"},
        m,
        expect=(409,),
    )
    done = api.call("PATCH", f"/requests/{rid}/status", {"status": "COMPLETED", "expected_version": 2}, m)[1]
    assert done["version"] == 3 and len(done["history"]) == 3
    steps.append("manager processed and completed it (stale update got 409)")

    seen = api.call("GET", f"/requests/{rid}", token=w)[1]
    assert seen["status"] == "COMPLETED"
    summary = api.call("GET", "/dashboard/summary", token=m)[1]
    assert summary["COMPLETED"] >= 1
    api.call("POST", "/auth/logout", token=w, expect=(204,))
    api.call("GET", "/auth/me", token=w, expect=(401,))
    steps.append("worker sees COMPLETED; logout revokes the token")
    for s in steps:
        print("PASS", s)
    return 0


if __name__ == "__main__":
    sys.exit(main())
