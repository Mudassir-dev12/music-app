import hashlib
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
from app.routes.preferences import default_recommendation_engine
from app.sources.models import (
    Artist,
    ChartsResponse,
    MediaItem,
    SearchFilterResponse,
    SearchResponse,
    Shelf,
    Track,
)


class _StubDiscovery:
    async def search_songs(self, db, query: str, limit: int = 10):
        slug = hashlib.sha1(query.encode("utf-8")).hexdigest()[:7]
        tracks = [
            Track(
                video_id=f"{slug}_{i:02d}",
                title=f"{query} Track {i}",
                artists=[Artist(id=f"ar_{i}", name=query.split()[0])],
                artist=query.split()[0],
                duration_seconds=210,
                thumbnail=None,
            )
            for i in range(1, 5)
        ]
        return SearchResponse(query=query, filter="songs", results=tracks), "MISS"

    async def search_filter(self, db, query: str, filter_type: str, limit: int = 10):
        return (
            SearchFilterResponse(
                query=query,
                filter=filter_type,
                results=[
                    MediaItem(
                        type="artist",
                        id=f"uc_{query.lower().replace(' ', '_')[:12]}",
                        title=query,
                        thumbnail="https://example.invalid/artist.jpg",
                    )
                ],
            ),
            "MISS",
        )

    async def get_charts(self, db, region: str = "PK"):
        return (
            ChartsResponse(
                region=region,
                shelves=[
                    Shelf(
                        key="charts_songs",
                        title="Top Songs",
                        items=[
                            MediaItem(
                                type="song",
                                id="pkchart0001",
                                title="PK Chart Song 1",
                                subtitle="Atif Aslam",
                            )
                        ],
                    )
                ],
            ),
            "MISS",
        )


async def _register_user(client: AsyncClient) -> dict:
    email = f"p9_{uuid.uuid4().hex[:8]}@example.com"
    resp = await client.post(
        "/auth/register",
        json={"email": email, "password": "ValidPassword123!", "display_name": "P9"},
    )
    assert resp.status_code == 201
    return resp.json()


@pytest.mark.asyncio
async def test_preferences_crud_and_user_isolation(client: AsyncClient):
    u1 = await _register_user(client)
    u2 = await _register_user(client)
    h1 = {"Authorization": f"Bearer {u1['access_token']}"}
    h2 = {"Authorization": f"Bearer {u2['access_token']}"}

    # Initial defaults
    g1 = await client.get("/me/preferences", headers=h1)
    assert g1.status_code == 200
    assert g1.json()["onboarding_completed"] is False

    # Save User 1 preferences
    p1 = await client.put(
        "/me/preferences",
        json={
            "preferred_genres": ["Pakistani Pop", "Coke Studio", "Sufi"],
            "favourite_artists": ["Atif Aslam", "Arijit Singh", "The Weeknd"],
            "preferred_languages": ["Urdu", "English"],
            "preferred_moods": ["Chill & Relaxing", "Romantic"],
            "onboarding_completed": True,
        },
        headers=h1,
    )
    assert p1.status_code == 200
    assert p1.json()["onboarding_completed"] is True
    assert p1.json()["favourite_artists"] == ["Atif Aslam", "Arijit Singh", "The Weeknd"]

    # User 2 remains isolated
    g2 = await client.get("/me/preferences", headers=h2)
    assert g2.status_code == 200
    assert g2.json()["onboarding_completed"] is False
    assert g2.json()["favourite_artists"] == []

    # Reset onboarding keeps saved tastes
    rst = await client.post("/me/preferences/reset-onboarding", headers=h1)
    assert rst.status_code == 200
    assert rst.json()["onboarding_completed"] is False
    assert "Atif Aslam" in rst.json()["favourite_artists"]


@pytest.mark.asyncio
async def test_onboarding_catalog_and_artists_search(client: AsyncClient):
    u = await _register_user(client)
    h = {"Authorization": f"Bearer {u['access_token']}"}

    cat = await client.get("/discover/onboarding/catalog", headers=h)
    assert cat.status_code == 200
    data = cat.json()
    assert "Pakistani / South Asian" in data["genres"]
    assert "International" in data["genres"]
    assert "Pakistani Artists" in data["artist_categories"]
    assert len(data["moods"]) == 11
    assert len(data["languages"]) == 9

    artists = await client.get(
        "/discover/onboarding/artists?category=Pakistani%20Artists&q=Atif",
        headers=h,
    )
    assert artists.status_code == 200
    names = [a["name"] for a in artists.json()["artists"]]
    assert "Atif Aslam" in names


