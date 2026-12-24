"""Shared by the rule parity tests: the golden state, setup rows, and turning results into the JSON Swift wrote.
The golden files are fixed fixtures now (the Swift generators were deleted on 2026-12-20)."""
import json
from pathlib import Path
from typing import Any, Callable

from prp_backend import rows
from prp_backend.health.model import RunDisplayUnit, WeightUnit
from prp_backend.health.rules.common import RuleError
from prp_backend.health.rules.fmt import TrainFormat
from prp_backend.health.state import HealthChanges, HealthState

GOLDEN = Path(__file__).parent / "golden"


def golden_rows() -> list[dict[str, Any]]:
    return [r for r in json.loads((GOLDEN / "rows.json").read_text()) if r["module"] == "health"]


def state_from(rs: list[dict[str, Any]]) -> HealthState:
    return rows.health_load(rs).state


def apply_rows(rs: list[dict[str, Any]], ops: dict[str, Any]) -> list[dict[str, Any]]:
    """What the database does with one change set (clear, delete, then upsert)."""
    out = [r for r in rs if r["kind"] not in ops["clear"]]
    gone = {(d["kind"], d["id"]) for d in ops["delete"]}
    out = [r for r in out if (r["kind"], r["id"]) not in gone]
    for u in ops["upsert"]:
        out = [r for r in out if (r["kind"], r["id"]) != (u["kind"], u["id"])] + [u]
    return out


def load(name: str) -> tuple[HealthState, list[dict[str, Any]]]:
    """A golden case file: a list of cases on the golden state, or {setup, cases} (setup rows applied first)."""
    g = json.loads((GOLDEN / name).read_text())
    rs = golden_rows()
    if isinstance(g, dict):
        for ops in g["setup"]:
            rs = apply_rows(rs, ops)
        return state_from(rs), g["cases"]
    return state_from(rs), g


def ops(c: HealthChanges, st: HealthState) -> dict[str, Any]:
    return rows.health_ops(c, st.applying(c)).json()


def result(f: Callable[[], Any], ok: Callable[[Any], Any]) -> dict[str, Any]:
    try:
        v = f()
    except RuleError as e:
        return {"error": e.message}
    return {"ok": ok(v)}


def fmt(a: dict[str, Any]) -> TrainFormat:
    f = a.get("format") or {}
    return TrainFormat(weightUnit=WeightUnit(f.get("weightUnit") or "kg"), runUnit=RunDisplayUnit(f.get("runUnit") or "km/h"),
                       timeZone=f.get("timeZone") or "Asia/Tokyo")
