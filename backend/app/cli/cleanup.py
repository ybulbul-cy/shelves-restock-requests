"""Delete expired revoked tokens and stale login counters (NFR-18). Safe to run on a schedule."""

from __future__ import annotations

from app.db.session import get_sessionmaker
from app.modules.auth.ratelimit import cleanup_expired
from app.modules.auth.service import cleanup_revoked


def main() -> int:
    with get_sessionmaker()() as db:
        tokens = cleanup_revoked(db)
        counters = cleanup_expired(db)
        db.commit()
    print(f"removed revoked_tokens={tokens} login_rate_limits={counters}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
