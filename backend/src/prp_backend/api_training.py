"""Training: ▶ start, 完成, 改记录 / 删除记录, yoga 记录, saving a record as a variant, saved trainings. The training in
progress (timer, pages, drafts, 「保存并退出」) stays in the App: start returns the prefilled drafts, finish takes them
back as they are."""
from typing import Annotated, Any

from fastapi import Depends, FastAPI, Header, Query
from fastapi.encoders import jsonable_encoder
from pydantic import BaseModel, ConfigDict, Field, model_validator

from prp_backend.api_library import VariantFormBody, form_json, rule_form
from prp_backend.api_write import ApiError, WriteBody, WriteCall, Writer, body_of, to_draft
from prp_backend.health.model import Feel, HeartEntry, SessionStatus, SpeedEntry
from prp_backend.health.rules import record_edit, train_save, training, yoga
from prp_backend.health.state import HealthState


class _Strict(BaseModel):
    model_config = ConfigDict(extra="forbid")


class StrengthSet(_Strict):
    weightKg: float | None = None
    reps: int | None = None
    rir: int | None = None
    done: bool = False
    restSec: float | None = None


class StrengthDraft(_Strict):
    exerciseId: str
    sets: list[StrengthSet]


class TimedSet(_Strict):
    target: float
    seconds: float | None = None
    done: bool = False


class TimedDraft(_Strict):
    exerciseId: str
    sets: list[TimedSet]


class RunLog(_Strict):
    speedLog: list[SpeedEntry] = []
    heartLog: list[HeartEntry] = []


class RunDraft(_Strict):
    exerciseId: str
    log: RunLog = RunLog()


class DraftPart(_Strict):
    """One of strength / timed / run, as ▶ start returned it."""
    strength: StrengthDraft | None = None
    timed: TimedDraft | None = None
    run: RunDraft | None = None

    @model_validator(mode="after")
    def _one(self) -> "DraftPart":
        if sum(x is not None for x in (self.strength, self.timed, self.run)) != 1:
            raise ValueError("每一项只能是 strength / timed / run 其中之一")
        return self


class Range(_Strict):
    model_config = ConfigDict(extra="forbid", populate_by_name=True)
    from_: int = Field(alias="from")
    to: int


class RunRanges(_Strict):
    speed: list[Range] = []
    heart: list[Range] = []


class FinishBody(WriteBody):
    drafts: dict[str, list[DraftPart]] = Field(description="workoutId → 草稿（▶ start 返回的，改好后发回）")
    skipReasons: dict[str, str] = Field({}, description="workoutId → 跳过原因")
    feel: Feel | None = None
    distanceKm: dict[str, float] = Field({}, description="跑步 workoutId → 距离 km")
    runRanges: dict[str, RunRanges] = Field({}, description="跑步 workoutId → 每段速度 / 心率的起止秒")
    seconds: float = Field(ge=0, le=86400, description="训练时长（秒）")

    def rule_input(self) -> tuple[dict[str, Any], dict[str, Any]]:
        drafts = {k: [p.model_dump(mode="json", exclude_none=True) for p in v] for k, v in self.drafts.items()}
        inp = {"skipReasons": self.skipReasons, "feel": self.feel.value if self.feel else None, "distanceKm": self.distanceKm,
               "runRanges": {k: v.model_dump(by_alias=True) for k, v in self.runRanges.items()}}
        return drafts, inp


RecordBody = body_of(record_edit.RecordDraft, "RecordBody", "改记录：GET 同一路径取草稿，改好后发回。", path=("sessionId",))


class AddSetBody(BaseModel):
    draft: record_edit.RecordDraft
    item: int
    part: int


class YogaBody(WriteBody):
    completed: bool = Field(description="true：完成（按视频或计划时长算训练时间）；false：没做完")
    feel: Feel | None = None
    note: str = Field("", description="备注，最多 500 字")


class VariantFromRecordBody(WriteBody):
    exerciseId: str
    asNew: bool = Field(description="true：存成新变体；false：更新原来的变体")
    name: str
    form: VariantFormBody


SessionTemplateBody = body_of(train_save.SessionTemplateDraft, "SessionTemplateBody",
                              "保存的训练：先 GET /v1/health/session-templates/draft 取草稿；带 id 是修改。")


