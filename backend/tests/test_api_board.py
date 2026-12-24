"""The pages' read routes: the Train page, the Diet page, the calendar steps and Mine → 模板. The golden tests check the
rules (board.py); these check the wiring, the parameters and the JSON the App decodes."""
from fastapi.encoders import jsonable_encoder as enc

from prp_backend.health.rules import board as B
from prp_backend.health.rules import day_plan
from test_api_read import TODAY, done, get, loaded  # noqa: F401  (fixtures)
from test_api_write import client, h, seed, store  # noqa: F401  (fixtures)


def test_train_page(done, store, user):  # noqa: F811
    s, f = loaded(store, user)
    j = get(done, user, "/v1/health/pages/train?weekStart=2026-11-23&selected=2026-11-26")
    w = B.CalendarWindow.make(TODAY, s)
    t = B.TrainBoard(s, TODAY, None, f)
    assert j["today"] == TODAY and j["window"] == enc(w)
    assert j["todayCard"] == enc(t.today_card())
    assert j["cells"] == enc(t.week_cells("2026-11-23", "2026-11-26", w))
    assert j["header"] == enc(t.day_header("2026-11-26")) and j["sessions"] == enc(t.sessions("2026-11-26"))
    assert j["emptyDay"] == B.EMPTY_DAY
    assert j["weekSummary"] == {"sessions": 1, "minutes": 30}
    a = get(done, user, "/v1/health/pages/train?weekStart=2026-11-23&selected=2026-11-26&active=s_1126_1")
    assert a["sessions"] == enc(B.TrainBoard(s, TODAY, "s_1126_1", f).sessions("2026-11-26"))
    get(done, user, "/v1/health/pages/train?weekStart=2026-11-23&selected=11-26", status=422)


def test_diet_page(done, store, user):  # noqa: F811
    s, _ = loaded(store, user)
    j = get(done, user, "/v1/health/pages/diet?weekStart=2026-11-23&date=2026-11-25")
    d = B.DietBoard(s, TODAY, "Asia/Tokyo")
    w = B.CalendarWindow.make(TODAY, s)
    assert j["today"] == TODAY and j["hasPlan"] is True and j["window"] == enc(w)
    assert j["intake"] == enc(d.intake("2026-11-25")) and j["cards"] == enc(d.cards("2026-11-25"))
    assert j["cells"] == enc(d.week_cells("2026-11-23", "2026-11-25", w))
    assert j["canSaveWeek"] is False
    c = day_plan.clear_text("2026-11-25", s, TODAY)
    assert j["clearText"] == ({"title": c[0], "message": c[1]} if c else None)
    assert get(done, user, "/v1/health/pages/diet?weekStart=2026-11-16&date=2026-11-25")["canSaveWeek"] is True


def test_calendar_step(done, user):  # noqa: F811
    assert get(done, user, "/v1/health/calendar/step?weekStart=2026-11-23&by=7") == {"weekStart": "2026-11-30", "selected": "2026-11-30"}
    r = done.get("/v1/health/calendar/step?weekStart=2026-12-07&by=7", headers=h(user))
    assert r.status_code == 422 and r.json() == {"error": "refused", "message": "最多显示到 12/09（未来 2 周）"}


def test_templates(done, store, user):  # noqa: F811
    s, _ = loaded(store, user)
    assert get(done, user, "/v1/health/templates") == enc(B.template_rows(s))
    assert get(done, user, "/v1/health/session-templates") == enc(B.template_cards(s))
    assert get(done, user, "/v1/health/macro-week-templates") == enc(B.macro_week_cards(s))


def test_day_plan_summary(done, store, user):  # noqa: F811
    s, _ = loaded(store, user)
    d = get(done, user, "/v1/health/days/2026-11-26/plan")
    r = done.post("/v1/health/days/2026-11-26/plan/summary", json=d, headers=h(user))
    assert r.status_code == 200 and r.json() == enc(day_plan.summary(day_plan.draft("2026-11-26", s), s))


def test_macro_of_items(done, store, user):  # noqa: F811
    s, _ = loaded(store, user)
    from prp_backend.health.model import PortionItem
    from prp_backend.health.rules import diet
    items = [{"ingredientId": i.id, "qty": q} for i, q in zip(s.ingredients[:3], [100, None, 2])]
    r = done.post("/v1/health/macro", json={"items": items}, headers=h(user))
    assert r.status_code == 200 and r.json() == enc(diet.macro_of([PortionItem(**x) for x in items], s))


def test_widget(done, store, user):  # noqa: F811
    from prp_backend.health.rules import widget
    s, f = loaded(store, user)
    assert get(done, user, "/v1/health/widget") == enc(widget.health(s, TODAY, f))
