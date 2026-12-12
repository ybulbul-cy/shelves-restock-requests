"""Backup/restore drill for TC-44 / NFR-14.

Backs up SOURCE_DB with deploy/backup/backup.sh (age-encrypted pg_dump),
restores it into a brand-new database with deploy/backup/restore.sh, then
proves the copy matches: row counts and an ordered checksum per table,
foreign keys without orphans, triggers and sequence present, and the
append-only guard still refusing an UPDATE. Prints JSON with timings (RTO).

Usage: python scripts/restore_drill.py <source_db>
Runs only against the local devstack cluster; keys live in var/drill (0600).
"""

from __future__ import annotations

import json
import os
import secrets
import string
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
import devstack  # noqa: E402

TABLES = [
    "users",
    "products",
    "shelves",
    "product_on_shelves",
    "requests",
    "request_items",
    "request_status_history",
    "revoked_tokens",
    "login_rate_limits",
    "alembic_version",
]
FKS = [
    ("product_on_shelves", "shelf_id", "shelves"),
    ("product_on_shelves", "product_id", "products"),
    ("requests", "worker_id", "users"),
    ("requests", "shelf_id", "shelves"),
    ("request_items", "request_id", "requests"),
    ("request_items", "product_on_shelf_id", "product_on_shelves"),
    ("request_items", "product_id", "products"),
    ("request_status_history", "request_id", "requests"),
    ("request_status_history", "actor_id", "users"),
]


def psql(stack: dict, db: str, sql: str) -> str:
    env = {**os.environ, "PGPASSWORD": stack["migrator_password"]}
    return subprocess.run(
        [
            f"{devstack.PG_BIN}/psql",
            "-h",
            "127.0.0.1",
            "-p",
            str(stack["port"]),
            "-U",
            stack["migrator_user"],
            "-d",
            db,
            "-Atqc",
            sql,
        ],
        check=True,
        capture_output=True,
        text=True,
        env=env,
    ).stdout.strip()


def fingerprint(stack: dict, db: str) -> dict:
    out = {}
    for t in TABLES:
        key = (
            "version_num"
            if t == "alembic_version"
            else ("key_hash" if t == "login_rate_limits" else ("jti" if t == "revoked_tokens" else "id"))
        )
        out[t] = psql(
            stack,
            db,
            f"SELECT count(*) || ':' || coalesce(md5(string_agg(md5(x::text), '' "
            f"ORDER BY x.{key})), '-') FROM {t} x",
        )
    out["fk_orphans"] = sum(
        int(
            psql(
                stack, db, f"SELECT count(*) FROM {c} a LEFT JOIN {p} b ON b.id = a.{col} WHERE b.id IS NULL"
            )
        )
        for c, col, p in FKS
    )
    out["triggers"] = psql(
        stack, db, "SELECT string_agg(tgname, ',' ORDER BY tgname) FROM pg_trigger WHERE NOT tgisinternal"
    )
    out["request_number_seq"] = psql(stack, db, "SELECT last_value FROM request_number_seq")
    return out


def main() -> None:
    src = sys.argv[1]
    stack = devstack._load()
    work = ROOT / "var" / "drill"
    work.mkdir(mode=0o700, parents=True, exist_ok=True)
    ident, recip = work / "identity.txt", work / "recipients.txt"
    if not ident.exists():
        subprocess.run(["age-keygen", "-o", str(ident)], check=True, capture_output=True)
        os.chmod(ident, 0o600)
    pub = subprocess.run(["age-keygen", "-y", str(ident)], check=True, capture_output=True, text=True).stdout
    recip.write_text(pub)
    target = "shvr_" + "".join(secrets.choice(string.ascii_lowercase + string.digits) for _ in range(10))
    pgpass = work / "pgpass"
    pgpass.write_text(
        "".join(
            f"127.0.0.1:{stack['port']}:{db}:{stack['migrator_user']}:{stack['migrator_password']}\n"
            for db in (src, target)
        )
    )
    os.chmod(pgpass, 0o600)
    env = {
        **os.environ,
        "PGHOST": "127.0.0.1",
        "PGPORT": str(stack["port"]),
        "PGUSER": stack["migrator_user"],
        "PGPASSFILE": str(pgpass),
        "PG_BIN": str(devstack.PG_BIN),
    }
    env.pop("PGPASSWORD", None)

    before = fingerprint(stack, src)
    t0 = time.monotonic()
    dump = subprocess.run(
        [str(ROOT / "deploy/backup/backup.sh")],
        check=True,
        capture_output=True,
        text=True,
        env={
            **env,
            "PGDATABASE": src,
            "BACKUP_DIR": str(work / "backups"),
            "AGE_RECIPIENTS_FILE": str(recip),
        },
    ).stdout.strip()
    backup_s = time.monotonic() - t0
    head = Path(dump).read_bytes()[:40]

    t1 = time.monotonic()
    devstack.provision_database(stack, target)
    subprocess.run(
        [str(ROOT / "deploy/backup/restore.sh"), dump],
        check=True,
        capture_output=True,
        text=True,
        env={
            **env,
            "TARGET_DB": target,
            "AGE_IDENTITY_FILE": str(ident),
            "RUNTIME_ROLE": stack["runtime_user"],
        },
    )
    after = fingerprint(stack, target)
    rto_s = time.monotonic() - t1

    guard = subprocess.run(
        [
            f"{devstack.PG_BIN}/psql",
            "-d",
            target,
            "-Atqc",
            "UPDATE request_status_history SET note = 'x' WHERE sequence = 1",
        ],
        capture_output=True,
        text=True,
        env=env,
    )
    refuse = subprocess.run(
        [str(ROOT / "deploy/backup/restore.sh"), dump],
        capture_output=True,
        text=True,
        env={
            **env,
            "TARGET_DB": target,
            "AGE_IDENTITY_FILE": str(ident),
            "RUNTIME_ROLE": stack["runtime_user"],
        },
    )
    print(
        json.dumps(
            {
                "backup_seconds": round(backup_s, 2),
                "backup_size_mb": round(Path(dump).stat().st_size / 2**20, 2),
                "encrypted_header": head.split(b"\n")[0].decode(errors="replace"),
                "plain_dump_magic_visible": b"PGDMP" in Path(dump).read_bytes()[:4096],
                "restore_and_verify_seconds_rto": round(rto_s, 2),
                "identical": before == after,
                "fk_orphans": after["fk_orphans"],
                "row_counts": {t: int(after[t].split(":")[0]) for t in TABLES},
                "triggers": after["triggers"],
                "append_only_guard_after_restore": "refused"
                if guard.returncode != 0 and "append-only" in guard.stderr
                else "NOT refused",
                "restore_over_non_empty_db": "refused"
                if refuse.returncode == 3
                else f"exit {refuse.returncode}",
                "mismatches": [k for k in before if before[k] != after[k]],
            },
            indent=2,
        )
    )


if __name__ == "__main__":
    main()
