"""AI 提议 → 用户确认 (migration 20261225000000).

An AI (MCP) signs in with an agent token (`prp_agent_…`). It may call the read routes in `AGENT_READS` and propose the
writes in `PROPOSABLE`; it can never write. A proposal is the write request itself (method, path, body), kept with the
time and time zone it was made in.

Proposals wait per area (训练 / 饮食 / 目标 / 一念). An area is shown, and approved, as one change: its pending proposals
are replayed in order, in a sandbox copy of the API that runs every rule on an in-memory copy of the user's rows. The
difference between the real rows and the replayed rows is what approving writes, as one change set. New records get
ids derived from the proposal id, so a replay gives the same ids the AI was told and later proposals can use them.

The preview carries a `token` (a hash of what would be written and of the versions it is based on). Approving with a
token that no longer matches means the data changed since the user looked: nothing is written and the new preview is
returned. A proposal that no longer works (the rule refuses it now) is skipped and marked `failed`.
Rows are never deleted, only marked.
"""
from __future__ import annotations

import hashlib
import json
import logging
import re
import secrets
import threading
from dataclasses import dataclass, field
from typing import Any

from fastapi.testclient import TestClient

from prp_backend.auth import User
from prp_backend.api_write import train_format
from prp_backend.proposal_text import Describer
from prp_backend.rows import Ops, Row
from prp_backend.store import CommandResult, Conflict, StoredRow

log = logging.getLogger("prp_backend")
Key = tuple[str, str]
TOKEN_PREFIX = "prp_agent_"

AREAS = {"train": "训练", "diet": "饮食", "target": "营养目标", "mind": "一念"}
AREA_MODULE = {"train": "health", "diet": "health", "target": "health", "mind": "mind"}

# (method, route) → area. Only these writes can be proposed (docs/backend/mcp-plan.md).
PROPOSABLE: dict[tuple[str, str], str] = {
    ("POST", "/v1/health/sessions"): "train",
    ("PUT", "/v1/health/sessions/{session_id}"): "train",
    ("DELETE", "/v1/health/sessions/{session_id}"): "train",
    ("POST", "/v1/health/workouts/{workout_id}/adjust"): "train",
    ("POST", "/v1/health/session-templates/{template_id}/apply"): "train",
    ("PUT", "/v1/health/sessions/{session_id}/record"): "train",
    ("POST", "/v1/health/sessions/{session_id}/yoga"): "train",
    ("POST", "/v1/health/categories/{category_id}/variants"): "train",
    ("POST", "/v1/health/meals/{meal_id}/log"): "diet",
    ("POST", "/v1/health/meals/{meal_id}/undo"): "diet",
    ("POST", "/v1/health/meals/{meal_id}/skip"): "diet",
    ("POST", "/v1/health/meals/{meal_id}/replace-ingredient"): "diet",
    ("PUT", "/v1/health/meals/{meal_id}"): "diet",
    ("PUT", "/v1/health/days/{date}/plan"): "diet",
    ("POST", "/v1/health/foods"): "diet",
    ("PUT", "/v1/health/foods/{food_id}"): "diet",
    ("POST", "/v1/health/diet-templates/{template_id}/apply"): "diet",
    ("PUT", "/v1/health/targets/total"): "target",
    ("PUT", "/v1/health/targets/days/{date}"): "target",
    ("DELETE", "/v1/health/targets/days/{date}"): "target",
    ("POST", "/v1/mind/entries"): "mind",
    ("PUT", "/v1/mind/entries/{entry_id}"): "mind",
}

# What an agent token may call besides proposing.
AGENT_READS: set[tuple[str, str]] = {
    ("GET", p) for p in (
        "/v1/mind/screen", "/v1/mind/entries/{entry_id}",
        "/v1/health/pages/train", "/v1/health/pages/diet",
        "/v1/health/sessions/{session_id}/draft", "/v1/health/sessions/{session_id}/record",
        "/v1/health/sessions/{session_id}/detail", "/v1/health/templates", "/v1/health/library",
        "/v1/health/days/{date}/diet", "/v1/health/days/{date}/plan", "/v1/health/foods", "/v1/health/targets/week",
        "/v1/health/history/training", "/v1/health/history/meals",
        "/v1/health/exercises/{exercise_id}/history", "/v1/health/exercises/{exercise_id}/last-best",
        "/v1/proposals", "/v1/proposals/history",
    )
} | {("POST", "/v1/health/macro"), ("POST", "/v1/proposals")}


