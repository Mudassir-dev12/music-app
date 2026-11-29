import json
import time
import httpx
import jwt
import pytest
import respx
from cryptography.hazmat.primitives.asymmetric import rsa
from jwt.algorithms import RSAAlgorithm

from app.config import Settings
from app.oauth.base import OAuthVerificationError
from app.oauth.replay import TokenReplayProtector
from app.oauth.supabase_verifier import SupabaseOAuthVerifier


def _make_rsa_keypair(kid: str = "key-1"):
    private_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    public_key = private_key.public_key()
    jwk_dict = json.loads(RSAAlgorithm.to_jwk(public_key))
    jwk_dict["kid"] = kid
    jwk_dict["use"] = "sig"
    jwk_dict["alg"] = "RS256"
    return private_key, jwk_dict


def _make_settings(**overrides) -> Settings:
    defaults = {
        "APP_JWT_SECRET": "a" * 40,
        "SUPABASE_URL": "https://proj123.supabase.co",
        "OAUTH_PROVIDERS": "google,spotify",
        "OAUTH_MAX_TOKEN_AGE_SECONDS": 600,
        "OAUTH_JWKS_CACHE_SECONDS": 3600,
    }
    defaults.update(overrides)
    return Settings(**defaults)


def _sign_rs256(
    private_key,
    *,
    kid: str = "key-1",
    claims: dict | None = None,
    now: float | None = None,
) -> str:
    t = now if now is not None else time.time()
    payload = {
        "iss": "https://proj123.supabase.co/auth/v1",
        "aud": "authenticated",
        "sub": "supa-user-123",
        "email": "User@Example.com",
        "email_verified": True,
        "iat": int(t),
        "exp": int(t) + 300,
        "app_metadata": {"provider": "google"},
        "user_metadata": {"full_name": "Test Listener"},
    }
    if claims:
        payload.update(claims)
    return jwt.encode(payload, private_key, algorithm="RS256", headers={"kid": kid})


@pytest.mark.asyncio
async def test_valid_google_and_spotify_tokens_and_replay_rejected():
    priv, jwk = _make_rsa_keypair("k1")
    now = time.time()
    cfg = _make_settings()
    verifier = SupabaseOAuthVerifier(
        settings_provider=lambda: cfg,
        replay_protector=TokenReplayProtector(prefix="test_replay_1"),
        clock=lambda: now,
    )

    with respx.mock(assert_all_mocked=True) as mock:
        jwks_route = mock.get("https://proj123.supabase.co/auth/v1/.well-known/jwks.json").mock(
            return_value=httpx.Response(200, json={"keys": [jwk]})
        )

        google_tok = _sign_rs256(priv, kid="k1", now=now)
        ident_g = await verifier.verify_and_consume(google_tok)
        assert ident_g.provider == "google"
        assert ident_g.subject == "supa-user-123"
        assert ident_g.email == "user@example.com"
        assert ident_g.email_verified is True
        assert ident_g.display_name == "Test Listener"

        # Replay of exact same token must fail
        with pytest.raises(OAuthVerificationError) as exc:
            await verifier.verify_and_consume(google_tok)
        assert exc.value.code == "token_replayed"

        # Spotify token uses cached JWKS (no second HTTP call)
        spotify_tok = _sign_rs256(
            priv,
            kid="k1",
            now=now,
            claims={
                "sub": "supa-sp-1",
                "app_metadata": {"provider": "spotify"},
                "user_metadata": {"name": "Spotify User"},
            },
        )
        ident_s = await verifier.verify_and_consume(spotify_tok)
        assert ident_s.provider == "spotify"
        assert ident_s.display_name == "Spotify User"
        assert jwks_route.call_count == 1


