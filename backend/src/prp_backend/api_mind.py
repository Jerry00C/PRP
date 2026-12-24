"""一念 write routes. Times in bodies are ISO 8601 (e.g. 2026-11-25T21:40:00+09:00); records store them as Swift
Dates (seconds since 2001-01-01), the same JSON the App writes."""
import datetime as _dt
from zoneinfo import ZoneInfo
from typing import Annotated, Any

from fastapi import Depends, FastAPI, Header, Query
from fastapi.encoders import jsonable_encoder
from pydantic import Field

from prp_backend import rows
from prp_backend.api_write import ApiError, Now, WriteBody, WriteCall, Writer, _check_tz
from prp_backend.mind import rules as R
from prp_backend.mind.model import SWIFT_EPOCH
from prp_backend.mind.state import MindChanges, MindState


class EntryBody(WriteBody):
    moodId: str = Field(description="心情 id，见 GET /v1/mind/state 的 moods")
    text: str = Field("", description="一句话，可以为空；最多 2000 字")
    at: _dt.datetime | None = Field(None, description="记录的时间（ISO 8601，带时区）；新建时默认现在，修改时默认原来的时间")


class MoodBody(WriteBody):
    symbol: str = Field(description="一个 emoji 或字符")
    name: str = Field(description="名字，1–6 个字，不能和别的心情重名")
    color: str = Field("mist", description="配色 id：calm bright energy low quiet mist moss pine mint sky sea indigo plum rose "
                                           "coral apricot mustard tea sand graphite")


class HiddenBody(WriteBody):
    hidden: bool


class OrderBody(WriteBody):
    ids: list[str] = Field(description="全部心情 id 的新顺序")


def _swift(at: _dt.datetime) -> float:
    if at.tzinfo is None:
        raise ApiError(422, "invalid_input", "at 需要带时区，例如 2026-11-25T21:40:00+09:00")
    return at.timestamp() - SWIFT_EPOCH


def _iso(at: float, tz: str) -> str:
    """A record's time as ISO 8601 in its own time zone, to the second."""
    return _dt.datetime.fromtimestamp(at + SWIFT_EPOCH, ZoneInfo(tz)).isoformat(timespec="seconds")


