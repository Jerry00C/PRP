"""Read routes for the values the App shows but does not compute: day totals and targets, food lists, the 动作库 and
pickers, history, the training views. Each runs the ported rule on the user's state, with their display units and
「今天」 in `X-Time-Zone`. The POST routes here compute from a draft the App is editing and save nothing."""
from typing import Annotated, Any, Literal

from fastapi import Depends, FastAPI, Header, Query
from fastapi.encoders import jsonable_encoder
from pydantic import BaseModel, Field

from prp_backend.api_write import ApiError, Writer, _check_tz
from prp_backend.health.model import CategoryType, IngredientCategory, MacroTag, PortionItem
from prp_backend.health.rules import (dates, day_plan, diet, diet_save, foods, history, library, macro_week, meal_types,
                                      plan_edit, record_edit, train_save, training, yoga)

Preset = Literal["last7", "last14", "last28", "last42"]


class TargetInput(BaseModel):
    kcal: float | None = None
    protein: float | None = None
    carb: float | None = None
    fat: float | None = None


class ItemsBody(BaseModel):
    items: list[PortionItem]


class MacroWeekPreview(BaseModel):
    draft: macro_week.MacroWeekDraft
    action: Literal["useTotal", "copyMonday"] | None = Field(None, description="useTotal：每天用总目标；copyMonday：复制周一到每天")


