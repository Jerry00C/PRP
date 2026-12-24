"""The HTTP API: login required, each user reads only their own data, errors are {error, message}."""
import json
import time
import uuid
from pathlib import Path

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import ec
from fastapi.testclient import TestClient

from prp_backend.api import create_app
from prp_backend.auth import Verifier
from prp_backend.rows import Ops, Row
from prp_backend.store import Store

ISS = "https://proj.supabase.co/auth/v1"
KEY = ec.generate_private_key(ec.SECP256R1())
GOLDEN = json.loads((Path(__file__).parent / "golden" / "rows.json").read_text())


def bearer(uid):
    t = jwt.encode({"sub": uid, "aud": "authenticated", "role": "authenticated", "iss": ISS,
                    "exp": int(time.time()) + 600}, KEY, algorithm="ES256", headers={"kid": "k1"})
    return {"Authorization": f"Bearer {t}"}


@pytest.fixture()
def store(pg_uri):
    s = Store(pg_uri)
    yield s
    s.close()


@pytest.fixture()
def client(store):
    app = create_app(store=store, verifier=Verifier(issuer=ISS, key_for=lambda kid: KEY.public_key()))
    return TestClient(app)


def seed(store, uid):
    """The golden rows (as the Swift App wrote them) for this user."""
    for module in ("health", "mind"):
        o = Ops()
        for r in GOLDEN:
            if r["module"] == module:
                o.put(Row(r["kind"], r["id"], r["date"], r["payload"]))
        store.apply(uid, module, o, actor="user")


def test_login_is_required(client):
    for headers in ({}, {"Authorization": "Bearer nope"}, {"Authorization": "Basic x"}):
        r = client.get("/v1/health/state", headers=headers)
        assert r.status_code == 401
        assert r.json() == {"error": "signed_out", "message": "请先登录"}


def test_me(client, user):
    assert client.get("/v1/me", headers=bearer(user)).json() == {"id": user}


def test_health_state_is_the_users_own(client, store, user, db):
    seed(store, user)
    other = str(uuid.uuid4())
    db.execute("insert into auth.users (id) values (%s)", (other,))
    body = client.get("/v1/health/state", headers=bearer(user)).json()
    assert len(body["state"]["sessions"]) == 13 and len(body["state"]["meals"]) == 43
    assert body["prefs"] == {"unit": "lb"}
    assert body["state"]["manualDietDays"] == ["2026-11-24"]
    assert body["versions"]["sessions/s_g_yoga"] == 1
    s = next(x for x in body["state"]["sessions"] if x["id"] == "s_g_yoga")
    assert s == next(r["payload"] for r in GOLDEN if r["id"] == "s_g_yoga")      # same JSON as the App wrote
    assert client.get("/v1/health/state", headers=bearer(other)).json()["state"]["sessions"] == []


def test_mind_state(client, store, user):
    seed(store, user)
    body = client.get("/v1/mind/state", headers=bearer(user)).json()
    assert [e["id"] for e in body["state"]["entries"]] == ["e1", "e2"]          # newest first
    assert len(body["state"]["moods"]) == 6


def test_openapi_lists_the_endpoints(client):
    paths = client.get("/openapi.json").json()["paths"]
    assert {"/v1/me", "/v1/health/state", "/v1/mind/state"} <= set(paths)


def test_unknown_route_uses_the_error_shape(client, user):
    r = client.get("/v1/nope", headers=bearer(user))
    assert r.status_code == 404 and r.json()["error"] == "not_found"
