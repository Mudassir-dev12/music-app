import datetime
import hashlib
import hmac
import uuid
from fastapi import HTTPException, status
from sqlalchemy import delete, func, select, update
from sqlalchemy.ext.asyncio import AsyncSession
from app.auth.passwords import (
    hash_password,
    validate_password_strength,
    verify_dummy,
    verify_password,
)
from app.auth.schemas import (
    IdentitiesResponse,
    IdentityOut,
    LoginRequest,
    RegisterRequest,
    TokenPair,
    UserOut,
)
from app.auth.tokens import (
    create_access_token,
    generate_refresh_token,
    hash_refresh_token,
)
from app.cache.factory import get_cache
from app.config import settings
from app.db.models import AuthIdentity, RefreshToken, User
from app.oauth.base import VerifiedOAuthIdentity


def sanitize_display_name(raw: str | None, *, allow_none: bool = True) -> str | None:
    if raw is None:
        if allow_none:
            return None
        raise HTTPException(status_code=422, detail="Display name cannot be empty.")
    cleaned = raw.strip()
    if not cleaned:
        if allow_none:
            return None
        raise HTTPException(status_code=422, detail="Display name cannot be empty.")
    if len(cleaned) > 60:
        raise HTTPException(
            status_code=422, detail="Display name must be at most 60 characters."
        )
    if any(ord(ch) < 32 or ord(ch) == 127 for ch in cleaned):
        raise HTTPException(
            status_code=422, detail="Display name contains invalid characters."
        )
    return cleaned


def get_ip_hash(ip: str) -> str:
    secret = settings.APP_JWT_SECRET or "salt_default"
    return hashlib.sha256(f"{ip}:{secret}".encode("utf-8")).hexdigest()[:16]


def get_email_hash(email: str) -> str:
    return hashlib.sha256(email.strip().lower().encode("utf-8")).hexdigest()[:16]


