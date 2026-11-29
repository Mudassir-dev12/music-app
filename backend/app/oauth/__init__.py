from app.oauth.base import OAuthVerificationError, OAuthVerifier, VerifiedOAuthIdentity
from app.oauth.replay import TokenReplayProtector
from app.oauth.supabase_verifier import SupabaseOAuthVerifier

_verifier_singleton: OAuthVerifier | None = None


def get_oauth_verifier() -> OAuthVerifier:
    global _verifier_singleton
    if _verifier_singleton is None:
        _verifier_singleton = SupabaseOAuthVerifier()
    return _verifier_singleton


__all__ = [
    "OAuthVerificationError",
    "OAuthVerifier",
    "VerifiedOAuthIdentity",
    "TokenReplayProtector",
    "SupabaseOAuthVerifier",
    "get_oauth_verifier",
]
