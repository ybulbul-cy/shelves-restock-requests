from __future__ import annotations

import uuid
from datetime import datetime

from sqlalchemy import (
    CheckConstraint,
    DateTime,
    Enum,
    ForeignKey,
    Index,
    Integer,
    Sequence,
    String,
    UniqueConstraint,
    text,
)
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base, RequestStatus, created_col, updated_col, uuid_pk

status_enum = Enum(RequestStatus, name="request_status", values_callable=lambda e: [m.value for m in e])
request_number_seq = Sequence("request_number_seq", start=1, increment=1, metadata=Base.metadata)


class ReplenishmentRequest(Base):
    __tablename__ = "requests"
    __table_args__ = (
        UniqueConstraint("worker_id", "idempotency_key", name="uq_requests_worker_idempotency"),
        CheckConstraint("version >= 1", name="version_positive"),
        CheckConstraint("request_number ~ '^SH-[0-9]{8,}$'", name="request_number_format"),
        CheckConstraint("note IS NULL OR char_length(note) BETWEEN 1 AND 500", name="note_length"),
        Index("ix_requests_worker_created", "worker_id", text("created_at DESC"), "id"),
        Index("ix_requests_status_created", "status", text("created_at DESC"), "id"),
        Index("ix_requests_shelf_created", "shelf_id", text("created_at DESC"), "id"),
        Index("ix_requests_created", text("created_at DESC"), "id"),
    )

    id: Mapped[uuid.UUID] = uuid_pk()
    request_number: Mapped[str] = mapped_column(String(20), nullable=False, unique=True)
    worker_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="RESTRICT"), nullable=False
    )
    shelf_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("shelves.id", ondelete="RESTRICT"), nullable=False
    )
    worker_name_snapshot: Mapped[str] = mapped_column(String(120), nullable=False)
    shelf_code_snapshot: Mapped[str] = mapped_column(String(64), nullable=False)
    shelf_name_snapshot: Mapped[str] = mapped_column(String(120), nullable=False)
    status: Mapped[RequestStatus] = mapped_column(status_enum, nullable=False)
    note: Mapped[str | None] = mapped_column(String(500), nullable=True)
    version: Mapped[int] = mapped_column(Integer, nullable=False, server_default=text("1"), default=1)
    idempotency_key: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), nullable=False)
    payload_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    created_at: Mapped[datetime] = created_col()
    updated_at: Mapped[datetime] = updated_col()


class RequestItem(Base):
    __tablename__ = "request_items"
    __table_args__ = (
        UniqueConstraint("request_id", "product_id", name="uq_request_items_request_product"),
        CheckConstraint("quantity BETWEEN 1 AND 9999", name="quantity_range"),
    )

    id: Mapped[uuid.UUID] = uuid_pk()
    request_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("requests.id", ondelete="RESTRICT"), nullable=False, index=True
    )
    product_on_shelf_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("product_on_shelves.id", ondelete="RESTRICT"),
        nullable=False,
        index=True,
    )
    product_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("products.id", ondelete="RESTRICT"), nullable=False, index=True
    )
    sku_snapshot: Mapped[str] = mapped_column(String(64), nullable=False)
    name_snapshot: Mapped[str] = mapped_column(String(120), nullable=False)
    unit_snapshot: Mapped[str] = mapped_column(String(30), nullable=False)
    quantity: Mapped[int] = mapped_column(Integer, nullable=False)


class RequestStatusHistory(Base):
    __tablename__ = "request_status_history"
    __table_args__ = (
        UniqueConstraint("request_id", "sequence", name="uq_request_status_history_request_sequence"),
        CheckConstraint("sequence >= 1", name="sequence_positive"),
        CheckConstraint("note IS NULL OR char_length(note) BETWEEN 1 AND 500", name="note_length"),
        CheckConstraint(
            "(sequence = 1 AND from_status IS NULL) OR (sequence > 1 AND from_status IS NOT NULL)",
            name="first_event_has_no_from",
        ),
    )

    id: Mapped[uuid.UUID] = uuid_pk()
    request_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("requests.id", ondelete="RESTRICT"), nullable=False
    )
    sequence: Mapped[int] = mapped_column(Integer, nullable=False)
    from_status: Mapped[RequestStatus | None] = mapped_column(status_enum, nullable=True)
    to_status: Mapped[RequestStatus] = mapped_column(status_enum, nullable=False)
    actor_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="RESTRICT"), nullable=False, index=True
    )
    actor_name_snapshot: Mapped[str] = mapped_column(String(120), nullable=False)
    note: Mapped[str | None] = mapped_column(String(500), nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=text("now()")
    )