class DateBody(WriteBody):
    date: str = Field(description="YYYY-MM-DD")


def _replacing(pairs: list[str]) -> dict[str, str]:
    out = {}
    for p in pairs:
        old, sep, new = p.partition(":")
        if not sep or not old or not new:
            raise ApiError(422, "invalid_input", "replace 要写成 旧变体id:新变体id")
        out[old] = new
    return out


def register(app: FastAPI, writer: Writer, current_user: Any) -> None:
    W = Annotated[WriteCall, Depends(writer.dependency(current_user))]
    U = Annotated[Any, Depends(current_user)]
    TZ = Annotated[str, Header(alias="X-Time-Zone")]
    tag: list[Any] = ["Health · 训练"]

    def run(call: WriteCall, body: WriteBody | None, rule: Any) -> dict[str, Any]:
        return writer.run(call, "health", body, rule)

    def not_found(what: str) -> ApiError:
        return ApiError(404, "not_found", f"找不到{what}")

    # MARK: start / finish

    @app.post("/v1/health/sessions/{session_id}/start", summary="▶ 开始训练", tags=tag,
              description="训练变成进行中。返回 pages（还没完成的项目，按顺序）和 drafts（按计划预填的草稿）。")
    def start(session_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        def rule(s: HealthState, now: Any) -> Any:
            c, pages, drafts = training.start(session_id, s, now.stamp)
            return c, {"pages": pages, "drafts": drafts}
        return run(call, body, rule)

    @app.post("/v1/health/sessions/{session_id}/finish", summary="完成训练", tags=tag,
              description="发回草稿：有完成的组 / 分段 → 完成；没有 → 跳过（可带原因）。返回提示文字和新 PR。")
    def finish(session_id: str, body: FinishBody, call: W) -> dict[str, Any]:
        def rule(s: HealthState, now: Any) -> Any:
            drafts, inp = body.rule_input()
            c, toast, prs = training.finish(session_id, s, drafts, inp, body.seconds, now.stamp)
            return c, {"toast": toast, "prs": prs}
        return run(call, body, rule)

    # MARK: records

    @app.get("/v1/health/sessions/{session_id}/record", summary="改记录的草稿", tags=tag, description="重量按用户的单位。")
    def record_draft(session_id: str, user: U, tz: TZ = "Asia/Tokyo") -> Any:
        s, fmt = writer.read(user.id, tz)
        se = s.session(session_id)
        d = record_edit.draft(session_id, s, fmt) if se is not None and se.status == SessionStatus.done else None
        if d is None:
            raise not_found("这次训练的记录")
        return jsonable_encoder(d)

    @app.post("/v1/health/sessions/{session_id}/record/add-set", summary="改记录：＋ 加一组", tags=tag,
              description="不保存，只返回多了一行的草稿（按上一行或计划预填）。")
    def record_add_set(session_id: str, body: AddSetBody, user: U, tz: TZ = "Asia/Tokyo") -> Any:
        s, fmt = writer.read(user.id, tz)
        record_edit.add_set(body.draft, body.item, body.part, s, fmt)
        return jsonable_encoder(body.draft)

    @app.put("/v1/health/sessions/{session_id}/record", summary="保存改过的记录", tags=tag,
             description="只能改近 6 周已完成的训练。一组都不剩的项目变成跳过。")
    def record_save(session_id: str, body: RecordBody, call: W) -> dict[str, Any]:  # type: ignore[valid-type]
        def rule(s: HealthState, now: Any) -> Any:
            d = to_draft(record_edit.RecordDraft, body, sessionId=session_id)
            return record_edit.save(d, s, now.today, now.format), None
        return run(call, body, rule)

    @app.delete("/v1/health/sessions/{session_id}/record", summary="删除记录", tags=tag,
                description="训练回到计划中：时间、感受、实际记录都清空。")
    def record_delete(session_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (training.delete_record(session_id, s), None))

    @app.post("/v1/health/sessions/{session_id}/yoga", summary="记录瑜伽 / 改记录", tags=tag,
              description="当天或以后才能记。改记录时第一次的时间不变。")
    def yoga_record(session_id: str, body: YogaBody, call: W) -> dict[str, Any]:
        return run(call, body, lambda s, now: (yoga.record(session_id, body.completed, body.feel, body.note, s, now.today, now.stamp), None))

    # MARK: save as variant

    @app.get("/v1/health/workouts/{workout_id}/save-variant", summary="把记录存成变体的草稿", tags=tag,
             description="按这次的记录预填；默认存成新变体「原名 · 日期」。plannedUses：以后计划里用到原变体的次数。")
    def variant_draft(workout_id: str, user: U, exercise_id: Annotated[str, Query(alias="exerciseId")],
                      tz: TZ = "Asia/Tokyo") -> dict[str, Any]:
        s, fmt = writer.read(user.id, tz)
        w = next((w for w in s.workouts if w.id == workout_id), None)
        x = s.exercise(exercise_id)
        se = s.session(w.sessionId) if w else None
        if w is None or x is None or se is None:
            raise not_found("这一项")
        d = train_save.variant_draft(workout_id, exercise_id, x.name, se.date, s, fmt)
        return {"exerciseId": d.exerciseId, "asNew": d.asNew, "name": d.name, "form": form_json(d.form),
                "plannedUses": train_save.planned_uses(exercise_id, s)}

    @app.post("/v1/health/variants/from-record", summary="把记录存成变体", tags=tag,
              description="asNew=true 存成同一动作的新变体；false 更新原来的变体（计划中的训练一起变）。")
    def variant_from_record(body: VariantFromRecordBody, call: W) -> dict[str, Any]:
        def rule(s: HealthState, now: Any) -> Any:
            d = train_save.VariantSaveDraft(body.exerciseId, body.asNew, body.name, rule_form(body.form))
            c, id = train_save.save_variant(d, s, now.new_id("ex"))
            return c, {"exerciseId": id}
        return run(call, body, rule)

    # MARK: saved trainings

    @app.get("/v1/health/session-templates/draft", summary="保存训练的草稿", tags=tag,
             description="从一次训练取：标题、开始时间、时长和项目。replace=旧变体id:新变体id 换成刚存的变体。")
    def template_draft(user: U, session: str, replace: Annotated[list[str], Query()] = []) -> Any:
        s = writer.state(user.id)
        if s.session(session) is None:
            raise not_found("这次训练")
        return jsonable_encoder(train_save.template_draft(session, _replacing(replace), s))

    @app.get("/v1/health/session-templates/{template_id}", summary="打开保存的训练", tags=tag)
    def open_template(template_id: str, user: U) -> Any:
        d = train_save.open_training(template_id, writer.state(user.id))
        if d is None:
            raise not_found("保存的训练")
        return jsonable_encoder(d)

    @app.post("/v1/health/session-templates", summary="保存训练", tags=tag, description="带 id（已有的）是修改，不带是新建。")
    def save_template(body: SessionTemplateBody, call: W) -> dict[str, Any]:  # type: ignore[valid-type]
        def rule(s: HealthState, now: Any) -> Any:
            d = to_draft(train_save.SessionTemplateDraft, body)
            new = now.new_id("tpl")
            tid = d.id if d.id is not None and any(t.id == d.id for t in s.sessionTemplates) else new
            return train_save.save_template(d, s, new, now.stamp), {"templateId": tid}
        return run(call, body, rule)

    @app.post("/v1/health/session-templates/{template_id}/apply", summary="用保存的训练新建一次训练", tags=tag,
              description="放在那天其他训练之后，不替换。")
    def apply_template(template_id: str, body: DateBody, call: W) -> dict[str, Any]:
        def rule(s: HealthState, now: Any) -> Any:
            r = train_save.apply(template_id, body.date, s, now.today, now.new_id)
            return r.changes, {"sessionId": r.sessionId}
        return run(call, body, rule)

    @app.delete("/v1/health/session-templates/{template_id}", summary="删除保存的训练", tags=tag)
    def delete_template(template_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (train_save.delete_template(template_id), None))

    # MARK: saved diet (opened to change; the diet routes save it)

    @app.get("/v1/health/diet-templates/{template_id}", summary="打开保存的饮食", tags=["Health · 饮食"],
             description="改好后用 POST /v1/health/diet-templates 发回（带 id 是修改）。")
    def open_diet(template_id: str, user: U) -> Any:
        d = train_save.open_diet(template_id, writer.state(user.id))
        if d is None:
            raise not_found("保存的饮食")
        return jsonable_encoder(d)
