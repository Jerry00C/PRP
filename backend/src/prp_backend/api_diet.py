"""Diet routes beyond one meal: 整天计划, 餐次, foods, targets, 一周热量 and saved diet plans. A draft the App edits is
read with GET, changed, and sent back as it is."""
from typing import Annotated, Any

from fastapi import Depends, FastAPI, Query
from fastapi.encoders import jsonable_encoder
from pydantic import Field

from prp_backend.api_write import ApiError, Now, WriteBody, WriteCall, Writer, body_of, to_draft
from prp_backend.health.rules import day_plan, diet, diet_save, foods, macro_week, meal_types
from prp_backend.health.state import HealthChanges, HealthState

DayPlanBody = body_of(day_plan.DayPlanDraft, "DayPlanBody", "整天计划：每个显示的餐次一段，rows 的 text 是数量（空 = 适量）。",
                      path=("date",))
FoodBody = body_of(foods.FoodDraft, "FoodBody", "自己的食物：每 100 g / 1 个 / 1 scoop 的 P C F（热量自动算）。", skip=("id",))
MacroBody = body_of(foods.MacroInput, "MacroBody", "热量目标：kcal、蛋白质、碳水、脂肪四项都要给。")
DayTargetBody = body_of(foods.MacroInput, "DayTargetBody", "某一天自己的热量目标。", extra={"note": (str, Field("", description="备注"))})
MacroWeekBody = body_of(macro_week.MacroWeekDraft, "MacroWeekBody", "一周热量：7 行，values 是 kcal P C F（按输入的文字）。",
                        path=("monday",))
MacroWeekTemplateBody = body_of(macro_week.MacroWeekDraft, "MacroWeekTemplateBody", "把一周热量存成模板。",
                                extra={"name": (str, Field(description="名字，最多 40 字"))})
DietTemplateBody = body_of(diet_save.DietTemplateDraft, "DietTemplateBody",
                           "保存的一餐 / 一天 / 一周。先用 GET /v1/health/diet-templates/draft 取草稿，改名字后发回。")


class ArrangeBody(WriteBody):
    date: str
    session: str = Field(description="餐次 id，例如 breakfast / lunch / dinner")


class NameBody(WriteBody):
    name: str


class HiddenBody(WriteBody):
    hidden: bool


class OrderBody(WriteBody):
    ids: list[str] = Field(description="全部 id 的新顺序")


class MondayBody(WriteBody):
    monday: str = Field(description="那一周的周一 YYYY-MM-DD")


class ApplyBody(WriteBody):
    date: str | None = Field(None, description="一天 / 一餐：放到这天")
    session: str | None = Field(None, description="一餐：放到这个餐次")
    monday: str | None = Field(None, description="一周：从这个周一开始")


