"""一念 read routes for the App: the screen (Home row and card, the 一念 page, the 心情 ⚙ list) and a record opened to
change. Each value is what the ported rule gives (golden-tested); these check the wiring and the JSON."""
import datetime as dt

from fastapi.encoders import jsonable_encoder as enc

from prp_backend import rows
from prp_backend.mind import rules as R
from test_api_write import NOW, client, h, store  # noqa: F401  (fixtures)

TODAY = "2026-11-25"


def write(client, user, path, body, method="post"):  # noqa: F811
    r = getattr(client, method)(path, json=body, headers=h(user))
    assert r.status_code == 200, r.json()
    return r.json()["result"]


def state_of(store, user):  # noqa: F811
    return rows.mind_load([{"kind": r.kind, "id": r.id, "payload": r.payload} for r in store.load(user, "mind")])


def test_the_screen(client, store, user):  # noqa: F811
    assert client.get("/v1/mind/screen", headers=h(user)).json()["moods"] == []            # the App seeds then
    write(client, user, "/v1/mind/seed", {})
    write(client, user, "/v1/mind/moods", {"symbol": "🌱", "name": "新芽", "color": "moss"})
    write(client, user, "/v1/mind/entries", {"moodId": "calm", "text": "早"})
    write(client, user, "/v1/mind/entries", {"moodId": "mood_new1", "text": "晚", "at": "2026-11-24T21:40:00+09:00"})
    write(client, user, "/v1/mind/moods/low/hidden", {"hidden": True})
    s = state_of(store, user)
    got = client.get("/v1/mind/screen?limit=1", headers=h(user)).json()
    assert got == enc({
        "today": TODAY,
        "todayMoodId": R.today_mood(s, TODAY),
        "todayThemeId": R.theme_id(R.today_mood(s, TODAY), s),
        "moods": [{**m.dump(), "themeId": R.theme_id(m.id, s)} for m in s.moods],
        "visibleMoods": [m.dump() for m in R.visible_moods(s)],
        "recent": R.recent(s, TODAY),
        "days": R.days(s, TODAY, 1),
        "hasMoreDays": True,
        "limits": {"maxText": R.MAX_TEXT, "maxMoods": R.MAX_MOODS, "maxName": R.MAX_NAME},
        "palettes": R.PALETTES,
    })
    assert got["todayMoodId"] == "calm" and got["moods"][-1]["themeId"] == "moss"
    assert all(m["id"] != "low" for m in got["visibleMoods"])
    assert client.get("/v1/mind/screen", headers=h(user)).json()["hasMoreDays"] is False      # limit 30 by default


def test_the_day_follows_the_time_zone(client, user):  # noqa: F811
    la = {**h(user), "X-Time-Zone": "America/Los_Angeles"}
    assert client.get("/v1/mind/screen", headers=la).json()["today"] == "2026-11-24"
    assert client.get("/v1/mind/screen", headers={**h(user), "X-Time-Zone": "Mars/Base"}).status_code == 422


def test_a_record_opened_to_change(client, user):  # noqa: F811
    write(client, user, "/v1/mind/seed", {})
    eid = write(client, user, "/v1/mind/entries", {"moodId": "calm", "text": "一行", "at": "2026-11-24T21:40:00+09:00"})["id"]
    d = client.get(f"/v1/mind/entries/{eid}", headers=h(user)).json()
    assert d == {"id": eid, "moodId": "calm", "text": "一行", "at": "2026-11-24T21:40:00+09:00", "timeZone": "Asia/Tokyo"}
    assert dt.datetime.fromisoformat(d["at"]).timestamp() < NOW
    assert client.get("/v1/mind/entries/nope", headers=h(user)).status_code == 404
