"""Writes src/prp_mcp/tools.json from the backend's own routes, so names, fields and texts never drift.
Run with the backend's environment: `cd backend && uv run python ../mcp/scripts/gen_tools.py`
(backend/tests/test_mcp.py fails when the file is out of date)."""
import json
from pathlib import Path
from typing import Any

from prp_backend.agent import AREAS, PROPOSABLE, Sandbox, SandboxStore, SandboxVerifier
from prp_backend.api import create_app

OUT = Path(__file__).resolve().parents[1] / "src" / "prp_mcp" / "tools.json"
H, M = "/v1/health", "/v1/mind"

READS = {
    "get_training_page": ("GET", f"{H}/pages/train"),
    "get_diet_page": ("GET", f"{H}/pages/diet"),
    "get_day_diet": ("GET", f"{H}/days/{{date}}/diet"),
    "get_day_plan_draft": ("GET", f"{H}/days/{{date}}/plan"),
    "get_week_targets": ("GET", f"{H}/targets/week"),
    "list_foods": ("GET", f"{H}/foods"),
    "compute_macros": ("POST", f"{H}/macro"),
    "list_exercises": ("GET", f"{H}/library"),
    "get_exercise_history": ("GET", f"{H}/exercises/{{exercise_id}}/history"),
    "get_exercise_best": ("GET", f"{H}/exercises/{{exercise_id}}/last-best"),
    "list_templates": ("GET", f"{H}/templates"),
    "get_session_draft": ("GET", f"{H}/sessions/{{session_id}}/draft"),
    "get_session_detail": ("GET", f"{H}/sessions/{{session_id}}/detail"),
    "get_session_record": ("GET", f"{H}/sessions/{{session_id}}/record"),
    "get_training_history": ("GET", f"{H}/history/training"),
    "get_meal_history": ("GET", f"{H}/history/meals"),
    "get_mind": ("GET", f"{M}/screen"),
    "get_mind_entry": ("GET", f"{M}/entries/{{entry_id}}"),
}
WRITES = {
    "propose_new_session": ("POST", f"{H}/sessions"),
    "propose_edit_session": ("PUT", f"{H}/sessions/{{session_id}}"),
    "propose_delete_session": ("DELETE", f"{H}/sessions/{{session_id}}"),
    "propose_adjust_exercise": ("POST", f"{H}/workouts/{{workout_id}}/adjust"),
    "propose_apply_session_template": ("POST", f"{H}/session-templates/{{template_id}}/apply"),
    "propose_edit_record": ("PUT", f"{H}/sessions/{{session_id}}/record"),
    "propose_yoga_record": ("POST", f"{H}/sessions/{{session_id}}/yoga"),
    "propose_new_variant": ("POST", f"{H}/categories/{{category_id}}/variants"),
    "propose_log_meal": ("POST", f"{H}/meals/{{meal_id}}/log"),
    "propose_undo_meal": ("POST", f"{H}/meals/{{meal_id}}/undo"),
    "propose_skip_meal": ("POST", f"{H}/meals/{{meal_id}}/skip"),
    "propose_replace_ingredient": ("POST", f"{H}/meals/{{meal_id}}/replace-ingredient"),
    "propose_edit_meal": ("PUT", f"{H}/meals/{{meal_id}}"),
    "propose_day_plan": ("PUT", f"{H}/days/{{date}}/plan"),
    "propose_new_food": ("POST", f"{H}/foods"),
    "propose_edit_food": ("PUT", f"{H}/foods/{{food_id}}"),
    "propose_apply_diet_template": ("POST", f"{H}/diet-templates/{{template_id}}/apply"),
    "propose_total_target": ("PUT", f"{H}/targets/total"),
    "propose_day_target": ("PUT", f"{H}/targets/days/{{date}}"),
    "propose_remove_day_target": ("DELETE", f"{H}/targets/days/{{date}}"),
    "propose_mind_entry": ("POST", f"{M}/entries"),
    "propose_edit_mind_entry": ("PUT", f"{M}/entries/{{entry_id}}"),
}
HINTS = {
    "propose_day_plan": "先用 get_day_plan_draft 取草稿，改好后去掉 date 放进 body。",
    "propose_edit_session": "先用 get_session_draft 取草稿，改好后去掉 id 放进 body。",
    "propose_edit_record": "先用 get_session_record 取草稿，改好后去掉 sessionId 放进 body。",
}


def inline(x: Any, defs: dict[str, Any]) -> Any:
    """The schema with every $ref replaced; `expect` (row versions) left out: approving checks that itself."""
    if isinstance(x, list):
        return [inline(v, defs) for v in x]
    if not isinstance(x, dict):
        return x
    if "$ref" in x:
        rest = {k: v for k, v in x.items() if k != "$ref"}
        return {**inline(defs[x["$ref"].rsplit("/", 1)[1]], defs), **rest}
    out = {}
    for k, v in x.items():
        if k == "properties":
            out[k] = {n: inline(s, defs) for n, s in v.items() if n != "expect"}
        elif not (k == "title" and isinstance(v, str)):
            out[k] = inline(v, defs)
    return out


def tool(name: str, method: str, path: str, spec: dict[str, Any], proposes: bool) -> dict[str, Any]:
    op, defs = spec["paths"][path][method.lower()], spec["components"]["schemas"]
    props: dict[str, Any] = {}
    required = []
    for p in op.get("parameters", []):
        if p["in"] == "header" or p["name"] == "dryRun":
            continue
        s = inline(p["schema"], defs)
        props[p["name"]] = {**s, **({"description": p["description"]} if p.get("description") else {})}
        if p.get("required"):
            required.append(p["name"])
    body = op.get("requestBody", {}).get("content", {}).get("application/json", {}).get("schema")
    if body and "$ref" in body:                                    # a body that may be left out has nothing to say
        props["body"] = inline(body, defs)
        required.append("body")
    text = f"{op['summary']}。{op.get('description', '')}"
    out = {"name": name, "method": method, "path": path, "proposes": proposes}
    if proposes:
        props["reason"] = {"type": "string", "minLength": 1, "description": "一句中文，告诉用户为什么这样改；会显示在确认页面上"}
        required.append("reason")
        out["area"] = AREAS[PROPOSABLE[(method, path)]]
        text += f" {HINTS.get(name, '')}【只是提议：用户在 App「待确认」的{out['area']}里确认后才生效】"
    return {**out, "description": text.strip(),
            "inputSchema": {"type": "object", "properties": props, "required": required, "additionalProperties": False}}


def build() -> list[dict[str, Any]]:
    sb = Sandbox()
    spec = create_app(SandboxStore(sb), SandboxVerifier(sb), _register_agent=False).openapi()
    return [tool(n, *r, spec, False) for n, r in READS.items()] + [tool(n, *r, spec, True) for n, r in WRITES.items()]


def text() -> str:
    return json.dumps(build(), ensure_ascii=False, indent=1) + "\n"


if __name__ == "__main__":
    OUT.write_text(text())
    print(f"{OUT}: {len(build())} tools")
