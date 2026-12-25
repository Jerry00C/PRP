"""The HTTP API (FastAPI). Every route needs a Supabase login; the user id comes only from the token. Errors are
`{error: code, message: 中文说明}` so the App, the admin page and later an AI model can act on them."""

import time
from typing import Annotated, Any, Callable

from fastapi import Depends, FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from fastapi.testclient import TestClient
from psycopg.rows import tuple_row
from starlette.routing import Match
from starlette.exceptions import HTTPException as StarletteHTTPException

from prp_backend import api_agent, api_board, api_diet, api_health, api_library, api_read, api_rows, api_training, api_mind, rows
from prp_backend.agent import (TOKEN_PREFIX, Replayer, Sandbox, SandboxStore, SandboxVerifier, agent_allowed,
                               token_hash)
from prp_backend.api_write import ApiError, Writer, default_new_id
from prp_backend.auth import AuthError, User, Verifier
from prp_backend.health.state import HealthState
from prp_backend.store import Conflict, Store


def _sandbox_app(sb: Sandbox) -> FastAPI:
    return create_app(SandboxStore(sb), SandboxVerifier(sb), sb.clock, sb.new_id, _register_agent=False)


def _dump_health(s: HealthState) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for name in ("categories", "exercises", "supersets", "ingredients", "sessions", "workouts", "meals", "dayTargets",
                 "weights", "mealTypes", "sessionTemplates", "mealTemplates", "dayTemplates", "weekTemplates",
                 "macroWeekTemplates"):
        out[name] = [x.dump() for x in getattr(s, name)]
    out["macroTarget"] = s.macroTarget.dump() if s.macroTarget else None
    out["manualDietDays"] = sorted(s.manualDietDays)
    return out


def create_app(store: Store, verifier: Verifier, clock: Callable[[], float] = time.time,
               new_id: Callable[[str], str] = default_new_id, *, _register_agent: bool = True) -> FastAPI:
    app = FastAPI(title="PRP API", version="0.1.0",
                  description="Health 和一念的业务 API。所有请求都要带 Supabase 登录凭证（Authorization: Bearer）。")

    def current_user(request: Request) -> User:
        agent_user = getattr(request.state, "agent_user", None)
        if agent_user is not None:
            return agent_user
        h = request.headers.get("authorization", "")
        if not h.lower().startswith("bearer "):
            raise ApiError(401, "signed_out", "请先登录")
        try:
            return verifier.verify(h[7:].strip())
        except AuthError:
            raise ApiError(401, "signed_out", "请先登录") from None

    Me = Annotated[User, Depends(current_user)]

    @app.middleware("http")
    async def agent_access(request: Request, call_next: Callable[..., Any]) -> Any:
        authorization = request.headers.get("authorization", "")
        if authorization.lower().startswith("bearer "):
            token = authorization[7:].strip()
            if token.startswith(TOKEN_PREFIX):
                with store.pool.connection() as c:
                    row = c.cursor(row_factory=tuple_row).execute(
                        "select id, user_id from public.agent_tokens where token_hash = %s and revoked_at is null",
                        (token_hash(token),),
                    ).fetchone()
                if row is None:
                    return JSONResponse({"error": "signed_out", "message": "AI token 无效或已撤销"}, status_code=401)

                route_path = None
                partial_path = None
                for route in app.router.routes:
                    match, _ = route.matches(request.scope)
                    if match == Match.FULL:
                        route_path = route.path
                        break
                    if match == Match.PARTIAL and partial_path is None:
                        partial_path = route.path
                route_path = route_path or partial_path
                if route_path is None or not agent_allowed(request.method, route_path):
                    return JSONResponse({"error": "agent_not_allowed", "message": "AI token 不能调用这个接口"},
                                        status_code=403)

                with store.pool.connection() as c:
                    c.execute("update public.agent_tokens set last_used_at = now() where id = %s", (row[0],))
                request.state.agent_user = User(id=str(row[1]), email=None)
                request.state.agent_token_id = str(row[0])
        return await call_next(request)

    @app.exception_handler(ApiError)
    async def _api_error(_: Request, e: ApiError) -> JSONResponse:
        return JSONResponse({"error": e.error, "message": e.message, **e.extra}, status_code=e.status)

    @app.exception_handler(Conflict)
    async def _conflict(_: Request, e: Conflict) -> JSONResponse:  # also raised by a dry run with `expect`
        return JSONResponse({"error": "conflict", "message": str(e),
                             "rows": [f"{k}/{i}" for k, i in e.keys]}, status_code=409)

    @app.exception_handler(StarletteHTTPException)
    async def _http(_: Request, e: StarletteHTTPException) -> JSONResponse:
        code = {404: "not_found", 405: "method_not_allowed"}.get(e.status_code, "http_error")
        return JSONResponse({"error": code, "message": str(e.detail)}, status_code=e.status_code)

    @app.exception_handler(RequestValidationError)
    async def _invalid(_: Request, e: RequestValidationError) -> JSONResponse:
        return JSONResponse({"error": "invalid_input", "message": "请求内容不对", "details": e.errors()},
                            status_code=422)

    @app.get("/v1/me", summary="当前登录的用户")
    def me(user: Me) -> dict[str, str]:
        return {"id": user.id}

    @app.get("/v1/health/state", summary="读取我的全部 Health 数据",
             description="训练、动作库、饮食、食材、目标、模板，加上显示设置（prefs）和每条记录的版本号（versions，改的时候用来防止覆盖别人的修改）。")
    def health_state(user: Me) -> dict[str, Any]:
        stored = store.load(user.id, "health")
        loaded = rows.health_load([{"kind": r.kind, "id": r.id, "payload": r.payload} for r in stored])
        return {"state": _dump_health(loaded.state), "prefs": loaded.prefs,
                "versions": {f"{r.kind}/{r.id}": r.version for r in stored}}

    @app.get("/v1/mind/state", summary="读取我的全部一念数据", description="心情列表和记录（新的在前），以及版本号。")
    def mind_state(user: Me) -> dict[str, Any]:
        stored = store.load(user.id, "mind")
        s = rows.mind_load([{"kind": r.kind, "id": r.id, "payload": r.payload} for r in stored])
        return {"state": {"moods": [m.dump() for m in s.moods], "entries": [e.dump() for e in s.entries]},
                "versions": {f"{r.kind}/{r.id}": r.version for r in stored}}

    writer = Writer(store, clock, new_id)
    api_health.register(app, writer, current_user)
    api_diet.register(app, writer, current_user)
    api_library.register(app, writer, current_user)
    api_training.register(app, writer, current_user)
    api_read.register(app, writer, current_user)
    api_board.register(app, writer, current_user)
    api_mind.register(app, writer, current_user)
    api_rows.register(app, writer, current_user)
    if _register_agent:
        sb = Sandbox()
        replay_app = _sandbox_app(sb)
        api_agent.register(app, store, clock, current_user, Replayer(sb, TestClient(replay_app)))
    return app
