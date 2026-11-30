import datetime
import json
import uuid
from typing import List, Literal, Optional
from fastapi import APIRouter, Depends, Response, status
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from app.db.models import User, UserMusicPreferences, UserRecommendationHistory
from app.db.session import get_db_session
from app.ratelimit import rate_limiter
from app.services.discovery_service import default_discovery_service
from app.services.recommendation_engine import RecommendationEngine, _loads_str_list

router = APIRouter(prefix="/me", tags=["preferences"])
default_recommendation_engine = RecommendationEngine(default_discovery_service)


class MusicPreferencesOut(BaseModel):
    preferred_genres: List[str] = []
    favourite_artists: List[str] = []
    preferred_languages: List[str] = []
    preferred_moods: List[str] = []
    onboarding_completed: bool = False
    updated_at: Optional[datetime.datetime] = None


class MusicPreferencesIn(BaseModel):
    preferred_genres: List[str] = Field(default_factory=list, max_length=50)
    favourite_artists: List[str] = Field(default_factory=list, max_length=100)
    preferred_languages: List[str] = Field(default_factory=list, max_length=20)
    preferred_moods: List[str] = Field(default_factory=list, max_length=30)
    onboarding_completed: bool = True


class RecommendationInteractionIn(BaseModel):
    song_video_id: str = Field(..., min_length=1, max_length=32)
    recommendation_source: str = Field(..., min_length=1, max_length=64)
    interaction_type: Literal["played", "liked", "skipped", "added_to_playlist"]


def _clean_list(values: List[str]) -> List[str]:
    seen = set()
    cleaned: List[str] = []
    for raw in values:
        item = raw.strip()
        if not item:
            continue
        key = item.lower()
        if key in seen:
            continue
        seen.add(key)
        cleaned.append(item[:80])
    return cleaned


@router.get("/preferences", response_model=MusicPreferencesOut)
async def get_my_preferences(
    user: User = Depends(rate_limiter),
    db: AsyncSession = Depends(get_db_session),
):
    res = await db.execute(
        select(UserMusicPreferences).where(
            UserMusicPreferences.user_id == user.id
        )
    )
    pref = res.scalar_one_or_none()
    if pref is None:
        return MusicPreferencesOut()

    return MusicPreferencesOut(
        preferred_genres=_loads_str_list(pref.preferred_genres),
        favourite_artists=_loads_str_list(pref.favourite_artists),
        preferred_languages=_loads_str_list(pref.preferred_languages),
        preferred_moods=_loads_str_list(pref.preferred_moods),
        onboarding_completed=bool(pref.onboarding_completed),
        updated_at=pref.updated_at,
    )


@router.put("/preferences", response_model=MusicPreferencesOut)
async def update_my_preferences(
    req: MusicPreferencesIn,
    user: User = Depends(rate_limiter),
    db: AsyncSession = Depends(get_db_session),
):
    genres = _clean_list(req.preferred_genres)
    artists = _clean_list(req.favourite_artists)
    languages = _clean_list(req.preferred_languages)
    moods = _clean_list(req.preferred_moods)
    now = datetime.datetime.now(datetime.timezone.utc)

    res = await db.execute(
        select(UserMusicPreferences).where(
            UserMusicPreferences.user_id == user.id
        )
    )
    pref = res.scalar_one_or_none()
    if pref is None:
        pref = UserMusicPreferences(
            id=str(uuid.uuid4()),
            user_id=user.id,
            preferred_genres=json.dumps(genres),
            favourite_artists=json.dumps(artists),
            preferred_languages=json.dumps(languages),
            preferred_moods=json.dumps(moods),
            onboarding_completed=req.onboarding_completed,
            created_at=now,
            updated_at=now,
        )
        db.add(pref)
    else:
        pref.preferred_genres = json.dumps(genres)
        pref.favourite_artists = json.dumps(artists)
        pref.preferred_languages = json.dumps(languages)
        pref.preferred_moods = json.dumps(moods)
        pref.onboarding_completed = req.onboarding_completed
        pref.updated_at = now

    await db.commit()
    await default_recommendation_engine.invalidate_user_feed_cache(user.id)

    return MusicPreferencesOut(
        preferred_genres=genres,
        favourite_artists=artists,
        preferred_languages=languages,
        preferred_moods=moods,
        onboarding_completed=bool(pref.onboarding_completed),
        updated_at=pref.updated_at,
    )


@router.post("/preferences/reset-onboarding", response_model=MusicPreferencesOut)
async def reset_onboarding(
    user: User = Depends(rate_limiter),
    db: AsyncSession = Depends(get_db_session),
):
    now = datetime.datetime.now(datetime.timezone.utc)
    res = await db.execute(
        select(UserMusicPreferences).where(
            UserMusicPreferences.user_id == user.id
        )
    )
    pref = res.scalar_one_or_none()
    if pref is None:
        return MusicPreferencesOut(onboarding_completed=False)

    pref.onboarding_completed = False
    pref.updated_at = now
    await db.commit()
    return MusicPreferencesOut(
        preferred_genres=_loads_str_list(pref.preferred_genres),
        favourite_artists=_loads_str_list(pref.favourite_artists),
        preferred_languages=_loads_str_list(pref.preferred_languages),
        preferred_moods=_loads_str_list(pref.preferred_moods),
        onboarding_completed=False,
        updated_at=pref.updated_at,
    )


@router.post("/recommendations/refresh", status_code=status.HTTP_204_NO_CONTENT)
async def refresh_recommendations(
    user: User = Depends(rate_limiter),
):
    await default_recommendation_engine.invalidate_user_feed_cache(user.id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post(
    "/recommendations/interaction",
    status_code=status.HTTP_204_NO_CONTENT,
)
async def log_recommendation_interaction(
    req: RecommendationInteractionIn,
    user: User = Depends(rate_limiter),
    db: AsyncSession = Depends(get_db_session),
):
    now = datetime.datetime.now(datetime.timezone.utc)
    db.add(
        UserRecommendationHistory(
            id=str(uuid.uuid4()),
            user_id=user.id,
            song_video_id=req.song_video_id.strip(),
            recommendation_source=req.recommendation_source.strip(),
            interaction_type=req.interaction_type,
            created_at=now,
        )
    )
    await db.commit()
    if req.interaction_type in {"liked", "skipped"}:
        await default_recommendation_engine.invalidate_user_feed_cache(user.id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
