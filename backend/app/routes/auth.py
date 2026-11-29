from fastapi import APIRouter, Depends, HTTPException, Request, Response, status
from sqlalchemy.ext.asyncio import AsyncSession
from app.auth.deps import get_client_ip, get_current_user
from app.auth.schemas import (
    AuthConfigOut,
    LoginRequest,
    LogoutRequest,
    OAuthExchangeRequest,
    RefreshRequest,
    RegisterRequest,
    TokenPair,
)
from app.auth.service import AuthService
from app.config import settings
from app.db.models import User
from app.db.session import get_db_session
from app.oauth import OAuthVerificationError, OAuthVerifier, get_oauth_verifier

router = APIRouter(prefix="/auth", tags=["auth"])


@router.get("/config", response_model=AuthConfigOut)
async def get_auth_config():
    return AuthConfigOut(
        registration_enabled=settings.ALLOW_REGISTRATION,
        invite_required=bool(settings.REGISTRATION_INVITE_CODE.strip()),
        oauth_providers=settings.oauth_providers_list,
        password_min_length=10,
    )


@router.post(
    "/register",
    response_model=TokenPair,
    status_code=status.HTTP_201_CREATED,
)
async def register(
    req: RegisterRequest,
    request: Request,
    db: AsyncSession = Depends(get_db_session),
):
    service = AuthService(db)
    client_ip = get_client_ip(request)
    ua = request.headers.get("user-agent")
    return await service.register(req, client_ip=client_ip, user_agent=ua)


@router.post(
    "/login",
    response_model=TokenPair,
    status_code=status.HTTP_200_OK,
)
async def login(
    req: LoginRequest,
    request: Request,
    db: AsyncSession = Depends(get_db_session),
):
    service = AuthService(db)
    client_ip = get_client_ip(request)
    ua = request.headers.get("user-agent")
    return await service.login(req, client_ip=client_ip, user_agent=ua)


@router.post(
    "/refresh",
    response_model=TokenPair,
    status_code=status.HTTP_200_OK,
)
async def refresh(
    req: RefreshRequest,
    request: Request,
    db: AsyncSession = Depends(get_db_session),
):
    service = AuthService(db)
    client_ip = get_client_ip(request)
    ua = request.headers.get("user-agent")
    return await service.refresh(
        req.refresh_token, client_ip=client_ip, user_agent=ua
    )


@router.post(
    "/logout",
    status_code=status.HTTP_204_NO_CONTENT,
)
async def logout(
    req: LogoutRequest,
    db: AsyncSession = Depends(get_db_session),
):
    service = AuthService(db)
    await service.logout(req.refresh_token)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post(
    "/logout-all",
    status_code=status.HTTP_204_NO_CONTENT,
)
async def logout_all(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db_session),
):
    service = AuthService(db)
    await service.logout_all(user.id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post(
    "/oauth/exchange",
    response_model=TokenPair,
    status_code=status.HTTP_200_OK,
)
async def oauth_exchange(
    req: OAuthExchangeRequest,
    request: Request,
    db: AsyncSession = Depends(get_db_session),
    verifier: OAuthVerifier = Depends(get_oauth_verifier),
):
    try:
        identity = await verifier.verify_and_consume(req.access_token)
    except OAuthVerificationError as exc:
        raise HTTPException(
            status_code=exc.status_code,
            detail=exc.message,
            headers={"X-Error-Code": exc.code},
        ) from exc

    service = AuthService(db)
    client_ip = get_client_ip(request)
    ua = request.headers.get("user-agent")
    return await service.oauth_exchange(
        identity,
        invite_code=req.invite_code,
        client_ip=client_ip,
        user_agent=ua,
    )
