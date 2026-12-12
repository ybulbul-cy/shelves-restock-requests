"""Create the first MANAGER account. No default username or password exists anywhere.

Usage:
    python -m app.cli.create_manager --username <name> --display-name "<name>"
    printf '%s' "$PASSWORD" | python -m app.cli.create_manager --username <name> --display-name "<name>" --password-stdin
"""

from __future__ import annotations

import argparse
import getpass
import sys

from app.core.errors import AppError
from app.db.base import Role
from app.db.session import get_sessionmaker
from app.modules.auth.service import create_account


def _read_password(from_stdin: bool) -> str:
    if from_stdin:
        return sys.stdin.read().rstrip("\r\n")
    first = getpass.getpass("New manager password: ")
    if first != getpass.getpass("Repeat password: "):
        raise SystemExit("Passwords do not match.")
    return first


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="create_manager")
    parser.add_argument("--username", required=True)
    parser.add_argument("--display-name", required=True)
    parser.add_argument("--password-stdin", action="store_true")
    args = parser.parse_args(argv)
    password = _read_password(args.password_stdin)
    with get_sessionmaker()() as db:
        try:
            user = create_account(
                db, args.username, args.display_name, password, Role.MANAGER, must_change=False
            )
            db.commit()
        except AppError as exc:
            reasons = ", ".join(f"{d.get('field')}: {d.get('reason')}" for d in exc.details or [])
            print(f"error: {exc.message}" + (f" ({reasons})" if reasons else ""), file=sys.stderr)
            return 2
    print(f"manager created: {user.username}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
