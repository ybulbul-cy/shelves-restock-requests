#!/usr/bin/env python3
"""Local PostgreSQL 16 stack for development and tests, without Docker.

Everything that could be guessed is random: the OS service account, the
cluster superuser, the two database roles, the database names, the port and
every password and key. The generated settings land in <state>/stack.json and
<state>/.env (both 0600). Nothing here is used in production.

    python3 scripts/devstack.py up        # create (first run) and start
    python3 scripts/devstack.py down      # stop
    python3 scripts/devstack.py env       # print the API .env path
    python3 scripts/devstack.py destroy   # stop and delete all local data
"""

from __future__ import annotations

import json
import os
import secrets
import shutil
import socket
import string
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STATE = Path(os.environ.get("SHELVES_STACK_DIR", ROOT / "var"))
STACK_FILE = STATE / "stack.json"
PG_BIN = Path(os.environ.get("PG_BIN", "/usr/lib/postgresql/16/bin"))


def _ident(prefix: str) -> str:
    alphabet = string.ascii_lowercase + string.digits
    return prefix + "".join(secrets.choice(alphabet) for _ in range(10))


def _free_port() -> int:
    for _ in range(200):
        port = 20000 + secrets.randbelow(12000)
        with socket.socket() as s:
            try:
                s.bind(("127.0.0.1", port))
            except OSError:
                continue
            return port
    raise SystemExit("no free port found")


def _run(cmd: list[str], *, user: str | None = None, env: dict | None = None, input_: str | None = None):
    if user and os.geteuid() == 0:
        cmd = ["runuser", "-u", user, "--", *cmd]
    return subprocess.run(cmd, check=True, text=True, input=input_, env=env, capture_output=True)


def _psql(stack: dict, sql: str, db: str = "postgres") -> str:
    env = dict(os.environ, PGPASSWORD=stack["super_password"])
    out = _run(
        [
            str(PG_BIN / "psql"),
            "-h",
            "127.0.0.1",
            "-p",
            str(stack["port"]),
            "-U",
            stack["super_user"],
            "-d",
            db,
            "-v",
            "ON_ERROR_STOP=1",
            "-qAt",
            "-c",
            sql,
        ],
        env=env,
    )
    return out.stdout.strip()


def _create() -> dict:
    STATE.mkdir(parents=True, exist_ok=True)
    os.chmod(STATE, 0o700)
    stack = {
        "os_user": _ident("svc"),
        "super_user": _ident("su_"),
        "super_password": secrets.token_urlsafe(32),
        "migrator_user": _ident("mig_"),
        "migrator_password": secrets.token_urlsafe(32),
        "runtime_user": _ident("rt_"),
        "runtime_password": secrets.token_urlsafe(32),
        "database": _ident("shv_"),
        "test_database": _ident("shvt_"),
        "port": _free_port(),
        "jwt_secret": secrets.token_urlsafe(48),
        "rate_key": secrets.token_urlsafe(48),
        "jwt_issuer": "shelves-" + secrets.token_hex(4),
        "jwt_audience": "shelves-app-" + secrets.token_hex(4),
    }
    data_dir = Path("/var/lib") / stack["os_user"] / "pgdata"
    stack["data_dir"] = str(data_dir)
    if os.geteuid() == 0:
        subprocess.run(
            ["useradd", "--system", "--no-create-home", "--shell", "/usr/sbin/nologin", stack["os_user"]],
            check=True,
        )
        data_dir.parent.mkdir(parents=True, exist_ok=True)
        shutil.chown(data_dir.parent, stack["os_user"], stack["os_user"])
        os.chmod(data_dir.parent, 0o700)
    pwfile = data_dir.parent / ".pw"
    pwfile.write_text(stack["super_password"])
    if os.geteuid() == 0:
        shutil.chown(pwfile, stack["os_user"], stack["os_user"])
    os.chmod(pwfile, 0o600)
    _run(
        [
            str(PG_BIN / "initdb"),
            "-D",
            str(data_dir),
            "-U",
            stack["super_user"],
            "--pwfile",
            str(pwfile),
            "--auth=scram-sha-256",
            "--encoding=UTF8",
            "--locale=C.UTF-8",
        ],
        user=stack["os_user"],
    )
    pwfile.unlink()
    conf = data_dir / "postgresql.conf"
    with conf.open("a") as fh:
        fh.write(f"\nlisten_addresses = '127.0.0.1'\nport = {stack['port']}\n")
        fh.write("unix_socket_directories = ''\nmax_connections = 200\nshared_buffers = 256MB\n")
        fh.write("password_encryption = 'scram-sha-256'\nlog_min_messages = warning\n")
    STACK_FILE.write_text(json.dumps(stack, indent=2))
    os.chmod(STACK_FILE, 0o600)
    return stack


def _load() -> dict | None:
    return json.loads(STACK_FILE.read_text()) if STACK_FILE.exists() else None


def _pg_ctl(stack: dict, action: str) -> None:
    args = [str(PG_BIN / "pg_ctl"), "-D", stack["data_dir"], "-w", "-t", "60"]
    if action == "start":
        args += ["-l", str(Path(stack["data_dir"]).parent / "server.log"), "start"]
    else:
        args += ["-m", "fast", action]
    _run(args, user=stack["os_user"])