def agent_allowed(method: str, route: str) -> bool:
    return (method.upper(), route) in AGENT_READS


def _pattern(route: str) -> re.Pattern[str]:
    return re.compile("^" + re.sub(r"\\\{[^}]+\\\}", "[^/?#]+", re.escape(route)) + "$")


_PROPOSABLE = [(m, _pattern(r), a) for (m, r), a in PROPOSABLE.items()]


def area_of(method: str, path: str) -> str | None:
    """The area of a proposable write, or None. No percent-encoding: the server decodes it, so `x%2Frecord` would match
    `{session_id}` here and then reach another route."""
    if ".." in path or "%" in path:
        return None
    m = method.upper()
    return next((a for mm, p, a in _PROPOSABLE if mm == m and p.match(path)), None)


# MARK: what the user sees

KIND_NAMES = {
    "sessions": "训练", "workouts": "训练动作", "categories": "动作", "exercises": "动作变体", "supersets": "超级组",
    "meals": "餐", "ingredients": "食物", "day_targets": "某天目标", "weights": "体重",
    "session_templates": "训练模板", "meal_templates": "一餐模板", "day_templates": "一天模板", "week_templates": "一周模板",
    "macro_week_templates": "一周热量模板", "entries": "一念记录", "moods": "心情",
}
META_NAMES = {"macroTarget": "总目标", "mealTypes": "餐次"}
HIDDEN = {("meta", "manualDietDays")}  # bookkeeping that follows a meal change; written, not listed


@dataclass
class Outcome:
    id: str
    ok: bool
    status: int
    result: Any = None
    changes: Any = None
    error: str | None = None
    message: str | None = None
    details: Any = None


@dataclass
class AreaView:
    area: str
    outcomes: list[Outcome]
    ops: Ops
    changes: list[dict[str, Any]]
    token: str


# MARK: the sandbox

class Sandbox:
    """In-memory rows of one user while one area is replayed. Used by one replay at a time (`lock`)."""

    def __init__(self) -> None:
        self.lock = threading.Lock()
        self.user_id = ""
        self.rows: dict[str, dict[Key, StoredRow]] = {}
        self.epoch = 0.0
        self.seed = ""
        self.count = 0

    def clock(self) -> float:
        return self.epoch

    def new_id(self, kind: str) -> str:
        self.count += 1
        h = hashlib.sha256(f"{self.seed}:{self.count}".encode()).hexdigest()[:12]
        return f"{kind.rstrip('0123456789')}_{h}"

    def sorted(self, module: str) -> list[StoredRow]:
        return [self.rows.setdefault(module, {})[k] for k in sorted(self.rows.setdefault(module, {}))]

    def apply(self, module: str, ops: Ops) -> dict[Key, int]:
        rows = self.rows.setdefault(module, {})
        for k in [k for k in rows if k[0] in ops.clear]:
            del rows[k]
        for k in ops.delete:
            rows.pop(k, None)
        versions = {}
        for r in ops.upsert:
            old = rows.get((r.kind, r.id))
            v = old.version + 1 if old else 1
            rows[(r.kind, r.id)] = StoredRow(r.kind, r.id, r.date, r.payload, v)
            versions[(r.kind, r.id)] = v
        return versions


class SandboxStore:
    """What the API needs of `Store`, on the sandbox rows; nothing reaches the database."""

    def __init__(self, sb: Sandbox):
        self.sb = sb

    def load(self, user_id: str, module: str) -> list[StoredRow]:
        return self.sb.sorted(module)

    def find_request(self, user_id: str, request_id: str) -> Any:
        return None

    def command(self, user_id: str, module: str, run: Any, *, actor: str, fingerprint: str,
                request_id: str | None = None, expect: dict[Key, int | None] | None = None,
                dry_run: bool = False) -> CommandResult:
        rows = self.sb.sorted(module)
        ops, result = run(rows)
        current = {(r.kind, r.id): r.version for r in rows}
        changed = sorted(k for k, v in (expect or {}).items() if current.get(k) != v)
        if changed:
            raise Conflict(changed, {k: current.get(k) for k in changed})
        body: dict[str, Any] = {"result": result, "changes": ops.json()}
        if dry_run:
            body["versions"] = {}
            return CommandResult(body=body, dry_run=True)
        versions = self.sb.apply(module, ops)
        body["versions"] = {f"{k}/{i}": v for (k, i), v in sorted(versions.items())}
        return CommandResult(body=body)

    def apply(self, *a: Any, **kw: Any) -> Any:
        raise RuntimeError("not available in a proposal")


