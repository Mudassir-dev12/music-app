import logging
import os
import shutil
import tempfile
import uuid
import pytest
from alembic import command
from alembic.config import Config
from httpx import AsyncClient
from sqlalchemy import create_engine, inspect, text
from app.config import settings


@pytest.mark.asyncio
async def test_auth_config_endpoint(client: AsyncClient, monkeypatch):
    monkeypatch.setattr(settings, "ALLOW_REGISTRATION", True)
    monkeypatch.setattr(settings, "REGISTRATION_INVITE_CODE", "INVITE-42")

    resp = await client.get("/auth/config")
    assert resp.status_code == 200
    body = resp.json()
    assert body["registration_enabled"] is True
    assert body["invite_required"] is True
    assert body["password_min_length"] == 10
    assert "oauth_providers" not in body
    assert "providers" not in body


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


def test_migration_0005_remove_identities_on_populated_database(monkeypatch):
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

        # Populate DB at 0004_identities
        command.upgrade(alembic_cfg, "0004_identities")
        engine = create_engine(sync_url)
        with engine.begin() as conn:
            conn.execute(
                text(
                    "INSERT INTO users (id, email, password_hash, display_name, email_verified, is_active, created_at) "
                    "VALUES ('u1', 'owner@example.com', 'argon2hash', 'Owner', 0, 1, '2026-01-01 00:00:00')"
                )
            )
            conn.execute(
                text(
                    "INSERT INTO auth_identities (id, user_id, provider, provider_subject, created_at) "
                    "VALUES ('id1', 'u1', 'google', 'sub1', '2026-01-01 00:00:00')"
                )
            )
        engine.dispose()

        # Upgrade to 0005_remove_identities (head)
        command.upgrade(alembic_cfg, "head")
        engine = create_engine(sync_url)
        with engine.begin() as conn:
            assert "auth_identities" not in inspect(conn).get_table_names()
            row = conn.execute(
                text("SELECT id, email, display_name, email_verified FROM users WHERE id='u1'")
            ).fetchone()
            assert row is not None
            assert row[1] == "owner@example.com"
            assert row[2] == "Owner"
        engine.dispose()

        # Downgrade back to 0004_identities
        command.downgrade(alembic_cfg, "0004_identities")
        engine = create_engine(sync_url)
        with engine.begin() as conn:
            assert "auth_identities" in inspect(conn).get_table_names()
        engine.dispose()
    finally:
        shutil.rmtree(temp_dir, ignore_errors=True)
