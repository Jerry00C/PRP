"""The production entry point: `uvicorn --factory prp_backend.server:build`. Settings come from the environment (on Fly.io:
`fly secrets set`), never from files in the repo:

- SUPABASE_URL: https://<project>.supabase.co (login tokens are checked against its public keys)
- DATABASE_URL: the Postgres connection as the `prp_backend` role (secret)
"""
import logging
import os

from fastapi import FastAPI
from fastapi.responses import JSONResponse

from prp_backend.api import create_app
from prp_backend.auth import Verifier
from prp_backend.store import Store

log = logging.getLogger("prp_backend")
SETTINGS = ("SUPABASE_URL", "DATABASE_URL")


def build() -> FastAPI:
    missing = [k for k in SETTINGS if not os.environ.get(k)]
    if missing:
        raise SystemExit(f"缺少环境变量：{', '.join(missing)}")
    store = Store(os.environ["DATABASE_URL"], min_size=0)
    app = create_app(store=store, verifier=Verifier.for_project(os.environ["SUPABASE_URL"]))

    @app.get("/healthz", include_in_schema=False)
    def healthz() -> dict[str, bool]:
        return {"ok": True}
    @app.get("/healthz/db", include_in_schema=False)
    def healthz_db() -> JSONResponse:
        """Logs in as the backend and reads nothing from its table; the answer has no data and no error details."""
        try:
            with store.pool.connection(timeout=10) as c:
                c.execute("select 1 from public.items limit 0")
            return JSONResponse({"ok": True, "db": True})
        except Exception:  # noqa: BLE001
            log.exception("db check failed")
            return JSONResponse({"ok": False, "db": False, "message": "连不上数据库"}, status_code=503)

    return app