class SandboxVerifier:
    def __init__(self, sb: Sandbox):
        self.sb = sb

    def verify(self, token: str) -> User:
        return User(id=self.sb.user_id, email=None)


@dataclass
class Call:
    """One proposal as it is replayed."""
    id: str
    method: str
    path: str
    body: Any
    tz: str
    epoch: float


@dataclass
class Replayer:
    sb: Sandbox
    client: TestClient = field(repr=False)

    def replay(self, user_id: str, module: str, base: list[StoredRow], calls: list[Call]) -> tuple[list[Outcome], dict[Key, StoredRow]]:
        """Runs `calls` in order on a copy of `base`; a call the API refuses leaves the rows as they were."""
        with self.sb.lock:
            self.sb.user_id = user_id
            self.sb.rows = {module: {(r.kind, r.id): r for r in base}}
            out = []
            for c in calls:
                self.sb.epoch, self.sb.seed, self.sb.count = c.epoch, c.id, 0
                kept = dict(self.sb.rows[module])
                try:
                    r = self.client.request(c.method, c.path, json=c.body,
                                            headers={"Authorization": "Bearer sandbox", "X-Time-Zone": c.tz})
                    data = r.json()
                except Exception:  # noqa: BLE001  one proposal that crashes must not hide the whole area
                    log.exception("proposal %s could not run", c.id)
                    self.sb.rows[module] = kept
                    out.append(Outcome(c.id, False, 500, error="failed", message="执行出错"))
                    continue
                if r.status_code == 200:
                    out.append(Outcome(c.id, True, 200, data.get("result"), data.get("changes")))
                else:
                    self.sb.rows[module] = kept
                    out.append(Outcome(c.id, False, r.status_code, error=data.get("error", "failed"),
                                       message=data.get("message", "执行出错"), details=data.get("details")))
            return out, dict(self.sb.rows[module])

    def view(self, user_id: str, area: str, base: list[StoredRow], calls: list[Call]) -> AreaView:
        outcomes, final = self.replay(user_id, AREA_MODULE[area], base, calls)
        module = AREA_MODULE[area]
        before = {(r.kind, r.id): r for r in base}
        prefs = {r.id: r.payload for r in base if r.kind == "meta" and isinstance(r.payload, str)}
        fmt = train_format(prefs, calls[-1].tz if calls else "Asia/Tokyo")
        old, new = Describer(module, base, fmt), Describer(module, list(final.values()), fmt)
        ops = Ops()
        changes = []
        for k in sorted(set(before) | set(final)):
            b, a = before.get(k), final.get(k)
            if a is not None and (b is None or (b.date, b.payload) != (a.date, a.payload)):
                ops.put(Row(a.kind, a.id, a.date, a.payload))
                action = "add" if b is None else "change"
            elif a is None and b is not None:
                ops.remove(*k)
                action = "delete"
            else:
                continue
            if k in HIDDEN:
                continue
            kind, id = k
            was = old.describe(kind, id, b.payload) if b else None
            now = new.describe(kind, id, a.payload) if a else None
            lines = (was[1] if was else [], now[1] if now else [])
            if was and now and was == now:
                lines[1].append("其他细节有改动")                    # never look unchanged when something is written
            changes.append({"kind": kind, "id": id, "action": action,
                            "kindName": META_NAMES.get(id, id) if kind == "meta" else KIND_NAMES.get(kind, kind),
                            "label": (now or was)[0] or id, "beforeLines": lines[0], "afterLines": lines[1],
                            "before": b.payload if b else None, "after": a.payload if a else None})
        touched = sorted({(r.kind, r.id) for r in ops.upsert} | set(ops.delete))
        token = hashlib.sha256(json.dumps({
            "ok": [o.id for o in outcomes if o.ok], "failed": [o.id for o in outcomes if not o.ok], "ops": ops.json(),
            "versions": [[k, i, before[(k, i)].version if (k, i) in before else None] for k, i in touched],
        }, sort_keys=True, ensure_ascii=False).encode()).hexdigest()[:32]
        return AreaView(area, outcomes, ops, changes, token)


# MARK: tokens

def new_token() -> tuple[str, str]:
    """(token shown once, its hash kept)."""
    t = TOKEN_PREFIX + secrets.token_urlsafe(32)
    return t, token_hash(t)


def token_hash(t: str) -> str:
    return hashlib.sha256(t.encode()).hexdigest()
