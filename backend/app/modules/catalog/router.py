"""Products, shelves and shelf links (FR-P*, FR-S*, FR-L*)."""

from __future__ import annotations

import logging
import uuid
from typing import Annotated

from fastapi import APIRouter, Query
from sqlalchemy import case, func, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.common import (
    Page,
    Paging,
    SearchTerm,
    clean_text,
    has_control_chars,
    like_pattern,
    normalize_code,
)
from app.core.errors import Conflict, Forbidden, NotFound, ValidationFailed
from app.db.base import StockStatus
from app.modules.auth.deps import Current, DbSession, ManagerOnly
from app.modules.catalog.models import Product, ProductOnShelf, Shelf, stock_status
from app.modules.catalog.schemas import (
    LinkCreate,
    LinkUpdate,
    ProductCreate,
    ProductPublic,
    ProductUpdate,
    ShelfCreate,
    ShelfProductPublic,
    ShelfPublic,
    ShelfUpdate,
)

router = APIRouter(tags=["catalog"])
audit = logging.getLogger("shelves.audit")


def _require_fields(body) -> set[str]:
    fields = set(body.model_fields_set)
    if not fields:
        raise ValidationFailed(details=[{"field": "body", "reason": "no_fields"}])
    return fields


def _no_null(body, fields: set[str], nullable: frozenset[str] = frozenset()) -> None:
    for name in fields:
        if getattr(body, name) is None and name not in nullable:
            raise ValidationFailed(details=[{"field": name, "reason": "null_not_allowed"}])


def _check_plain(**values: str | None) -> None:
    for field, value in values.items():
        if value is not None and has_control_chars(value):
            raise ValidationFailed(details=[{"field": field, "reason": "control_characters"}])


def _commit_unique(db: Session, field: str) -> None:
    try:
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        if "uq_" in str(exc.orig):
            raise Conflict(
                f"{field} already exists", details=[{"field": field, "reason": "duplicate"}]
            ) from None
        raise ValidationFailed(details=[{"field": field, "reason": "constraint"}]) from None


# --------------------------------------------------------------------------- products


@router.get("/products", response_model=Page[ProductPublic])
def list_products(
    _: ManagerOnly,
    db: DbSession,
    paging: Paging,
    q: Annotated[SearchTerm | None, Query()] = None,
    is_active: bool | None = None,
):
    cond = []
    if q:
        pat = like_pattern(q)
        cond.append(or_(Product.sku.ilike(pat, escape="\\"), Product.name.ilike(pat, escape="\\")))
    if is_active is not None:
        cond.append(Product.is_active.is_(is_active))
    total = db.scalar(select(func.count()).select_from(Product).where(*cond)) or 0
    rows = db.scalars(
        select(Product)
        .where(*cond)
        .order_by(Product.sku, Product.id)
        .offset(paging.offset)
        .limit(paging.page_size)
    ).all()
    return Page[ProductPublic](
        items=[ProductPublic.model_validate(r) for r in rows],
        page=paging.page,
        page_size=paging.page_size,
        total=total,
    )


@router.post("/products", status_code=201, response_model=ProductPublic)
def create_product(body: ProductCreate, principal: ManagerOnly, db: DbSession):
    _check_plain(name=body.name, unit=body.unit)
    product = Product(
        id=uuid.uuid4(),
        sku=normalize_code(body.sku),
        name=clean_text(body.name),
        unit=clean_text(body.unit),
        is_active=True,
    )
    db.add(product)
    _commit_unique(db, "sku")
    audit.info(
        "product_created",
        extra={"event": "admin.product_created", "actor_id": str(principal.id), "target_id": str(product.id)},
    )
    return ProductPublic.model_validate(product)


def _product(db: Session, product_id: uuid.UUID, lock: bool = False) -> Product:
    stmt = select(Product).where(Product.id == product_id)
    if lock:
        stmt = stmt.with_for_update()
    product = db.scalar(stmt)
    if product is None:
        raise NotFound()
    return product


@router.get("/products/{product_id}", response_model=ProductPublic)
def get_product(product_id: uuid.UUID, _: ManagerOnly, db: DbSession):
    return ProductPublic.model_validate(_product(db, product_id))


@router.patch("/products/{product_id}", response_model=ProductPublic)
def update_product(product_id: uuid.UUID, body: ProductUpdate, principal: ManagerOnly, db: DbSession):
    fields = _require_fields(body)
    _no_null(body, fields)
    _check_plain(name=body.name, unit=body.unit)
    product = _product(db, product_id, lock=True)
    if "sku" in fields:
        product.sku = normalize_code(body.sku)  # type: ignore[arg-type]
    if "name" in fields:
        product.name = clean_text(body.name)  # type: ignore[assignment]
    if "unit" in fields:
        product.unit = clean_text(body.unit)  # type: ignore[assignment]
    if "is_active" in fields:
        product.is_active = bool(body.is_active)
    _commit_unique(db, "sku")
    audit.info(
        "product_updated",
        extra={
            "event": "admin.product_updated",
            "actor_id": str(principal.id),
            "target_id": str(product.id),
            "fields": sorted(fields),
        },
    )
    return ProductPublic.model_validate(product)


