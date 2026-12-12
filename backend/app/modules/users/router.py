"""Worker account management (Manager only). Managers are never listed or changed here."""

from __future__ import annotations

import logging
import uuid
from typing import Annotated

from fastapi import APIRouter, Query
from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from app.core.common import Page, Paging, SearchTerm, like_pattern
from app.core.errors import NotFound, ValidationFailed
from app.core.security import hash_password
from app.db.base import Role
from app.modules.auth.deps import DbSession, ManagerOnly
from app.modules.auth.service import check_new_password, create_account
from app.modules.users.models import User
from app.modules.users.schemas import PasswordReset, WorkerCreate, WorkerPublic, WorkerUpdate

router = APIRouter(prefix="/users", tags=["users"])
audit = logging.getLogger("shelves.audit")


def _worker(db: Session, user_id: uuid.UUID, lock: bool = False) -> User:
    stmt = select(User).where(User.id == user_id, User.role == Role.WORKER)
    if lock:
        stmt = stmt.with_for_update()
    user = db.scalar(stmt)
    if user is None:
        raise NotFound()
    return user


@router.get("", response_model=Page[WorkerPublic])
def list_workers(
    _: ManagerOnly,
    db: DbSession,
    paging: Paging,
    q: Annotated[SearchTerm | None, Query()] = None,
    is_active: bool | None = None,
):
    cond = [User.role == Role.WORKER]
    if q:
        pat = like_pattern(q.lower())
        cond.append(or_(User.username.like(pat, escape="\\"), User.display_name.ilike(pat, escape="\\")))
    if is_active is not None:
        cond.append(User.is_active.is_(is_active))
    total = db.scalar(select(func.count()).select_from(User).where(*cond)) or 0
    rows = db.scalars(
        select(User)
        .where(*cond)
        .order_by(User.username, User.id)
        .offset(paging.offset)
        .limit(paging.page_size)
    ).all()
    return Page[WorkerPublic](
        items=[WorkerPublic.model_validate(r) for r in rows],
        page=paging.page,
        page_size=paging.page_size,
        total=total,
    )


@router.post("", status_code=201, response_model=WorkerPublic)
def create_worker(body: WorkerCreate, principal: ManagerOnly, db: DbSession):
    user = create_account(
        db, body.username, body.display_name, body.temporary_password, Role.WORKER, must_change=True
    )
    db.commit()
    audit.info(
        "worker_created",
        extra={"event": "admin.worker_created", "actor_id": str(principal.id), "target_id": str(user.id)},
    )
    return WorkerPublic.model_validate(user)


@router.get("/{user_id}", response_model=WorkerPublic)
def get_worker(user_id: uuid.UUID, _: ManagerOnly, db: DbSession):
    return WorkerPublic.model_validate(_worker(db, user_id))


@router.patch("/{user_id}", response_model=WorkerPublic)
def update_worker(user_id: uuid.UUID, body: WorkerUpdate, principal: ManagerOnly, db: DbSession):
    fields = body.model_fields_set
    if not fields:
        raise ValidationFailed(details=[{"field": "body", "reason": "no_fields"}])
    for name in fields:
        if getattr(body, name) is None:
            raise ValidationFailed(details=[{"field": name, "reason": "null_not_allowed"}])
    user = _worker(db, user_id, lock=True)
    if "display_name" in fields:
        user.display_name = body.display_name  # type: ignore[assignment]
    if "is_active" in fields and body.is_active != user.is_active:
        user.is_active = bool(body.is_active)
        user.token_version += 1  # every existing token stops working (FR-U03)
    db.commit()
    audit.info(
        "worker_updated",
        extra={
            "event": "admin.worker_updated",
            "actor_id": str(principal.id),
            "target_id": str(user.id),
            "fields": sorted(fields),
        },
    )
    return WorkerPublic.model_validate(user)


@router.post("/{user_id}/reset-password", response_model=WorkerPublic)
def reset_password(user_id: uuid.UUID, body: PasswordReset, principal: ManagerOnly, db: DbSession):
    check_new_password(body.temporary_password, "temporary_password")
    user = _worker(db, user_id, lock=True)
    user.password_hash = hash_password(body.temporary_password)
    user.must_change_password = True
    user.token_version += 1
    db.commit()
    audit.info(
        "worker_password_reset",
        extra={"event": "admin.password_reset", "actor_id": str(principal.id), "target_id": str(user.id)},
    )
    return WorkerPublic.model_validate(user)