def _running(stack: dict) -> bool:
    with socket.socket() as s:
        s.settimeout(0.5)
        return s.connect_ex(("127.0.0.1", stack["port"])) == 0


def provision_database(stack: dict, db: str) -> None:
    """Create roles once, then a database owned by the migrator with least-privilege grants."""
    mig, rt = stack["migrator_user"], stack["runtime_user"]
    exists = _psql(stack, f"SELECT 1 FROM pg_roles WHERE rolname = '{mig}'")
    if not exists:
        _psql(
            stack,
            f"CREATE ROLE {mig} LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE "
            f"PASSWORD '{stack['migrator_password']}'",
        )
        _psql(
            stack,
            f"CREATE ROLE {rt} LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE "
            f"CONNECTION LIMIT 150 PASSWORD '{stack['runtime_password']}'",
        )
    if not _psql(stack, f"SELECT 1 FROM pg_database WHERE datname = '{db}'"):
        _psql(stack, f"CREATE DATABASE {db} OWNER {mig} ENCODING 'UTF8' TEMPLATE template0")
    _psql(stack, f"REVOKE ALL ON DATABASE {db} FROM PUBLIC")
    _psql(stack, f"GRANT CONNECT, TEMPORARY ON DATABASE {db} TO {rt}")
    text_ = "\n".join(
        line
        for line in (ROOT / "scripts" / "sql" / "grants.sql").read_text().splitlines()
        if not line.lstrip().startswith("--")
    )
    for sql in text_.split(";"):
        sql = sql.strip()
        if sql:
            _psql(stack, sql.replace(":migrator", mig).replace(":runtime", rt), db=db)


def write_env(stack: dict) -> Path:
    def url(user: str, pw: str, db: str) -> str:
        return f"postgresql+psycopg://{user}:{pw}@127.0.0.1:{stack['port']}/{db}"

    common = {
        "JWT_SECRET": stack["jwt_secret"],
        "JWT_ISSUER": stack["jwt_issuer"],
        "JWT_AUDIENCE": stack["jwt_audience"],
        "JWT_EXP_MINUTES": "60",
        "RATE_LIMIT_HMAC_KEY": stack["rate_key"],
        "TRUSTED_PROXY_IPS": "",
        "LOG_LEVEL": "INFO",
    }
    dev = {
        "APP_ENV": "development",
        "DATABASE_URL": url(stack["runtime_user"], stack["runtime_password"], stack["database"]),
        "MIGRATION_DATABASE_URL": url(stack["migrator_user"], stack["migrator_password"], stack["database"]),
        "BCRYPT_ROUNDS": "12",
        **common,
    }
    test = {
        "APP_ENV": "test",
        "DATABASE_URL": url(stack["runtime_user"], stack["runtime_password"], stack["test_database"]),
        "MIGRATION_DATABASE_URL": url(
            stack["migrator_user"], stack["migrator_password"], stack["test_database"]
        ),
        "BCRYPT_ROUNDS": "4",
        "ENABLE_API_DOCS": "true",
        **common,
    }
    for name, values in ((".env", dev), (".env.test", test)):
        path = STATE / name
        path.write_text("".join(f"{k}={v}\n" for k, v in values.items()))
        os.chmod(path, 0o600)
    admin = STATE / "admin.json"
    admin.write_text(
        json.dumps(
            {
                "port": stack["port"],
                "user": stack["super_user"],
                "password": stack["super_password"],
                "bin": str(PG_BIN),
                "os_user": stack["os_user"],
                "data_dir": stack["data_dir"],
                "databases": [stack["database"], stack["test_database"]],
                "migrator": stack["migrator_user"],
                "runtime": stack["runtime_user"],
            }
        )
    )
    os.chmod(admin, 0o600)
    return STATE / ".env"


def up() -> None:
    stack = _load() or _create()
    if not _running(stack):
        _pg_ctl(stack, "start")
        for _ in range(60):
            if _running(stack):
                break
            time.sleep(0.5)
    provision_database(stack, stack["database"])
    provision_database(stack, stack["test_database"])
    path = write_env(stack)
    print(f"postgres 16 running on 127.0.0.1:{stack['port']}; settings in {path} and {path}.test")


def down() -> None:
    stack = _load()
    if stack and _running(stack):
        _pg_ctl(stack, "stop")
    print("stopped")


def destroy() -> None:
    stack = _load()
    if not stack:
        return
    if _running(stack):
        _pg_ctl(stack, "stop")
    shutil.rmtree(Path(stack["data_dir"]).parent, ignore_errors=True)
    if os.geteuid() == 0:
        subprocess.run(["userdel", stack["os_user"]], check=False)
    for name in ("stack.json", ".env", ".env.test", "admin.json"):
        (STATE / name).unlink(missing_ok=True)
    print("destroyed")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "up"
    {"up": up, "down": down, "destroy": destroy, "env": lambda: print(STATE / ".env")}.get(
        cmd, lambda: sys.exit(__doc__)
    )()
