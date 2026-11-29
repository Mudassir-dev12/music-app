import logging
import os
import shutil
import tempfile
import uuid
import pytest
from alembic import command
from alembic.config import Config
from httpx import AsyncClient
from sqlalchemy import create_engine, text
from app.config import settings
from app.main import app
from app.oauth import OAuthVerificationError, OAuthVerifier, VerifiedOAuthIdentity, get_oauth_verifier


class _FakeVerifier(OAuthVerifier):
    def __init__(self, result: VerifiedOAuthIdentity | Exception):
        self._result = result

    async def verify_and_consume(self, token: str) -> VerifiedOAuthIdentity:
        if isinstance(self._result, Exception):
            raise self._result
        return self._result


def _set_fake_verifier(result: VerifiedOAuthIdentity | Exception) -> None:
    app.dependency_overrides[get_oauth_verifier] = lambda: _FakeVerifier(result)


@pytest.fixture(autouse=True)
def _cleanup_overrides():
    yield
    app.dependency_overrides.pop(get_oauth_verifier, None)


@pytest.mark.asyncio
async def test_auth_config_endpoint(client: AsyncClient, monkeypatch):
    monkeypatch.setattr(settings, "ALLOW_REGISTRATION", True)
    monkeypatch.setattr(settings, "REGISTRATION_INVITE_CODE", "INVITE-42")
    monkeypatch.setattr(settings, "OAUTH_PROVIDERS", "google,spotify")

    resp = await client.get("/auth/config")
    assert resp.status_code == 200
    body = resp.json()
    assert body["registration_enabled"] is True
    assert body["invite_required"] is True
    assert body["oauth_providers"] == ["google", "spotify"]
    assert body["password_min_length"] == 10


@pytest.mark.asyncio
async def test_oauth_exchange_creates_and_reuses_user_and_blocks_password_login(
    client: AsyncClient, monkeypatch
):
    email = f"oauth_{uuid.uuid4().hex[:8]}@example.com"
    sub = f"supa-{uuid.uuid4().hex[:8]}"
    _set_fake_verifier(
        VerifiedOAuthIdentity(
            provider="google",
            subject=sub,
            email=email,
            email_verified=True,
            display_name="Google Listener",
            token_sha256="hash1",
            expires_at=9_999_999_999,
        )
    )

    resp = await client.post("/auth/oauth/exchange", json={"access_token": "tok-1"})
    assert resp.status_code == 200
    data = resp.json()
    assert data["user"]["email"] == email
    assert data["user"]["display_name"] == "Google Listener"
    assert "access_token" in data and "refresh_token" in data

    # Password login against provider-only user must fail with generic 401
    pwd_login = await client.post(
        "/auth/login", json={"email": email, "password": "SomePassword123!"}
    )
    assert pwd_login.status_code == 401
    assert pwd_login.json()["detail"] == "Invalid email or password."

    # Subsequent OAuth login succeeds even when registration is closed
    monkeypatch.setattr(settings, "ALLOW_REGISTRATION", False)
    _set_fake_verifier(
        VerifiedOAuthIdentity(
            provider="google",
            subject=sub,
            email=email,
            email_verified=True,
            display_name="Google Listener",
            token_sha256="hash2",
            expires_at=9_999_999_999,
        )
    )
    resp2 = await client.post("/auth/oauth/exchange", json={"access_token": "tok-2"})
    assert resp2.status_code == 200
    assert resp2.json()["user"]["id"] == data["user"]["id"]