# --------------------------------------------------------------------------- shelves


@router.get("/shelves", response_model=Page[ShelfPublic])
def list_shelves(
    principal: Current,
    db: DbSession,
    paging: Paging,
    q: Annotated[SearchTerm | None, Query()] = None,
    is_active: bool | None = None,
):
    cond = []
    if not principal.is_manager:
        if is_active is not None:
            raise Forbidden("Filter not allowed for this account")
        cond.append(Shelf.is_active.is_(True))
    elif is_active is not None:
        cond.append(Shelf.is_active.is_(is_active))
    if q:
        pat = like_pattern(q)
        cond.append(
            or_(
                Shelf.code.ilike(pat, escape="\\"),
                Shelf.name.ilike(pat, escape="\\"),
                Shelf.location.ilike(pat, escape="\\"),
            )
        )
    total = db.scalar(select(func.count()).select_from(Shelf).where(*cond)) or 0
    rows = db.scalars(
        select(Shelf)
        .where(*cond)
        .order_by(Shelf.code, Shelf.id)
        .offset(paging.offset)
        .limit(paging.page_size)
    ).all()
    return Page[ShelfPublic](
        items=[ShelfPublic.model_validate(r) for r in rows],
        page=paging.page,
        page_size=paging.page_size,
        total=total,
    )


@router.post("/shelves", status_code=201, response_model=ShelfPublic)
def create_shelf(body: ShelfCreate, principal: ManagerOnly, db: DbSession):
    _check_plain(name=body.name, location=body.location)
    shelf = Shelf(
        id=uuid.uuid4(),
        code=normalize_code(body.code),
        name=clean_text(body.name),
        location=clean_text(body.location),
        is_active=True,
    )
    db.add(shelf)
    _commit_unique(db, "code")
    audit.info(
        "shelf_created",
        extra={"event": "admin.shelf_created", "actor_id": str(principal.id), "target_id": str(shelf.id)},
    )
    return ShelfPublic.model_validate(shelf)


def _shelf(db: Session, shelf_id: uuid.UUID, *, manager: bool, lock: bool = False) -> Shelf:
    stmt = select(Shelf).where(Shelf.id == shelf_id)
    if lock:
        stmt = stmt.with_for_update()
    shelf = db.scalar(stmt)
    if shelf is None or (not manager and not shelf.is_active):
        raise NotFound()
    return shelf


@router.get("/shelves/{shelf_id}", response_model=ShelfPublic)
def get_shelf(shelf_id: uuid.UUID, principal: Current, db: DbSession):
    return ShelfPublic.model_validate(_shelf(db, shelf_id, manager=principal.is_manager))


@router.patch("/shelves/{shelf_id}", response_model=ShelfPublic)
def update_shelf(shelf_id: uuid.UUID, body: ShelfUpdate, principal: ManagerOnly, db: DbSession):
    fields = _require_fields(body)
    _no_null(body, fields, nullable=frozenset({"location"}))
    _check_plain(name=body.name, location=body.location)
    shelf = _shelf(db, shelf_id, manager=True, lock=True)
    if "code" in fields:
        shelf.code = normalize_code(body.code)  # type: ignore[arg-type]
    if "name" in fields:
        shelf.name = clean_text(body.name)  # type: ignore[assignment]
    if "location" in fields:
        shelf.location = clean_text(body.location)
    if "is_active" in fields:
        shelf.is_active = bool(body.is_active)
    _commit_unique(db, "code")
    audit.info(
        "shelf_updated",
        extra={
            "event": "admin.shelf_updated",
            "actor_id": str(principal.id),
            "target_id": str(shelf.id),
            "fields": sorted(fields),
        },
    )
    return ShelfPublic.model_validate(shelf)


# --------------------------------------------------------------------------- links


def _status_expr():
    return case(
        (ProductOnShelf.current_quantity <= ProductOnShelf.critical_threshold, StockStatus.CRITICAL.value),
        (ProductOnShelf.current_quantity <= ProductOnShelf.low_threshold, StockStatus.LOW.value),
        else_=StockStatus.AVAILABLE.value,
    )


def _link_out(link: ProductOnShelf, product: Product) -> ShelfProductPublic:
    return ShelfProductPublic(
        id=link.id,
        shelf_id=link.shelf_id,
        product_id=link.product_id,
        sku=product.sku,
        name=product.name,
        unit=product.unit,
        current_quantity=link.current_quantity,
        critical_threshold=link.critical_threshold,
        low_threshold=link.low_threshold,
        stock_status=stock_status(link.current_quantity, link.critical_threshold, link.low_threshold),
        is_active=link.is_active,
        product_is_active=product.is_active,
    )


