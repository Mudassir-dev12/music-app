import asyncio
import hashlib
import logging
from typing import Any, Dict, List, Optional
from sqlalchemy.ext.asyncio import AsyncSession
from app.cache.factory import get_cache

logger = logging.getLogger("music_app.artist_catalog")

GENRE_GROUPS: Dict[str, List[str]] = {
    "Pakistani / South Asian": [
        "Pakistani Pop",
        "Coke Studio",
        "Pakistani Classical",
        "Sufi",
        "Qawwali",
        "Pakistani Hip-Hop",
        "Punjabi Music",
        "Urdu Pop",
        "Pashto Music",
        "Balochi Music",
        "Sindhi Music",
        "Bollywood",
        "Indian Classical",
        "Indian Pop",
        "Punjabi Indian Music",
    ],
    "International": [
        "Pop",
        "Hip-Hop",
        "R&B",
        "Rap",
        "Rock",
        "Alternative",
        "Electronic",
        "EDM",
        "Jazz",
        "Classical",
        "Indie",
        "Lo-fi",
        "Acoustic",
        "Soul",
        "Country",
    ],
}

ARTIST_GROUPS: Dict[str, List[str]] = {
    "Pakistani Artists": [
        "Atif Aslam",
        "Ali Zafar",
        "Asim Azhar",
        "Abdul Hannan",
        "Hasan Raheem",
        "Talha Anjum",
        "Talha Yunus",
        "Young Stunners",
        "Faris Shafi",
        "Umair",
        "Kaifi Khalil",
        "Aima Baig",
        "Momina Mustehsan",
        "Shae Gill",
        "Rahat Fateh Ali Khan",
        "Nusrat Fateh Ali Khan",
        "Strings",
        "Jal",
        "Bayaan",
        "Kashmir",
        "Abrar-ul-Haq",
        "Sajjad Ali",
        "Shafqat Amanat Ali",
        "Ali Sethi",
        "Quratulain Balouch",
        "Bilal Saeed",
        "Sahir Ali Bagga",
        "Asrar",
    ],
    "Indian / Bollywood Artists": [
        "Arijit Singh",
        "Shreya Ghoshal",
        "Sonu Nigam",
        "Armaan Malik",
        "Vishal Mishra",
        "Anuv Jain",
        "Pritam",
        "A.R. Rahman",
        "Diljit Dosanjh",
        "Sidhu Moose Wala",
        "AP Dhillon",
        "Karan Aujla",
        "Badshah",
        "Yo Yo Honey Singh",
        "Shankar Mahadevan",
        "Jubin Nautiyal",
        "Neha Kakkar",
        "Sunidhi Chauhan",
        "KK",
        "Mohit Chauhan",
        "King",
        "Sachet Tandon",
        "Parampara Tandon",
    ],
    "International / Hollywood Artists": [
        "The Weeknd",
        "Taylor Swift",
        "Justin Bieber",
        "Ed Sheeran",
        "Billie Eilish",
        "Bruno Mars",
        "Drake",
        "Eminem",
        "Rihanna",
        "Adele",
        "Ariana Grande",
        "Dua Lipa",
        "Coldplay",
        "Imagine Dragons",
        "Linkin Park",
        "OneRepublic",
        "Maroon 5",
        "Harry Styles",
        "Travis Scott",
        "Kendrick Lamar",
        "Post Malone",
        "SZA",
        "Olivia Rodrigo",
        "Lady Gaga",
        "Michael Jackson",
        "Beyoncé",
        "Shawn Mendes",
        "Charlie Puth",
        "Alan Walker",
        "David Guetta",
    ],
}

MOODS: List[str] = [
    "Chill & Relaxing",
    "Romantic",
    "Sad & Emotional",
    "Energetic",
    "Party & Dance",
    "Motivational",
    "Focus & Study",
    "Late Night",
    "Workout",
    "Spiritual & Peaceful",
    "Travel & Road Trips",
]

LANGUAGES: List[str] = [
    "Urdu",
    "Hindi",
    "Punjabi",
    "English",
    "Pashto",
    "Sindhi",
    "Arabic",
    "Bengali",
    "Other",
]

ARTIST_META_TTL = 86400 * 7


def _artist_cache_key(name: str) -> str:
    digest = hashlib.sha1(name.strip().lower().encode("utf-8")).hexdigest()[:16]
    return f"onboarding:artist_meta:v2:{digest}"


async def get_cached_artist_meta(name: str) -> Optional[Dict[str, Any]]:
    cache = get_cache()
    val = await cache.get(_artist_cache_key(name))
    return val if isinstance(val, dict) else None


async def resolve_artist_meta(
    discovery_service: Any,
    db: AsyncSession,
    name: str,
) -> Dict[str, Any]:
    cached = await get_cached_artist_meta(name)
    if cached is not None:
        return cached

    meta: Dict[str, Any] = {
        "name": name,
        "browse_id": None,
        "thumbnail": None,
    }
    try:
        res, _ = await discovery_service.search_filter(
            db, query=name, filter_type="artists", limit=3
        )
        if res.results:
            with_thumb = next((r for r in res.results if r.thumbnail), None)
            top = with_thumb or res.results[0]
            meta["browse_id"] = top.id
            meta["thumbnail"] = top.thumbnail
    except Exception as exc:
        logger.debug("Artist metadata lookup failed for %s: %s", name, exc)

    if meta["thumbnail"]:
        cache = get_cache()
        await cache.set(_artist_cache_key(name), meta, ttl=ARTIST_META_TTL)
    return meta


async def list_onboarding_artists(
    discovery_service: Any,
    db: AsyncSession,
    *,
    category: Optional[str] = None,
    query: Optional[str] = None,
    resolve_images: bool = False,
) -> List[Dict[str, Any]]:
    q_norm = (query or "").strip().lower()
    results: List[Dict[str, Any]] = []

    for cat_name, names in ARTIST_GROUPS.items():
        if category and category.strip().lower() != cat_name.lower():
            continue
        for artist_name in names:
            if q_norm and q_norm not in artist_name.lower():
                continue
            cached = await get_cached_artist_meta(artist_name)
            results.append(
                {
                    "name": artist_name,
                    "category": cat_name,
                    "browse_id": cached.get("browse_id") if cached else None,
                    "thumbnail": cached.get("thumbnail") if cached else None,
                }
            )

    if resolve_images and results:
        to_resolve = [r for r in results if r["thumbnail"] is None][:12]
        if to_resolve:
            sem = asyncio.Semaphore(3)

            async def _fetch(entry: Dict[str, Any]) -> None:
                async with sem:
                    meta = await resolve_artist_meta(
                        discovery_service, db, entry["name"]
                    )
                    entry["browse_id"] = meta.get("browse_id")
                    entry["thumbnail"] = meta.get("thumbnail")

            await asyncio.gather(*[_fetch(e) for e in to_resolve])

    # If user searched for an artist not in the curated list, also query ytmusicapi
    if q_norm and len(results) < 5:
        try:
            search_res, _ = await discovery_service.search_filter(
                db, query=query.strip(), filter_type="artists", limit=6
            )
            seen_names = {r["name"].lower() for r in results}
            for item in search_res.results:
                if item.title.lower() not in seen_names:
                    seen_names.add(item.title.lower())
                    results.append(
                        {
                            "name": item.title,
                            "category": "Search Results",
                            "browse_id": item.id,
                            "thumbnail": item.thumbnail,
                        }
                    )
        except Exception as exc:
            logger.debug("Live artist search failed for %s: %s", query, exc)

    return results
