"""Supabase login check. The App sends `Authorization: Bearer <access token>`; the token is an ES256 JWT signed by
the project (public keys at <SUPABASE_URL>/auth/v1/.well-known/jwks.json). No secret is needed. The user id used
for every query comes only from here."""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable

import jwt


class AuthError(Exception):
    pass


@dataclass(frozen=True)
class User:
    id: str
    email: str | None


class Verifier:
    def __init__(self, issuer: str, key_for: Callable[[str], Any]):
        """`key_for(kid)` returns the public key for a key id, or None."""
        self.issuer = issuer
        self.key_for = key_for

    @classmethod
    def for_project(cls, supabase_url: str) -> "Verifier":
        client = jwt.PyJWKClient(f"{supabase_url.rstrip('/')}/auth/v1/.well-known/jwks.json", cache_keys=True,
                                 lifespan=3600)

        def key_for(kid: str) -> Any:
            try:
                return client.get_signing_key(kid).key
            except jwt.PyJWKClientError:
                return None

        return cls(issuer=f"{supabase_url.rstrip('/')}/auth/v1", key_for=key_for)

    def verify(self, token: str) -> User:
        try:
            kid = jwt.get_unverified_header(token).get("kid")
        except jwt.PyJWTError as e:
            raise AuthError("bad token") from e
        key = self.key_for(kid) if kid else None
        if key is None:
            raise AuthError("unknown key")
        try:
            claims = jwt.decode(token, key, algorithms=["ES256", "RS256"], audience="authenticated",
                                issuer=self.issuer, options={"require": ["exp", "sub", "iss", "aud"]})
        except jwt.PyJWTError as e:
            raise AuthError(str(e)) from e
        if claims.get("role") != "authenticated" or not claims.get("sub"):
            raise AuthError("not a signed-in user")
        return User(id=claims["sub"], email=claims.get("email"))
