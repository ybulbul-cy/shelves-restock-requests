from __future__ import annotations

from typing import Literal

from pydantic import BaseModel, Field

from app.core.common import WriteModel
from app.modules.users.schemas import UserPublic


class LoginIn(WriteModel):
    username: str = Field(min_length=1, max_length=128)
    password: str = Field(min_length=1, max_length=256)


class LoginOut(BaseModel):
    access_token: str
    token_type: Literal["bearer"] = "bearer"  # noqa: S105 - OAuth2 token type, not a secret
    expires_in: int
    user: UserPublic


class ChangePasswordIn(WriteModel):
    current_password: str = Field(min_length=1, max_length=256)
    new_password: str = Field(min_length=1, max_length=256)


class StatusOut(BaseModel):
    status: Literal["ok"] = "ok"
    message: str
