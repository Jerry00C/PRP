"""Plan adjustments and the 动作库. Adjusting a planned workout: 「只改这次」 copies the variant for this workout,
「改动作库里的变体」 changes it everywhere it is planned (finished records keep their values). A form is one of
setsReps / timed / runRows / runLines, named by `kind`; GET returns it filled in, ready to change and send back."""
import dataclasses
from typing import Annotated, Any, Literal, Union

from fastapi import Depends, FastAPI, Header
from fastapi.encoders import jsonable_encoder
from pydantic import BaseModel, ConfigDict, Field

from prp_backend.api_write import ApiError, WriteBody, WriteCall, Writer, body_of, to_draft
from prp_backend.health.rules import library, plan_edit
from prp_backend.health.rules.common import RuleError
from prp_backend.health.model import WorkoutStatus
from prp_backend.health.state import HealthState


class _Form(BaseModel):
    model_config = ConfigDict(extra="forbid")


class SetsRepsForm(_Form):
    """力量：组数 × 次数（weightKg 一律是公斤）。"""
    kind: Literal["setsReps"]
    sets: int | None = 3
    reps: int | None = 10
    repsMax: int | None = None
    weightKg: float | None = None
    rir: int | None = 3
    rirMin: int | None = None
    restSec: float | None = 90
    perSide: bool = False
    bodyweight: bool = False
    prTest: bool = False


class TimedForm(_Form):
    """计时：每组秒数，例如「45, 30」。"""
    kind: Literal["timed"]
    durations: str
    restSec: float | None = None


class RunRow(_Form):
    name: str
    minutes: str
    speed: str = Field(description="按用户的速度单位；空 = 速度待定")
    incline: str = Field(description="坡度 %；空 = 无")


class RunRowsForm(_Form):
    """调整跑步：每个已有分段一行（行数不能变）。"""
    kind: Literal["runRows"]
    rows: list[RunRow]


class RunLinesForm(_Form):
    """新的跑步变体：每行一段「名称 分钟 [速度 [km/h|mph]] [坡度%]」。"""
    kind: Literal["runLines"]
    lines: str


AdjustFormBody = Annotated[Union[SetsRepsForm, TimedForm, RunRowsForm], Field(discriminator="kind")]
VariantFormBody = Annotated[Union[SetsRepsForm, TimedForm, RunLinesForm], Field(discriminator="kind")]

_RULE_FORMS = {"setsReps": library.SetsRepsForm, "timed": library.TimedForm, "runLines": library.RunLinesForm}


def rule_form(f: BaseModel) -> Any:
    if isinstance(f, RunRowsForm):
        return plan_edit.RunRowsForm([plan_edit.RunRow(**r.model_dump()) for r in f.rows])
    data = f.model_dump()
    return _RULE_FORMS[data.pop("kind")](**data)


_KINDS = {library.SetsRepsForm: "setsReps", library.TimedForm: "timed", plan_edit.RunRowsForm: "runRows",
          library.RunLinesForm: "runLines"}


def form_json(f: Any) -> dict[str, Any]:
    return {"kind": _KINDS[type(f)], **jsonable_encoder(dataclasses.asdict(f))}


class AdjustBody(WriteBody):
    scope: Literal["thisOnly", "library"] = Field(description="thisOnly：只改这次（复制一个变体）；library：改动作库里的变体")
    form: AdjustFormBody


class SupersetAdjustBody(WriteBody):
    onlyThis: bool = Field(description="true：只改这次（复制超级组）；false：改动作库里的超级组")
    rounds: str = Field(description="轮数 1–20")
    rest: str = Field(description="每轮休息（秒）：90 或 75–90")


CategoryBody = body_of(library.CategoryDraft, "CategoryBody", "动作：名称、类型（weight / run）、目标肌群（逗号分隔）、要点、PR、视频链接。",
                       skip=("id",))


class VariantBody(WriteBody):
    name: str = Field(description="变体名称，最多 40 字")
    form: VariantFormBody