@pytest.mark.asyncio
async def test_oauth_exchange_gates_and_email_collision(client: AsyncClient, monkeypatch):
    # 1. Closed registration for new user
    monkeypatch.setattr(settings, "ALLOW_REGISTRATION", False)
    _set_fake_verifier(
        VerifiedOAuthIdentity(
            provider="spotify",
            subject=f"sp-{uuid.uuid4().hex[:8]}",
            email=f"closed_{uuid.uuid4().hex[:8]}@example.com",
            email_verified=True,
            display_name=None,
            token_sha256="h",
            expires_at=9_999_999_999,
        )
    )
    r_closed = await client.post("/auth/oauth/exchange", json={"access_token": "t"})
    assert r_closed.status_code == 403

    # 2. Invite code enforcement
    monkeypatch.setattr(settings, "ALLOW_REGISTRATION", True)
    monkeypatch.setattr(settings, "REGISTRATION_INVITE_CODE", "SECRET-INV")
    r_no_inv = await client.post("/auth/oauth/exchange", json={"access_token": "t"})
    assert r_no_inv.status_code == 403

    r_ok_inv = await client.post(
        "/auth/oauth/exchange", json={"access_token": "t", "invite_code": "SECRET-INV"}
    )
    assert r_ok_inv.status_code == 200

    # 3. Email collision (local user exists -> 409 email_in_use, no auto-merge)
    monkeypatch.setattr(settings, "REGISTRATION_INVITE_CODE", "")
    local_email = f"local_{uuid.uuid4().hex[:8]}@example.com"
    reg = await client.post(
        "/auth/register",
        json={"email": local_email, "password": "ValidPassword123!"},
    )
    assert reg.status_code == 201

    _set_fake_verifier(
        VerifiedOAuthIdentity(
            provider="google",
            subject=f"g-{uuid.uuid4().hex[:8]}",
            email=local_email,
            email_verified=True,
            display_name="Collision",
            token_sha256="h2",
            expires_at=9_999_999_999,
        )
    )
    r_col = await client.post("/auth/oauth/exchange", json={"access_token": "t2"})
    assert r_col.status_code == 409
    assert r_col.headers.get("X-Error-Code") == "email_in_use"

    # 4. Missing email -> 422
    _set_fake_verifier(
        OAuthVerificationError(
            "Email address is missing from provider token.",
            code="email_missing",
            status_code=422,
        )
    )
    r_miss = await client.post("/auth/oauth/exchange", json={"access_token": "t3"})
    assert r_miss.status_code == 422


@pytest.mark.asyncio
async def test_identities_link_unlink_and_last_method_guard(client: AsyncClient):
    # Create provider-only user
    email = f"prov_{uuid.uuid4().hex[:8]}@example.com"
    sub_g = f"g-{uuid.uuid4().hex[:8]}"
    _set_fake_verifier(
        VerifiedOAuthIdentity(
            provider="google",
            subject=sub_g,
            email=email,
            email_verified=True,
            display_name="Prov User",
            token_sha256="h1",
            expires_at=9_999_999_999,
        )
    )
    ex = await client.post("/auth/oauth/exchange", json={"access_token": "t1"})
    assert ex.status_code == 200
    headers = {"Authorization": f"Bearer {ex.json()['access_token']}"}

    # GET /me/identities
    id_resp = await client.get("/me/identities", headers=headers)
    assert id_resp.status_code == 200
    assert id_resp.json()["has_password"] is False
    assert [i["provider"] for i in id_resp.json()["identities"]] == ["google"]

    # Cannot unlink only sign-in method
    unlink_last = await client.delete("/me/identities/google", headers=headers)
    assert unlink_last.status_code == 409
    assert unlink_last.headers.get("X-Error-Code") == "last_sign_in_method"

    # Link Spotify
    sub_s = f"s-{uuid.uuid4().hex[:8]}"
    _set_fake_verifier(
        VerifiedOAuthIdentity(
            provider="spotify",
            subject=sub_s,
            email=email,
            email_verified=True,
            display_name="Prov User",
            token_sha256="h2",
            expires_at=9_999_999_999,
        )
    )
    link_resp = await client.post(
        "/me/identities/link", json={"access_token": "t2"}, headers=headers
    )
    assert link_resp.status_code == 200
    assert sorted(i["provider"] for i in link_resp.json()["identities"]) == [
        "google",
        "spotify",
    ]

    # Another user trying to link the same Spotify identity gets 409 identity_in_use
    other_reg = await client.post(
        "/auth/register",
        json={
            "email": f"other_{uuid.uuid4().hex[:8]}@example.com",
            "password": "ValidPassword123!",
        },
    )
    other_headers = {"Authorization": f"Bearer {other_reg.json()['access_token']}"}
    link_conflict = await client.post(
        "/me/identities/link", json={"access_token": "t2"}, headers=other_headers
    )
    assert link_conflict.status_code == 409
    assert link_conflict.headers.get("X-Error-Code") == "identity_in_use"

    # Now original user can unlink google, leaving spotify
    unlink_g = await client.delete("/me/identities/google", headers=headers)
    assert unlink_g.status_code == 200
    assert [i["provider"] for i in unlink_g.json()["identities"]] == ["spotify"]


