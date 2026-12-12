"""Authentication and authorisation dependencies (the single source of RBAC)."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Annotated

import jwt
from fastapi import Depends, Request
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import Forbidden, PasswordChangeRequired, Unauthorized
from app.core.security import TokenClaims, decode_token
from app.db.base import Role
from app.db.session import get_db
from app.modules.users.models import RevokedToken, User

DbSession = Annotated[Session, Depends(get_db)]


@dataclass
class Principal:
    user: User
    claims: TokenClaims

    @property
    def id(self):
        return self.user.id

    @property
    def is_manager(self) -> bool:
        return self.user.role == Role.MANAGER


def _bearer(request: Request) -> str:
    header = request.headers.get("authorization", "")
    scheme, _, token = header.partition(" ")
    if scheme.lower() != "bearer" or not token or " " in token.strip():
        raise Unauthorized()
    return token.strip()


def authenticated(request: Request, db: DbSession) -> Principal:
    """Valid signature, claims, live account, current token_version, role and not revoked."""
    token = _bearer(request)
    try:
        claims = decode_token(token)
    except (jwt.PyJWTError, ValueError, KeyError, TypeError):
        raise Unauthorized("Invalid or expired token") from None
    user = db.get(User, claims.user_id)
    if (
        user is None
        or not user.is_active
        or user.token_version != claims.token_version
        or user.role.value != claims.role
    ):
        raise Unauthorized("Invalid or expired token")
    revoked = db.scalar(select(RevokedToken.jti).where(RevokedToken.jti == claims.jti))
    if revoked is not None:
        raise Unauthorized("Invalid or expired token")
    request.state.actor_id = str(user.id)
    return Principal(user=user, claims=claims)


AuthAny = Annotated[Principal, Depends(authenticated)]


def active_principal(principal: AuthAny) -> Principal:
    """FR-A08: a temporary password unlocks only me / change-password / logout."""
    if principal.user.must_change_password:
        raise PasswordChangeRequired()
    return principal


Current = Annotated[Principal, Depends(active_principal)]


def manager(principal: Current) -> Principal:
    if principal.user.role != Role.MANAGER:
        raise Forbidden()
    return principal


def worker(principal: Current) -> Principal:
    if principal.user.role != Role.WORKER:
        raise Forbidden()
    return principal


ManagerOnly = Annotated[Principal, Depends(manager)]
WorkerOnly = Annotated[Principal, Depends(worker)]