def register(app: FastAPI, writer: Writer, current_user: Any) -> None:
    U = Annotated[Any, Depends(current_user)]
    TZ = Annotated[str, Header(alias="X-Time-Zone")]
    diet_tag: list[Any] = ["Health · 饮食"]
    train_tag: list[Any] = ["Health · 训练"]
    lib_tag: list[Any] = ["Health · 动作库"]
    hist_tag: list[Any] = ["Health · 历史"]

    def ctx(user: Any, tz: str) -> tuple[Any, Any, str]:
        s, f = writer.read(user.id, tz)
        return s, f, writer.now(_check_tz(tz)).today

    def not_found(what: str) -> ApiError:
        return ApiError(404, "not_found", f"找不到{what}")

    def history_range(today: str, preset: str | None, from_: str | None, to: str | None) -> history.HistoryRange:
        r = history.HistoryRange(today)
        if preset is not None and (from_ is not None or to is not None):
            raise ApiError(422, "invalid_input", "preset 和 from / to 只能给一种")
        if preset is not None:
            r.set(preset)
        for d in (from_, to):
            if d is not None and not dates.is_valid(d):
                raise ApiError(422, "invalid_input", f"日期要写成 YYYY-MM-DD：{d}")
        if from_ is not None:
            r.set_from(from_)
        if to is not None:
            r.set_to(to)
        return r

    def range_json(r: history.HistoryRange) -> dict[str, Any]:
        return {"preset": r.preset, "from": r.start, "to": r.end, "days": r.days, "note": r.note}

    # MARK: diet

    @app.get("/v1/health/days/{date}/diet", summary="某一天的饮食：每餐、计划 / 已记录合计、目标", tags=diet_tag)
    def day_diet(date: str, user: U) -> Any:
        s = writer.state(user.id)
        return jsonable_encoder({"date": date, "meals": diet.meals_on(date, s), "planned": diet.planned_total(date, s),
                                 "logged": diet.logged_total(date, s), "target": diet.target(date, s)})

    @app.get("/v1/health/foods", summary="食物库列表", tags=diet_tag, description="category：food / supplement；tag：protein / carb / fat。")
    def food_list(user: U, category: IngredientCategory = IngredientCategory.food, tag: MacroTag | None = None, q: str = "") -> Any:
        s = writer.state(user.id)
        return jsonable_encoder({"counts": foods.food_counts(s), "rows": foods.food_rows(s, category, tag, q)})

    @app.get("/v1/health/food-picker", summary="选食材：分组的食物库", tags=diet_tag)
    def food_picker(user: U) -> Any:
        return jsonable_encoder(diet.picker_groups(writer.state(user.id)))

    @app.get("/v1/health/meal-types", summary="餐次设置的列表", tags=diet_tag)
    def meal_type_rows(user: U) -> Any:
        return jsonable_encoder(meal_types.rows(writer.state(user.id)))

    @app.get("/v1/health/targets/week", summary="一周的热量目标", tags=diet_tag, description="start：那一周的第一天。ownDays：自己定了目标的天数。")
    def target_week(user: U, start: str, tz: TZ = "Asia/Tokyo") -> Any:
        s, _, today = ctx(user, tz)
        return jsonable_encoder({"rows": foods.goal_rows(start, s, today), "ownDays": foods.own_day_count(s, today)})

    @app.post("/v1/health/targets/preview", summary="热量目标输入时的提示", tags=diet_tag,
              description="不保存。valid：四项都有效；hint：P/C/F 换算的 kcal；split：蛋白质 / 碳水 / 脂肪占比。")
    def target_preview(body: TargetInput, user: U) -> Any:
        i = foods.MacroInput(**body.model_dump())
        m = foods.macro(i)
        return jsonable_encoder({"valid": m is not None, "hint": foods.target_hint(i), "split": foods.split(m) if m else None})

    @app.post("/v1/health/days/{date}/plan/total", summary="整天计划草稿的合计", tags=diet_tag, description="不保存；数量写错时为 null。")
    def day_plan_total(date: str, body: day_plan.DayPlanDraft, user: U) -> Any:
        return jsonable_encoder(day_plan.total(body, writer.state(user.id)))

    @app.post("/v1/health/days/{date}/plan/summary", summary="整天计划草稿：合计 / 当日目标（文字）", tags=diet_tag, description="不保存。")
    def day_plan_summary(date: str, body: day_plan.DayPlanDraft, user: U) -> Any:
        return jsonable_encoder(day_plan.summary(body, writer.state(user.id)))

    @app.get("/v1/health/days/{date}/plan/clear-text", summary="清空整天计划的确认文字", tags=diet_tag, description="没有可清空的餐时为 null。")
    def day_plan_clear_text(date: str, user: U, tz: TZ = "Asia/Tokyo") -> Any:
        s, _, today = ctx(user, tz)
        t = day_plan.clear_text(date, s, today)
        return {"title": t[0], "message": t[1]} if t else None

    @app.get("/v1/health/days/{date}/meal-picks", summary="保存一天饮食时可选的餐", tags=diet_tag, description="defaultPicked：默认勾选的（已记录的）餐。")
    def meal_picks(date: str, user: U) -> Any:
        s = writer.state(user.id)
        return jsonable_encoder({"picks": diet_save.picks(date, s), "defaultPicked": sorted(diet_save.default_picked(date, s))})

    @app.get("/v1/health/days/overwrite-note", summary="放保存的饮食前：会覆盖哪些天", tags=diet_tag, description="没有会被覆盖的计划时 note 为 null。")
    def overwrite_note(user: U, date: Annotated[list[str], Query()]) -> Any:
        return {"note": diet_save.overwrite_note(date, writer.state(user.id))}

    @app.post("/v1/health/macro-weeks/{monday}/preview", summary="一周热量草稿：套用 / 检查", tags=diet_tag,
              description="不保存。返回（套用后的）草稿和每行的提示（P/C/F 与 kcal 相差太多时）。")
    def macro_week_preview(monday: str, body: MacroWeekPreview, user: U) -> Any:
        d = body.draft
        if body.action == "useTotal":
            d = macro_week.use_total(d, writer.state(user.id))
        elif body.action == "copyMonday":
            d = macro_week.copy_monday(d)
        return jsonable_encoder({"draft": d, "warnings": [macro_week.row_warning(r) for r in d.rows]})

    @app.post("/v1/health/macro", summary="几种食材的 macro 合计", tags=diet_tag, description="不保存。qty 为 null（适量）不计。")
    def macro_of(body: ItemsBody, user: U) -> Any:
        return jsonable_encoder(diet.macro_of(body.items, writer.state(user.id)))

    @app.post("/v1/health/diet-templates/total", summary="保存的饮食草稿的合计", tags=diet_tag, description="不保存。")
    def diet_template_total(body: diet_save.DietTemplateDraft, user: U) -> Any:
        return jsonable_encoder(diet_save.macro(body, writer.state(user.id)))

    # MARK: 动作库 and pickers

    @app.get("/v1/health/library", summary="动作库列表", tags=lib_tag, description="type：weight / run（不填 = 全部）；q：搜索。")
    def library_list(user: U, type: CategoryType | None = None, q: str = "", tz: TZ = "Asia/Tokyo") -> Any:
        s, f = writer.read(user.id, tz)
        return jsonable_encoder(library.library_rows(s, type, q, f))

    @app.get("/v1/health/supersets", summary="超级组列表", tags=lib_tag)
    def superset_list(user: U, q: str = "", tz: TZ = "Asia/Tokyo") -> Any:
        s, f = writer.read(user.id, tz)
        return jsonable_encoder(library.superset_rows(s, q, f))

    @app.get("/v1/health/superset-members", summary="超级组里的动作（A1、A2 …）", tags=lib_tag)
    def superset_members(user: U, ids: Annotated[list[str], Query()], tz: TZ = "Asia/Tokyo") -> Any:
        s, f = writer.read(user.id, tz)
        return jsonable_encoder(library.superset_members(ids, s, f))

    @app.get("/v1/health/variants/{variant_id}/history", summary="变体最近的记录和计划中的用量", tags=lib_tag)
    def variant_history(variant_id: str, user: U, tz: TZ = "Asia/Tokyo") -> Any:
        s, f = writer.read(user.id, tz)
        if s.exercise(variant_id) is None:
            raise not_found("动作")
        return jsonable_encoder({"history": library.variant_history(variant_id, s, f), "plannedUses": plan_edit.usage(variant_id, s)})

    @app.get("/v1/health/plan-picker", summary="编辑训练：添加动作", tags=lib_tag, description="这个类型的变体（按动作分组）和超级组。")
    def plan_picker(user: U, type: CategoryType, q: str = "", tz: TZ = "Asia/Tokyo") -> Any:
        s, f = writer.read(user.id, tz)
        return jsonable_encoder(plan_edit.picker(type, q, s, f))

    @app.get("/v1/health/yoga/videos", summary="最近用过的瑜伽视频", tags=train_tag)
    def yoga_videos(user: U, exclude: str | None = None) -> Any:
        return jsonable_encoder(yoga.recent_videos(writer.state(user.id), exclude))

    # MARK: training views

    @app.get("/v1/health/sessions/{session_id}/detail", summary="完成的训练：详情页", tags=train_tag)
    def training_detail(session_id: str, user: U, tz: TZ = "Asia/Tokyo") -> Any:
        s, f, today = ctx(user, tz)
        d = history.training_detail(session_id, s, f)
        if d is None:
            raise not_found("完成的训练")
        return {**jsonable_encoder(d), "canEdit": record_edit.can_edit(s.session(session_id), today)}

    @app.get("/v1/health/sessions/{session_id}/diffs", summary="完成后：和计划不一样的动作", tags=train_tag,
             description="可以把这些记录存成变体（GET /v1/health/workouts/{id}/save-variant）。")
    def training_diffs(session_id: str, user: U, tz: TZ = "Asia/Tokyo") -> Any:
        s, f = writer.read(user.id, tz)
        return jsonable_encoder(train_save.diffs(session_id, s, f))

    @app.get("/v1/health/exercises/{exercise_id}/history", summary="这个变体的历史记录（分页）", tags=train_tag)
    def exercise_history(exercise_id: str, user: U, exclude: str | None = None,
                         limit: Annotated[int, Query(ge=1, le=200)] = 20, tz: TZ = "Asia/Tokyo") -> Any:
        s, f = writer.read(user.id, tz)
        return jsonable_encoder(history.exercise_page(exercise_id, exclude, limit, s, f))

    @app.get("/v1/health/exercises/{exercise_id}/history/fold", summary="训练中：上次的记录（折叠）", tags=train_tag)
    def exercise_fold(exercise_id: str, user: U, exclude: str | None = None, tz: TZ = "Asia/Tokyo") -> Any:
        s, f = writer.read(user.id, tz)
        return jsonable_encoder(history.exercise_fold(exercise_id, exclude, s, f))

    @app.get("/v1/health/exercises/{exercise_id}/last-run", summary="上次跑这个变体", tags=train_tag)
    def last_run(exercise_id: str, user: U, exclude: str | None = None, tz: TZ = "Asia/Tokyo") -> Any:
        s, f = writer.read(user.id, tz)
        return jsonable_encoder(history.last_run(exercise_id, exclude, s, f))

    @app.get("/v1/health/exercises/{exercise_id}/last-best", summary="上次最重的一组", tags=train_tag)
    def last_best(exercise_id: str, user: U) -> Any:
        return jsonable_encoder(training.last_best(exercise_id, writer.state(user.id)))

    # MARK: history

    @app.get("/v1/health/history/training", summary="训练历史", tags=hist_tag,
             description="preset：last7 / last14 / last28 / last42（默认）；或 from / to（最早 6 周前）。")
    def training_history(user: U, preset: Preset | None = None, from_: Annotated[str | None, Query(alias="from")] = None,
                         to: str | None = None, tz: TZ = "Asia/Tokyo") -> Any:
        s, f, today = ctx(user, tz)
        r = history_range(today, preset, from_, to)
        return {"range": range_json(r), **jsonable_encoder(history.training_history(r, s, f))}

    @app.get("/v1/health/history/sessions/{session_id}", summary="历史：一次训练", tags=hist_tag)
    def session_detail(session_id: str, user: U, tz: TZ = "Asia/Tokyo") -> Any:
        s, f, today = ctx(user, tz)
        se = s.session(session_id)
        if se is None:
            raise not_found("这次训练")
        return {**jsonable_encoder(history.session_detail(session_id, s, f)), "canEdit": record_edit.can_edit(se, today)}

    @app.get("/v1/health/history/meals", summary="饮食历史", tags=hist_tag, description="范围同训练历史。")
    def meal_history(user: U, preset: Preset | None = None, from_: Annotated[str | None, Query(alias="from")] = None,
                     to: str | None = None, tz: TZ = "Asia/Tokyo") -> Any:
        s, _, today = ctx(user, tz)
        r = history_range(today, preset, from_, to)
        h = history.meal_history(r, s)
        return {"range": range_json(r), **jsonable_encoder(h), "weeks": jsonable_encoder(history.meal_weeks(h, today))}

    @app.get("/v1/health/history/meals/{date}", summary="历史：某一天吃了什么", tags=hist_tag)
    def meal_day(date: str, user: U, tz: TZ = "Asia/Tokyo") -> Any:
        return jsonable_encoder(history.meal_day_detail(date, writer.state(user.id), _check_tz(tz)))
