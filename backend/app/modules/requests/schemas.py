from __future__ import annotations

import uuid
from datetime import datetime
from typing import Annotated

from pydantic import BaseModel, Field, StrictInt

from app.core.common import WriteModel
from app.db.base import RequestStatus

ItemQuantity = Annotated[StrictInt, Field(ge=1, le=9999)]


class RequestItemIn(WriteModel):
    product_on_shelf_id: uuid.UUID
    quantity: ItemQuantity


class RequestCreate(WriteModel):
    shelf_id: uuid.UUID
    items: list[RequestItemIn] = Field(min_length=1, max_length=100)
    note: str | None = Field(default=None, max_length=2000)


class StatusChange(WriteModel):
    status: RequestStatus
    expected_version: Annotated[StrictInt, Field(ge=1)]
    note: str | None = Field(default=None, max_length=2000)


class RequestItemOut(BaseModel):
    id: uuid.UUID
    product_id: uuid.UUID
    sku: str
    name: str
    unit: str
    quantity: int


class HistoryOut(BaseModel):
    sequence: int
    from_status: RequestStatus | None
    to_status: RequestStatus
    actor_name: str
    note: str | None
    created_at: datetime


class RequestSummary(BaseModel):
    id: uuid.UUID
    request_number: str
    worker_name: str
    shelf_name: str
    status: RequestStatus
    item_count: int
    total_quantity: int
    version: int
    created_at: datetime
    updated_at: datetime


class RequestDetail(RequestSummary):
    shelf_id: uuid.UUID
    shelf_code: str
    worker_id: uuid.UUID
    note: str | None
    items: list[RequestItemOut]
    history: list[HistoryOut]


class DashboardSummary(BaseModel):
    PENDING: int
    PROCESSING: int
    COMPLETED: int
    CANCELLED: int
    total: int
