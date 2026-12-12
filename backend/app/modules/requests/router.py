from __future__ import annotations

import uuid
from datetime import datetime

from fastapi import APIRouter, Header, Query, Response
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.common import Page, Paging, SearchTerm, like_pattern
from app.core.errors import Forbidden, NotFound, ValidationFailed
from app.db.base import RequestStatus
from app.modules.auth.deps import Current, DbSession, ManagerOnly, WorkerOnly
from app.modules.requests import service
from app.modules.requests.models import ReplenishmentRequest, RequestItem
from app.modules.requests.schemas import (
    DashboardSummary,
    RequestCreate,
    RequestDetail,
    RequestSummary,
    StatusChange,
)

router = APIRouter(tags=["requests"])


@router.post("/requests", response_model=RequestDetail, status_code=201)
def create_request(
    body: RequestCreate,
    principal: WorkerOnly,
    db: DbSession,
    response: Response,
    idempotency_key: str | None = Header(default=None, alias="Idempotency-Key"),
):
    key = service.parse_idempotency_key(idempotency_key)
    result, created = service.create_request(db, principal, body, key)
    if not created:
        response.status_code = 200
    return result


def _aware(value: datetime | None, field: str) -> datetime | None:
    if value is not None and value.tzinfo is None:
        raise ValidationFailed(details=[{"field": field, "reason": "timezone_required"}])
    return value


@router.get("/requests", response_model=Page[RequestSummary])
def list_requests(
    principal: Current,
    db: DbSession,
    paging: Paging,
    status: RequestStatus | None = None,
    shelf_id: uuid.UUID | None = None,
    from_: datetime | None = Query(default=None, alias="from"),
    to: datetime | None = None,
    worker_id: uuid.UUID | None = None,
    q: SearchTerm | None = None,
):
    if not principal.is_manager and (worker_id is not None or q is not None):
        raise Forbidden("These filters are for managers")
    start, end = _aware(from_, "from"), _aware(to, "to")
    if start is not None and end is not None and start >= end:
        raise ValidationFailed(details=[{"field": "from", "reason": "must_be_before_to"}])

    conds = []
    if not principal.is_manager:
        conds.append(ReplenishmentRequest.worker_id == principal.id)
    elif worker_id is not None:
        conds.append(ReplenishmentRequest.worker_id == worker_id)
    if status is not None:
        conds.append(ReplenishmentRequest.status == status)
    if shelf_id is not None:
        conds.append(ReplenishmentRequest.shelf_id == shelf_id)
    if start is not None:
        conds.append(ReplenishmentRequest.created_at >= start)
    if end is not None:
        conds.append(ReplenishmentRequest.created_at < end)
    term = (q or "").strip()
    if term:
        conds.append(ReplenishmentRequest.request_number.ilike(like_pattern(term), escape="\\"))

    total = db.scalar(select(func.count()).select_from(ReplenishmentRequest).where(*conds)) or 0
    agg = (
        select(RequestItem.request_id, func.count().label("n"), func.sum(RequestItem.quantity).label("qty"))
        .group_by(RequestItem.request_id)
        .subquery()
    )
    rows = db.execute(
        select(ReplenishmentRequest, agg.c.n, agg.c.qty)
        .join(agg, agg.c.request_id == ReplenishmentRequest.id)
        .where(*conds)
        .order_by(ReplenishmentRequest.created_at.desc(), ReplenishmentRequest.id.desc())
        .offset(paging.offset)
        .limit(paging.page_size)
    ).all()
    items = [
        RequestSummary(
            id=r.id,
            request_number=r.request_number,
            worker_name=r.worker_name_snapshot,
            shelf_name=r.shelf_name_snapshot,
            status=r.status,
            item_count=n,
            total_quantity=int(qty),
            version=r.version,
            created_at=r.created_at,
            updated_at=r.updated_at,
        )
        for r, n, qty in rows
    ]
    return Page[RequestSummary](items=items, page=paging.page, page_size=paging.page_size, total=total)


def _visible(db: Session, request_id: uuid.UUID, principal) -> ReplenishmentRequest:
    req = db.get(ReplenishmentRequest, request_id)
    if req is None or (not principal.is_manager and req.worker_id != principal.id):
        raise NotFound()
    return req


@router.get("/requests/{request_id}", response_model=RequestDetail)
def get_request(request_id: uuid.UUID, principal: Current, db: DbSession):
    return service.detail(db, _visible(db, request_id, principal))


@router.patch("/requests/{request_id}/status", response_model=RequestDetail)
def change_status(request_id: uuid.UUID, body: StatusChange, principal: ManagerOnly, db: DbSession):
    return service.change_status(db, principal, request_id, body)


@router.get("/dashboard/summary", response_model=DashboardSummary)
def dashboard(_: ManagerOnly, db: DbSession):
    counts = {s.value: 0 for s in RequestStatus}
    for status_value, n in db.execute(
        select(ReplenishmentRequest.status, func.count()).group_by(ReplenishmentRequest.status)
    ):
        counts[status_value.value] = n
    return DashboardSummary(**counts, total=sum(counts.values()))
