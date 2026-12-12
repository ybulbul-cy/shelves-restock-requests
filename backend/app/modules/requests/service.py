"""Request lifecycle: creation (idempotent, atomic, snapshotted) and status transitions."""

from __future__ import annotations

import hashlib
import json
import logging
import uuid
from datetime import UTC, datetime

from sqlalchemy import func, select, text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.common import clean_text, has_control_chars
from app.core.errors import Conflict, NotFound, ValidationFailed
from app.db.base import RequestStatus
from app.modules.auth.deps import Principal
from app.modules.catalog.models import Product, ProductOnShelf, Shelf
from app.modules.requests.models import ReplenishmentRequest, RequestItem, RequestStatusHistory
from app.modules.requests.schemas import (
    HistoryOut,
    RequestCreate,
    RequestDetail,
    RequestItemOut,
    StatusChange,
)

audit = logging.getLogger("shelves.audit")

# Section 5.1: the only allowed transitions.
TRANSITIONS: dict[RequestStatus, frozenset[RequestStatus]] = {
    RequestStatus.PENDING: frozenset({RequestStatus.PROCESSING, RequestStatus.CANCELLED}),
    RequestStatus.PROCESSING: frozenset({RequestStatus.COMPLETED, RequestStatus.CANCELLED}),
    RequestStatus.COMPLETED: frozenset(),
    RequestStatus.CANCELLED: frozenset(),
}

NOTE_MAX = 500


def allowed(current: RequestStatus, target: RequestStatus) -> bool:
    return target in TRANSITIONS[current]


def normalize_note(note: str | None, field: str = "note") -> str | None:
    value = clean_text(note)
    if value is None:
        return None
    if len(value) > NOTE_MAX:
        raise ValidationFailed(details=[{"field": field, "reason": "too_long"}])
    if has_control_chars(value):
        raise ValidationFailed(details=[{"field": field, "reason": "control_characters"}])
    return value


def payload_hash(body: RequestCreate, note: str | None) -> str:
    """Canonical JSON: shelf, items sorted by link id, normalised note. Order-independent."""
    canonical = {
        "shelf_id": str(body.shelf_id),
        "items": sorted([str(i.product_on_shelf_id), i.quantity] for i in body.items),
        "note": note,
    }
    raw = json.dumps(canonical, sort_keys=True, separators=(",", ":"), ensure_ascii=False)
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()


def parse_idempotency_key(raw: str | None) -> uuid.UUID:
    if not raw:
        raise ValidationFailed(
            "Idempotency-Key header is required", details=[{"field": "Idempotency-Key", "reason": "missing"}]
        )
    try:
        return uuid.UUID(raw.strip())
    except ValueError:
        raise ValidationFailed(details=[{"field": "Idempotency-Key", "reason": "not_a_uuid"}]) from None


def _existing(db: Session, worker_id: uuid.UUID, key: uuid.UUID) -> ReplenishmentRequest | None:
    return db.scalar(
        select(ReplenishmentRequest).where(
            ReplenishmentRequest.worker_id == worker_id, ReplenishmentRequest.idempotency_key == key
        )
    )


def _replay(db: Session, found: ReplenishmentRequest, digest: str) -> RequestDetail:
    if found.payload_hash != digest:
        raise Conflict(
            "Idempotency-Key was already used with different content",
            details=[{"field": "Idempotency-Key", "reason": "payload_mismatch"}],
        )
    return detail(db, found)


