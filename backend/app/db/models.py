"""Import every model so Alembic and tests see the full metadata."""

from app.db.base import Base
from app.modules.catalog.models import Product, ProductOnShelf, Shelf
from app.modules.requests.models import ReplenishmentRequest, RequestItem, RequestStatusHistory
from app.modules.users.models import LoginRateLimit, RevokedToken, User

__all__ = [
    "Base",
    "LoginRateLimit",
    "Product",
    "ProductOnShelf",
    "ReplenishmentRequest",
    "RequestItem",
    "RequestStatusHistory",
    "RevokedToken",
    "Shelf",
    "User",
]
