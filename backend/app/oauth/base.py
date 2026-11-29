from abc import ABC, abstractmethod
from dataclasses import dataclass
from typing import Optional


@dataclass(frozen=True)
class VerifiedOAuthIdentity:
    provider: str
    subject: str
    email: str
    email_verified: bool
    display_name: Optional[str]
    token_sha256: str
    expires_at: int


class OAuthVerificationError(Exception):
    def __init__(
        self,
        message: str = "Invalid authentication token.",
        *,
        code: str = "invalid_token",
        status_code: int = 401,
    ):
        super().__init__(message)
        self.message = message
        self.code = code
        self.status_code = status_code


class OAuthVerifier(ABC):
    @abstractmethod
    async def verify_and_consume(self, token: str) -> VerifiedOAuthIdentity:
        """Verify an external OAuth broker token and mark it consumed against replay."""
        raise NotImplementedError
