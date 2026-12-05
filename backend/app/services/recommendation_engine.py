import asyncio
import datetime
import json
import logging
from collections import Counter
from typing import Any, Dict, List, Optional, Set, Tuple
from sqlalchemy import desc, select
from sqlalchemy.ext.asyncio import AsyncSession
from app.cache.factory import get_cache
from app.config import settings
from app.db.models import (
    LikedTrack,
    PlayHistory,
    Playlist,
    PlaylistTrack,
    Track as TrackRow,
    UserMusicPreferences,
    UserRecommendationHistory,
)
from app.services.artist_catalog import ARTIST_GROUPS
from app.sources.models import Artist, HomeResponse, MediaItem, Shelf, Track

logger = logging.getLogger("music_app.recommendation_engine")

_PK_ARTISTS_LOWER = {a.lower() for a in ARTIST_GROUPS["Pakistani Artists"]}
_IN_ARTISTS_LOWER = {a.lower() for a in ARTIST_GROUPS["Indian / Bollywood Artists"]}


def _loads_str_list(raw: Optional[str]) -> List[str]:
    if not raw:
        return []
    try:
        parsed = json.loads(raw)
        if isinstance(parsed, list):
            return [str(x).strip() for x in parsed if str(x).strip()]
    except Exception:
        pass
    return []


def _track_row_to_model(row: TrackRow) -> Track:
    artists: List[Artist] = []
    if getattr(row, "artists_json", None):
        try:
            parsed = json.loads(row.artists_json)
            if isinstance(parsed, list):
                artists = [
                    Artist(id=a.get("id"), name=a.get("name", row.artist))
                    for a in parsed
                    if isinstance(a, dict)
                ]
        except Exception:
            artists = []
    if not artists:
        artists = [Artist(id=None, name=row.artist)]
    return Track(
        video_id=row.video_id,
        title=row.title,
        artists=artists,
        artist=row.artist,
        album=row.album,
        album_id=row.album_id,
        duration_seconds=row.duration_seconds,
        thumbnail=row.thumbnail,
        is_explicit=bool(row.is_explicit),
    )


def _track_to_media_item(track: Track) -> MediaItem:
    return MediaItem(
        type="song",
        id=track.video_id,
        title=track.title,
        subtitle=track.artist,
        thumbnail=track.thumbnail,
        track=track,
        is_explicit=track.is_explicit,
    )