@pytest.mark.asyncio
async def test_personalized_feed_differs_per_user_and_respects_skips(
    client: AsyncClient, monkeypatch
):
    monkeypatch.setattr(default_recommendation_engine, "_discovery", _StubDiscovery())

    u1 = await _register_user(client)
    u2 = await _register_user(client)
    h1 = {"Authorization": f"Bearer {u1['access_token']}"}
    h2 = {"Authorization": f"Bearer {u2['access_token']}"}

    await client.put(
        "/me/preferences",
        json={
            "preferred_genres": ["Pakistani Pop", "Bollywood", "Pop"],
            "favourite_artists": ["Atif Aslam", "Arijit Singh", "The Weeknd"],
            "preferred_languages": ["Urdu", "Hindi", "English"],
            "preferred_moods": ["Romantic"],
            "onboarding_completed": True,
        },
        headers=h1,
    )
    await client.put(
        "/me/preferences",
        json={
            "preferred_genres": ["Pakistani Hip-Hop", "Rap", "Punjabi Music"],
            "favourite_artists": ["Talha Anjum", "Hasan Raheem", "Young Stunners"],
            "preferred_languages": ["Urdu", "Punjabi"],
            "preferred_moods": ["Energetic"],
            "onboarding_completed": True,
        },
        headers=h2,
    )

    f1 = await client.get("/discover/personalized?batch=0", headers=h1)
    assert f1.status_code == 200
    assert f1.headers.get("X-Cache") == "MISS"

    f2 = await client.get("/discover/personalized?batch=0", headers=h2)
    assert f2.status_code == 200

    titles1 = [s["title"] for s in f1.json()["shelves"]]
    titles2 = [s["title"] for s in f2.json()["shelves"]]
    assert "Because You Like Atif Aslam" in titles1
    assert "Because You Like Talha Anjum" in titles2

    fav_shelf = next(
        s for s in f1.json()["shelves"] if s["key"] == "your_favourite_artists"
    )
    assert fav_shelf["items"][0]["thumbnail"] == "https://example.invalid/artist.jpg"
    assert not fav_shelf["items"][0]["id"].startswith("search:")

    # Second call hits cache
    f1_cached = await client.get("/discover/personalized?batch=0", headers=h1)
    assert f1_cached.headers.get("X-Cache") == "HIT"

    # Batch 1 extended shelves
    f1_b1 = await client.get("/discover/personalized?batch=1", headers=h1)
    assert f1_b1.status_code == 200
    b1_keys = {s["key"] for s in f1_b1.json()["shelves"]}
    assert "recommended_for_you" in b1_keys
    assert "discover_weekly" in b1_keys

    # Log a skip interaction -> invalidates cache
    first_song_id = f1.json()["shelves"][0]["items"][0]["id"]
    inter = await client.post(
        "/me/recommendations/interaction",
        json={
            "song_video_id": first_song_id,
            "recommendation_source": "made_for_you",
            "interaction_type": "skipped",
        },
        headers=h1,
    )
    assert inter.status_code == 204

    f1_after_skip = await client.get("/discover/personalized?batch=0", headers=h1)
    assert f1_after_skip.headers.get("X-Cache") == "MISS"
    all_ids_after = [
        item["id"]
        for s in f1_after_skip.json()["shelves"]
        for item in s["items"]
        if item["type"] == "song"
    ]
    assert first_song_id not in all_ids_after

    # Trending PK endpoint
    pk = await client.get("/discover/trending-pk", headers=h1)
    assert pk.status_code == 200
    pk_titles = [s["title"] for s in pk.json()["shelves"]]
    assert "Trending in Pakistan" in pk_titles


def test_migration_0006_music_preferences(monkeypatch):
    temp_dir = tempfile.mkdtemp()
    try:
        db_file = os.path.join(temp_dir, "mig9.db")
        sync_url = f"sqlite:///{db_file}"
        async_url = f"sqlite+aiosqlite:///{db_file}"
        monkeypatch.setattr(settings, "DATABASE_URL", async_url)

        alembic_cfg = Config(
            os.path.abspath(os.path.join(os.path.dirname(__file__), "../alembic.ini"))
        )
        alembic_cfg.set_main_option("sqlalchemy.url", async_url)

        command.upgrade(alembic_cfg, "0005_remove_identities")
        engine = create_engine(sync_url)
        with engine.begin() as conn:
            conn.execute(
                text(
                    "INSERT INTO users (id, email, password_hash, display_name, email_verified, is_active, created_at) "
                    "VALUES ('u1', 'p9@example.com', 'hash', 'P9', 0, 1, '2026-01-01 00:00:00')"
                )
            )
        engine.dispose()

        command.upgrade(alembic_cfg, "head")
        engine = create_engine(sync_url)
        with engine.begin() as conn:
            tables = set(inspect(conn).get_table_names())
            assert "user_music_preferences" in tables
            assert "user_recommendation_history" in tables
        engine.dispose()

        command.downgrade(alembic_cfg, "0005_remove_identities")
        engine = create_engine(sync_url)
        with engine.begin() as conn:
            tables = set(inspect(conn).get_table_names())
            assert "user_music_preferences" not in tables
            assert "user_recommendation_history" not in tables
        engine.dispose()
    finally:
        shutil.rmtree(temp_dir, ignore_errors=True)
