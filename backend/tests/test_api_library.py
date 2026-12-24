"""Plan adjustments (只改这次 / 改动作库 / 超级组) and the 动作库 (categories, variants, supersets). The forms are a union,
told apart by `kind`: setsReps, timed, runRows (adjusting a run: one row per existing segment) and runLines (a new
run variant, one segment per line)."""
import pytest

from test_api_write import client, h, seed, state, store  # noqa: F401  (fixtures)


@pytest.fixture()
def seeded(client, store, user):  # noqa: F811
    seed(store, user, "health")
    return client


def ok(r):
    assert r.status_code == 200, r.json()
    return r.json()


def refused(r, msg):
    assert r.status_code == 422 and r.json() == {"error": "refused", "message": msg}, r.json()


def by_id(st, kind, id):
    return next((x for x in st["state"][kind] if x["id"] == id), None)


# MARK: 调整

def test_adjust_only_this_copies_the_variant(seeded, user):
    f = ok(seeded.get("/v1/health/workouts/s_1126_1_w0/adjust", headers=h(user)))
    assert f["variantId"] == "ex_squat_3x5" and f["form"]["kind"] == "setsReps" and f["form"]["sets"] == 3
    form = {**f["form"], "sets": 4}
    r = ok(seeded.post("/v1/health/workouts/s_1126_1_w0/adjust", json={"scope": "thisOnly", "form": form}, headers=h(user)))
    assert r["result"] == {"exerciseId": "ex_new1"}
    st = state(seeded, user)
    x = by_id(st, "exercises", "ex_new1")
    assert x["setting"]["sets"] == 4 and x["name"].startswith("3×5 @ RIR 3 · ")
    assert by_id(st, "workouts", "s_1126_1_w0")["exerciseId"] == "ex_new1"
    assert by_id(st, "sessions", "s_1126_1")["editedManually"] is True
    assert by_id(st, "exercises", "ex_squat_3x5")["setting"]["sets"] == 3       # the library is untouched


def test_adjust_library_changes_the_variant(seeded, user):
    form = {"kind": "setsReps", "sets": 4, "reps": 8, "weightKg": 80, "rir": 3, "rirMin": 2, "restSec": 120}
    r = ok(seeded.post("/v1/health/workouts/s_1126_1_w1/adjust", json={"scope": "library", "form": form}, headers=h(user)))
    assert r["result"] == {"exerciseId": "ex_rdl_3x8"}
    s = by_id(state(seeded, user), "exercises", "ex_rdl_3x8")["setting"]
    assert (s["sets"], s["weightKg"], s["restSec"]) == (4, 80, 120)


def test_adjust_a_run_keeps_its_segments(seeded, user):
    f = ok(seeded.get("/v1/health/workouts/s_1123_0_w0/adjust", headers=h(user)))["form"]
    assert f["kind"] == "runRows" and f["rows"]
    f["rows"][0]["speed"] = "9"
    ok(seeded.post("/v1/health/workouts/s_1123_0_w0/adjust", json={"scope": "library", "form": f}, headers=h(user)))
    assert by_id(state(seeded, user), "exercises", "rx_z2_30")["setting"]["segments"][0]["speedKmh"] == 9
    refused(seeded.post("/v1/health/workouts/s_1123_0_w0/adjust",
                        json={"scope": "library", "form": {"kind": "runRows", "rows": f["rows"] * 2}}, headers=h(user)), "分段不匹配")


def test_adjust_refusals(seeded, user):
    form = {"kind": "setsReps", "sets": 3, "reps": 5}
    refused(seeded.post("/v1/health/workouts/w_g_1/adjust", json={"scope": "thisOnly", "form": form}, headers=h(user)),
            "只能修改还没开始的训练")
    refused(seeded.post("/v1/health/workouts/nope/adjust", json={"scope": "thisOnly", "form": form}, headers=h(user)), "找不到这一项")
    refused(seeded.post("/v1/health/workouts/s_1126_1_w0/adjust", json={"scope": "thisOnly", "form": {**form, "sets": 0}},
                        headers=h(user)), "组数 1–20、次数 1–100")
    r = seeded.post("/v1/health/workouts/s_1126_1_w0/adjust", json={"scope": "all", "form": form}, headers=h(user))
    assert r.status_code == 422 and r.json()["error"] == "invalid_input"
    r = seeded.post("/v1/health/workouts/s_1126_1_w0/adjust", json={"scope": "library", "form": {"kind": "swim"}}, headers=h(user))
    assert r.status_code == 422 and r.json()["error"] == "invalid_input"
    assert seeded.get("/v1/health/workouts/nope/adjust", headers=h(user)).status_code == 404


def test_adjust_superset(seeded, user):
    f = ok(seeded.get("/v1/health/workouts/s_1125_1_w2/adjust", headers=h(user)))
    assert f["supersetId"] == "ss_fly_scap" and f["rounds"] == "2"
    r = ok(seeded.post("/v1/health/workouts/s_1125_1_w2/superset", json={"onlyThis": True, "rounds": "4", "rest": "60–75"},
                       headers=h(user)))
    assert r["result"] == {"supersetId": "ss_new1"}
    st = state(seeded, user)
    ss = by_id(st, "supersets", "ss_new1")
    assert (ss["rounds"], ss["restBetweenRoundsSecMin"], ss["restBetweenRoundsSec"]) == (4, 60, 75)
    assert by_id(st, "workouts", "s_1125_1_w2")["supersetExerciseId"] == "ss_new1"
    assert by_id(st, "supersets", "ss_fly_scap")["rounds"] == 2
    refused(seeded.post("/v1/health/workouts/s_1127_1_w2/superset", json={"onlyThis": False, "rounds": "0", "rest": "90"},
                        headers=h(user)), "轮数 1–20")