def register(app: FastAPI, writer: Writer, current_user: Any) -> None:
    W = Annotated[WriteCall, Depends(writer.dependency(current_user))]
    U = Annotated[Any, Depends(current_user)]
    TZ = Annotated[str, Header(alias="X-Time-Zone")]

    def load(user: Any) -> MindState:
        return rows.mind_load([{"kind": r.kind, "id": r.id, "payload": r.payload} for r in writer.store.load(user.id, "mind")])

    @app.get("/v1/mind/screen", summary="一念的页面数据", tags=["一念"],
             description="首页心情行和一念卡片、一念页（最近 limit 天）、心情 ⚙ 列表（每个心情的配色 themeId）。"
                         "moods 为空时先调用 POST /v1/mind/seed。")
    def screen(user: U, limit: Annotated[int, Query(ge=1, le=3650)] = 30, tz: TZ = "Asia/Tokyo") -> Any:
        s, today = load(user), writer.now(_check_tz(tz)).today
        mood = R.today_mood(s, today)
        return jsonable_encoder({
            "today": today, "todayMoodId": mood, "todayThemeId": R.theme_id(mood, s),
            "moods": [{**m.dump(), "themeId": R.theme_id(m.id, s)} for m in s.moods],
            "visibleMoods": [m.dump() for m in R.visible_moods(s)],
            "recent": R.recent(s, today), "days": R.days(s, today, limit),
            "hasMoreDays": len({e.date for e in s.entries}) > limit,
            "limits": {"maxText": R.MAX_TEXT, "maxMoods": R.MAX_MOODS, "maxName": R.MAX_NAME},
            "palettes": R.PALETTES})

    @app.get("/v1/mind/entries/{entry_id}", summary="打开一条记录（改之前）", tags=["一念"],
             description="at 是记录的时间（ISO 8601，记录时的时区）。")
    def entry(entry_id: str, user: U) -> dict[str, Any]:
        d = R.draft(entry_id, load(user))
        if d is None:
            raise ApiError(404, "not_found", "找不到这条记录")
        return {"id": d.id, "moodId": d.moodId, "text": d.text, "at": _iso(d.at, d.timeZone), "timeZone": d.timeZone}

    def run(call: WriteCall, body: WriteBody | None, rule: Any) -> dict[str, Any]:
        return writer.run(call, "mind", body, rule)

    @app.post("/v1/mind/seed", summary="放入 5 个自带心情", tags=["一念"],
              description="只在还没有任何心情时写入（平静、开心、活力、低落、安静）；已经有心情就什么都不改。")
    def seed(call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (R.seed() if not s.moods else MindChanges(), None))

    @app.post("/v1/mind/entries", summary="记一条心情", tags=["一念"],
              description="选一个心情，可以加一句话；时间默认现在，不能晚于现在。结果里的 id 是新记录的 id。")
    def add_entry(body: EntryBody, call: W) -> dict[str, Any]:
        def rule(s: MindState, now: Now) -> tuple[MindChanges, Any]:
            at = _swift(body.at) if body.at else now.epoch - SWIFT_EPOCH
            c, id = R.save(R.EntryDraft(None, body.moodId, body.text, at, now.tz), s, now.epoch - SWIFT_EPOCH,
                           lambda: now.new_id("entry"))
            return c, {"id": id}
        return run(call, body, rule)

    @app.put("/v1/mind/entries/{entry_id}", summary="改一条心情记录", tags=["一念"],
             description="换心情、改那句话或时间。不给 at 就保留原来的时间和时区。")
    def edit_entry(entry_id: str, body: EntryBody, call: W) -> dict[str, Any]:
        def rule(s: MindState, now: Now) -> tuple[MindChanges, Any]:
            old = s.entry(entry_id)
            at = _swift(body.at) if body.at else (old.at if old else now.epoch - SWIFT_EPOCH)
            tz = old.timeZone if old and body.at is None else now.tz
            c, id = R.save(R.EntryDraft(entry_id, body.moodId, body.text, at, tz), s, now.epoch - SWIFT_EPOCH,
                           lambda: now.new_id("entry"))
            return c, {"id": id}
        return run(call, body, rule)

    @app.delete("/v1/mind/entries/{entry_id}", summary="删一条心情记录", tags=["一念"],
                description="已经不存在时什么都不改（deleted: false）。")
    def delete_entry(entry_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (R.delete(entry_id), {"deleted": True}) if s.entry(entry_id)
                   else (MindChanges(), {"deleted": False}))

    @app.post("/v1/mind/moods", summary="新建一个自己的心情", tags=["一念"],
              description="最多 20 个心情。结果里的 id 是新心情的 id。")
    def add_mood(body: MoodBody, call: W) -> dict[str, Any]:
        def rule(s: MindState, now: Now) -> tuple[MindChanges, Any]:
            c = R.save_mood(R.MoodDraft(body.symbol, body.name, body.color), s, lambda: now.new_id("mood"))
            return c, {"id": c.moods[0].id}
        return run(call, body, rule)

    @app.put("/v1/mind/moods/order", summary="调整心情顺序", tags=["一念"], description="给出全部心情 id 的新顺序。")
    def order_moods(body: OrderBody, call: W) -> dict[str, Any]:
        return run(call, body, lambda s, now: (R.reorder(body.ids, s), None))

    @app.put("/v1/mind/moods/{mood_id}", summary="改自己的心情", tags=["一念"],
             description="自带的 5 个心情不能改，只能隐藏。")
    def edit_mood(mood_id: str, body: MoodBody, call: W) -> dict[str, Any]:
        return run(call, body, lambda s, now: (R.save_mood(R.MoodDraft(body.symbol, body.name, body.color, mood_id), s,
                                                           lambda: now.new_id("mood")), {"id": mood_id}))

    @app.post("/v1/mind/moods/{mood_id}/hidden", summary="隐藏 / 显示一个心情", tags=["一念"],
              description="隐藏的心情不出现在首页和选择里，旧记录照常显示。至少留一个不隐藏。")
    def hide_mood(mood_id: str, body: HiddenBody, call: W) -> dict[str, Any]:
        return run(call, body, lambda s, now: (R.set_hidden(mood_id, body.hidden, s), None))

    @app.delete("/v1/mind/moods/{mood_id}", summary="删除自己的心情", tags=["一念"],
                description="只能删自己建的、没有记录用到的心情；否则只能隐藏。")
    def delete_mood(mood_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (R.delete_mood(mood_id, s), None))
