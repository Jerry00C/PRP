"""The core of AI 提议 (prp_backend.agent) without HTTP routes: which writes have an area, and replaying an area's
proposals on an in-memory copy of the rows."""
import pytest
from fastapi.testclient import TestClient

from prp_backend.agent import PROPOSABLE, Call, Replayer, Sandbox, SandboxStore, SandboxVerifier, area_of
from prp_backend.api import create_app
from prp_backend.store import StoredRow
from test_api_write import GOLDEN, NOW

DINNER = "2026-11-26:dinner"
SWAP = f"/v1/health/meals/{DINNER}/replace-ingredient"


@pytest.fixture(scope="module")
def replayer():
    sb = Sandbox()
    app = create_app(store=SandboxStore(sb), verifier=SandboxVerifier(sb), clock=sb.clock, new_id=sb.new_id)
    return Replayer(sb, TestClient(app, raise_server_exceptions=False))


def base(module="health"):
    return [StoredRow(r["kind"], r["id"], r["date"], r["payload"], 1) for r in GOLDEN if r["module"] == module]


def call(id, method, path, body=None):
    return Call(id, method, path, body, "Asia/Tokyo", NOW)


def test_areas():
    assert area_of("POST", SWAP) == "diet"
    assert area_of("put", "/v1/health/targets/total") == "target"
    assert area_of("POST", "/v1/mind/entries") == "mind"
    for m, p in (("POST", "/v1/health/clear"), ("POST", "/v1/health/ops"), ("GET", "/v1/health/foods"),
                 ("DELETE", f"/v1/health/meals/{DINNER}"), ("POST", SWAP + "?dryRun=true"), ("POST", "/v1/health/meals/../clear"),
                 # the server decodes %2F, which would reach another route (here: delete a training record)
                 ("DELETE", "/v1/health/sessions/s_1%2Frecord"), ("DELETE", "/v1/health/sessions/s_1%252Frecord")):
        assert area_of(m, p) is None, (m, p)


def test_every_proposable_write_is_a_real_route(replayer):
    spec = replayer.client.app.openapi()["paths"]
    for m, p in PROPOSABLE:
        assert m.lower() in spec.get(p, {}), (m, p)


def test_stacked_calls_are_one_change_and_the_base_is_untouched(replayer):
    rows = base()
    v = replayer.view("u", "diet", rows, [call("a", "POST", SWAP, {"from": "beef", "to": "chicken"}),
                                          call("b", "POST", SWAP, {"from": "chicken", "to": "egg", "qty": 3})])
    assert [o.ok for o in v.outcomes] == [True, True], v.outcomes
    [c] = v.changes
    assert (c["kind"], c["id"], c["action"]) == ("meals", DINNER, "change")
    assert c["before"]["items"][0]["ingredientId"] == "beef" and c["after"]["items"][0]["ingredientId"] == "egg"
    assert rows == base()


def test_a_refused_call_is_skipped(replayer):
    v = replayer.view("u", "diet", base(), [call("a", "POST", SWAP, {"from": "tofu", "to": "chicken"}),
                                            call("b", "POST", "/v1/health/meals/2026-11-26:lunch/skip", {"skipped": True})])
    assert [(o.ok, o.message) for o in v.outcomes] == [(False, "这一餐里没有这个食材：tofu"), (True, None)]
    assert [c["id"] for c in v.changes] == ["2026-11-26:lunch"]


def test_replay_is_repeatable_and_new_ids_can_be_used(replayer):
    s = {"date": "2026-11-27", "type": "yoga", "title": "晨练", "plannedMin": 20}
    first = call("a", "POST", "/v1/health/sessions", s)
    sid = replayer.view("u", "train", base(), [first]).outcomes[0].result["sessionId"]
    calls = [first, call("b", "PUT", f"/v1/health/sessions/{sid}", {**s, "plannedMin": 30})]
    v, again = (replayer.view("u", "train", base(), calls) for _ in range(2))
    assert all(o.ok for o in v.outcomes), v.outcomes
    [c] = [c for c in v.changes if c["id"] == sid]
    assert c["action"] == "add" and c["after"]["plannedMin"] == 30
    assert v.token == again.token


def test_the_token_changes_when_a_touched_row_changed(replayer):
    calls = [call("a", "POST", SWAP, {"from": "beef", "to": "chicken"})]
    rows = base()
    old = replayer.view("u", "diet", rows, calls).token
    for r in rows:
        if r.id == DINNER:
            r.version = 2
    assert replayer.view("u", "diet", rows, calls).token != old


# MARK: the texts on the 「待确认」 page

def change(replayer, area, *calls, module="health"):
    v = replayer.view("u", area, base(module), [call(str(i), *c) for i, c in enumerate(calls)])
    assert all(o.ok for o in v.outcomes), v.outcomes
    return v.changes


def test_a_meal_change_reads_in_chinese(replayer):
    [c] = change(replayer, "diet", ("POST", SWAP, {"from": "beef", "to": "egg", "qty": 3}))
    assert c["label"] == "2026-11-26 Dinner"
    assert c["beforeLines"][0].endswith(" g") and c["afterLines"][0].endswith("3 个")
    assert c["beforeLines"][1:] == c["afterLines"][1:]                              # the other foods did not change
    [c] = change(replayer, "diet", ("POST", "/v1/health/meals/2026-11-26:lunch/skip", {"skipped": True}))
    assert c["afterLines"][0] == "不吃"


def test_targets_and_entries_read_in_chinese(replayer):
    [c] = change(replayer, "target", ("PUT", "/v1/health/targets/total", {"kcal": 2200, "protein": 160, "carb": 220, "fat": 70}))
    assert (c["kindName"], c["label"]) == ("总目标", "每天")
    assert c["beforeLines"] == ["2000 kcal · P 150.5 · C 200 · F 60"] and "P 160" in c["afterLines"][0]
    [c] = change(replayer, "mind", ("POST", "/v1/mind/entries", {"moodId": "calm", "text": "散步"}), module="mind")
    assert (c["action"], c["label"], c["beforeLines"], c["afterLines"]) == ("add", "2026-11-25", [], ["平静 · 09:53", "散步"])


def test_every_kind_of_row_can_be_described():
    from prp_backend.agent import KIND_NAMES
    from prp_backend.health.rules.fmt import TrainFormat
    from prp_backend.proposal_text import Describer
    for module in ("health", "mind"):
        rows = base(module)
        d = Describer(module, rows, TrainFormat())
        for r in rows:
            title, lines = d.describe(r.kind, r.id, r.payload)
            assert all(isinstance(x, str) and x for x in lines), (r.kind, r.id, lines)
            assert r.kind == "meta" or (title and r.kind in KIND_NAMES), (r.kind, r.id)


def test_a_crashing_proposal_does_not_hide_the_others(replayer, monkeypatch):
    real = replayer.client.request

    def request(method, path, **kw):
        if "replace-ingredient" in path:
            raise RuntimeError("boom")
        return real(method, path, **kw)
    monkeypatch.setattr(replayer.client, "request", request)
    v = replayer.view("u", "diet", base(), [call("a", "POST", SWAP, {"from": "beef", "to": "egg"}),
                                            call("b", "POST", "/v1/health/meals/2026-11-26:lunch/skip", {"skipped": True})])
    assert [(o.ok, o.message) for o in v.outcomes] == [(False, "执行出错"), (True, None)]
