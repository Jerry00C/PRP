"""A real Postgres for the tests (pgserver, no Docker). It gets a stub of Supabase's `auth` schema and the same
migrations as the real project (supabase/migrations), so the SQL is tested as it runs in the cloud."""
import tempfile
import uuid
from pathlib import Path

import psycopg
import pytest

MIGRATIONS = Path(__file__).resolve().parents[2] / "supabase" / "migrations"

AUTH_STUB = """
create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
create schema auth;
create table auth.users (id uuid primary key, email text);
create function auth.uid() returns uuid language sql stable as
  $$ select nullif(current_setting('request.jwt.claims', true)::json->>'sub', '')::uuid $$;
create schema extensions;
"""


@pytest.fixture(scope="session")
def pg_uri():
    import pgserver
    srv = pgserver.get_server(tempfile.mkdtemp(prefix="prp-pg-"))
    uri = srv.get_uri()
    with psycopg.connect(uri, autocommit=True) as c:
        c.execute(AUTH_STUB)
        for f in sorted(MIGRATIONS.glob("*.sql")):
            c.execute(f.read_text())
    yield uri
    srv.cleanup()


@pytest.fixture()
def db(pg_uri):
    """A connection with empty data tables."""
    with psycopg.connect(pg_uri, autocommit=True) as c:
        c.execute("truncate public.items, public.change_log, public.profiles, public.invite_codes, auth.users cascade")
        yield c


@pytest.fixture()
def user(db):
    """A signed-up user id."""
    uid = str(uuid.uuid4())
    db.execute("insert into auth.users (id, email) values (%s, %s)", (uid, f"{uid[:8]}@example.com"))
    return uid
