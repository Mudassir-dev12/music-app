import hashlib
import time
from app.cache.factory import get_cache
from app.oauth.base import OAuthVerificationError


class TokenReplayProtector:
    """Tracks SHA-256 hashes of exchanged OAuth tokens for their remaining lifetime."""

    def __init__(self, prefix: str = "oauth_replay"):
        self._prefix = prefix

    @staticmethod
    def hash_token(token: str) -> str:
        return hashlib.sha256(token.encode("utf-8")).hexdigest()

    async def check_and_mark(self, token: str, *, expires_at: int) -> str:
        token_hash = self.hash_token(token)
        key = f"{self._prefix}:{token_hash}"
        cache = get_cache()

        already_used = await cache.get(key)
        if already_used:
            raise OAuthVerificationError(
                "Authentication token has already been used.",
                code="token_replayed",
                status_code=401,
            )

        remaining = max(1, int(expires_at) - int(time.time()) + 30)
        await cache.set(key, 1, ttl=remaining)
        return token_hash