class VariantEditBody(WriteBody):
    name: str
    form: AdjustFormBody


class SupersetBody(WriteBody):
    name: str
    exerciseIds: list[str] = Field(description="2–6 个同类型的变体")
    rounds: str
    rest: str


SupersetEditBody = body_of(library.SupersetDraft, "SupersetEditBody", "超级组：GET 取草稿，改好后发回。", path=("id",))


def register(app: FastAPI, writer: Writer, current_user: Any) -> None:
    W = Annotated[WriteCall, Depends(writer.dependency(current_user))]
    U = Annotated[Any, Depends(current_user)]
    TZ = Annotated[str, Header(alias="X-Time-Zone")]
    tag: list[Any] = ["Health · 动作库"]

    def run(call: WriteCall, body: WriteBody | None, rule: Any) -> dict[str, Any]:
        return writer.run(call, "health", body, rule)

    def not_found(what: str) -> ApiError:
        return ApiError(404, "not_found", f"找不到{what}")

    # MARK: 调整 a planned workout

    @app.get("/v1/health/workouts/{workout_id}/adjust", summary="「调整」的表单", tags=tag,
             description="单个动作：variantId + form；超级组：supersetId + rounds + rest。")
    def adjust_form(workout_id: str, user: U, tz: TZ = "Asia/Tokyo") -> dict[str, Any]:
        s, fmt = writer.read(user.id, tz)
        w = next((w for w in s.workouts if w.id == workout_id), None)
        if w is None:
            raise not_found("这一项")
        if w.supersetExerciseId is not None:
            d = library.superset_draft(w.supersetExerciseId, s)
            if d is None:
                raise not_found("超级组")
            return {"workoutId": w.id, "supersetId": d.id, "rounds": d.rounds, "rest": d.rest}
        x = s.exercise(w.exerciseId) if w.exerciseId is not None else None
        if x is None:
            raise not_found("动作")
        return {"workoutId": w.id, "variantId": x.id, "form": form_json(plan_edit.form(x.setting, fmt))}

    @app.post("/v1/health/workouts/{workout_id}/adjust", summary="调整一个计划中的动作", tags=tag,
              description="scope=thisOnly 只改这次（结果是新变体的 id）；scope=library 改动作库里的变体，所有计划中的训练一起变。")
    def adjust(workout_id: str, body: AdjustBody, call: W) -> dict[str, Any]:
        def rule(s: HealthState, now: Any) -> Any:
            f = rule_form(body.form)
            if body.scope == "thisOnly":
                new = now.new_id("ex")
                return plan_edit.adjust_only_this(workout_id, f, s, now.format, new), {"exerciseId": new}
            w, _ = plan_edit._planned_workout(workout_id, s)
            if w.exerciseId is None:
                raise RuleError("找不到动作")
            return plan_edit.adjust_library(w.exerciseId, f, s, now.format), {"exerciseId": w.exerciseId}
        return run(call, body, rule)

    @app.post("/v1/health/workouts/{workout_id}/superset", summary="调整一个计划中的超级组", tags=tag,
              description="轮数和每轮休息；onlyThis=true 复制一个超级组只给这次用。")
    def adjust_superset(workout_id: str, body: SupersetAdjustBody, call: W) -> dict[str, Any]:
        def rule(s: HealthState, now: Any) -> Any:
            new = now.new_id("ss")
            c = plan_edit.adjust_superset(workout_id, body.onlyThis, body.rounds, body.rest, s, new)
            return c, {"supersetId": c.supersets[0].id}
        return run(call, body, rule)

    # MARK: 动作 (categories)

    def category_rule(body: Any, id: str | None) -> Any:
        def rule(s: HealthState, now: Any) -> Any:
            if id is not None and s.category(id) is None:
                raise RuleError("找不到动作")
            new = id or now.new_id("cat")
            return library.save_category(to_draft(library.CategoryDraft, body, id=id), s, new), {"categoryId": new}
        return rule

    @app.post("/v1/health/categories", summary="新建动作", tags=tag)
    def add_category(body: CategoryBody, call: W) -> dict[str, Any]:  # type: ignore[valid-type]
        return run(call, body, category_rule(body, None))

    @app.put("/v1/health/categories/{category_id}", summary="修改动作", tags=tag,
             description="已有训练安排或记录的动作不能改类型。videoURL 留空 = 去掉视频。")
    def save_category(category_id: str, body: CategoryBody, call: W) -> dict[str, Any]:  # type: ignore[valid-type]
        return run(call, body, category_rule(body, category_id))

    @app.delete("/v1/health/categories/{category_id}", summary="删除动作", tags=tag,
                description="连同它的变体，以及会少一个变体的超级组。已有训练安排或记录的不能删。")
    def delete_category(category_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (library.delete_category(category_id, s), None))

    # MARK: 变体

    @app.post("/v1/health/categories/{category_id}/variants", summary="给动作加一个变体", tags=tag)
    def add_variant(category_id: str, body: VariantBody, call: W) -> dict[str, Any]:
        def rule(s: HealthState, now: Any) -> Any:
            new = now.new_id("ex")
            return library.add_variant(category_id, body.name, rule_form(body.form), s, new), {"exerciseId": new}
        return run(call, body, rule)

    @app.get("/v1/health/variants/{variant_id}/form", summary="编辑变体的表单", tags=tag)
    def variant_form(variant_id: str, user: U, tz: TZ = "Asia/Tokyo") -> dict[str, Any]:
        s, fmt = writer.read(user.id, tz)
        x = s.exercise(variant_id)
        if x is None:
            raise not_found("动作")
        return {"id": x.id, "categoryId": x.categoryId, "name": x.name, "form": form_json(plan_edit.form(x.setting, fmt))}

    @app.put("/v1/health/variants/{variant_id}", summary="修改变体", tags=tag,
             description="名称和设置；所有计划中的训练一起变，已完成的记录不变。")
    def update_variant(variant_id: str, body: VariantEditBody, call: W) -> dict[str, Any]:
        return run(call, body, lambda s, now: (
            plan_edit.update_variant(variant_id, body.name, rule_form(body.form), s, now.format), None))

    @app.delete("/v1/health/variants/{variant_id}", summary="删除变体", tags=tag, description="用在训练或超级组里的不能删。")
    def delete_variant(variant_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (library.delete_variant(variant_id, s), None))

    # MARK: 超级组

    @app.post("/v1/health/supersets", summary="新建超级组", tags=tag)
    def add_superset(body: SupersetBody, call: W) -> dict[str, Any]:
        def rule(s: HealthState, now: Any) -> Any:
            new = now.new_id("ss")
            return library.add_superset(body.name, body.exerciseIds, body.rounds, body.rest, s, new), {"supersetId": new}
        return run(call, body, rule)

    @app.get("/v1/health/supersets/{superset_id}", summary="超级组的草稿", tags=tag)
    def superset_draft(superset_id: str, user: U) -> Any:
        s = writer.state(user.id)
        d = library.superset_draft(superset_id, s)
        if d is None:
            raise not_found("超级组")
        uses = [w for w in s.workouts if w.supersetExerciseId == superset_id]
        recorded = sum(1 for w in uses if w.status != WorkoutStatus.planned)
        return {**jsonable_encoder(d), "uses": len(uses), "recorded": recorded}

    @app.put("/v1/health/supersets/{superset_id}", summary="修改超级组", tags=tag,
             description="名称、轮数、休息随时可改；已有记录的不能换动作。")
    def save_superset(superset_id: str, body: SupersetEditBody, call: W) -> dict[str, Any]:  # type: ignore[valid-type]
        return run(call, body, lambda s, now: (library.save_superset(to_draft(library.SupersetDraft, body, id=superset_id), s), None))

    @app.delete("/v1/health/supersets/{superset_id}", summary="删除超级组", tags=tag, description="有训练用着的不能删。")
    def delete_superset(superset_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (library.delete_superset(superset_id, s), None))

