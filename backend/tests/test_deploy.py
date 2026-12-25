"""Deployment: the backend logs in to Postgres as its own role `prp_backend` (migration 20261219010000), which can
read and write `items` and add to `change_log` for any user — the user id comes from the verified token — and
nothing else. `prp_backend.server` builds the app from environment variables."""
import importlib

import psycopg
import pytest
from fastapi.testclient import TestClient
from psycopg.conninfo import make_conninfo

from prp_backend.rows import Ops, Row
from prp_backend.store import Store


@pytest.fixture()
def backend_uri(pg_uri, db):
    db.execute("alter role prp_backend with password 'test-only'")
    return make_conninfo(pg_uri, user="prp_backend", password="test-only")


def test_the_backend_role_can_do_its_job(backend_uri, user):
    s = Store(backend_uri)
    try:
        o = Ops()
        o.put(Row("sessions", "s1", "2026-11-25", {"id": "s1"}))
        s.apply(user, "health", o, actor="user")
        r = s.command(user, "health", lambda rows: (Ops(), {"n": len(rows)}), actor="ai", fingerprint="f", request_id="k1")
        assert r.body["result"] == {"n": 1}
        o2 = Ops()
        o2.remove("sessions", "s1")
        s.apply(user, "health", o2, actor="user")
        assert s.load(user, "health") == []
    finally:
        s.close()


@pytest.mark.parametrize("sql", [
    "select * from public.profiles",
    "select * from public.invite_codes",
    "select * from auth.users",
    "delete from public.change_log",
    "update public.change_log set actor = 'user'",
    "create table public.x (id int)",
    "delete from public.agent_proposals",                       # proposals are only marked, never deleted
    "delete from public.agent_tokens",
])
def test_the_backend_role_can_do_nothing_else(backend_uri, sql):
    with psycopg.connect(backend_uri, autocommit=True) as c:
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            c.execute(sql)


def test_the_backend_role_keeps_proposals(backend_uri, user):
    """agent_tokens / agent_proposals (migration 20261225000000): the backend adds and marks rows."""
    import uuid
    with psycopg.connect(backend_uri, autocommit=True) as c:
        t = c.execute("insert into public.agent_tokens (user_id, name, token_hash) values (%s, 'x', 'h') returning id",
                      (user,)).fetchone()[0]
        p = str(uuid.uuid4())
        c.execute("insert into public.agent_proposals (id, user_id, token_id, area, module, method, path, tz, epoch) "
                  "values (%s, %s, %s, 'diet', 'health', 'POST', '/v1/health/meals/x/skip', 'Asia/Tokyo', 0)", (p, user, t))
        c.execute("update public.agent_proposals set status = 'rejected' where id = %s", (p,))
        assert c.execute("select status from public.agent_proposals where id = %s", (p,)).fetchone()[0] == "rejected"


def test_the_app_roles_still_have_no_direct_access(db):
    """The new grants and policies are for prp_backend only; the App keeps going through items_load / items_apply."""
    for role in ("anon", "authenticated"):
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            with db.transaction():
                db.execute(f"set local role {role}")
                db.execute("select * from public.items")


def test_server_reads_its_settings_from_the_environment(monkeypatch, pg_uri):
    monkeypatch.setenv("SUPABASE_URL", "https://example.supabase.co")
    monkeypatch.setenv("DATABASE_URL", pg_uri)
    server = importlib.import_module("prp_backend.server")
    app = server.build()
    c = TestClient(app)
    assert c.get("/healthz").json() == {"ok": True}
    assert c.get("/v1/health/state").status_code == 401           # every other route needs a login


def test_server_names_the_missing_settings(monkeypatch):
    monkeypatch.delenv("SUPABASE_URL", raising=False)
    monkeypatch.delenv("DATABASE_URL", raising=False)
    server = importlib.import_module("prp_backend.server")
    with pytest.raises(SystemExit, match="SUPABASE_URL, DATABASE_URL"):
        server.build()


def test_db_check_uses_the_backend_role(monkeypatch, backend_uri):
    """`/healthz/db`: can the backend log in and read its table? No data in the answer."""
    monkeypatch.setenv("SUPABASE_URL", "https://example.supabase.co")
    monkeypatch.setenv("DATABASE_URL", backend_uri)
    c = TestClient(importlib.import_module("prp_backend.server").build())
    assert c.get("/healthz/db").json() == {"ok": True, "db": True}


def test_db_check_reports_a_bad_connection_without_details(monkeypatch, pg_uri):
    monkeypatch.setenv("SUPABASE_URL", "https://example.supabase.co")
    monkeypatch.setenv("DATABASE_URL", make_conninfo(pg_uri, user="nobody", password="wrong"))
    c = TestClient(importlib.import_module("prp_backend.server").build())
    r = c.get("/healthz/db")
    assert r.status_code == 503 and r.json() == {"ok": False, "db": False, "message": "连不上数据库"}