@pytest.mark.asyncio
async def test_profile_update_password_change_and_logout_all(
    client: AsyncClient, caplog
):
    caplog.set_level(logging.INFO)
    email = f"acct_{uuid.uuid4().hex[:8]}@example.com"
    old_pwd = "OldPassword123!"
    new_pwd = "NewPassword456!"

    reg = await client.post(
        "/auth/register",
        json={"email": email, "password": old_pwd, "display_name": "Initial"},
    )
    assert reg.status_code == 201
    access1 = reg.json()["access_token"]
    refresh1 = reg.json()["refresh_token"]
    headers = {"Authorization": f"Bearer {access1}"}

    # Second session
    login2 = await client.post("/auth/login", json={"email": email, "password": old_pwd})
    refresh2 = login2.json()["refresh_token"]

    # PATCH /me validation & update
    bad_name = await client.patch(
        "/me", json={"display_name": "bad\x00name"}, headers=headers
    )
    assert bad_name.status_code == 422

    ok_name = await client.patch(
        "/me", json={"display_name": "  Updated Name  "}, headers=headers
    )
    assert ok_name.status_code == 200
    assert ok_name.json()["display_name"] == "Updated Name"

    # Change password with wrong current password -> 401
    bad_cp = await client.post(
        "/me/password",
        json={"current_password": "WrongPassword123!", "new_password": new_pwd},
        headers=headers,
    )
    assert bad_cp.status_code == 401

    # Change password keeping refresh1 alive, revoking refresh2
    ok_cp = await client.post(
        "/me/password",
        json={
            "current_password": old_pwd,
            "new_password": new_pwd,
            "current_refresh_token": refresh1,
        },
        headers=headers,
    )
    assert ok_cp.status_code == 204

    # refresh2 was revoked
    r_revoked = await client.post("/auth/refresh", json={"refresh_token": refresh2})
    assert r_revoked.status_code == 401

    # refresh1 still works
    r_kept = await client.post("/auth/refresh", json={"refresh_token": refresh1})
    assert r_kept.status_code == 200
    refresh1_new = r_kept.json()["refresh_token"]

    # Logout all revokes refresh1_new too
    lo_all = await client.post("/auth/logout-all", headers=headers)
    assert lo_all.status_code == 204
    r_after = await client.post("/auth/refresh", json={"refresh_token": refresh1_new})
    assert r_after.status_code == 401

    # Verify no secrets leaked in logs
    log_text = "\n".join(rec.getMessage() for rec in caplog.records)
    for secret in [old_pwd, new_pwd, access1, refresh1, refresh2, refresh1_new]:
        assert secret not in log_text


def test_migration_0004_on_populated_database(monkeypatch):
    temp_dir = tempfile.mkdtemp()
    try:
        db_file = os.path.join(temp_dir, "mig.db")
        sync_url = f"sqlite:///{db_file}"
        async_url = f"sqlite+aiosqlite:///{db_file}"
        monkeypatch.setattr(settings, "DATABASE_URL", async_url)

        alembic_cfg = Config(
            os.path.abspath(os.path.join(os.path.dirname(__file__), "../alembic.ini"))
        )
        alembic_cfg.set_main_option("sqlalchemy.url", async_url)

        # Upgrade to 0003_download_usage first
        command.upgrade(alembic_cfg, "0003_download_usage")

        engine = create_engine(sync_url)
        with engine.begin() as conn:
            conn.execute(
                text(
                    "INSERT INTO users (id, email, password_hash, display_name, is_active, created_at) "
                    "VALUES ('u1', 'legacy@example.com', 'argon2hash', 'Legacy User', 1, '2026-01-01 00:00:00')"
                )
            )
        engine.dispose()

        # Upgrade to 0004_identities
        command.upgrade(alembic_cfg, "head")

        engine = create_engine(sync_url)
        with engine.begin() as conn:
            row = conn.execute(
                text("SELECT id, email, password_hash, display_name, email_verified FROM users WHERE id='u1'")
            ).fetchone()
            assert row is not None
            assert row[1] == "legacy@example.com"
            assert row[2] == "argon2hash"
            assert row[3] == "Legacy User"
            assert row[4] in (0, False)

            # Verify auth_identities table exists and accepts rows
            conn.execute(
                text(
                    "INSERT INTO auth_identities (id, user_id, provider, provider_subject, created_at) "
                    "VALUES ('id1', 'u1', 'google', 'sub1', '2026-01-01 00:00:00')"
                )
            )
        engine.dispose()

        # Downgrade back to 0003_download_usage
        command.downgrade(alembic_cfg, "0003_download_usage")
    finally:
        shutil.rmtree(temp_dir, ignore_errors=True)