class RecommendationEngine:
    def __init__(self, discovery_service: Any):
        self._discovery = discovery_service

    @staticmethod
    def _feed_cache_key(user_id: str, batch: int) -> str:
        return f"rec:feed:v3:{user_id}:{batch}"

    async def invalidate_user_feed_cache(self, user_id: str) -> None:
        cache = get_cache()
        for batch in (0, 1):
            await cache.delete(self._feed_cache_key(user_id, batch))

    async def _load_user_signals(
        self, db: AsyncSession, user_id: str
    ) -> Dict[str, Any]:
        pref_res = await db.execute(
            select(UserMusicPreferences).where(
                UserMusicPreferences.user_id == user_id
            )
        )
        pref = pref_res.scalar_one_or_none()

        fav_artists = _loads_str_list(pref.favourite_artists) if pref else []
        fav_genres = _loads_str_list(pref.preferred_genres) if pref else []
        pref_langs = _loads_str_list(pref.preferred_languages) if pref else []
        pref_moods = _loads_str_list(pref.preferred_moods) if pref else []

        # Recent play history (last 50)
        hist_res = await db.execute(
            select(TrackRow)
            .join(PlayHistory, PlayHistory.video_id == TrackRow.video_id)
            .where(PlayHistory.user_id == user_id)
            .order_by(desc(PlayHistory.played_at))
            .limit(50)
        )
        history_tracks = [_track_row_to_model(r) for r in hist_res.scalars().all()]

        # Liked tracks (last 50)
        liked_res = await db.execute(
            select(TrackRow)
            .join(LikedTrack, LikedTrack.video_id == TrackRow.video_id)
            .where(LikedTrack.user_id == user_id)
            .order_by(desc(LikedTrack.liked_at))
            .limit(50)
        )
        liked_tracks = [_track_row_to_model(r) for r in liked_res.scalars().all()]

        # Playlist tracks (last 40)
        pl_res = await db.execute(
            select(TrackRow)
            .join(PlaylistTrack, PlaylistTrack.video_id == TrackRow.video_id)
            .join(Playlist, Playlist.id == PlaylistTrack.playlist_id)
            .where(Playlist.user_id == user_id)
            .limit(40)
        )
        playlist_tracks = [_track_row_to_model(r) for r in pl_res.scalars().all()]

        # Skipped / recent recommendation interactions
        rec_hist_res = await db.execute(
            select(UserRecommendationHistory)
            .where(UserRecommendationHistory.user_id == user_id)
            .order_by(desc(UserRecommendationHistory.created_at))
            .limit(100)
        )
        skipped_ids: Set[str] = set()
        recent_rec_ids: Set[str] = set()
        for row in rec_hist_res.scalars().all():
            recent_rec_ids.add(row.song_video_id)
            if row.interaction_type == "skipped":
                skipped_ids.add(row.song_video_id)

        top_played_artists = [
            name
            for name, _ in Counter(
                t.artist for t in (liked_tracks + history_tracks) if t.artist
            ).most_common(5)
        ]

        return {
            "fav_artists": fav_artists,
            "fav_genres": fav_genres,
            "pref_langs": pref_langs,
            "pref_moods": pref_moods,
            "history_tracks": history_tracks,
            "liked_tracks": liked_tracks,
            "playlist_tracks": playlist_tracks,
            "skipped_ids": skipped_ids,
            "recent_rec_ids": recent_rec_ids,
            "top_played_artists": top_played_artists,
        }

    async def _search_songs_safe(
        self, db: AsyncSession, query: str, limit: int = 12
    ) -> List[Track]:
        try:
            resp, _ = await self._discovery.search_songs(db, query=query, limit=limit)
            return resp.results
        except Exception as exc:
            logger.debug("Song search failed for '%s': %s", query, exc)
            return []

    def _score_track(
        self,
        track: Track,
        signals: Dict[str, Any],
        *,
        source_kind: str,
    ) -> float:
        score = 0.0
        artist_lower = track.artist.lower()
        title_lower = track.title.lower()

        fav_artists_lower = {a.lower() for a in signals["fav_artists"]}
        played_artists_lower = {a.lower() for a in signals["top_played_artists"]}
        liked_ids = {t.video_id for t in signals["liked_tracks"]}
        history_ids = {t.video_id for t in signals["history_tracks"]}

        if any(a in artist_lower for a in fav_artists_lower):
            score += settings.REC_WEIGHT_ARTISTS
        if any(a in artist_lower for a in played_artists_lower):
            score += settings.REC_WEIGHT_HISTORY * 0.6
        if track.video_id in liked_ids:
            score += settings.REC_WEIGHT_HISTORY * 0.4
        elif track.video_id in history_ids:
            score += settings.REC_WEIGHT_HISTORY * 0.25

        if source_kind == "genre":
            score += settings.REC_WEIGHT_GENRES
        elif source_kind == "language":
            score += settings.REC_WEIGHT_LANGUAGES
        elif source_kind == "mood":
            score += settings.REC_WEIGHT_MOODS
        elif source_kind == "trending":
            score += settings.REC_WEIGHT_TRENDING

        # Boost Pakistani/South Asian match if user selected Pakistani artists or Urdu/Punjabi
        if any(a in artist_lower for a in _PK_ARTISTS_LOWER) and (
            any(a in fav_artists_lower for a in _PK_ARTISTS_LOWER)
            or any(
                l.lower() in {"urdu", "punjabi", "pashto", "sindhi"}
                for l in signals["pref_langs"]
            )
        ):
            score += 0.12

        if "remix" in title_lower or "slowed" in title_lower:
            score -= 0.03

        if track.video_id in signals["skipped_ids"]:
            score -= 0.55
        if track.video_id in signals["recent_rec_ids"]:
            score -= 0.10

        return score

    @staticmethod
    def _dedupe_items(
        tracks: List[Track],
        used_ids: Set[str],
        skipped_ids: Set[str],
        *,
        limit: int = 12,
    ) -> List[MediaItem]:
        items: List[MediaItem] = []
        for t in tracks:
            if not t.video_id or t.video_id in skipped_ids or t.video_id in used_ids:
                continue
            used_ids.add(t.video_id)
            items.append(_track_to_media_item(t))
            if len(items) >= limit:
                break
        return items

    async def get_personalized_feed(
        self, db: AsyncSession, user_id: str, *, batch: int = 0
    ) -> Tuple[HomeResponse, str]:
        cache = get_cache()
        cache_key = self._feed_cache_key(user_id, batch)
        cached = await cache.get(cache_key)
        if isinstance(cached, dict):
            return HomeResponse(**cached), "HIT"

        signals = await self._load_user_signals(db, user_id)
        fav_artists: List[str] = signals["fav_artists"]
        fav_genres: List[str] = signals["fav_genres"]
        pref_langs: List[str] = signals["pref_langs"]
        pref_moods: List[str] = signals["pref_moods"]
        skipped_ids: Set[str] = signals["skipped_ids"]

        shelves: List[Shelf] = []
        used_ids: Set[str] = set()

        if batch == 0:
            # 1. Seed queries from favourite artists, top genre, top mood
            artist_seeds = fav_artists[:3] or signals["top_played_artists"][:2] or ["Atif Aslam", "Arijit Singh"]
            genre_seed = fav_genres[0] if fav_genres else "Pakistani Pop"
            mood_seed = pref_moods[0] if pref_moods else "Chill"
            lang_seed = pref_langs[0] if pref_langs else "Urdu"

            tasks = [
                self._search_songs_safe(db, f"{artist} hits", limit=10)
                for artist in artist_seeds
            ]
            tasks.append(self._search_songs_safe(db, f"{genre_seed} songs", limit=10))
            tasks.append(self._search_songs_safe(db, f"{lang_seed} {mood_seed} songs", limit=10))
            tasks.append(self._search_songs_safe(db, f"{artist_seeds[0]} songs", limit=12))
            results = await asyncio.gather(*tasks)

            artist_tracks = [t for sub in results[: len(artist_seeds)] for t in sub]
            genre_tracks = results[len(artist_seeds)]
            mood_tracks = results[len(artist_seeds) + 1]
            because_raw_tracks = results[len(artist_seeds) + 2]

            # Made For You: weighted blend of all signals + familiar liked tracks
            scored: List[Tuple[float, Track]] = []
            for t in artist_tracks:
                scored.append((self._score_track(t, signals, source_kind="artist"), t))
            for t in genre_tracks:
                scored.append((self._score_track(t, signals, source_kind="genre"), t))
            for t in mood_tracks:
                scored.append((self._score_track(t, signals, source_kind="mood"), t))
            for t in signals["liked_tracks"][:6]:
                scored.append((self._score_track(t, signals, source_kind="history"), t))

            scored.sort(key=lambda pair: pair[0], reverse=True)
            made_items = self._dedupe_items(
                [t for _, t in scored], used_ids, skipped_ids, limit=12
            )
            if made_items:
                shelves.append(
                    Shelf(
                        key="made_for_you",
                        title="Made For You",
                        subtitle="Tailored to your artists, genres, and listening",
                        items=made_items,
                    )
                )

            # Your Favourite Artists (resolve metadata with bounded concurrency & 7-day cache)
            if fav_artists:
                from app.services.artist_catalog import resolve_artist_meta

                sem = asyncio.Semaphore(3)

                async def _resolve_artist(artist_name: str) -> Dict[str, Any]:
                    async with sem:
                        return await resolve_artist_meta(
                            self._discovery, db, artist_name
                        )

                artist_metas = await asyncio.gather(
                    *[_resolve_artist(name) for name in fav_artists[:10]]
                )
                artist_cards = [
                    MediaItem(
                        type="artist",
                        id=meta.get("browse_id") or f"search:{name}",
                        title=name,
                        subtitle="Favourite Artist",
                        thumbnail=meta.get("thumbnail"),
                    )
                    for name, meta in zip(fav_artists[:10], artist_metas)
                ]
                shelves.append(
                    Shelf(
                        key="your_favourite_artists",
                        title="Your Favourite Artists",
                        subtitle="Jump back into artists you chose",
                        items=artist_cards,
                    )
                )

            # Because You Like <Top Artist>
            primary_artist = artist_seeds[0]
            because_items = self._dedupe_items(
                because_raw_tracks, used_ids, skipped_ids, limit=10
            )
            if because_items:
                shelves.append(
                    Shelf(
                        key="because_you_like",
                        title=f"Because You Like {primary_artist}",
                        subtitle="Tracks matching this artist's sound",
                        items=because_items,
                    )
                )

            # Trending in Pakistan / Popular Picks
            pk_home, _ = await self.get_trending_pakistan(db)
            for pk_shelf in pk_home.shelves[:2]:
                deduped = [
                    item
                    for item in pk_shelf.items
                    if item.id not in used_ids and item.id not in skipped_ids
                ]
                for item in deduped:
                    used_ids.add(item.id)
                if deduped:
                    shelves.append(
                        Shelf(
                            key=pk_shelf.key,
                            title=pk_shelf.title,
                            subtitle=pk_shelf.subtitle,
                            items=deduped[:12],
                        )
                    )

        else:
            # Batch 1: extended personalized shelves (lazy-loaded)
            genre_q = fav_genres[1] if len(fav_genres) > 1 else (fav_genres[0] if fav_genres else "Coke Studio")
            lang_q = pref_langs[0] if pref_langs else "Urdu"
            mood_q = pref_moods[1] if len(pref_moods) > 1 else (pref_moods[0] if pref_moods else "Late Night")
            sim_artist = fav_artists[-1] if fav_artists else "Kaifi Khalil"

            (
                bollywood_tracks,
                intl_tracks,
                genre_tracks,
                new_rel_tracks,
                similar_tracks,
                daily_mix_tracks,
            ) = await asyncio.gather(
                self._search_songs_safe(db, "Bollywood Arijit Singh Pritam hits", limit=10),
                self._search_songs_safe(db, "International Pop R&B hits", limit=10),
                self._search_songs_safe(db, f"{genre_q} {lang_q}", limit=10),
                self._search_songs_safe(db, f"new {lang_q} songs 2026", limit=10),
                self._search_songs_safe(db, f"artists similar to {sim_artist}", limit=10),
                self._search_songs_safe(db, f"{mood_q} mix songs", limit=10),
            )

            candidates = [
                ("recommended_for_you", "Recommended For You", "Fresh picks beyond your usual rotation", genre_tracks + daily_mix_tracks),
                ("bollywood_indian_hits", "Bollywood & Indian Hits", "Popular tracks from across India", bollywood_tracks),
                ("international_hits", "International Hits", "Global pop, hip-hop, and R&B", intl_tracks),
                ("your_favourite_genres", "Your Favourite Genres", f"Inspired by {genre_q}", genre_tracks),
                ("new_releases", "New Releases", "Recent drops in your preferred languages", new_rel_tracks),
                ("discover_weekly", "Discover Weekly", "New discoveries mixed with familiar vibes", similar_tracks + genre_tracks),
                ("similar_artists", "Similar Artists", f"Because you listen to {sim_artist}", similar_tracks),
                ("your_daily_mix", "Your Daily Mix", f"{mood_q} mix built for today", daily_mix_tracks),
            ]
            for key, title, subtitle, trks in candidates:
                items = self._dedupe_items(trks, used_ids, skipped_ids, limit=10)
                if items:
                    shelves.append(
                        Shelf(
                            key=key,
                            title=title,
                            subtitle=subtitle,
                            items=items,
                        )
                    )

        response = HomeResponse(shelves=shelves)
        await cache.set(
            cache_key,
            response.model_dump(),
            ttl=settings.REC_CACHE_TTL_SECONDS,
        )
        return response, "MISS"

    async def get_trending_pakistan(
        self, db: AsyncSession
    ) -> Tuple[HomeResponse, str]:
        cache = get_cache()
        cache_key = "rec:trending_pk:v3"
        cached = await cache.get(cache_key)
        if isinstance(cached, dict):
            return HomeResponse(**cached), "HIT"

        shelves: List[Shelf] = []
        # 1. Try real PK chart data from ytmusicapi
        try:
            charts, _ = await self._discovery.get_charts(db, region="PK")
            for idx, s in enumerate(charts.shelves[:2]):
                if s.items:
                    shelves.append(
                        Shelf(
                            key=f"pk_chart_{idx}",
                            title="Trending in Pakistan" if idx == 0 else s.title,
                            subtitle="YouTube Music Pakistan charts",
                            items=s.items[:12],
                        )
                    )
        except Exception as exc:
            logger.debug("PK chart fetch unavailable: %s", exc)

        # 2. Search-backed regional picks — truthfully labeled "Popular Picks"
        urdu_tracks, punjabi_tracks, bollywood_tracks, intl_tracks = await asyncio.gather(
            self._search_songs_safe(db, "Pakistani Urdu hit songs", limit=10),
            self._search_songs_safe(db, "Pakistani Punjabi hit songs", limit=10),
            self._search_songs_safe(db, "Popular Bollywood songs", limit=10),
            self._search_songs_safe(db, "International chart music hits", limit=10),
        )

        if not shelves and urdu_tracks:
            shelves.append(
                Shelf(
                    key="pk_popular_picks",
                    title="Popular Picks in Pakistan",
                    subtitle="Pakistani & Urdu favourites",
                    items=[_track_to_media_item(t) for t in urdu_tracks],
                )
            )
        elif urdu_tracks:
            shelves.append(
                Shelf(
                    key="urdu_popular_picks",
                    title="Urdu Popular Picks",
                    subtitle="Popular Urdu & Pakistani tracks",
                    items=[_track_to_media_item(t) for t in urdu_tracks],
                )
            )

        if punjabi_tracks:
            shelves.append(
                Shelf(
                    key="punjabi_popular_picks",
                    title="Punjabi Popular Picks",
                    subtitle="Popular Punjabi tracks",
                    items=[_track_to_media_item(t) for t in punjabi_tracks],
                )
            )
        if bollywood_tracks:
            shelves.append(
                Shelf(
                    key="bollywood_popular_picks",
                    title="Bollywood Popular Picks",
                    subtitle="Popular Hindi & Indian songs",
                    items=[_track_to_media_item(t) for t in bollywood_tracks],
                )
            )
        if intl_tracks:
            shelves.append(
                Shelf(
                    key="intl_popular_picks",
                    title="International Popular Picks",
                    subtitle="Global pop and R&B",
                    items=[_track_to_media_item(t) for t in intl_tracks],
                )
            )

        # 3. Popular Pakistani Artists (circular artist cards opening ArtistScreen)
        from app.services.artist_catalog import resolve_artist_meta

        pk_artist_names = [
            "Atif Aslam",
            "Talha Anjum",
            "Hasan Raheem",
            "Rahat Fateh Ali Khan",
            "Kaifi Khalil",
            "Shae Gill",
            "Ali Zafar",
            "Aima Baig",
        ]
        sem = asyncio.Semaphore(4)

        async def _resolve_pk_artist(name: str) -> Dict[str, Any]:
            async with sem:
                return await resolve_artist_meta(self._discovery, db, name)

        pk_metas = await asyncio.gather(
            *[_resolve_pk_artist(n) for n in pk_artist_names]
        )
        pk_artist_items = [
            MediaItem(
                type="artist",
                id=m.get("browse_id") or f"search:{n}",
                title=n,
                subtitle="Pakistani Artist",
                thumbnail=m.get("thumbnail"),
            )
            for n, m in zip(pk_artist_names, pk_metas)
        ]
        if pk_artist_items:
            shelves.append(
                Shelf(
                    key="popular_pakistani_artists",
                    title="Popular Pakistani Artists",
                    subtitle="Tap an artist to open their profile",
                    items=pk_artist_items,
                )
            )

        response = HomeResponse(shelves=shelves)
        await cache.set(cache_key, response.model_dump(), ttl=settings.REC_CACHE_TTL_SECONDS)
        return response, "MISS"
