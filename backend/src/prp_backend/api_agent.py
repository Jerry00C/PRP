"""AI token and proposal routes."""

import uuid
from typing import Annotated, Any, Callable

from fastapi import Depends, FastAPI, Header, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel, ConfigDict
from psycopg.rows import dict_row, tuple_row
from psycopg.types.json import Jsonb

from prp_backend.agent import AREA_MODULE, AREAS, AreaView, Call, Replayer, area_of, new_token
from prp_backend.api_write import ApiError, _check_tz
from prp_backend.auth import User
from prp_backend.rows import Ops
from prp_backend.store import Conflict, Store


class TokenBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    name: str


class ProposalBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    method: str
    path: str
    body: Any = None
    note: str = ""


class ApproveBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    token: str


class RejectBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    reason: str | None = None


def _lock_area(c: Any, user_id: str, area: str) -> None:
    c.execute("select pg_advisory_xact_lock(hashtextextended(%s, 0))", (f"proposals:{user_id}:{area}",))


def _lock_module(c: Any, user_id: str, module: str) -> None:
    c.execute("select pg_advisory_xact_lock(hashtextextended(%s, 0))", (f"write:{user_id}:{module}",))


def _not_found() -> ApiError:
    return ApiError(404, "not_found", "找不到待确认的提议")


def _proposal_response(row: dict[str, Any], *, replayed: bool = False) -> dict[str, Any]:
    result = row["result"]
    if row["status"] == "refused" and isinstance(result, dict) and "error" in result:
        return {key: result[key] for key in ("error", "message", "details")
                if key in result and result[key] is not None and (key != "details" or result[key])}
    status = row["status"]
    if replayed and status in {"approved", "rejected", "failed"}:
        status = "pending"
    return {
        "proposal": {
            "id": str(row["id"]), "area": row["area"], "status": status,
            "method": row["method"], "path": row["path"], "note": row["note"],
            "createdAt": row["created_at"],
        },
        "result": result,
        "changes": row["changes"],
    }


def _pending(c: Any, user_id: str, area: str) -> list[dict[str, Any]]:
    return c.cursor(row_factory=dict_row).execute(
        "select id, method, path, body, note, tz, epoch, result, changes, status, message, seq, created_at "
        "from public.agent_proposals where user_id = %s and area = %s and status = 'pending' order by seq",
        (user_id, area),
    ).fetchall()


def _calls(records: list[dict[str, Any]]) -> list[Call]:
    return [Call(str(row["id"]), row["method"], row["path"], row["body"], row["tz"], row["epoch"])
            for row in records]


def _area_payload(user_id: str, area: str, records: list[dict[str, Any]], store: Store,
                  replayer: Replayer) -> dict[str, Any]:
    module = AREA_MODULE[area]
    base = store.load(user_id, module)
    view = replayer.view(user_id, area, base, _calls(records))
    return _area_payload_from_view(area, records, view)


def _touched_versions(ops: Ops, base: list[Any]) -> dict[tuple[str, str], int | None]:
    versions = {(row.kind, row.id): row.version for row in base}
    touched = set(ops.delete) | {(row.kind, row.id) for row in ops.upsert}
    touched.update((row.kind, row.id) for row in base if row.kind in ops.clear)
    return {key: versions.get(key) for key in touched}