class AuthService:
    def __init__(self, db: AsyncSession):
        self.db = db
        self.cache = get_cache()

    async def check_login_rate_limit(self, email: str, ip_hash: str) -> None:
        email_hash = get_email_hash(email)
        email_key = f"lf:{email_hash}:{ip_hash}"
        ip_key = f"lf:ip:{ip_hash}"

        cached_email_fails = await self.cache.get(email_key) or 0
        cached_ip_fails = await self.cache.get(ip_key) or 0

        max_email_fails = settings.LOGIN_MAX_FAILURES
        max_ip_fails = settings.LOGIN_MAX_FAILURES * 6

        if int(cached_email_fails) >= max_email_fails or int(cached_ip_fails) >= max_ip_fails:
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="Too many failed login attempts. Please try again later.",
                headers={"Retry-After": str(settings.LOGIN_WINDOW_SECONDS)},
            )

    async def record_login_failure(self, email: str, ip_hash: str) -> None:
        email_hash = get_email_hash(email)
        email_key = f"lf:{email_hash}:{ip_hash}"
        ip_key = f"lf:ip:{ip_hash}"

        await self.cache.incr(email_key, settings.LOGIN_WINDOW_SECONDS)
        await self.cache.incr(ip_key, settings.LOGIN_WINDOW_SECONDS)

    async def record_login_success(self, email: str, ip_hash: str) -> None:
        email_hash = get_email_hash(email)
        email_key = f"lf:{email_hash}:{ip_hash}"
        await self.cache.delete(email_key)

    async def register(
        self, req: RegisterRequest, client_ip: str, user_agent: str | None = None
    ) -> TokenPair:
        if not settings.ALLOW_REGISTRATION:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Registration is currently disabled.",
            )

        if settings.REGISTRATION_INVITE_CODE:
            if not req.invite_code or not hmac.compare_digest(
                req.invite_code.strip(), settings.REGISTRATION_INVITE_CODE.strip()
            ):
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="Invalid or missing invite code.",
                )

        ip_hash = get_ip_hash(client_ip)
        reg_limit_key = f"reg:{ip_hash}"
        reg_count = await self.cache.incr(reg_limit_key, 3600)
        if reg_count > 5:
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="Registration limit exceeded for this IP. Please try again later.",
                headers={"Retry-After": "3600"},
            )

        if settings.MAX_USERS > 0:
            user_count_res = await self.db.execute(select(func.count(User.id)))
            current_users = user_count_res.scalar() or 0
            if current_users >= settings.MAX_USERS:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="User limit reached on this server.",
                )

        normalized_email = req.email.strip().lower()

        try:
            validate_password_strength(req.password, normalized_email)
        except ValueError as e:
            raise HTTPException(
                status_code=422,
                detail=str(e),
            )

        existing = await self.db.execute(
            select(User).where(User.email == normalized_email)
        )
        if existing.scalar_one_or_none():
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="An account with this email already exists.",
            )

        pwd_hash = await hash_password(req.password)
        clean_name = sanitize_display_name(req.display_name, allow_none=True)
        now = datetime.datetime.now(datetime.timezone.utc)
        user = User(
            id=str(uuid.uuid4()),
            email=normalized_email,
            password_hash=pwd_hash,
            display_name=clean_name,
            is_active=True,
            created_at=now,
            last_login_at=now,
        )
        self.db.add(user)
        await self.db.flush()

        return await self._issue_token_pair(
            user, ip_hash=ip_hash, user_agent=user_agent, now=now
        )

    async def login(
        self, req: LoginRequest, client_ip: str, user_agent: str | None = None
    ) -> TokenPair:
        ip_hash = get_ip_hash(client_ip)
        normalized_email = req.email.strip().lower()

        await self.check_login_rate_limit(normalized_email, ip_hash)

        res = await self.db.execute(select(User).where(User.email == normalized_email))
        user = res.scalar_one_or_none()

        if not user or not user.password_hash:
            await verify_dummy()
            await self.record_login_failure(normalized_email, ip_hash)
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid email or password.",
                headers={"WWW-Authenticate": "Bearer"},
            )

        valid, needs_rehash = await verify_password(req.password, user.password_hash)
        if not valid:
            await self.record_login_failure(normalized_email, ip_hash)
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid email or password.",
                headers={"WWW-Authenticate": "Bearer"},
            )

        if not user.is_active:
            await self.record_login_failure(normalized_email, ip_hash)
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Account is inactive.",
                headers={"WWW-Authenticate": "Bearer"},
            )

        await self.record_login_success(normalized_email, ip_hash)

        now = datetime.datetime.now(datetime.timezone.utc)
        user.last_login_at = now
        if needs_rehash:
            user.password_hash = await hash_password(req.password)

        raw_refresh = generate_refresh_token()
        refresh_obj = RefreshToken(
            id=str(uuid.uuid4()),
            user_id=user.id,
            family_id=str(uuid.uuid4()),
            token_hash=hash_refresh_token(raw_refresh),
            created_at=now,
            expires_at=now + datetime.timedelta(days=settings.REFRESH_TOKEN_TTL_DAYS),
            user_agent=user_agent[:200] if user_agent else None,
            ip_hash=ip_hash,
        )
        self.db.add(refresh_obj)
        await self.db.commit()
        await self.db.refresh(user)

        access_token = create_access_token(user.id)
        return TokenPair(
            access_token=access_token,
            refresh_token=raw_refresh,
            token_type="bearer",
            expires_in=settings.ACCESS_TOKEN_TTL_MIN * 60,
            user=UserOut.model_validate(user),
        )

    async def refresh(
        self, refresh_token_raw: str, client_ip: str, user_agent: str | None = None
    ) -> TokenPair:
        token_hash = hash_refresh_token(refresh_token_raw)
        res = await self.db.execute(
            select(RefreshToken).where(RefreshToken.token_hash == token_hash)
        )
        token_obj = res.scalar_one_or_none()

        if not token_obj:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid refresh token.",
                headers={"WWW-Authenticate": "Bearer"},
            )

        now = datetime.datetime.now(datetime.timezone.utc)

        # Token expiration check
        expires_at = token_obj.expires_at
        if expires_at.tzinfo is None:
            expires_at = expires_at.replace(tzinfo=datetime.timezone.utc)

        if expires_at < now:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Refresh token has expired.",
                headers={"WWW-Authenticate": "Bearer"},
            )

        # Reuse detection
        if token_obj.revoked_at is not None:
            revoked_at = token_obj.revoked_at
            if revoked_at.tzinfo is None:
                revoked_at = revoked_at.replace(tzinfo=datetime.timezone.utc)

            time_since_revoked = (now - revoked_at).total_seconds()
            if time_since_revoked > settings.REFRESH_REUSE_GRACE_SECONDS:
                # Potential token theft: Revoke entire token family
                await self.db.execute(
                    update(RefreshToken)
                    .where(
                        RefreshToken.family_id == token_obj.family_id,
                        RefreshToken.revoked_at.is_(None),
                    )
                    .values(revoked_at=now)
                )
                await self.db.commit()
                raise HTTPException(
                    status_code=status.HTTP_401_UNAUTHORIZED,
                    detail="Invalid refresh token.",
                    headers={"WWW-Authenticate": "Bearer"},
                )
            else:
                # Within grace period (concurrent requests), reject without revoking family
                raise HTTPException(
                    status_code=status.HTTP_401_UNAUTHORIZED,
                    detail="Invalid refresh token.",
                    headers={"WWW-Authenticate": "Bearer"},
                )

        # Fetch active user
        user_res = await self.db.execute(
            select(User).where(User.id == token_obj.user_id, User.is_active == True)
        )
        user = user_res.scalar_one_or_none()
        if not user:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="User inactive or not found.",
                headers={"WWW-Authenticate": "Bearer"},
            )

        # Rotate token
        new_token_id = str(uuid.uuid4())
        raw_refresh = generate_refresh_token()
        token_obj.revoked_at = now
        token_obj.replaced_by = new_token_id

        ip_hash = get_ip_hash(client_ip)
        new_refresh_obj = RefreshToken(
            id=new_token_id,
            user_id=user.id,
            family_id=token_obj.family_id,
            token_hash=hash_refresh_token(raw_refresh),
            created_at=now,
            expires_at=now + datetime.timedelta(days=settings.REFRESH_TOKEN_TTL_DAYS),
            user_agent=user_agent[:200] if user_agent else None,
            ip_hash=ip_hash,
        )
        self.db.add(new_refresh_obj)
        await self.db.commit()

        access_token = create_access_token(user.id)
        return TokenPair(
            access_token=access_token,
            refresh_token=raw_refresh,
            token_type="bearer",
            expires_in=settings.ACCESS_TOKEN_TTL_MIN * 60,
            user=UserOut.model_validate(user),
        )

    async def logout(self, refresh_token_raw: str) -> None:
        token_hash = hash_refresh_token(refresh_token_raw)
        res = await self.db.execute(
            select(RefreshToken).where(RefreshToken.token_hash == token_hash)
        )
        token_obj = res.scalar_one_or_none()
        if token_obj:
            now = datetime.datetime.now(datetime.timezone.utc)
            await self.db.execute(
                update(RefreshToken)
                .where(
                    RefreshToken.family_id == token_obj.family_id,
                    RefreshToken.revoked_at.is_(None),
                )
                .values(revoked_at=now)
            )
            await self.db.commit()
        # Always idempotent (no error raised if token not found)

    async def _issue_token_pair(
        self,
        user: User,
        *,
        ip_hash: str,
        user_agent: str | None = None,
        now: datetime.datetime | None = None,
    ) -> TokenPair:
        now = now or datetime.datetime.now(datetime.timezone.utc)
        raw_refresh = generate_refresh_token()
        refresh_obj = RefreshToken(
            id=str(uuid.uuid4()),
            user_id=user.id,
            family_id=str(uuid.uuid4()),
            token_hash=hash_refresh_token(raw_refresh),
            created_at=now,
            expires_at=now + datetime.timedelta(days=settings.REFRESH_TOKEN_TTL_DAYS),
            user_agent=user_agent[:200] if user_agent else None,
            ip_hash=ip_hash,
        )
        self.db.add(refresh_obj)
        await self.db.commit()
        await self.db.refresh(user)

        access_token = create_access_token(user.id)
        return TokenPair(
            access_token=access_token,
            refresh_token=raw_refresh,
            token_type="bearer",
            expires_in=settings.ACCESS_TOKEN_TTL_MIN * 60,
            user=UserOut.model_validate(user),
        )

    async def oauth_exchange(
        self,
        identity: VerifiedOAuthIdentity,
        *,
        invite_code: str | None,
        client_ip: str,
        user_agent: str | None = None,
    ) -> TokenPair:
        ip_hash = get_ip_hash(client_ip)
        now = datetime.datetime.now(datetime.timezone.utc)

        res = await self.db.execute(
            select(AuthIdentity).where(
                AuthIdentity.provider == identity.provider,
                AuthIdentity.provider_subject == identity.subject,
            )
        )
        existing_identity = res.scalar_one_or_none()

        if existing_identity is not None:
            user_res = await self.db.execute(
                select(User).where(User.id == existing_identity.user_id)
            )
            user = user_res.scalar_one_or_none()
            if not user or not user.is_active:
                raise HTTPException(
                    status_code=status.HTTP_401_UNAUTHORIZED,
                    detail="Account is inactive.",
                    headers={"WWW-Authenticate": "Bearer"},
                )
            existing_identity.last_login_at = now
            existing_identity.provider_email = identity.email
            user.last_login_at = now
            if identity.email_verified and not user.email_verified:
                user.email_verified = True
            return await self._issue_token_pair(
                user, ip_hash=ip_hash, user_agent=user_agent, now=now
            )

        # First-time OAuth sign-in -> registration gates apply
        if not settings.ALLOW_REGISTRATION:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Registration is currently disabled.",
            )

        if settings.REGISTRATION_INVITE_CODE:
            if not invite_code or not hmac.compare_digest(
                invite_code.strip(), settings.REGISTRATION_INVITE_CODE.strip()
            ):
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="Invalid or missing invite code.",
                )

        reg_limit_key = f"reg:{ip_hash}"
        reg_count = await self.cache.incr(reg_limit_key, 3600)
        if reg_count > 5:
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="Registration limit exceeded for this IP. Please try again later.",
                headers={"Retry-After": "3600"},
            )

        if settings.MAX_USERS > 0:
            user_count_res = await self.db.execute(select(func.count(User.id)))
            current_users = user_count_res.scalar() or 0
            if current_users >= settings.MAX_USERS:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="User limit reached on this server.",
                )

        existing_user_res = await self.db.execute(
            select(User).where(User.email == identity.email)
        )
        if existing_user_res.scalar_one_or_none() is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=(
                    "An account with this email already exists. "
                    "Sign in with your password, then link this sign-in method in Settings."
                ),
                headers={"X-Error-Code": "email_in_use"},
            )

        clean_name = sanitize_display_name(identity.display_name, allow_none=True)
        user = User(
            id=str(uuid.uuid4()),
            email=identity.email,
            password_hash=None,
            display_name=clean_name,
            email_verified=identity.email_verified,
            is_active=True,
            created_at=now,
            last_login_at=now,
        )
        self.db.add(user)
        await self.db.flush()

        auth_identity = AuthIdentity(
            id=str(uuid.uuid4()),
            user_id=user.id,
            provider=identity.provider,
            provider_subject=identity.subject,
            provider_email=identity.email,
            created_at=now,
            last_login_at=now,
        )
        self.db.add(auth_identity)
        return await self._issue_token_pair(
            user, ip_hash=ip_hash, user_agent=user_agent, now=now
        )

    async def logout_all(self, user_id: str) -> None:
        now = datetime.datetime.now(datetime.timezone.utc)
        await self.db.execute(
            update(RefreshToken)
            .where(
                RefreshToken.user_id == user_id,
                RefreshToken.revoked_at.is_(None),
            )
            .values(revoked_at=now)
        )
        await self.db.commit()

    async def _load_db_user(self, user_id: str) -> User:
        res = await self.db.execute(select(User).where(User.id == user_id))
        db_user = res.scalar_one_or_none()
        if not db_user or not db_user.is_active:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="User account is inactive or not found.",
            )
        return db_user

    async def list_identities(self, user_id: str) -> IdentitiesResponse:
        db_user = await self._load_db_user(user_id)
        res = await self.db.execute(
            select(AuthIdentity)
            .where(AuthIdentity.user_id == user_id)
            .order_by(AuthIdentity.created_at.asc())
        )
        rows = res.scalars().all()
        return IdentitiesResponse(
            has_password=bool(db_user.password_hash),
            identities=[
                IdentityOut(
                    provider=row.provider,
                    email=row.provider_email,
                    created_at=row.created_at,
                    last_login_at=row.last_login_at,
                )
                for row in rows
            ],
        )

    async def link_identity(
        self, user_id: str, identity: VerifiedOAuthIdentity
    ) -> IdentitiesResponse:
        await self._load_db_user(user_id)
        now = datetime.datetime.now(datetime.timezone.utc)

        res = await self.db.execute(
            select(AuthIdentity).where(
                AuthIdentity.provider == identity.provider,
                AuthIdentity.provider_subject == identity.subject,
            )
        )
        existing = res.scalar_one_or_none()
        if existing is not None:
            if existing.user_id != user_id:
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail="This sign-in method is already linked to another account.",
                    headers={"X-Error-Code": "identity_in_use"},
                )
            existing.provider_email = identity.email
            existing.last_login_at = now
            await self.db.commit()
            return await self.list_identities(user_id)

        same_provider_res = await self.db.execute(
            select(AuthIdentity).where(
                AuthIdentity.user_id == user_id,
                AuthIdentity.provider == identity.provider,
            )
        )
        if same_provider_res.scalar_one_or_none() is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"A {identity.provider} account is already linked. Unlink it first.",
                headers={"X-Error-Code": "provider_already_linked"},
            )

        self.db.add(
            AuthIdentity(
                id=str(uuid.uuid4()),
                user_id=user_id,
                provider=identity.provider,
                provider_subject=identity.subject,
                provider_email=identity.email,
                created_at=now,
                last_login_at=now,
            )
        )
        await self.db.commit()
        return await self.list_identities(user_id)

    async def unlink_identity(self, user_id: str, provider: str) -> IdentitiesResponse:
        clean_provider = provider.strip().lower()
        if clean_provider not in {"google", "spotify"}:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Unknown sign-in provider.",
            )

        db_user = await self._load_db_user(user_id)
        res = await self.db.execute(
            select(AuthIdentity).where(AuthIdentity.user_id == user_id)
        )
        identities = res.scalars().all()
        target = next((i for i in identities if i.provider == clean_provider), None)
        if target is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Sign-in method is not linked.",
            )

        if not db_user.password_hash and len(identities) <= 1:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="You cannot unlink your only sign-in method.",
                headers={"X-Error-Code": "last_sign_in_method"},
            )

        await self.db.execute(
            delete(AuthIdentity).where(AuthIdentity.id == target.id)
        )
        await self.db.commit()
        return await self.list_identities(user_id)

    async def update_profile(
        self, user_id: str, display_name: str | None
    ) -> UserOut:
        db_user = await self._load_db_user(user_id)
        if display_name is not None and display_name.strip() == "":
            raise HTTPException(
                status_code=422, detail="Display name cannot be empty."
            )
        db_user.display_name = sanitize_display_name(display_name, allow_none=True)
        await self.db.commit()
        await self.db.refresh(db_user)
        await self.cache.delete(f"uact:{user_id}")
        return UserOut.model_validate(db_user)

    async def change_password(
        self,
        user_id: str,
        *,
        current_password: str,
        new_password: str,
        current_refresh_token: str | None = None,
    ) -> None:
        db_user = await self._load_db_user(user_id)
        if not db_user.password_hash:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="This account does not have a password set.",
                headers={"X-Error-Code": "no_password_set"},
            )

        valid, _ = await verify_password(current_password, db_user.password_hash)
        if not valid:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Current password is incorrect.",
            )

        try:
            validate_password_strength(new_password, db_user.email)
        except ValueError as e:
            raise HTTPException(status_code=422, detail=str(e))

        db_user.password_hash = await hash_password(new_password)
        now = datetime.datetime.now(datetime.timezone.utc)
        stmt = (
            update(RefreshToken)
            .where(
                RefreshToken.user_id == user_id,
                RefreshToken.revoked_at.is_(None),
            )
            .values(revoked_at=now)
        )
        if current_refresh_token:
            current_hash = hash_refresh_token(current_refresh_token)
            stmt = stmt.where(RefreshToken.token_hash != current_hash)
        await self.db.execute(stmt)
        await self.db.commit()
