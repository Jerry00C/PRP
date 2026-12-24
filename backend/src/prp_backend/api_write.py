"""The one path every API write takes. A route reads its body, then calls `Writer.run(module, body, rule)`; `rule`
gets the user's current state and a `Now` and returns (change set, result). Around it:

- `Idempotency-Key` header: the same key runs once; a repeat returns the first answer (`replayed: true`); the key with
  another request is refused.
- `expect` in the body: `{"kind/id": version}` (null = must not exist). A row changed since → 409, nothing written.
- `?dryRun=true`: the answer as it would be, plus the rows `before`, nothing saved.
- `X-PRP-Actor`: `user` (default) or `ai`, kept in change_log with the request id.
- `X-Time-Zone`: the user's IANA time zone (default Asia/Tokyo) for 「今天」 and time stamps.

The answer: `{result, changes, versions: {"kind/id": version}, dryRun, replayed}` (+ `before` on a dry run).
"""
import dataclasses
import datetime as _dt
import hashlib
import json
import typing
import uuid
from dataclasses import dataclass
from typing import Annotated, Any, Callable
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from fastapi import Depends, Header, Query, Request
from pydantic import BaseModel, ConfigDict, Field, create_model

from prp_backend import rows
from prp_backend.auth import User
from prp_backend.health import exchange
from prp_backend.health.rules import dates
from prp_backend.health.model import RunDisplayUnit, WeightUnit
from prp_backend.health.rules.common import RuleError
from prp_backend.health.rules.fmt import TrainFormat
from prp_backend.health.state import HealthChanges, HealthState
from prp_backend.mind.rules import MindError
from prp_backend.mind.state import MindChanges, MindState
from prp_backend.store import IdempotencyMismatch, Store


class ApiError(Exception):
    def __init__(self, status: int, error: str, message: str, **extra: Any):
        super().__init__(message)
        self.status, self.error, self.message, self.extra = status, error, message, extra


class WriteBody(BaseModel):
    """Fields every write accepts. Unknown fields are refused, so a typo is not silently ignored."""
    model_config = ConfigDict(extra="forbid")
    expect: dict[str, int | None] | None = None


def body_of(dc: type, title: str, doc: str = "", skip: tuple[str, ...] = (), path: tuple[str, ...] = (),
            extra: dict[str, Any] | None = None) -> type[WriteBody]:
    """A write body with the fields of a rule's draft dataclass (same names, as the App sends them), plus `expect`
    and any `extra` fields given as (type, Field). `path` fields come from the URL: optional in the body, and when
    given they must match (see `to_draft`)."""
    hints = typing.get_type_hints(dc)
    fields: dict[str, Any] = {}
    for f in dataclasses.fields(dc):
        if f.name in skip:
            continue
        if f.name in path:
            fields[f.name] = (hints[f.name] | None, Field(None, description="可不填；填了要和网址里的一致"))
            continue
        if f.default is not dataclasses.MISSING:
            fields[f.name] = (hints[f.name], Field(f.default))
        elif f.default_factory is not dataclasses.MISSING:
            fields[f.name] = (hints[f.name], Field(default_factory=f.default_factory))
        elif type(None) in typing.get_args(hints[f.name]):
            fields[f.name] = (hints[f.name], Field(None))             # Swift leaves nil out of its JSON
        else:
            fields[f.name] = (hints[f.name], ...)
    fields.update(extra or {})
    return create_model(title, __base__=WriteBody, __doc__=doc or dc.__doc__, **fields)


def to_draft(dc: type, body: BaseModel, **path: Any) -> Any:
    """The draft dataclass back from a body made by `body_of`; `path` values (from the URL) win, and a different
    value for them in the body is refused."""
    for k, v in path.items():
        given = getattr(body, k, None)
        if given is not None and given != v:
            raise ApiError(422, "invalid_input", f"{k} 和网址里的不一致：{given} ≠ {v}")
    names = {f.name for f in dataclasses.fields(dc)}
    return dc(**{**{k: getattr(body, k) for k in type(body).model_fields if k in names}, **path})


def default_new_id(kind: str) -> str:
    return f"{kind.rstrip('0123456789')}_{uuid.uuid4().hex[:12]}"


@dataclass
class Now:
    epoch: float  # seconds since 1970
    tz: str
    today: str  # in `tz`
    new_id: Callable[[str], str]
    format: TrainFormat = dataclasses.field(default_factory=TrainFormat)  # the user's display units (Health)

    @property
    def stamp(self) -> str:
        """「2026-11-25T09:53:20+09:00」."""
        from prp_backend.health.rules.diet import timestamp
        return timestamp(self.epoch, self.tz)


@dataclass
class WriteCall:
    """The parts of a write request that are not its body."""
    user: User
    request: Request
    dry_run: bool
    key: str | None
    tz: str
    actor: str


def _expect(e: dict[str, int | None] | None) -> dict[tuple[str, str], int | None]:
    out = {}
    for k, v in (e or {}).items():
        kind, sep, id_ = k.partition("/")
        if not sep or not kind or not id_:
            raise ApiError(422, "invalid_input", f"expect 的键要写成 kind/id，例如 sessions/s_1：{k}")
        out[(kind, id_)] = v
    return out


