import asyncio
import json
import time
from typing import Any, Callable, Dict, Optional
import httpx
import jwt
from jwt.algorithms import ECAlgorithm, OKPAlgorithm, RSAAlgorithm

from app.config import Settings, settings as default_settings
from app.oauth.base import OAuthVerificationError, OAuthVerifier, VerifiedOAuthIdentity
from app.oauth.replay import TokenReplayProtector

_ASYMMETRIC_ALGS = {"RS256", "RS384", "RS512", "ES256", "ES384", "ES512", "PS256", "EdDSA"}


def _clean_display_name(raw: Any) -> Optional[str]:
    if not isinstance(raw, str):
        return None
    cleaned = "".join(ch for ch in raw if ord(ch) >= 32 and ord(ch) != 127).strip()
    if not cleaned:
        return None
    return cleaned[:60]


class SupabaseOAuthVerifier(OAuthVerifier):
    """Verifies Supabase Auth access JWTs via JWKS (or legacy HS256 secret) and enforces replay protection."""

    def __init__(
        self,
        *,
        settings_provider: Callable[[], Settings] = lambda: default_settings,
        replay_protector: Optional[TokenReplayProtector] = None,
        clock: Callable[[], float] = time.time,
        http_client_factory: Optional[Callable[[], httpx.AsyncClient]] = None,
    ):
        self._get_settings = settings_provider
        self._replay = replay_protector or TokenReplayProtector()
        self._now = clock
        self._http_client_factory = http_client_factory
        self._jwks_keys: Dict[str, Any] = {}
        self._jwks_fetched_at: float = 0.0
        self._last_jwks_attempt: float = 0.0
        self._jwks_lock = asyncio.Lock()

    def _jwks_url(self, cfg: Settings) -> str:
        base = cfg.SUPABASE_URL.strip().rstrip("/")
        return f"{base}/auth/v1/.well-known/jwks.json"

    def _issuer(self, cfg: Settings) -> str:
        base = cfg.SUPABASE_URL.strip().rstrip("/")
        return f"{base}/auth/v1"

    @staticmethod
    def _jwk_to_key(jwk_dict: Dict[str, Any]) -> Any:
        kty = jwk_dict.get("kty")
        raw = json.dumps(jwk_dict)
        if kty == "RSA":
            return RSAAlgorithm.from_jwk(raw)
        if kty == "EC":
            return ECAlgorithm.from_jwk(raw)
        if kty == "OKP":
            return OKPAlgorithm.from_jwk(raw)
        raise ValueError("Unsupported JWK key type")

    async def _fetch_jwks(self, cfg: Settings, *, force_unknown_kid: bool = False) -> None:
        async with self._jwks_lock:
            now = self._now()
            cache_valid = (
                self._jwks_keys
                and (now - self._jwks_fetched_at) < cfg.OAUTH_JWKS_CACHE_SECONDS
            )
            if cache_valid and not force_unknown_kid:
                return

            # Rate-limit unknown-kid refetches to at most once per 60 seconds
            if force_unknown_kid and (now - self._last_jwks_attempt) < 60.0:
                return

            self._last_jwks_attempt = now
            url = self._jwks_url(cfg)
            try:
                if self._http_client_factory is not None:
                    async with self._http_client_factory() as client:
                        resp = await client.get(url)
                else:
                    async with httpx.AsyncClient(
                        timeout=5.0,
                        follow_redirects=False,
                    ) as client:
                        resp = await client.get(url)

                if resp.status_code != 200:
                    raise OAuthVerificationError("Invalid authentication token.")

                payload = resp.json()
                raw_keys = payload.get("keys")
                if not isinstance(raw_keys, list):
                    raise OAuthVerificationError("Invalid authentication token.")

                parsed: Dict[str, Any] = {}
                for k in raw_keys:
                    if isinstance(k, dict) and isinstance(k.get("kid"), str):
                        try:
                            parsed[k["kid"]] = self._jwk_to_key(k)
                        except Exception:
                            continue
                if not parsed:
                    raise OAuthVerificationError("Invalid authentication token.")

                self._jwks_keys = parsed
                self._jwks_fetched_at = now
            except OAuthVerificationError:
                raise
            except Exception as exc:
                raise OAuthVerificationError("Invalid authentication token.") from exc

    async def _get_key_for_kid(self, cfg: Settings, kid: str) -> Any:
        await self._fetch_jwks(cfg, force_unknown_kid=False)
        if kid in self._jwks_keys:
            return self._jwks_keys[kid]

        await self._fetch_jwks(cfg, force_unknown_kid=True)
        if kid in self._jwks_keys:
            return self._jwks_keys[kid]

        raise OAuthVerificationError("Invalid authentication token.")

    async def verify_and_consume(self, token: str) -> VerifiedOAuthIdentity:
        cfg = self._get_settings()
        supa_url = cfg.SUPABASE_URL.strip()
        enabled_providers = cfg.oauth_providers_list
        if not supa_url or not enabled_providers:
            raise OAuthVerificationError(
                "External sign-in is not configured.",
                code="oauth_not_configured",
                status_code=503,
            )

        if not token or not isinstance(token, str) or len(token) > 8192:
            raise OAuthVerificationError("Invalid authentication token.")

        try:
            header = jwt.get_unverified_header(token)
        except Exception as exc:
            raise OAuthVerificationError("Invalid authentication token.") from exc

        alg = header.get("alg")
        if not isinstance(alg, str) or alg.lower() == "none":
            raise OAuthVerificationError("Invalid authentication token.")

        hs_secret = cfg.SUPABASE_JWT_SECRET.strip()
        if alg == "HS256":
            if not hs_secret:
                raise OAuthVerificationError("Invalid authentication token.")
            verify_key: Any = hs_secret
            allowed_algs = ["HS256"]
        elif alg in _ASYMMETRIC_ALGS:
            kid = header.get("kid")
            if not isinstance(kid, str) or not kid.strip():
                raise OAuthVerificationError("Invalid authentication token.")
            verify_key = await self._get_key_for_kid(cfg, kid)
            allowed_algs = [alg]
        else:
            raise OAuthVerificationError("Invalid authentication token.")

        try:
            claims = jwt.decode(
                token,
                verify_key,
                algorithms=allowed_algs,
                issuer=self._issuer(cfg),
                audience="authenticated",
                options={
                    "require": ["exp", "sub", "iss", "aud"],
                    "verify_exp": False,
                    "verify_nbf": False,
                    "verify_iss": True,
                    "verify_aud": True,
                },
            )
        except Exception as exc:
            raise OAuthVerificationError("Invalid authentication token.") from exc

        now = self._now()
        exp = claims.get("exp")
        if not isinstance(exp, (int, float)) or isinstance(exp, bool):
            raise OAuthVerificationError("Invalid authentication token.")
        if float(exp) + 30 < now:
            raise OAuthVerificationError("Authentication token has expired.")

        nbf = claims.get("nbf")
        if nbf is not None:
            if not isinstance(nbf, (int, float)) or isinstance(nbf, bool):
                raise OAuthVerificationError("Invalid authentication token.")
            if float(nbf) - 30 > now:
                raise OAuthVerificationError("Invalid authentication token.")

        sub = claims.get("sub")
        if not isinstance(sub, str) or not sub.strip():
            raise OAuthVerificationError("Invalid authentication token.")

        # Validate token age (iat)
        iat = claims.get("iat")
        if not isinstance(iat, (int, float)) or isinstance(iat, bool):
            raise OAuthVerificationError("Invalid authentication token.")
        if float(iat) > now + 30 or (now - float(iat)) > cfg.OAUTH_MAX_TOKEN_AGE_SECONDS:
            raise OAuthVerificationError("Authentication token has expired.")

        # Provider check
        app_meta = claims.get("app_metadata")
        provider = (
            app_meta.get("provider").strip().lower()
            if isinstance(app_meta, dict) and isinstance(app_meta.get("provider"), str)
            else ""
        )
        if not provider or provider not in enabled_providers:
            raise OAuthVerificationError(
                "Sign-in provider is not enabled.",
                code="provider_disabled",
                status_code=403,
            )

        user_meta = claims.get("user_metadata")
        if not isinstance(user_meta, dict):
            user_meta = {}

        raw_email = claims.get("email") or user_meta.get("email")
        if not isinstance(raw_email, str) or not raw_email.strip():
            raise OAuthVerificationError(
                "Email address is missing from provider token.",
                code="email_missing",
                status_code=422,
            )
        email = raw_email.strip().lower()

        raw_verified = claims.get("email_verified")
        if raw_verified is None:
            raw_verified = user_meta.get("email_verified")
        email_verified = bool(raw_verified) if isinstance(raw_verified, bool) else False

        display_name = (
            _clean_display_name(user_meta.get("full_name"))
            or _clean_display_name(user_meta.get("name"))
            or _clean_display_name(user_meta.get("preferred_username"))
        )

        token_hash = await self._replay.check_and_mark(
            token,
            expires_at=int(claims["exp"]),
        )

        return VerifiedOAuthIdentity(
            provider=provider,
            subject=sub.strip(),
            email=email,
            email_verified=email_verified,
            display_name=display_name,
            token_sha256=token_hash,
            expires_at=int(claims["exp"]),
        )
