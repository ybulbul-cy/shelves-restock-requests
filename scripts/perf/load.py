"""NFR-13 reference load: 20 concurrent users against a seeded database.

16 worker sessions and 4 manager sessions run closed loops with no think time
(a harsher load than people tapping a phone). After a warm-up the script
measures for a fixed window and prints JSON with p50/p95/p99 per operation
class, error rates and the API/PostgreSQL resource samples.

Usage: python scripts/perf/load.py --base http://127.0.0.1:PORT/api/v1 \
          --warmup 60 --measure 300 --api-pids 1,2 --pg-user OSUSER
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import pwd
import random
import statistics
import subprocess
import time
import uuid
from pathlib import Path

import httpx

ROOT = Path(__file__).resolve().parents[2]


class Stats:
    def __init__(self) -> None:
        self.measuring = False
        self.samples: dict[str, list[float]] = {}
        self.codes: dict[str, dict[int, int]] = {}
        self.net_errors: dict[str, int] = {}

    def add(self, op: str, ms: float, code: int) -> None:
        if not self.measuring:
            return
        self.samples.setdefault(op, []).append(ms)
        c = self.codes.setdefault(op, {})
        c[code] = c.get(code, 0) + 1


def pct(xs: list[float], p: float) -> float:
    xs = sorted(xs)
    k = max(0, min(len(xs) - 1, round(p / 100 * len(xs) + 0.5) - 1))
    return round(xs[k], 1)


async def call(client: httpx.AsyncClient, stats: Stats, op: str, method: str, url: str, **kw):
    t = time.perf_counter()
    try:
        r = await client.request(method, url, **kw)
    except httpx.HTTPError:
        if stats.measuring:
            stats.net_errors[op] = stats.net_errors.get(op, 0) + 1
            stats.add(op, (time.perf_counter() - t) * 1000, 599)
        return None
    stats.add(op, (time.perf_counter() - t) * 1000, r.status_code)
    return r


async def login(client: httpx.AsyncClient, user: str, pw: str) -> None:
    r = await client.post("auth/login", json={"username": user, "password": pw})
    r.raise_for_status()
    client.headers["Authorization"] = "Bearer " + r.json()["access_token"]


async def worker_loop(client, stats, shelves, links, stop):
    i = 0
    while not stop.is_set():
        i += 1
        shelf = random.choice(shelves)
        await call(client, stats, "read", "GET", "shelves", params={"page": random.randint(1, 5)})
        await call(
            client,
            stats,
            "read",
            "GET",
            f"shelves/{shelf}/products",
            params={"page": random.randint(1, 25), "page_size": 20},
        )
        if i % 3 == 0:
            await call(
                client,
                stats,
                "read",
                "GET",
                f"shelves/{shelf}/products",
                params={"stock_status": random.choice(["CRITICAL", "LOW", "AVAILABLE"])},
            )
        if i % 2 == 0:
            items = [
                {"product_on_shelf_id": lid, "quantity": random.randint(1, 30)}
                for lid in random.sample(links[shelf], 20)
            ]
            await call(
                client,
                stats,
                "create_20_items",
                "POST",
                "requests",
                json={"shelf_id": shelf, "items": items},
                headers={"Idempotency-Key": str(uuid.uuid4())},
            )
        r = await call(client, stats, "read", "GET", "requests", params={"page": 1})
        if r is not None and r.status_code == 200 and r.json()["items"]:
            rid = random.choice(r.json()["items"])["id"]
            await call(client, stats, "read", "GET", f"requests/{rid}")


async def manager_loop(client, stats, shelves, stop):
    while not stop.is_set():
        await call(client, stats, "read", "GET", "dashboard/summary")
        r = await call(
            client,
            stats,
            "read",
            "GET",
            "requests",
            params={"status": random.choice(["PENDING", "PROCESSING"]), "page": 1},
        )
        if r is not None and r.status_code == 200 and r.json()["items"]:
            item = random.choice(r.json()["items"])
            d = await call(client, stats, "read", "GET", f"requests/{item['id']}")
            if d is not None and d.status_code == 200:
                body = d.json()
                to = {"PENDING": "PROCESSING", "PROCESSING": "COMPLETED"}.get(body["status"])
                if to:
                    await call(
                        client,
                        stats,
                        "transition",
                        "PATCH",
                        f"requests/{item['id']}/status",
                        json={"status": to, "expected_version": body["version"]},
                    )
        await call(
            client, stats, "read", "GET", "requests", params={"shelf_id": random.choice(shelves), "page": 1}
        )
        await call(
            client, stats, "read", "GET", "requests", params={"q": f"SH-{random.randint(1, 10000):08d}"}
        )
        await call(
            client,
            stats,
            "read",
            "GET",
            "products",
            params={"q": f"perf product {random.randint(1, 999)}", "page": 1},
        )


def sample_resources(api_pids: list[int], pg_user: str) -> dict:
    out = subprocess.run(
        ["ps", "-eo", "pid,ppid,uid,pcpu,rss,comm", "--no-headers"], capture_output=True, text=True
    ).stdout.splitlines()
    rows = [line.split(None, 5) for line in out]
    api = set(api_pids)
    changed = True
    while changed:  # include uvicorn worker children
        changed = False
        for pid, ppid, *_ in rows:
            if int(ppid) in api and int(pid) not in api:
                api.add(int(pid))
                changed = True
    a = [r for r in rows if int(r[0]) in api]
    uid = str(pwd.getpwnam(pg_user).pw_uid)
    p = [r for r in rows if r[2] == uid]

    def pss(rows_) -> float:
        kb = 0
        for r in rows_:
            try:
                for line in Path(f"/proc/{r[0]}/smaps_rollup").read_text().splitlines():
                    if line.startswith("Pss:"):
                        kb += int(line.split()[1])
            except OSError:
                pass
        return round(kb / 1024, 1)

    return {"api_rss_mb": pss(a), "pg_rss_mb": pss(p)}


def cpu_seconds(pids: list[int]) -> float:
    tick = os.sysconf("SC_CLK_TCK")
    total = 0.0
    for pid in pids:
        try:
            f = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
            total += (int(f[11]) + int(f[12])) / tick
        except (FileNotFoundError, ProcessLookupError):
            pass
    return total


def pids_of(api_pids: list[int], pg_user: str) -> tuple[list[int], list[int]]:
    out = subprocess.run(["ps", "-eo", "pid,ppid,uid", "--no-headers"], capture_output=True, text=True).stdout
    rows = [line.split() for line in out.splitlines()]
    api = set(api_pids)
    for _ in range(3):
        api |= {int(p) for p, pp, _u in rows if int(pp) in api}
    uid = str(pwd.getpwnam(pg_user).pw_uid)
    pg = [int(p) for p, _pp, u in rows if u == uid]
    return sorted(api), pg


async def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", required=True)
    ap.add_argument("--warmup", type=int, default=60)
    ap.add_argument("--measure", type=int, default=300)
    ap.add_argument("--api-pids", default="")
    ap.add_argument("--pg-user", default="")
    a = ap.parse_args()
    creds = json.loads((ROOT / "var" / "perf.json").read_text())
    limits = httpx.Limits(max_connections=4, max_keepalive_connections=4)
    timeout = httpx.Timeout(connect=10, read=30, write=30, pool=30)
    mk = lambda: httpx.AsyncClient(base_url=a.base.rstrip("/") + "/", limits=limits, timeout=timeout)  # noqa: E731
    mgr_user, mgr_pw = creds["manager"]
    setup = mk()
    await login(setup, mgr_user, mgr_pw)
    shelves, links = [], {}
    for page in (1, 2):
        r = await setup.get("shelves", params={"page": page, "page_size": 100})
        shelves += [s["id"] for s in r.json()["items"]]
    for sid in shelves:
        links[sid] = []
        for page in range(1, 6):
            r = await setup.get(f"shelves/{sid}/products", params={"page": page, "page_size": 100})
            links[sid] += [x["id"] for x in r.json()["items"]]
    await setup.aclose()
    stats, stop = Stats(), asyncio.Event()
    clients = []
    for user, pw in creds["workers"][:16]:
        c = mk()
        await login(c, user, pw)
        clients.append(("w", c))
    for _ in range(4):
        c = mk()
        await login(c, mgr_user, mgr_pw)
        clients.append(("m", c))
    tasks = [
        asyncio.create_task(
            worker_loop(c, stats, shelves, links, stop)
            if kind == "w"
            else manager_loop(c, stats, shelves, stop)
        )
        for kind, c in clients
    ]
    await asyncio.sleep(a.warmup)
    api_pids = [int(x) for x in a.api_pids.split(",") if x]
    apids, pgpids = pids_of(api_pids, a.pg_user)
    cpu0, t0 = cpu_seconds(apids) + cpu_seconds(pgpids), time.monotonic()
    api_cpu0, pg_cpu0 = cpu_seconds(apids), cpu_seconds(pgpids)
    stats.measuring = True
    mem = []
    end = time.monotonic() + a.measure
    while time.monotonic() < end:
        await asyncio.sleep(10)
        if api_pids:
            mem.append(sample_resources(api_pids, a.pg_user))
    stats.measuring = False
    elapsed = time.monotonic() - t0
    api_cpu, pg_cpu = cpu_seconds(apids) - api_cpu0, cpu_seconds(pgpids) - pg_cpu0
    del cpu0
    stop.set()
    await asyncio.gather(*tasks, return_exceptions=True)
    for _, c in clients:
        await c.aclose()
    report = {"window_s": round(elapsed, 1), "users": len(clients), "ops": {}}
    total = errors5 = 0
    for op, xs in stats.samples.items():
        codes = stats.codes[op]
        n = len(xs)
        e5 = sum(v for k, v in codes.items() if k >= 500)
        total += n
        errors5 += e5
        report["ops"][op] = {
            "count": n,
            "rps": round(n / elapsed, 1),
            "p50_ms": pct(xs, 50),
            "p95_ms": pct(xs, 95),
            "p99_ms": pct(xs, 99),
            "mean_ms": round(statistics.fmean(xs), 1),
            "max_ms": round(max(xs), 1),
            "codes": {str(k): v for k, v in sorted(codes.items())},
        }
    report["server_error_rate_pct"] = round(100 * errors5 / total, 3) if total else None
    report["total_requests"] = total
    if mem:
        report["api_pss_mb_peak"] = max(m["api_rss_mb"] for m in mem)
        report["pg_pss_mb_peak"] = max(m["pg_rss_mb"] for m in mem)
        report["api_cpu_cores_avg"] = round(api_cpu / elapsed, 2)
        report["pg_cpu_cores_avg"] = round(pg_cpu / elapsed, 2)
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    asyncio.run(main())