def _check_tz(tz: str) -> str:
    try:
        ZoneInfo(tz)
    except (ZoneInfoNotFoundError, ValueError):
        raise ApiError(422, "invalid_input", "X-Time-Zone 不是有效的时区（例如 Asia/Tokyo）") from None
    return tz


def _without_same(ops: rows.Ops, stored: list[Any]) -> rows.Ops:
    """Drops upserts that would write a row exactly as it is, so only real changes get a new version."""
    current = {(r.kind, r.id): (r.date, r.payload) for r in stored}
    keep = [u for u in ops.upsert if u.kind in ops.clear or current.get((u.kind, u.id)) != (u.date, u.payload)]
    return rows.Ops(clear=ops.clear, delete=ops.delete, upsert=keep)


def train_format(prefs: dict[str, str], tz: str) -> TrainFormat:
    """Display units as the App keeps them (meta/unit, meta/runUnit); unknown values → the defaults."""
    w = prefs.get("unit")
    r = prefs.get("runUnit")
    return TrainFormat(weightUnit=WeightUnit(w) if w in {u.value for u in WeightUnit} else WeightUnit.kg,
                       runUnit=RunDisplayUnit(r) if r in {u.value for u in RunDisplayUnit} else RunDisplayUnit.kmh,
                       timeZone=tz)


class Writer:
    def __init__(self, store: Store, clock: Callable[[], float], new_id: Callable[[str], str]):
        self.store, self.clock, self.new_id = store, clock, new_id

    def loaded(self, user_id: str) -> rows.LoadedHealth:
        stored = self.store.load(user_id, "health")
        return rows.health_load([{"kind": r.kind, "id": r.id, "payload": r.payload} for r in stored])

    def state(self, user_id: str) -> HealthState:
        """The user's Health state, for read routes."""
        return self.loaded(user_id).state

    def read(self, user_id: str, tz: str) -> tuple[HealthState, TrainFormat]:
        """State + display units, for read routes that format numbers."""
        h = self.loaded(user_id)
        return h.state, train_format(h.prefs, _check_tz(tz))

    def now(self, tz: str) -> Now:
        e = self.clock()
        return Now(e, tz, dates.today(tz, _dt.datetime.fromtimestamp(e, _dt.timezone.utc)), self.new_id)

    def dependency(self, current_user: Callable[..., User]) -> Any:
        def call(request: Request, user: Annotated[User, Depends(current_user)],
                 dry_run: Annotated[bool, Query(alias="dryRun", description="true：只预览改动（含改前的记录），不保存")] = False,
                 key: Annotated[str | None, Header(alias="Idempotency-Key", description="同一个 key 只执行一次，重复请求返回第一次的结果")] = None,
                 tz: Annotated[str, Header(alias="X-Time-Zone", description="用户所在时区，用来算「今天」和时间戳")] = "Asia/Tokyo",
                 actor: Annotated[str, Header(alias="X-PRP-Actor", description="谁发起的：user 或 ai，写进修改记录")] = "user",
                 ) -> WriteCall:
            if actor not in ("user", "ai"):
                raise ApiError(422, "invalid_input", "X-PRP-Actor 只能是 user 或 ai")
            if key is not None and not 1 <= len(key) <= 200:
                raise ApiError(422, "invalid_input", "Idempotency-Key 需为 1–200 个字符")
            return WriteCall(user, request, dry_run, key, _check_tz(tz), actor)
        return call

    @staticmethod
    def fingerprint(call: WriteCall, body: BaseModel | None) -> str:
        """What a request asked for: method, path and body. The same Idempotency-Key with another one is refused."""
        content = body.model_dump(mode="json") if body is not None else None
        return hashlib.sha256(json.dumps([call.request.method, call.request.url.path, content],
                                         sort_keys=True, ensure_ascii=False).encode()).hexdigest()

    def run(self, call: WriteCall, module: str, body: WriteBody | None,
            rule: Callable[[Any, Now], tuple[Any, Any]]) -> dict[str, Any]:
        """Runs `rule(state, now)` → (HealthChanges | MindChanges, result) as one write of `module`."""
        now = self.now(call.tz)
        fingerprint = self.fingerprint(call, body)

        def run_rows(stored: list[Any]) -> tuple[rows.Ops, Any]:
            data = [{"kind": r.kind, "id": r.id, "payload": r.payload} for r in stored]
            if module == "health":
                h = rows.health_load(data)
                st: HealthState = h.state
                now.format = train_format(h.prefs, call.tz)
                c, result = rule(st, now)
                assert isinstance(c, HealthChanges)
                ops = rows.health_ops(c, st.applying(c))
            else:
                ms: MindState = rows.mind_load(data)
                c, result = rule(ms, now)
                assert isinstance(c, MindChanges)
                ops = rows.mind_ops(c)
            return _without_same(ops, stored), result
        try:
            r = self.store.command(call.user.id, module, run_rows, actor=call.actor, fingerprint=fingerprint,
                                   request_id=call.key, expect=_expect(body.expect if body else None), dry_run=call.dry_run)
        except (RuleError, MindError) as e:
            raise ApiError(422, "refused", e.message) from None
        except exchange.ImportError as e:
            raise ApiError(422, "invalid_file", e.message, missing=e.missing, ids=e.ids) from None
        except IdempotencyMismatch as e:
            raise ApiError(422, "idempotency_key_reused", str(e)) from None
        return {**r.body, "dryRun": r.dry_run, "replayed": r.replayed}