# MARK: 动作库

CAT = {"name": "Hip Thrust", "type": "weight", "muscles": "臀, 腿后侧", "cue": "", "prKg": None, "videoURL": ""}


def test_categories(seeded, user):
    r = ok(seeded.post("/v1/health/categories", json=CAT, headers=h(user)))
    assert r["result"] == {"categoryId": "cat_new1"}
    c = by_id(state(seeded, user), "categories", "cat_new1")
    assert c["targetMuscle"] == ["臀", "腿后侧"] and c["type"] == "weight"
    ok(seeded.put("/v1/health/categories/cat_new1", json={**CAT, "name": "Barbell Hip Thrust", "prKg": 140}, headers=h(user)))
    c = by_id(state(seeded, user), "categories", "cat_new1")
    assert (c["name"], c["prKg"]) == ("Barbell Hip Thrust", 140)
    refused(seeded.post("/v1/health/categories", json={**CAT, "type": "yoga"}, headers=h(user)), "瑜伽不用动作库，视频写在瑜伽训练里")
    refused(seeded.put("/v1/health/categories/nope", json=CAT, headers=h(user)), "找不到动作")
    refused(seeded.delete("/v1/health/categories/cat_bench", headers=h(user)), "这个动作已有训练安排或记录，不能删除")
    ok(seeded.delete("/v1/health/categories/cat_new1", headers=h(user)))
    assert by_id(state(seeded, user), "categories", "cat_new1") is None


def test_variants(seeded, user):
    r = ok(seeded.post("/v1/health/categories/cat_bench/variants",
                       json={"name": "5×5", "form": {"kind": "setsReps", "sets": 5, "reps": 5, "weightKg": 60}}, headers=h(user)))
    assert r["result"] == {"exerciseId": "ex_new1"}
    f = ok(seeded.get("/v1/health/variants/ex_new1/form", headers=h(user)))
    assert f["name"] == "5×5" and f["form"]["sets"] == 5
    ok(seeded.put("/v1/health/variants/ex_new1", json={"name": "5×5 heavy", "form": {**f["form"], "weightKg": 80}}, headers=h(user)))
    x = by_id(state(seeded, user), "exercises", "ex_new1")
    assert (x["name"], x["setting"]["weightKg"]) == ("5×5 heavy", 80)
    r = ok(seeded.post("/v1/health/categories/cat_easy/variants",
                       json={"name": "40 min", "form": {"kind": "runLines", "lines": "热身 10 8\n主段 30 10 1%"}}, headers=h(user)))
    segs = by_id(state(seeded, user), "exercises", r["result"]["exerciseId"])["setting"]["segments"]
    assert [(g["name"], g["minutes"], g.get("speedKmh"), g.get("inclinePct")) for g in segs] == [("热身", 10, 8, None), ("主段", 30, 10, 1)]
    refused(seeded.post("/v1/health/categories/cat_bench/variants",
                        json={"name": "x", "form": {"kind": "runLines", "lines": "跑 10"}}, headers=h(user)), "力量动作不能加跑步分段")
    refused(seeded.delete("/v1/health/variants/ex_bench_3x5", headers=h(user)), "该变体已在训练或超级组中使用，不能删除")
    ok(seeded.delete("/v1/health/variants/ex_new1", headers=h(user)))
    assert by_id(state(seeded, user), "exercises", "ex_new1") is None
    assert seeded.get("/v1/health/variants/nope/form", headers=h(user)).status_code == 404


def test_supersets(seeded, user):
    body = {"name": "Bench + Row", "exerciseIds": ["ex_bench_3x5", "ex_csrow_3x8"], "rounds": "3", "rest": "90"}
    r = ok(seeded.post("/v1/health/supersets", json=body, headers=h(user)))
    assert r["result"] == {"supersetId": "ss_new1"}
    d = ok(seeded.get("/v1/health/supersets/ss_new1", headers=h(user)))
    assert d == {"id": "ss_new1", "name": "Bench + Row", "exerciseIds": ["ex_bench_3x5", "ex_csrow_3x8"], "rounds": "3", "rest": "90",
                 "uses": 0, "recorded": 0}
    used = ok(seeded.get("/v1/health/supersets/ss_fly_scap", headers=h(user)))
    assert (used["uses"], used["recorded"]) == (1, 0)
    del d["uses"], d["recorded"]
    ok(seeded.put("/v1/health/supersets/ss_new1", json={**d, "rest": "75–90"}, headers=h(user)))
    ss = by_id(state(seeded, user), "supersets", "ss_new1")
    assert (ss["restBetweenRoundsSecMin"], ss["restBetweenRoundsSec"]) == (75, 90)
    refused(seeded.post("/v1/health/supersets", json={**body, "exerciseIds": ["ex_bench_3x5", "rx_z2_30"]}, headers=h(user)),
            "超级组里的变体要是同一类型")
    refused(seeded.delete("/v1/health/supersets/ss_fly_scap", headers=h(user)), "有 1 次训练用了它，先从训练里移除")
    ok(seeded.delete("/v1/health/supersets/ss_new1", headers=h(user)))
    assert by_id(state(seeded, user), "supersets", "ss_new1") is None
    assert seeded.get("/v1/health/supersets/nope", headers=h(user)).status_code == 404


def test_optional_fields_may_be_left_out(seeded, user):
    """The App leaves nil out of its JSON: an Optional field without a default is optional in the body."""
    body = {k: v for k, v in CAT.items() if k != "prKg"}
    r = ok(seeded.post("/v1/health/categories", json=body, headers=h(user)))
    assert by_id(state(seeded, user), "categories", r["result"]["categoryId"]).get("prKg") is None