def register(app: FastAPI, store: Store, clock: Callable[[], float], current_user: Any, replayer: Replayer) -> None:
    @app.post("/v1/agent-tokens", summary="新建 AI token")
    def create_token(body: TokenBody, user: Annotated[User, Depends(current_user)]) -> dict[str, Any]:
        token, hashed = new_token()
        with store.pool.connection() as c:
            row = c.cursor(row_factory=dict_row).execute(
                "insert into public.agent_tokens (user_id, name, token_hash) values (%s, %s, %s) "
                "returning id, name", (user.id, body.name, hashed),
            ).fetchone()
        return {"id": str(row["id"]), "name": row["name"], "token": token}

    @app.get("/v1/agent-tokens", summary="列出 AI token")
    def list_tokens(user: Annotated[User, Depends(current_user)]) -> dict[str, Any]:
        with store.pool.connection() as c:
            rows = c.cursor(row_factory=dict_row).execute(
                "select id, name, created_at, last_used_at, revoked_at from public.agent_tokens "
                "where user_id = %s order by created_at, id", (user.id,),
            ).fetchall()
        return {"tokens": [
            {"id": str(row["id"]), "name": row["name"], "createdAt": row["created_at"],
             "lastUsedAt": row["last_used_at"], "revokedAt": row["revoked_at"]}
            for row in rows
        ]}

    @app.delete("/v1/agent-tokens/{token_id}", summary="撤销 AI token")
    def revoke_token(token_id: str, user: Annotated[User, Depends(current_user)]) -> dict[str, bool]:
        try:
            token_uuid = uuid.UUID(token_id)
        except ValueError:
            raise _not_found() from None
        with store.pool.connection() as c:
            row = c.cursor(row_factory=tuple_row).execute(
                "update public.agent_tokens set revoked_at = coalesce(revoked_at, now()) "
                "where id = %s and user_id = %s returning id", (token_uuid, user.id),
            ).fetchone()
        if row is None:
            raise _not_found()
        return {"revoked": True}

    @app.post("/v1/proposals", summary="提交 AI 提议")
    def propose(
        body: ProposalBody,
        request: Request,
        user: Annotated[User, Depends(current_user)],
        key: Annotated[str | None, Header(alias="Idempotency-Key")] = None,
        tz: Annotated[str, Header(alias="X-Time-Zone")] = "Asia/Tokyo",
    ) -> Any:
        if key is not None and not 1 <= len(key) <= 200:
            raise ApiError(422, "invalid_input", "Idempotency-Key 需为 1–200 个字符")
        method = body.method.upper()

        with store.pool.connection() as c, c.transaction():
            if key:
                c.execute("select pg_advisory_xact_lock(hashtextextended(%s, 0))", (f"{user.id}:{key}",))
                existing = c.cursor(row_factory=dict_row).execute(
                    "select id, area, method, path, body, note, tz, result, changes, status, created_at "
                    "from public.agent_proposals where user_id = %s and request_id = %s",
                    (user.id, key),
                ).fetchone()
                if existing is not None:
                    if (existing["method"] != method or existing["path"] != body.path or
                            existing["body"] != body.body or existing["note"] != body.note or
                            existing["tz"] != tz):
                        raise ApiError(422, "idempotency_key_reused",
                                       "这个 Idempotency-Key 已经用在另一个请求上了，请换一个")
                    response = _proposal_response(existing, replayed=True)
                    if existing["status"] == "refused":
                        return JSONResponse(response, status_code=422)
                    return response
            area = area_of(method, body.path)
            if area is None:
                raise ApiError(422, "not_proposable", "这个写入不能作为提议提交")
            timezone = _check_tz(tz)
            timestamp = clock()
            proposal_id = str(uuid.uuid4())
            module = AREA_MODULE[area]
            _lock_area(c, user.id, area)
            records = _pending(c, user.id, area)
            call = Call(proposal_id, method, body.path, body.body, timezone, timestamp)
            base = store.load_from_connection(c, user.id, module)
            view = replayer.view(user.id, area, base, [*_calls(records), call])
            outcome = view.outcomes[-1]
            token_id = getattr(request.state, "agent_token_id", None)
            result = outcome.result
            changes = outcome.changes
            status = "pending" if outcome.ok else "refused"
            message = outcome.message
            if not outcome.ok:
                result = {"error": outcome.error, "message": outcome.message, "details": outcome.details}
                changes = None
            saved = c.cursor(row_factory=dict_row).execute(
                "insert into public.agent_proposals "
                "(id, user_id, token_id, area, module, method, path, body, note, request_id, tz, epoch, "
                "result, changes, status, message) "
                "values (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s) "
                "returning id, area, method, path, note, result, changes, status, created_at",
                (proposal_id, user.id, token_id, area, module, method, body.path,
                 Jsonb(body.body) if body.body is not None else None, body.note, key, timezone, timestamp,
                 Jsonb(result) if result is not None else None, Jsonb(changes) if changes is not None else None,
                 status, message),
            ).fetchone()
        if not outcome.ok:
            return JSONResponse(
                {"error": outcome.error, "message": outcome.message, **({"details": outcome.details} if outcome.details else {})},
                status_code=422,
            )
        return _proposal_response(saved)

    @app.get("/v1/proposals", summary="查看待确认的提议")
    def pending_areas(user: Annotated[User, Depends(current_user)]) -> dict[str, Any]:
        with store.pool.connection() as c:
            records = c.cursor(row_factory=dict_row).execute(
                "select id, area, method, path, body, note, tz, epoch, result, changes, status, message, seq, created_at "
                "from public.agent_proposals where user_id = %s and status = 'pending' order by seq", (user.id,),
            ).fetchall()
        grouped: dict[str, list[dict[str, Any]]] = {}
        for row in records:
            grouped.setdefault(row["area"], []).append(row)
        return {"areas": [_area_payload(user.id, area, grouped[area], store, replayer) for area in AREAS if area in grouped]}

    @app.get("/v1/proposals/history", summary="查看所有提议")
    def proposal_history(user: Annotated[User, Depends(current_user)]) -> dict[str, Any]:
        with store.pool.connection() as c:
            rows = c.cursor(row_factory=dict_row).execute(
                "select id, area, method, path, body, note, result, changes, status, message, reason, commit_id, created_at "
                "from public.agent_proposals where user_id = %s order by seq desc", (user.id,),
            ).fetchall()
        return {"proposals": [
            {"id": str(row["id"]), "area": row["area"], "method": row["method"], "path": row["path"],
             "body": row["body"], "note": row["note"], "result": row["result"], "changes": row["changes"],
             "status": row["status"], "message": row["message"], "reason": row["reason"],
             "commitId": str(row["commit_id"]) if row["commit_id"] else None, "createdAt": row["created_at"]}
            for row in rows
        ]}

    @app.post("/v1/proposals/areas/{area}/approve", summary="确认一个区域的提议")
    def approve_area(area: str, body: ApproveBody, user: Annotated[User, Depends(current_user)]) -> Any:
        if area not in AREAS:
            raise _not_found()
        module = AREA_MODULE[area]
        commit_id = uuid.uuid4()
        approved = failed = 0
        try:
            with store.pool.connection() as c, c.transaction():
                _lock_area(c, user.id, area)
                _lock_module(c, user.id, module)
                records = _pending(c, user.id, area)
                if not records:
                    raise _not_found()
                base = store.load_from_connection(c, user.id, module)
                view = replayer.view(user.id, area, base, _calls(records))
                preview = _area_payload_from_view(area, records, view)
                if body.token != view.token:
                    return JSONResponse({"error": "preview_changed", "message": "数据已经变化，请重新确认", "area": preview},
                                        status_code=409)

                # The module lock is held while previewing; _write uses its own row locks and version checks.
                expect = _touched_versions(view.ops, base)
                store._write(c, user.id, module, view.ops, actor="ai", request_id=f"proposals:{commit_id}",
                             expect=expect, response=lambda _: {"commitId": str(commit_id)})
                for outcome in view.outcomes:
                    status = "approved" if outcome.ok else "failed"
                    c.execute(
                        "update public.agent_proposals set status = %s, message = %s, commit_id = %s, decided_at = now() "
                        "where id = %s and user_id = %s and status = 'pending'",
                        (status, None if outcome.ok else outcome.message, commit_id, outcome.id, user.id),
                    )
                    approved += outcome.ok
                    failed += not outcome.ok
        except Conflict:
            records = _pending_records(store, user.id, area)
            if not records:
                raise _not_found()
            preview = _area_payload(user.id, area, records, store, replayer)
            return JSONResponse({"error": "preview_changed", "message": "数据已经变化，请重新确认", "area": preview},
                                status_code=409)
        return {"approved": approved, "failed": failed, "commitId": str(commit_id)}

    @app.post("/v1/proposals/areas/{area}/reject", summary="拒绝一个区域的提议")
    def reject_area(area: str, user: Annotated[User, Depends(current_user)],
                    body: RejectBody | None = None) -> dict[str, int]:
        if area not in AREAS:
            raise _not_found()
        with store.pool.connection() as c, c.transaction():
            _lock_area(c, user.id, area)
            row = c.cursor(row_factory=tuple_row).execute(
                "update public.agent_proposals set status = 'rejected', reason = %s, decided_at = now() "
                "where user_id = %s and area = %s and status = 'pending' returning id",
                (body.reason if body else None, user.id, area),
            ).fetchall()
            if not row:
                raise _not_found()
        return {"rejected": len(row)}


def _pending_records(store: Store, user_id: str, area: str) -> list[dict[str, Any]]:
    with store.pool.connection() as c:
        return _pending(c, user_id, area)


def _area_payload_from_view(area: str, records: list[dict[str, Any]], view: AreaView) -> dict[str, Any]:
    proposals = []
    for record, outcome in zip(records, view.outcomes):
        proposals.append({
            "id": str(record["id"]), "note": record["note"], "method": record["method"], "path": record["path"],
            "ok": outcome.ok, "result": outcome.result, "changes": outcome.changes,
            "error": outcome.error, "message": outcome.message,
        })
    return {"area": area, "title": AREAS[area], "proposals": proposals, "changes": view.changes, "token": view.token}
