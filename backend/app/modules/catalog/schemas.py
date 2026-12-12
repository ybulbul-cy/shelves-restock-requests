from __future__ import annotations

import uuid
from datetime import datetime
from typing import Annotated

from pydantic import BaseModel, ConfigDict, Field, StrictBool, StrictInt

from app.core.common import Code64, Location200, Name120, Unit30, WriteModel
from app.db.base import StockStatus

Quantity = Annotated[StrictInt, Field(ge=0, le=999_999)]


class ProductPublic(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    sku: str
    name: str
    unit: str
    is_active: bool
    created_at: datetime
    updated_at: datetime


class ProductCreate(WriteModel):
    sku: Code64
    name: Name120
    unit: Unit30


class ProductUpdate(WriteModel):
    sku: Code64 | None = None
    name: Name120 | None = None
    unit: Unit30 | None = None
    is_active: StrictBool | None = None


class ShelfPublic(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    code: str
    name: str
    location: str | None
    is_active: bool
    created_at: datetime
    updated_at: datetime


class ShelfCreate(WriteModel):
    code: Code64
    name: Name120
    location: Location200 | None = None


class ShelfUpdate(WriteModel):
    code: Code64 | None = None
    name: Name120 | None = None
    location: Location200 | None = None
    is_active: StrictBool | None = None


class ShelfProductPublic(BaseModel):
    id: uuid.UUID
    shelf_id: uuid.UUID
    product_id: uuid.UUID
    sku: str
    name: str
    unit: str
    current_quantity: int
    critical_threshold: int
    low_threshold: int
    stock_status: StockStatus
    is_active: bool
    product_is_active: bool


class LinkCreate(WriteModel):
    product_id: uuid.UUID
    current_quantity: Quantity
    critical_threshold: Quantity
    low_threshold: Quantity


class LinkUpdate(WriteModel):
    current_quantity: Quantity | None = None
    critical_threshold: Quantity | None = None
    low_threshold: Quantity | None = None
    is_active: StrictBool | None = None
