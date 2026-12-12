"""SHELVES API application factory."""

from __future__ import annotations

from fastapi import APIRouter, FastAPI

from app.core.config import get_settings
from app.core.errors import install_error_handlers
from app.core.logging import RequestContextMiddleware, configure_logging
from app.modules.auth.router import router as auth_router
from app.modules.catalog.router import router as catalog_router
from app.modules.health.router import router as health_router
from app.modules.requests.router import router as requests_router
from app.modules.users.router import router as users_router

API_PREFIX = "/api/v1"


def create_app() -> FastAPI:
    settings = get_settings()
    configure_logging(settings.LOG_LEVEL)
    docs = settings.ENABLE_API_DOCS
    app = FastAPI(
        title="SHELVES API",
        version="1.0.0",
        docs_url=f"{API_PREFIX}/docs" if docs else None,
        redoc_url=None,
        openapi_url=f"{API_PREFIX}/openapi.json" if docs else None,
    )
    install_error_handlers(app)
    api = APIRouter(prefix=API_PREFIX)
    for r in (health_router, auth_router, users_router, catalog_router, requests_router):
        api.include_router(r)
    app.include_router(api)
    app.add_middleware(RequestContextMiddleware, max_body_bytes=settings.MAX_BODY_BYTES)
    return app


app = create_app()
