"""Read routes for whole pages: the Train page, the Diet page, the calendar's week steps and Mine → 模板. The App keeps
only what is on screen (the week shown, the selected day, the training running on the phone) and asks for the rest."""
from typing import Annotated, Any

from fastapi import Depends, FastAPI, Header
from fastapi.encoders import jsonable_encoder

from prp_backend.api_write import ApiError, Writer, _check_tz
from prp_backend.health.model import SessionStatus
from prp_backend.health.rules import board as B
from prp_backend.health.rules import dates, day_plan, diet_save, widget
from prp_backend.health.rules.common import swift_round


def _date(d: str, name: str) -> str:
    if not dates.is_valid(d):
        raise ApiError(422, "invalid_input", f"{name} 要写成 YYYY-MM-DD")
    return d


def register(app: FastAPI, writer: Writer, current_user: Any) -> None:
    U = Annotated[Any, Depends(current_user)]
    TZ = Annotated[str, Header(alias="X-Time-Zone")]
    tag: list[Any] = ["Health · 页面"]

    def ctx(user: Any, tz: str) -> tuple[Any, Any, str]:
        s, f = writer.read(user.id, tz)
        return s, f, writer.now(_check_tz(tz)).today

    @app.get("/v1/health/pages/train", summary="训练页", tags=tag,
             description="weekStart：显示的那一周的周一；selected：选中的日子；active：手机上正在进行的训练（可不填）。")
    def train_page(user: U, weekStart: str | None = None, selected: str | None = None,
                   active: str | None = None, tz: TZ = "Asia/Tokyo") -> Any:
        s, f, today = ctx(user, tz)
        weekStart = dates.monday(today) if weekStart is None else weekStart
        selected = today if selected is None else selected
        _date(weekStart, "weekStart"), _date(selected, "selected")
        w = B.CalendarWindow.make(today, s)
        t = B.TrainBoard(s, today, active, f)
        start = dates.adding(-6, today)
        done = [x for x in s.sessions if x.status == SessionStatus.done and start <= x.date <= today]
        return jsonable_encoder({
            "today": today, "window": w, "todayCard": t.today_card(), "cells": t.week_cells(weekStart, selected, w),
            "header": t.day_header(selected), "sessions": t.sessions(selected), "emptyDay": B.EMPTY_DAY,
            "weekSummary": {"sessions": len(done), "minutes": int(swift_round(sum(x.activeSec or 0 for x in done) / 60))}})

    @app.get("/v1/health/widget", summary="桌面小组件：Health 部分", tags=tag,
             description="今天的训练卡片（休息日为 null）、今天已记录的饮食和目标、明天的训练和目标。")
    def widget_part(user: U, tz: TZ = "Asia/Tokyo") -> Any:
        s, f, today = ctx(user, tz)
        return jsonable_encoder(widget.health(s, today, f))

    @app.get("/v1/health/pages/diet", summary="饮食页", tags=tag, description="weekStart：显示的那一周的周一；date：选中的日子。clearText：「清空」的确认文字（没有可清空的为 null）。")
    def diet_page(user: U, weekStart: str | None = None, date: str | None = None, tz: TZ = "Asia/Tokyo") -> Any:
        s, _, today = ctx(user, tz)
        weekStart = dates.monday(today) if weekStart is None else weekStart
        date = today if date is None else date
        _date(weekStart, "weekStart"), _date(date, "date")
        w = B.CalendarWindow.make(today, s)
        d = B.DietBoard(s, today, _check_tz(tz))
        clear = day_plan.clear_text(date, s, today)
        return jsonable_encoder({"today": today, "window": w, "hasPlan": d.has_plan, "intake": d.intake(date),
                                 "cards": d.cards(date), "cells": d.week_cells(weekStart, date, w),
                                 "clearText": {"title": clear[0], "message": clear[1]} if clear else None,
                                 "canSaveWeek": diet_save.can_save_week(weekStart, today)})

    @app.get("/v1/health/calendar/step", summary="日历翻一周", tags=tag,
             description="by：±7（天）。返回新的 weekStart 和选中的日子；超出显示范围时拒绝并说明。")
    def calendar_step(user: U, weekStart: str, by: int, tz: TZ = "Asia/Tokyo") -> Any:
        s, _, today = ctx(user, tz)
        r = B.CalendarWindow.make(today, s).step(_date(weekStart, "weekStart"), by)
        if r.message:
            raise ApiError(422, "refused", r.message)
        return {"weekStart": r.weekStart, "selected": r.selected}

    @app.get("/v1/health/templates", summary="Mine → 模板：所有保存的计划", tags=tag)
    def templates(user: U) -> Any:
        return jsonable_encoder(B.template_rows(writer.state(user.id)))

    @app.get("/v1/health/session-templates", summary="保存的训练（新建训练时选）", tags=tag)
    def session_templates(user: U) -> Any:
        return jsonable_encoder(B.template_cards(writer.state(user.id)))

    @app.get("/v1/health/macro-week-templates", summary="保存的一周热量", tags=tag)
    def macro_week_templates(user: U) -> Any:
        return jsonable_encoder(B.macro_week_cards(writer.state(user.id)))