def create_request(
    db: Session, principal: Principal, body: RequestCreate, key: uuid.UUID
) -> tuple[RequestDetail, bool]:
    """Return (detail, created). created=False means an idempotent replay (HTTP 200)."""
    note = normalize_note(body.note)
    digest = payload_hash(body, note)
    worker = principal.user

    found = _existing(db, worker.id, key)
    if found is not None:
        return _replay(db, found, digest), False

    link_ids = [i.product_on_shelf_id for i in body.items]
    if len(set(link_ids)) != len(link_ids):
        raise ValidationFailed(details=[{"field": "items", "reason": "duplicate_item"}])

    # Locks in a fixed order (shelf, links by id, products by id) to avoid deadlocks with admin edits.
    shelf = db.scalar(select(Shelf).where(Shelf.id == body.shelf_id).with_for_update(read=True))
    if shelf is None or not shelf.is_active:
        db.rollback()
        raise ValidationFailed(
            "Shelf is not available", details=[{"field": "shelf_id", "reason": "inactive_or_missing"}]
        )
    links = {
        link.id: link
        for link in db.scalars(
            select(ProductOnShelf)
            .where(ProductOnShelf.id.in_(link_ids))
            .order_by(ProductOnShelf.id)
            .with_for_update(read=True)
        )
    }
    product_ids = sorted({link.product_id for link in links.values()})
    products = {
        p.id: p
        for p in db.scalars(
            select(Product).where(Product.id.in_(product_ids)).order_by(Product.id).with_for_update(read=True)
        )
    }
    problems = []
    for idx, item in enumerate(body.items):
        link = links.get(item.product_on_shelf_id)
        if link is None or link.shelf_id != shelf.id:
            problems.append({"field": f"items.{idx}.product_on_shelf_id", "reason": "not_on_shelf"})
        elif not link.is_active or not products[link.product_id].is_active:
            problems.append({"field": f"items.{idx}.product_on_shelf_id", "reason": "inactive"})
    if problems:
        db.rollback()
        raise ValidationFailed("Some items cannot be requested", details=problems)

    number = db.scalar(text("SELECT nextval('request_number_seq')"))
    now = datetime.now(UTC)
    req = ReplenishmentRequest(
        id=uuid.uuid4(),
        request_number=f"SH-{number:08d}",
        worker_id=worker.id,
        shelf_id=shelf.id,
        worker_name_snapshot=worker.display_name,
        shelf_code_snapshot=shelf.code,
        shelf_name_snapshot=shelf.name,
        status=RequestStatus.PENDING,
        note=note,
        version=1,
        idempotency_key=key,
        payload_hash=digest,
        created_at=now,
        updated_at=now,
    )
    db.add(req)
    try:
        db.flush()
        for item in body.items:
            link = links[item.product_on_shelf_id]
            product = products[link.product_id]
            db.add(
                RequestItem(
                    id=uuid.uuid4(),
                    request_id=req.id,
                    product_on_shelf_id=link.id,
                    product_id=product.id,
                    sku_snapshot=product.sku,
                    name_snapshot=product.name,
                    unit_snapshot=product.unit,
                    quantity=item.quantity,
                )
            )
        db.add(
            RequestStatusHistory(
                id=uuid.uuid4(),
                request_id=req.id,
                sequence=1,
                from_status=None,
                to_status=RequestStatus.PENDING,
                actor_id=worker.id,
                actor_name_snapshot=worker.display_name,
                note=None,
                created_at=now,
            )
        )
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        # Two retries of one request raced past the lookup above; the loser replays the winner (FR-R07).
        if "uq_requests_worker_idempotency" in str(exc.orig):
            found = _existing(db, worker.id, key)
            if found is not None:
                return _replay(db, found, digest), False
        raise
    audit.info(
        "request_created",
        extra={
            "event": "request.created",
            "actor_id": str(worker.id),
            "target_id": str(req.id),
            "item_count": len(body.items),
        },
    )
    return detail(db, req), True


def change_status(
    db: Session, principal: Principal, request_id: uuid.UUID, body: StatusChange
) -> RequestDetail:
    note = normalize_note(body.note)
    if body.status == RequestStatus.CANCELLED and not note:
        raise ValidationFailed(
            "A cancellation reason is required", details=[{"field": "note", "reason": "required_for_cancel"}]
        )
    req = db.scalar(
        select(ReplenishmentRequest).where(ReplenishmentRequest.id == request_id).with_for_update()
    )
    if req is None:
        db.rollback()
        raise NotFound()
    if req.version != body.expected_version:
        db.rollback()
        raise Conflict(
            "The request changed; reload it",
            details=[{"field": "expected_version", "reason": "stale", "current_version": req.version}],
        )
    if not allowed(req.status, body.status):
        db.rollback()
        raise Conflict(
            "Transition not allowed",
            details=[{"field": "status", "reason": f"{req.status.value}_to_{body.status.value}"}],
        )
    previous = req.status
    now = datetime.now(UTC)
    req.status = body.status
    req.version = req.version + 1
    req.updated_at = now
    seq = (
        db.scalar(
            select(func.max(RequestStatusHistory.sequence)).where(RequestStatusHistory.request_id == req.id)
        )
        or 0
    ) + 1
    db.add(
        RequestStatusHistory(
            id=uuid.uuid4(),
            request_id=req.id,
            sequence=seq,
            from_status=previous,
            to_status=body.status,
            actor_id=principal.user.id,
            actor_name_snapshot=principal.user.display_name,
            note=note,
            created_at=now,
        )
    )
    db.commit()
    audit.info(
        "request_status",
        extra={
            "event": "request.status_changed",
            "actor_id": str(principal.id),
            "target_id": str(req.id),
            "from": previous.value,
            "to": body.status.value,
        },
    )
    return detail(db, req)


def detail(db: Session, req: ReplenishmentRequest) -> RequestDetail:
    items = db.scalars(
        select(RequestItem)
        .where(RequestItem.request_id == req.id)
        .order_by(RequestItem.name_snapshot, RequestItem.id)
    ).all()
    history = db.scalars(
        select(RequestStatusHistory)
        .where(RequestStatusHistory.request_id == req.id)
        .order_by(RequestStatusHistory.sequence)
    ).all()
    return RequestDetail(
        id=req.id,
        request_number=req.request_number,
        worker_name=req.worker_name_snapshot,
        shelf_name=req.shelf_name_snapshot,
        status=req.status,
        item_count=len(items),
        total_quantity=sum(i.quantity for i in items),
        version=req.version,
        created_at=req.created_at,
        updated_at=req.updated_at,
        shelf_id=req.shelf_id,
        shelf_code=req.shelf_code_snapshot,
        worker_id=req.worker_id,
        note=req.note,
        items=[
            RequestItemOut(
                id=i.id,
                product_id=i.product_id,
                sku=i.sku_snapshot,
                name=i.name_snapshot,
                unit=i.unit_snapshot,
                quantity=i.quantity,
            )
            for i in items
        ],
        history=[
            HistoryOut(
                sequence=h.sequence,
                from_status=h.from_status,
                to_status=h.to_status,
                actor_name=h.actor_name_snapshot,
                note=h.note,
                created_at=h.created_at,
            )
            for h in history
        ],
    )
