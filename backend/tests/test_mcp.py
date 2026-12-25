"""The MCP tools (mcp/) against the real API: the tool list matches the routes, reads work with an agent token, and
changes only become proposals."""
import importlib.util
import json
import sys
from pathlib import Path

import pytest

from test_api_agent import DINNER, items, pending, seeded, token  # noqa: F401
from test_api_write import client, h, store  # noqa: F401

MCP = Path(__file__).resolve().parents[2] / "mcp"
sys.path.insert(0, str(MCP / "src"))
from prp_mcp.client import ALL, PRP, ToolError  # noqa: E402


def generator():
    spec = importlib.util.spec_from_file_location("gen_tools", MCP / "scripts" / "gen_tools.py")
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def test_tools_match_the_routes():
    from prp_backend.agent import AGENT_READS, PROPOSABLE
    g = generator()
    assert g.OUT.read_text() == g.text(), "运行：cd backend && uv run python ../mcp/scripts/gen_tools.py"
    assert set(g.WRITES.values()) == set(PROPOSABLE) and set(g.READS.values()) <= AGENT_READS


@pytest.fixture()
def prp(client, seeded):  # noqa: F811
    return PRP(client, token(client, seeded)["token"], "Asia/Tokyo")


def test_every_read_tool_works(prp, client, seeded):  # noqa: F811
    st = client.get("/v1/health/state", headers=h(seeded)).json()["state"]
    done = next(s["id"] for s in st["sessions"] if s.get("status") == "done" and s["type"] == "weight")
    entry = client.get("/v1/mind/state", headers=h(seeded)).json()["state"]["entries"][0]["id"]
    args = {"get_day_diet": {"date": "2026-11-26"}, "get_day_plan_draft": {"date": "2026-11-26"}, "get_week_targets": {"start": "2026-11-23"},
            "compute_macros": {"body": {"items": [{"ingredientId": "beef", "qty": 100}]}},
            "get_exercise_history": {"exercise_id": st["exercises"][0]["id"]}, "get_exercise_best": {"exercise_id": st["exercises"][0]["id"]},
            "get_session_draft": {"session_id": "s_1126_1"}, "get_session_detail": {"session_id": done},
            "get_session_record": {"session_id": done}, "get_mind_entry": {"entry_id": entry}}
    for t in ALL.values():
        if not t["proposes"]:
            prp.call(t["name"], args.get(t["name"], {}))


def test_changes_become_proposals(prp, client, store, seeded):  # noqa: F811
    r = prp.call("propose_replace_ingredient", {"meal_id": DINNER, "body": {"from": "beef", "to": "chicken"}, "reason": "少吃红肉"})
    assert r["area"] == "饮食" and "还没有变" in r["status"]
    plan = prp.call("get_day_plan_draft", {"date": "2026-11-27"})
    plan.pop("date")
    prp.call("propose_day_plan", {"date": "2026-11-27", "body": plan, "reason": "照旧"})
    draft = prp.call("get_session_draft", {"session_id": "s_1126_1"})
    draft.pop("id")
    body = {k: v for k, v in {**draft, "plannedMin": "30"}.items() if k in ALL["propose_edit_session"]["inputSchema"]["properties"]["body"]["properties"]}
    prp.call("propose_edit_session", {"session_id": "s_1126_1", "body": body, "reason": "时间不够"})
    assert items(store, seeded, "meals", DINNER)["items"][0]["ingredientId"] == "beef"
    a = pending(client, seeded)
    assert set(a) == {"diet", "train"} and [p["note"] for p in a["diet"]["proposals"]] == ["少吃红肉", "照旧"]
    assert json.dumps(prp.call("list_pending_proposals", {}), ensure_ascii=False).count("少吃红肉") == 1


def test_refusals_reach_the_ai(prp):
    with pytest.raises(ToolError, match="这一餐里没有这个食材：tofu"):
        prp.call("propose_replace_ingredient", {"meal_id": DINNER, "body": {"from": "tofu", "to": "chicken"}, "reason": "x"})
    with pytest.raises(ToolError, match="请求内容不对"):
        prp.call("propose_total_target", {"body": {"kcal": "x"}, "reason": "x"})
    prp.key = "prp_agent_nope"
    with pytest.raises(ToolError, match="密钥无效"):
        prp.call("get_mind", {})