def register(app: FastAPI, writer: Writer, current_user: Any) -> None:
    W = Annotated[WriteCall, Depends(writer.dependency(current_user))]
    U = Annotated[Any, Depends(current_user)]
    tag: list[Any] = ["Health · 饮食"]

    def run(call: WriteCall, body: WriteBody | None, rule: Any) -> dict[str, Any]:
        return writer.run(call, "health", body, rule)

    def read(user: Any) -> HealthState:
        return writer.state(user.id)

    # MARK: one meal slot, the whole day

    @app.post("/v1/health/meals/arrange", summary="在空的餐次上安排一餐", tags=tag, description="建一个空的计划餐，之后再放食材。")
    def arrange(body: ArrangeBody, call: W) -> dict[str, Any]:
        return run(call, body, lambda s, now: (diet.arrange(body.date, body.session, s), {"id": f"{body.date}:{body.session}"}))

    @app.delete("/v1/health/meals/{meal_id}", summary="删除一餐（计划）", tags=tag, description="已记录的餐要先撤销。")
    def delete_meal(meal_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (day_plan.delete_meal(meal_id, s), None))

    @app.get("/v1/health/days/{date}/plan", summary="整天计划的草稿", tags=tag)
    def day_plan_draft(date: str, user: U) -> Any:
        return jsonable_encoder(day_plan.draft(date, read(user)))

    @app.put("/v1/health/days/{date}/plan", summary="保存整天计划", tags=tag,
             description="把草稿（GET 同一路径）改好后发回。已记录的餐不改；空的段会删除计划餐。")
    def day_plan_save(date: str, body: DayPlanBody, call: W) -> dict[str, Any]:  # type: ignore[valid-type]
        return run(call, body, lambda s, now: (day_plan.save(to_draft(day_plan.DayPlanDraft, body, date=date), s), None))

    @app.delete("/v1/health/days/{date}/plan", summary="清空一天的计划餐", tags=tag, description="已记录的餐保留。")
    def day_plan_clear(date: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (day_plan.clear(date, s), None))

    # MARK: 餐次

    @app.post("/v1/health/meal-types", summary="新建餐次", tags=tag, description="名称不能重复。结果里的 id 是新餐次的 id。")
    def add_meal_type(body: NameBody, call: W) -> dict[str, Any]:
        def rule(s: HealthState, now: Now) -> tuple[HealthChanges, Any]:
            id = now.new_id("mt")
            return meal_types.add(body.name, s, id), {"id": id}
        return run(call, body, rule)

    @app.put("/v1/health/meal-types/order", summary="调整餐次顺序", tags=tag)
    def order_meal_types(body: OrderBody, call: W) -> dict[str, Any]:
        return run(call, body, lambda s, now: (meal_types.reorder(body.ids, s), None))

    @app.put("/v1/health/meal-types/{type_id}", summary="改餐次名称", tags=tag)
    def rename_meal_type(type_id: str, body: NameBody, call: W) -> dict[str, Any]:
        return run(call, body, lambda s, now: (meal_types.rename(type_id, body.name, s), None))

    @app.post("/v1/health/meal-types/{type_id}/hidden", summary="隐藏 / 显示餐次", tags=tag, description="至少保留一个显示的餐次。")
    def hide_meal_type(type_id: str, body: HiddenBody, call: W) -> dict[str, Any]:
        return run(call, body, lambda s, now: (meal_types.set_hidden(type_id, body.hidden, s), None))

    @app.delete("/v1/health/meal-types/{type_id}", summary="删除餐次", tags=tag, description="内置的和已有记录的不能删，可以隐藏。")
    def delete_meal_type(type_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (meal_types.delete(type_id, s), None))

    # MARK: foods and targets

    @app.post("/v1/health/foods", summary="新建自己的食物", tags=tag, description="结果里的 id 是新食物的 id。")
    def add_food(body: FoodBody, call: W) -> dict[str, Any]:  # type: ignore[valid-type]
        def rule(s: HealthState, now: Now) -> tuple[HealthChanges, Any]:
            id = now.new_id("ing")
            return foods.save_food(to_draft(foods.FoodDraft, body), s, id), {"id": id}
        return run(call, body, rule)

    @app.put("/v1/health/foods/{food_id}", summary="改自己的食物", tags=tag, description="内置食物只能看。")
    def edit_food(food_id: str, body: FoodBody, call: W) -> dict[str, Any]:  # type: ignore[valid-type]
        return run(call, body, lambda s, now: (foods.save_food(to_draft(foods.FoodDraft, body, id=food_id), s, food_id), {"id": food_id}))

    @app.delete("/v1/health/foods/{food_id}", summary="删除自己的食物", tags=tag, description="计划或记录里用到的不能删。")
    def delete_food(food_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (foods.delete_food(food_id, s), None))

    @app.put("/v1/health/targets/total", summary="设置总热量目标", tags=tag)
    def total_target(body: MacroBody, call: W) -> dict[str, Any]:  # type: ignore[valid-type]
        return run(call, body, lambda s, now: (foods.save_total_target(to_draft(foods.MacroInput, body)), None))

    @app.put("/v1/health/targets/days/{date}", summary="设置某一天的热量目标", tags=tag)
    def day_target(date: str, body: DayTargetBody, call: W) -> dict[str, Any]:  # type: ignore[valid-type]
        return run(call, body, lambda s, now: (foods.save_day_target(date, to_draft(foods.MacroInput, body), body.note, s), None))

    @app.delete("/v1/health/targets/days/{date}", summary="去掉某一天自己的目标", tags=tag, description="这天回到总目标。")
    def clear_day_target(date: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (foods.clear_day_target(date), None))

    # MARK: 一周热量

    @app.get("/v1/health/macro-weeks/{monday}", summary="一周热量的草稿", tags=tag)
    def macro_week_draft(monday: str, user: U) -> Any:
        return jsonable_encoder(macro_week.draft(monday, read(user)))

    @app.put("/v1/health/macro-weeks/{monday}", summary="保存一周热量", tags=tag, description="和总目标相同的一天不单独保存。")
    def macro_week_save(monday: str, body: MacroWeekBody, call: W) -> dict[str, Any]:  # type: ignore[valid-type]
        return run(call, body, lambda s, now: (macro_week.save(to_draft(macro_week.MacroWeekDraft, body, monday=monday), s), None))

    @app.post("/v1/health/macro-week-templates", summary="把一周热量存成模板", tags=tag)
    def macro_week_template(body: MacroWeekTemplateBody, call: W) -> dict[str, Any]:  # type: ignore[valid-type]
        def rule(s: HealthState, now: Now) -> tuple[HealthChanges, Any]:
            id = now.new_id("mw")
            return macro_week.save_template(to_draft(macro_week.MacroWeekDraft, body), body.name, s, id, now.stamp), {"id": id}
        return run(call, body, rule)

    @app.post("/v1/health/macro-week-templates/{template_id}/apply", summary="把一周热量模板用到某一周", tags=tag)
    def macro_week_apply(template_id: str, body: MondayBody, call: W) -> dict[str, Any]:
        return run(call, body, lambda s, now: (macro_week.apply(template_id, body.monday, s), None))

    @app.put("/v1/health/macro-week-templates/{template_id}", summary="改一周热量模板的名字", tags=tag)
    def macro_week_rename(template_id: str, body: NameBody, call: W) -> dict[str, Any]:
        return run(call, body, lambda s, now: (macro_week.rename(template_id, body.name, s), None))

    @app.delete("/v1/health/macro-week-templates/{template_id}", summary="删除一周热量模板", tags=tag)
    def macro_week_delete(template_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (macro_week.delete_template(template_id), None))

    # MARK: saved diet plans (一餐 / 一天 / 一周)

    @app.get("/v1/health/diet-templates/draft", summary="保存饮食计划的草稿", tags=tag,
             description="kind=meal 要 date 和 session；kind=day 要 date（picked 可选，默认已安排的餐次）；kind=week 要 monday。")
    def diet_template_draft(user: U, kind: Annotated[str, Query(pattern="^(meal|day|week)$")], date: str | None = None,
                            session: str | None = None, monday: str | None = None,
                            picked: Annotated[list[str] | None, Query()] = None, onlyLogged: bool = False) -> Any:
        s = read(user)
        if kind == "meal" and date and session:
            return jsonable_encoder(diet_save.draft_meal(date, session, s))
        if kind == "day" and date:
            return jsonable_encoder(diet_save.draft_day(date, set(picked) if picked else diet_save.default_picked(date, s), s))
        if kind == "week" and monday:
            return jsonable_encoder(diet_save.draft_week(monday, onlyLogged, s))
        raise ApiError(422, "invalid_input", "meal 需要 date 和 session，day 需要 date，week 需要 monday")

    @app.post("/v1/health/diet-templates", summary="保存一餐 / 一天 / 一周的饮食", tags=tag,
              description="带 id 时覆盖那个已保存的计划。结果里的 id 是保存后的 id。")
    def diet_template_save(body: DietTemplateBody, call: W) -> dict[str, Any]:  # type: ignore[valid-type]
        def rule(s: HealthState, now: Now) -> tuple[HealthChanges, Any]:
            d = to_draft(diet_save.DietTemplateDraft, body)
            c = diet_save.save(d, s, now.new_id("dt"), now.stamp)
            saved = (c.mealTemplates or c.dayTemplates or c.weekTemplates)[0]
            return c, {"id": saved.id}
        return run(call, body, rule)

    @app.post("/v1/health/diet-templates/{template_id}/apply", summary="把保存的饮食放到日历上", tags=tag,
              description="一餐：date + session；一天：date；一周：monday。会替换那些日子没记录的计划餐。先用 dryRun 看会覆盖什么。")
    def diet_template_apply(template_id: str, body: ApplyBody, call: W) -> dict[str, Any]:
        def rule(s: HealthState, now: Now) -> tuple[HealthChanges, Any]:
            if body.monday and not body.date and not body.session:
                return diet_save.apply_week(template_id, body.monday, s), None
            if body.date and body.session and not body.monday:
                return diet_save.apply_meal(template_id, body.date, body.session, s), None
            if body.date and not body.session and not body.monday:
                return diet_save.apply_day(template_id, body.date, s), None
            raise ApiError(422, "invalid_input", "一餐给 date 和 session，一天给 date，一周给 monday")
        return run(call, body, rule)

    @app.delete("/v1/health/diet-templates/{template_id}", summary="删除保存的饮食", tags=tag)
    def diet_template_delete(template_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (diet_save.delete_template(template_id), None))

