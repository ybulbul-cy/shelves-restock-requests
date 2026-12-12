from __future__ import annotations

from fastapi import APIRouter, Request, Response

from app.core.common import client_ip
from app.modules.auth import service
from app.modules.auth.deps import AuthAny, DbSession
from app.modules.auth.schemas import ChangePasswordIn, LoginIn, LoginOut, StatusOut
from app.modules.users.schemas import UserPublic

router = APIRouter(prefix="/auth", tags=["auth"])


@router.post("/login", response_model=LoginOut)
def login(body: LoginIn, request: Request, db: DbSession) -> LoginOut:
    token, ttl, user = service.login(db, body.username, body.password, client_ip(request))
    request.state.actor_id = str(user.id)
    return LoginOut(access_token=token, expires_in=ttl, user=UserPublic.model_validate(user))


@router.get("/me", response_model=UserPublic)
def me(principal: AuthAny) -> UserPublic:
    return UserPublic.model_validate(principal.user)


@router.post("/change-password", response_model=StatusOut)
def change_password(body: ChangePasswordIn, principal: AuthAny, db: DbSession) -> StatusOut:
    service.change_password(db, principal.user, body.current_password, body.new_password)
    return StatusOut(message="Password changed. Sign in again.")


@router.post("/logout", status_code=204, response_class=Response)
def logout(principal: AuthAny, db: DbSession) -> Response:
    service.logout(db, principal.user, principal.claims.jti, principal.claims.expires_at)
    return Response(status_code=204)
