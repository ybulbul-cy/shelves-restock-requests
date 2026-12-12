from __future__ import annotations

import uuid
from datetime import datetime

from sqlalchemy import Boolean, CheckConstraint, ForeignKey, Integer, String, UniqueConstraint, text
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base, StockStatus, created_col, updated_col, uuid_pk

_CODE_RE = "'^[a-z0-9_-]{1,64}$'"


class Product(Base):
    __tablename__ = "products"
    __table_args__ = (
        CheckConstraint(f"sku ~ {_CODE_RE}", name="sku_format"),
        CheckConstraint("char_length(name) BETWEEN 1 AND 120", name="name_length"),
        CheckConstraint("char_length(unit) BETWEEN 1 AND 30", name="unit_length"),
    )

    id: Mapped[uuid.UUID] = uuid_pk()
    sku: Mapped[str] = mapped_column(String(64), nullable=False, unique=True)
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    unit: Mapped[str] = mapped_column(String(30), nullable=False)
    is_active: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("true"), default=True
    )
    created_at: Mapped[datetime] = created_col()
    updated_at: Mapped[datetime] = updated_col()


class Shelf(Base):
    __tablename__ = "shelves"
    __table_args__ = (
        CheckConstraint(f"code ~ {_CODE_RE}", name="code_format"),
        CheckConstraint("char_length(name) BETWEEN 1 AND 120", name="name_length"),
        CheckConstraint(
            "location IS NULL OR char_length(location) BETWEEN 1 AND 200", name="location_length"
        ),
    )

    id: Mapped[uuid.UUID] = uuid_pk()
    code: Mapped[str] = mapped_column(String(64), nullable=False, unique=True)
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    location: Mapped[str | None] = mapped_column(String(200), nullable=True)
    is_active: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("true"), default=True
    )
    created_at: Mapped[datetime] = created_col()
    updated_at: Mapped[datetime] = updated_col()


class ProductOnShelf(Base):
    __tablename__ = "product_on_shelves"
    __table_args__ = (
        UniqueConstraint("shelf_id", "product_id", name="uq_product_on_shelves_shelf_product"),
        CheckConstraint("current_quantity BETWEEN 0 AND 999999", name="current_quantity_range"),
        CheckConstraint("critical_threshold >= 0", name="critical_non_negative"),
        CheckConstraint(
            "low_threshold > critical_threshold AND low_threshold <= 999999", name="low_above_critical"
        ),
    )

    id: Mapped[uuid.UUID] = uuid_pk()
    shelf_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("shelves.id", ondelete="RESTRICT"), nullable=False, index=True
    )
    product_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("products.id", ondelete="RESTRICT"), nullable=False, index=True
    )
    current_quantity: Mapped[int] = mapped_column(Integer, nullable=False)
    critical_threshold: Mapped[int] = mapped_column(Integer, nullable=False)
    low_threshold: Mapped[int] = mapped_column(Integer, nullable=False)
    is_active: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("true"), default=True
    )
    created_at: Mapped[datetime] = created_col()
    updated_at: Mapped[datetime] = updated_col()


def stock_status(quantity: int, critical: int, low: int) -> StockStatus:
    """FR-L03: derived on the server, never accepted from a client."""
    if quantity <= critical:
        return StockStatus.CRITICAL
    if quantity <= low:
        return StockStatus.LOW
    return StockStatus.AVAILABLE