def _check_thresholds(current: int, critical: int, low: int) -> None:
    if not (0 <= critical < low <= 999_999):
        raise ValidationFailed(details=[{"field": "low_threshold", "reason": "must_exceed_critical"}])
    if not (0 <= current <= 999_999):
        raise ValidationFailed(details=[{"field": "current_quantity", "reason": "out_of_range"}])


@router.get("/shelves/{shelf_id}/products", response_model=Page[ShelfProductPublic])
def list_links(
    shelf_id: uuid.UUID,
    principal: Current,
    db: DbSession,
    paging: Paging,
    q: Annotated[SearchTerm | None, Query()] = None,
    stock_status: StockStatus | None = None,
    is_active: bool | None = None,
):
    manager = principal.is_manager
    _shelf(db, shelf_id, manager=manager)
    cond = [ProductOnShelf.shelf_id == shelf_id]
    if not manager:
        if is_active is not None:
            raise Forbidden("Filter not allowed for this account")
        cond += [ProductOnShelf.is_active.is_(True), Product.is_active.is_(True)]
    elif is_active is not None:
        cond.append(ProductOnShelf.is_active.is_(is_active))
    if q:
        pat = like_pattern(q)
        cond.append(or_(Product.sku.ilike(pat, escape="\\"), Product.name.ilike(pat, escape="\\")))
    if stock_status is not None:
        cond.append(_status_expr() == stock_status.value)
    base = select(ProductOnShelf, Product).join(Product, Product.id == ProductOnShelf.product_id).where(*cond)
    total = db.scalar(select(func.count()).select_from(base.subquery())) or 0
    rows = db.execute(
        base.order_by(Product.name, ProductOnShelf.id).offset(paging.offset).limit(paging.page_size)
    ).all()
    return Page[ShelfProductPublic](
        items=[_link_out(link, prod) for link, prod in rows],
        page=paging.page,
        page_size=paging.page_size,
        total=total,
    )


@router.post("/shelves/{shelf_id}/products", status_code=201, response_model=ShelfProductPublic)
def create_link(shelf_id: uuid.UUID, body: LinkCreate, principal: ManagerOnly, db: DbSession):
    _check_thresholds(body.current_quantity, body.critical_threshold, body.low_threshold)
    shelf = _shelf(db, shelf_id, manager=True, lock=True)
    product = db.scalar(select(Product).where(Product.id == body.product_id).with_for_update())
    if product is None:
        raise NotFound("Product not found")
    inactive = [f for f, ok in (("shelf_id", shelf.is_active), ("product_id", product.is_active)) if not ok]
    if inactive:
        raise ValidationFailed(
            "Archived records cannot be linked",
            details=[{"field": f, "reason": "inactive"} for f in inactive],
        )
    link = ProductOnShelf(
        id=uuid.uuid4(),
        shelf_id=shelf.id,
        product_id=product.id,
        current_quantity=body.current_quantity,
        critical_threshold=body.critical_threshold,
        low_threshold=body.low_threshold,
        is_active=True,
    )
    db.add(link)
    _commit_unique(db, "product_id")
    audit.info(
        "link_created",
        extra={"event": "admin.link_created", "actor_id": str(principal.id), "target_id": str(link.id)},
    )
    return _link_out(link, product)


@router.patch("/shelves/{shelf_id}/products/{link_id}", response_model=ShelfProductPublic)
def update_link(
    shelf_id: uuid.UUID, link_id: uuid.UUID, body: LinkUpdate, principal: ManagerOnly, db: DbSession
):
    fields = _require_fields(body)
    _no_null(body, fields)
    link = db.scalar(
        select(ProductOnShelf)
        .where(ProductOnShelf.id == link_id, ProductOnShelf.shelf_id == shelf_id)
        .with_for_update()
    )
    if link is None:
        raise NotFound()
    current = body.current_quantity if "current_quantity" in fields else link.current_quantity
    critical = body.critical_threshold if "critical_threshold" in fields else link.critical_threshold
    low = body.low_threshold if "low_threshold" in fields else link.low_threshold
    _check_thresholds(current, critical, low)  # type: ignore[arg-type]
    link.current_quantity, link.critical_threshold, link.low_threshold = current, critical, low  # type: ignore[assignment]
    if "is_active" in fields:
        link.is_active = bool(body.is_active)
    db.commit()
    product = db.get(Product, link.product_id)
    audit.info(
        "link_updated",
        extra={
            "event": "admin.link_updated",
            "actor_id": str(principal.id),
            "target_id": str(link.id),
            "fields": sorted(fields),
        },
    )
    return _link_out(link, product)  # type: ignore[arg-type]
