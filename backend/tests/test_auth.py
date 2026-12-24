"""Login check: the backend accepts only Supabase access tokens (ES256, from the project's public keys)."""
import time

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import ec

from prp_backend.auth import AuthError, Verifier

ISS = "https://proj.supabase.co/auth/v1"
KEY = ec.generate_private_key(ec.SECP256R1())
OTHER = ec.generate_private_key(ec.SECP256R1())


def token(key=KEY, **over):
    claims = {"sub": "11111111-1111-1111-1111-111111111111", "aud": "authenticated", "role": "authenticated",
              "iss": ISS, "exp": int(time.time()) + 600, "email": "a@b.co"}
    claims.update(over)
    claims = {k: v for k, v in claims.items() if v is not None}
    return jwt.encode(claims, key, algorithm="ES256", headers={"kid": "k1"})


def verifier():
    return Verifier(issuer=ISS, key_for=lambda kid: KEY.public_key() if kid == "k1" else None)


def test_valid_token_gives_the_user():
    u = verifier().verify(token())
    assert u.id == "11111111-1111-1111-1111-111111111111" and u.email == "a@b.co"


@pytest.mark.parametrize("bad", [
    token(exp=int(time.time()) - 10),           # expired
    token(iss="https://other.supabase.co/auth/v1"),
    token(aud="anon"),
    token(role="anon"),
    token(sub=None),
    token(key=OTHER),                           # signed by someone else
    "not-a-token",
    "",
])
def test_bad_tokens_are_refused(bad):
    with pytest.raises(AuthError):
        verifier().verify(bad)


def test_hs256_is_refused_even_with_the_right_claims():
    t = jwt.encode({"sub": "x", "aud": "authenticated", "role": "authenticated", "iss": ISS,
                    "exp": int(time.time()) + 60}, "s" * 40, algorithm="HS256")
    with pytest.raises(AuthError):
        verifier().verify(t)


def test_unknown_key_id_is_refused():
    t = jwt.encode({"sub": "x", "aud": "authenticated", "role": "authenticated", "iss": ISS,
                    "exp": int(time.time()) + 60}, KEY, algorithm="ES256", headers={"kid": "zzz"})
    with pytest.raises(AuthError):
        verifier().verify(t)
