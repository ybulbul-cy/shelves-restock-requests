"""Seed a separate database with the NFR-13 reference volume.

10 000 products, 100 shelves, 50 000 shelf links, 10 000 requests (about 50 000
items and their status history), 1 manager and 20 workers. Every username and
password is random and written only to var/perf.json (mode 0600).

Usage:  MIGRATION_DATABASE_URL=... python scripts/perf/seed.py
"""

from __future__ import annotations

import json
import os
import secrets
import string
from pathlib import Path

import bcrypt
import psycopg

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "var" / "perf.json"


def _user(prefix: str) -> tuple[str, str]:
    alphabet = string.ascii_lowercase + string.digits
    name = prefix + "".join(secrets.choice(alphabet) for _ in range(9))
    password = secrets.token_urlsafe(18)  # 24 chars
    return name, password


def main() -> None:
    url = os.environ["MIGRATION_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://")
    manager = _user("m")
    workers = [_user("w") for _ in range(20)]
    rounds = int(os.environ.get("BCRYPT_ROUNDS", "12"))
    with psycopg.connect(url) as conn, conn.cursor() as cur:
        cur.execute("SELECT count(*) FROM products")
        if cur.fetchone()[0]:
            raise SystemExit("database already seeded; use a fresh database")
        for (name, pw), role in [(manager, "MANAGER")] + [(w, "WORKER") for w in workers]:
            h = bcrypt.hashpw(pw.encode(), bcrypt.gensalt(rounds)).decode()
            cur.execute(
                "INSERT INTO users (id, username, display_name, password_hash, role, must_change_password)"
                " VALUES (gen_random_uuid(), %s, %s, %s, %s, false)",
                (name, f"perf {role.lower()} {name[-4:]}", h, role),
            )
        cur.execute("""
            INSERT INTO products (id, sku, name, unit)
            SELECT gen_random_uuid(), 'pf-' || lpad(g::text, 6, '0'), 'perf product ' || g, 'unit'
            FROM generate_series(1, 10000) g""")
        cur.execute("""
            INSERT INTO shelves (id, code, name, location)
            SELECT gen_random_uuid(), 'ps-' || lpad(g::text, 4, '0'), 'perf shelf ' || g, 'aisle ' || (g % 20)
            FROM generate_series(1, 100) g""")
        cur.execute("""
            WITH s AS (SELECT id, row_number() OVER (ORDER BY code) - 1 AS si FROM shelves),
                 p AS (SELECT id, row_number() OVER (ORDER BY sku) - 1 AS pi FROM products)
            INSERT INTO product_on_shelves (id, shelf_id, product_id, current_quantity, critical_threshold, low_threshold)
            SELECT gen_random_uuid(), s.id, p.id, (random() * 40)::int, 5, 15
            FROM s CROSS JOIN generate_series(0, 499) j
            JOIN p ON p.pi = (s.si * 500 + j) % 10000""")
        cur.execute("""
            CREATE TEMP TABLE seed_req AS
            SELECT gen_random_uuid() AS id, g,
                   (SELECT id FROM users WHERE role = 'WORKER' ORDER BY username OFFSET (g % 20) LIMIT 1) AS worker_id,
                   (SELECT id FROM shelves ORDER BY code OFFSET (g % 100) LIMIT 1) AS shelf_id,
                   CASE WHEN g % 10 < 2 THEN 'PENDING' WHEN g % 10 < 4 THEN 'PROCESSING'
                        WHEN g % 10 < 9 THEN 'COMPLETED' ELSE 'CANCELLED' END::request_status AS status,
                   now() - make_interval(mins => 10000 - g) AS created_at
            FROM generate_series(1, 10000) g""")
        cur.execute("""
            INSERT INTO requests (id, request_number, worker_id, shelf_id, worker_name_snapshot,
                shelf_code_snapshot, shelf_name_snapshot, status, note, version, idempotency_key,
                payload_hash, created_at, updated_at)
            SELECT r.id, 'SH-' || lpad(nextval('request_number_seq')::text, 8, '0'), r.worker_id, r.shelf_id,
                   u.display_name, s.code, s.name, r.status, NULL,
                   CASE r.status WHEN 'PENDING' THEN 1 WHEN 'PROCESSING' THEN 2
                                 WHEN 'COMPLETED' THEN 3 ELSE 2 END,
                   gen_random_uuid(), encode(sha256(r.id::text::bytea), 'hex'), r.created_at, r.created_at
            FROM seed_req r JOIN users u ON u.id = r.worker_id JOIN shelves s ON s.id = r.shelf_id
            ORDER BY r.g""")
        cur.execute("""
            INSERT INTO request_items (id, request_id, product_on_shelf_id, product_id, sku_snapshot,
                name_snapshot, unit_snapshot, quantity)
            SELECT gen_random_uuid(), r.id, l.id, p.id, p.sku, p.name, p.unit, 1 + (r.g + l.rn) % 20
            FROM seed_req r
            JOIN LATERAL (SELECT id, product_id, row_number() OVER (ORDER BY id) AS rn
                          FROM product_on_shelves WHERE shelf_id = r.shelf_id
                          ORDER BY id OFFSET (r.g % 400) LIMIT 5) l ON true
            JOIN products p ON p.id = l.product_id""")
        mgr = "(SELECT id FROM users WHERE role = 'MANAGER')"
        mgr_name = "(SELECT display_name FROM users WHERE role = 'MANAGER')"
        for seq, frm, to, cond, note in [
            (1, "NULL", "'PENDING'", "true", "NULL"),
            (2, "'PENDING'", "'PROCESSING'", "r.status IN ('PROCESSING','COMPLETED')", "NULL"),
            (3, "'PROCESSING'", "'COMPLETED'", "r.status = 'COMPLETED'", "NULL"),
            (2, "'PENDING'", "'CANCELLED'", "r.status = 'CANCELLED'", "'perf seed cancel'"),
        ]:
            actor = "r.worker_id" if seq == 1 else mgr
            actor_name = "u.display_name" if seq == 1 else mgr_name
            cur.execute(f"""
                INSERT INTO request_status_history (id, request_id, sequence, from_status, to_status,
                    actor_id, actor_name_snapshot, note, created_at)
                SELECT gen_random_uuid(), r.id, {seq}, {frm}::request_status, {to}::request_status,
                       {actor}, {actor_name}, {note}, r.created_at + make_interval(secs => {seq})
                FROM seed_req r JOIN users u ON u.id = r.worker_id WHERE {cond}""")
        conn.commit()
        cur.execute("ANALYZE")
        counts = {}
        for t in (
            "products",
            "shelves",
            "product_on_shelves",
            "requests",
            "request_items",
            "request_status_history",
            "users",
        ):
            cur.execute(f"SELECT count(*) FROM {t}")
            counts[t] = cur.fetchone()[0]
    OUT.write_text(json.dumps({"manager": manager, "workers": workers, "counts": counts}))
    os.chmod(OUT, 0o600)
    print(json.dumps(counts))


if __name__ == "__main__":
    main()