@pytest.mark.asyncio
async def test_rejects_expired_wrong_iss_aud_sig_alg_none_old_iat_missing_claims():
    priv, jwk = _make_rsa_keypair("k1")
    other_priv, _ = _make_rsa_keypair("k1")
    now = 1_700_000_000.0
    cfg = _make_settings()
    verifier = SupabaseOAuthVerifier(
        settings_provider=lambda: cfg,
        replay_protector=TokenReplayProtector(prefix="test_replay_2"),
        clock=lambda: now,
    )

    with respx.mock(assert_all_mocked=False) as mock:
        mock.get("https://proj123.supabase.co/auth/v1/.well-known/jwks.json").mock(
            return_value=httpx.Response(200, json={"keys": [jwk]})
        )

        # Expired (past 30s leeway)
        expired = _sign_rs256(priv, kid="k1", now=now, claims={"exp": int(now) - 60, "iat": int(now) - 120})
        with pytest.raises(OAuthVerificationError):
            await verifier.verify_and_consume(expired)

        # Wrong issuer
        wrong_iss = _sign_rs256(priv, kid="k1", now=now, claims={"iss": "https://evil.supabase.co/auth/v1"})
        with pytest.raises(OAuthVerificationError):
            await verifier.verify_and_consume(wrong_iss)

        # Wrong audience
        wrong_aud = _sign_rs256(priv, kid="k1", now=now, claims={"aud": "service_role"})
        with pytest.raises(OAuthVerificationError):
            await verifier.verify_and_consume(wrong_aud)

        # Wrong signature
        wrong_sig = _sign_rs256(other_priv, kid="k1", now=now)
        with pytest.raises(OAuthVerificationError):
            await verifier.verify_and_consume(wrong_sig)

        # alg=none
        alg_none = jwt.encode(
            {"iss": "https://proj123.supabase.co/auth/v1", "aud": "authenticated", "sub": "x", "exp": int(now) + 100},
            None,
            algorithm="none",
        )
        with pytest.raises(OAuthVerificationError):
            await verifier.verify_and_consume(alg_none)

        # HS256 rejected when SUPABASE_JWT_SECRET not configured
        hs_tok = jwt.encode(
            {
                "iss": "https://proj123.supabase.co/auth/v1",
                "aud": "authenticated",
                "sub": "x",
                "email": "a@b.com",
                "iat": int(now),
                "exp": int(now) + 100,
                "app_metadata": {"provider": "google"},
            },
            "secret-1234567890",
            algorithm="HS256",
        )
        with pytest.raises(OAuthVerificationError):
            await verifier.verify_and_consume(hs_tok)

        # Token older than OAUTH_MAX_TOKEN_AGE_SECONDS
        too_old = _sign_rs256(priv, kid="k1", now=now, claims={"iat": int(now) - 700, "exp": int(now) + 300})
        with pytest.raises(OAuthVerificationError):
            await verifier.verify_and_consume(too_old)

        # Provider not enabled
        disabled_prov = _sign_rs256(priv, kid="k1", now=now, claims={"app_metadata": {"provider": "github"}})
        with pytest.raises(OAuthVerificationError) as exc_p:
            await verifier.verify_and_consume(disabled_prov)
        assert exc_p.value.code == "provider_disabled"

        # Missing email
        no_email = _sign_rs256(priv, kid="k1", now=now, claims={"email": ""})
        with pytest.raises(OAuthVerificationError) as exc_e:
            await verifier.verify_and_consume(no_email)
        assert exc_e.value.code == "email_missing"

        # Missing sub
        no_sub = _sign_rs256(priv, kid="k1", now=now, claims={"sub": ""})
        with pytest.raises(OAuthVerificationError):
            await verifier.verify_and_consume(no_sub)


@pytest.mark.asyncio
async def test_unknown_kid_refetch_rate_limited_to_once_per_minute():
    priv1, jwk1 = _make_rsa_keypair("k1")
    priv2, jwk2 = _make_rsa_keypair("k2")
    clock_now = [1_700_000_000.0]
    cfg = _make_settings()
    verifier = SupabaseOAuthVerifier(
        settings_provider=lambda: cfg,
        replay_protector=TokenReplayProtector(prefix="test_replay_3"),
        clock=lambda: clock_now[0],
    )

    with respx.mock(assert_all_mocked=True) as mock:
        route = mock.get("https://proj123.supabase.co/auth/v1/.well-known/jwks.json").mock(
            return_value=httpx.Response(200, json={"keys": [jwk1]})
        )

        # Warm cache with k1
        await verifier.verify_and_consume(_sign_rs256(priv1, kid="k1", now=clock_now[0]))
        assert route.call_count == 1

        # Unknown kid within 60s of last fetch -> does NOT refetch
        with pytest.raises(OAuthVerificationError):
            await verifier.verify_and_consume(_sign_rs256(priv2, kid="k2", now=clock_now[0]))
        assert route.call_count == 1

        # Advance 61s and update JWKS response to include k2 -> refetches once and succeeds
        clock_now[0] += 61.0
        route.mock(return_value=httpx.Response(200, json={"keys": [jwk1, jwk2]}))
        ident = await verifier.verify_and_consume(_sign_rs256(priv2, kid="k2", now=clock_now[0]))
        assert ident.subject == "supa-user-123"
        assert route.call_count == 2


def test_oauth_settings_startup_validation():
    # Valid disabled
    _make_settings(SUPABASE_URL="", OAUTH_PROVIDERS="").validate_oauth_config()
    # Missing SUPABASE_URL when providers set
    with pytest.raises(ValueError):
        _make_settings(SUPABASE_URL="", OAUTH_PROVIDERS="google").validate_oauth_config()
    # Non-https SUPABASE_URL
    with pytest.raises(ValueError):
        _make_settings(SUPABASE_URL="http://proj.supabase.co", OAUTH_PROVIDERS="google").validate_oauth_config()
    # Unknown provider
    with pytest.raises(ValueError):
        _make_settings(OAUTH_PROVIDERS="google,apple").validate_oauth_config()


@pytest.mark.asyncio
async def test_hs256_accepted_when_legacy_secret_configured():
    now = 1_700_000_000.0
    secret = "super-secret-legacy-supabase-hmac-key-32bytes"
    cfg = _make_settings(SUPABASE_JWT_SECRET=secret)
    verifier = SupabaseOAuthVerifier(
        settings_provider=lambda: cfg,
        replay_protector=TokenReplayProtector(prefix="test_replay_hs256"),
        clock=lambda: now,
    )
    tok = jwt.encode(
        {
            "iss": "https://proj123.supabase.co/auth/v1",
            "aud": "authenticated",
            "sub": "sub-hs-1",
            "email": "hs@example.com",
            "iat": int(now),
            "exp": int(now) + 300,
            "app_metadata": {"provider": "spotify"},
            "user_metadata": {"full_name": "HS User", "email_verified": True},
        },
        secret,
        algorithm="HS256",
    )
    ident = await verifier.verify_and_consume(tok)
    assert ident.provider == "spotify"
    assert ident.subject == "sub-hs-1"
    assert ident.email == "hs@example.com"
    assert ident.email_verified is True
    assert ident.display_name == "HS User"

