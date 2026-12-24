"""The App's data path: the rows of a module as stored (`GET /v1/{module}/rows`, as items_load gave them) and a change
set of rows (`POST /v1/{module}/ops`, as items_apply took it). The App keeps computing the change on the phone and shows
it at once; the backend checks that every row it is given is one it can read, then writes it like any other write
(one at a time per user, Idempotency-Key, X-PRP-Actor, change_log). Payloads are stored exactly as sent."""
from typing import Annotated, Any, Literal

from fastapi import Depends, FastAPI
from pydantic import BaseModel, ConfigDict, Field

from prp_backend import rows
from prp_backend.api_write import ApiError, WriteCall, Writer
from prp_backend.store import IdempotencyMismatch

Module = Literal["health", "mind"]
Kind = Annotated[str, Field(min_length=1, max_length=50)]
Id = Annotated[str, Field(min_length=1, max_length=200)]


class _Strict(BaseModel):
    model_config = ConfigDict(extra="forbid")


class RowKey(_Strict):
    kind: Kind
    id: Id


class RowIn(_Strict):
    kind: Kind
    id: Id
    date: str | None = None
    payload: Any


class SettingsBody(_Strict):
    """Display units; a field left out keeps its value."""
    unit: Literal["kg", "lb"] | None = None
    runUnit: Literal["km/h", "mph"] | None = None


class OpsBody(_Strict):
    """Every row of the `clear` kinds goes first, then `delete`, then `upsert`."""
    clear: list[Kind] = []
    delete: list[RowKey] = []
    upsert: list[RowIn] = []


def _kinds(module: str) -> set[str]:
    return set(rows.HEALTH_KINDS) | {"meta"} if module == "health" else set(rows.MIND_KINDS)


def to_ops(module: str, body: OpsBody) -> rows.Ops:
    known = _kinds(module)
    for k in [*body.clear, *(d.kind for d in body.delete), *(u.kind for u in body.upsert)]:
        if k not in known:
            raise ApiError(422, "invalid_input", f"不认识的数据类型：{k}")
    o = rows.Ops(clear=list(body.clear))
    for d in body.delete:
        o.remove(d.kind, d.id)
    for u in body.upsert:
        try:
            rows.decode(module, u.kind, u.id, u.payload)
        except Exception:  # noqa: BLE001
            what = "Health " if module == "health" else "一念"
            raise ApiError(422, "invalid_input", f"{what}数据读不出来（{u.kind}/{u.id}）") from None
        o.put(rows.Row(u.kind, u.id, u.date, u.payload))
    return o


def clear_summary(s: Any) -> str | None:
    """「训练 11 次 · 动作 20 个 · 超级组 4 个 · 餐 21 顿 · 食材 41 个 · 体重 3 条」; None when there is nothing to clear."""
    parts = [(len(s.sessions), "训练", "次"), (len(s.categories), "动作", "个"), (len(s.supersets), "超级组", "个"),
             (len(s.meals), "餐", "顿"), (len(s.ingredients), "食材", "个"), (len(s.weights), "体重", "条")]
    return " · ".join(f"{name} {n} {unit}" for n, name, unit in parts if n > 0) or None


def register(app: FastAPI, writer: Writer, current_user: Any) -> None:
    W = Annotated[WriteCall, Depends(writer.dependency(current_user))]
    U = Annotated[Any, Depends(current_user)]
    tag: list[Any] = ["App 数据"]

    @app.put("/v1/health/settings", summary="显示单位", tags=["Health"], description="unit：kg / lb；runUnit：km/h / mph。")
    def settings(body: SettingsBody, call: W) -> dict[str, Any]:
        o = rows.Ops()
        for k in ("unit", "runUnit"):
            if getattr(body, k) is not None:
                o.put(rows.Row("meta", k, None, getattr(body, k)))
        r = writer.store.command(call.user.id, "health", lambda stored: (o, None), actor=call.actor,
                                 fingerprint=writer.fingerprint(call, body), request_id=call.key, dry_run=call.dry_run)
        return {**r.body, "dryRun": r.dry_run, "replayed": r.replayed}

    @app.get("/v1/health/clear", summary="清除 Health 之前：会删除什么", tags=["Health"], description="没有可删的时 summary 为 null。")
    def clear_preview(user: U) -> dict[str, Any]:
        return {"summary": clear_summary(writer.state(user.id))}

    @app.post("/v1/health/clear", summary="清除 Health 数据", tags=["Health"],
              description="训练、动作库、饮食、食材、体重、模板、热量目标和餐次全部删除；单位设置保留。不能撤销。")
    def clear(call: W) -> dict[str, Any]:
        r = writer.store.command(call.user.id, "health", lambda stored: (rows.health_clear_all(), None), actor=call.actor,
                                 fingerprint=writer.fingerprint(call, None), request_id=call.key, dry_run=call.dry_run)
        return {**r.body, "dryRun": r.dry_run, "replayed": r.replayed}

    @app.get("/v1/{module}/rows", summary="一个模块的全部数据行", tags=tag,
             description="每行：kind、id、date、payload（App 写入时的 JSON）、version。")
    def get_rows(module: Module, user: U) -> list[dict[str, Any]]:
        return [{"kind": r.kind, "id": r.id, "date": r.date, "payload": r.payload, "version": r.version}
                for r in writer.store.load(user.id, module)]

    @app.post("/v1/{module}/ops", summary="写一组数据行", tags=tag,
              description="App 在手机上算好的改动：先清空 clear 的类型，再删 delete，再写 upsert。每行都要是后端读得懂的。")
    def post_ops(module: Module, body: OpsBody, call: W) -> dict[str, Any]:
        o = to_ops(module, body)
        fingerprint = writer.fingerprint(call, body)
        try:
            r = writer.store.command(call.user.id, module, lambda stored: (o, None), actor=call.actor, fingerprint=fingerprint,
                                     request_id=call.key, dry_run=call.dry_run)
        except IdempotencyMismatch as e:
            raise ApiError(422, "idempotency_key_reused", str(e)) from None
        return {**r.body, "dryRun": r.dry_run, "replayed": r.replayed}
