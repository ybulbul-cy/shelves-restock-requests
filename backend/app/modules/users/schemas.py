from __future__ import annotations

import uuid
from datetime import datetime

from pydantic import BaseModel, ConfigDict, Field, StrictBool

from app.core.common import Name120, Username, WriteModel
from app.db.base import Role


class UserPublic(BaseModel):
    """Never carries password_hash or token_version."""

    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    username: str
    display_name: str
    role: Role
    is_active: bool
    must_change_password: bool


class WorkerPublic(UserPublic):
    created_at: datetime
    updated_at: datetime


class WorkerCreate(WriteModel):
    username: Username
    display_name: Name120
    temporary_password: str = Field(min_length=1, max_length=256)


class WorkerUpdate(WriteModel):
    display_name: Name120 | None = None
    is_active: StrictBool | None = None


class PasswordReset(WriteModel):
    temporary_password: str = Field(min_length=1, max_length=256)
