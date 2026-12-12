"""Unauthenticated liveness/readiness probes. They reveal no versions, hosts or errors."""

from __future__ import annotations

import logging
from functools import lru_cache
from pathlib import Path

from alembic.config import Config
from alembic.script import ScriptDirectory
from fastapi import APIRouter
from sqlalchemy import text

from app.core.errors import NotReady
from app.db.session import get_engine

router = APIRouter(prefix="/health", tags=["health"])
log = logging.getLogger("shelves.health")
BACKEND_DIR = Path(__file__).resolve().parents[3]


@lru_cache
def expected_heads() -> frozenset[str]:
    cfg = Config(str(BACKEND_DIR / "alembic.ini"))
    cfg.set_main_option("script_location", str(BACKEND_DIR / "alembic"))
    return frozenset(ScriptDirectory.from_config(cfg).get_heads())


@router.get("/live")
def live():
    return {"status": "ok"}


@router.get("/ready")
def ready():
    try:
        with get_engine().connect() as conn:
            current = {row[0] for row in conn.execute(text("SELECT version_num FROM alembic_version"))}
    except Exception as exc:  # noqa: BLE001 - any DB failure means "not ready"
        log.warning("readiness_db_unavailable", extra={"error_type": type(exc).__name__})
        raise NotReady("Service not ready") from None
    if current != set(expected_heads()):
        log.warning("readiness_migrations_pending")
        raise NotReady("Service not ready")
    return {"status": "ready"}
