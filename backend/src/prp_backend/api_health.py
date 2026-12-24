"""Health routes: plan editing, meals, import / export. Each write runs the same rule as the App (ported, checked
against the Swift golden cases) through `Writer.run`."""
from typing import Annotated, Any

from fastapi import Depends, FastAPI, Query
from fastapi.encoders import jsonable_encoder
from pydantic import BaseModel, ConfigDict, Field

from prp_backend.api_write import ApiError, Now, WriteBody, WriteCall, Writer
from prp_backend.health import exchange
from prp_backend.health.model import CategoryType, PortionItem
from prp_backend.health.rules import diet, plan_edit
from prp_backend.health.rules.common import RuleError
from prp_backend.health.rules.dates import DateRange
from prp_backend.health.state import HealthChanges, HealthState


class ItemBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    id: str | None = Field(None, description="已有的 workout id（保留它）；新加的项不用填")
    exerciseId: str | None = Field(None, description="动作变体 id")
    supersetId: str | None = Field(None, description="超级组 id（和 exerciseId 二选一）")


class SessionBody(WriteBody):
    date: str = Field(description="日期 YYYY-MM-DD，今天或以后")
    type: CategoryType = Field(description="weight 力量 / run 跑步 / yoga 瑜伽")
    title: str = Field("", description="标题，最多 40 字")
    plannedStart: str = Field("", description="开始时间 HH:MM，可空")
    plannedMin: str | int = Field("", description="计划时长（分钟），可空")
    items: list[ItemBody] = Field(default_factory=list, description="按顺序的动作 / 超级组；跑步只能一个跑步计划；瑜伽不放")
    videoURL: str = Field("", description="瑜伽：YouTube 链接")
    videoTitle: str = ""
    videoMinutes: str | int = ""


class DurationBody(WriteBody):
    minutes: int = Field(ge=1, le=600, description="新的计划时长（分钟）")


class PortionBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    ingredientId: str
    qty: float | None = Field(description="数量：g / 个 / scoop；null = 适量")


class MealBody(WriteBody):
    items: list[PortionBody] = Field(description="这一餐的全部食材（至少一种）")
    log: bool = Field(False, description="true：同时记为已吃（只能今天或以前）")


class SkipBody(WriteBody):
    skipped: bool = Field(description="true：不吃；false：恢复")


class ReplaceBody(WriteBody):
    model_config = ConfigDict(extra="forbid", populate_by_name=True)
    from_: str = Field(alias="from", description="要换掉的食材 id")
    to: str = Field(description="换成的食材 id")
    qty: float | None = Field(None, description="新数量；不给就沿用原来的（单位不同时必须给）；null = 适量")


class ImportBody(WriteBody):
    model_config = ConfigDict(extra="forbid", populate_by_name=True)
    file: str = Field(description="prp_library 或 prp_plan 文件的 JSON 文本（schemaVersion 5）")
    from_: str | None = Field(None, alias="from", description="只导入这天及以后（YYYY-MM-DD）；早于今天的总会跳过")
    to: str | None = Field(None, description="只导入到这天为止")
    overwriteLibrary: bool = Field(False, description="同 id 内容不同的动作 / 食材：true 用文件的覆盖，false 保留 App 的")
    replaceMacroTarget: bool = Field(False, description="用文件的总热量目标替换 App 的")


def _meal(id: str, s: HealthState) -> Any:
    m = next((m for m in s.meals if m.id == id), None)
    if m is None:
        raise RuleError("找不到这一餐")
    return m


def register(app: FastAPI, writer: Writer, current_user: Any) -> None:
    W = Annotated[WriteCall, Depends(writer.dependency(current_user))]
    U = Annotated[Any, Depends(current_user)]
    tag: list[str | Any] = ["Health"]

    def run(call: WriteCall, body: WriteBody | None, rule: Any) -> dict[str, Any]:
        return writer.run(call, "health", body, rule)

    # MARK: 训练计划

    def draft(b: SessionBody, id: str | None) -> plan_edit.SessionDraft:
        return plan_edit.SessionDraft(
            date=b.date, type=b.type, id=id, title=b.title, plannedStart=b.plannedStart, plannedMin=str(b.plannedMin),
            items=[plan_edit.DraftItem(i.id or f"new_{k}", i.exerciseId, i.supersetId) for k, i in enumerate(b.items)],
            videoURL=b.videoURL, videoTitle=b.videoTitle, videoMinutes=str(b.videoMinutes))

    def save(d: plan_edit.SessionDraft, s: HealthState, now: Now) -> tuple[HealthChanges, Any]:
        r = plan_edit.save(d, s, now.today, now.new_id)
        return r.changes, {"sessionId": r.sessionId}

    @app.get("/v1/health/sessions/{session_id}/draft", summary="「编辑训练」的草稿", tags=tag,
             description="改好后（去掉 id）发给 PUT /v1/health/sessions/{id}。")
    def session_draft(session_id: str, user: U) -> Any:
        d = plan_edit.draft(session_id, writer.read(user.id, "UTC")[0])
        if d is None:
            raise ApiError(404, "not_found", "找不到这次训练")
        return jsonable_encoder(d)

    @app.post("/v1/health/sessions", summary="新建一次训练", tags=tag,
              description="排在当天最后。结果里的 sessionId 是新训练的 id。")
    def add_session(body: SessionBody, call: W) -> dict[str, Any]:
        return run(call, body, lambda s, now: save(draft(body, None), s, now))

    @app.put("/v1/health/sessions/{session_id}", summary="修改一次训练（整体）", tags=tag,
             description="只能改还没开始的训练。items 给出全部项：带 id 的保留，不在列表里的删除，没有 id 的新建。")
    def edit_session(session_id: str, body: SessionBody, call: W) -> dict[str, Any]:
        return run(call, body, lambda s, now: save(draft(body, session_id), s, now))

    @app.post("/v1/health/sessions/{session_id}/duration", summary="改一次训练的计划时长", tags=tag,
              description="例如「把明天的训练改成 30 分钟」。只能改还没开始的训练；会标记为手动修改。")
    def set_duration(session_id: str, body: DurationBody, call: W) -> dict[str, Any]:
        def rule(s: HealthState, now: Now) -> tuple[HealthChanges, Any]:
            d = plan_edit.draft(session_id, s)
            if d is None:
                raise RuleError("找不到这次训练")
            d.plannedMin = str(body.minutes)
            return save(d, s, now)
        return run(call, body, rule)

    @app.delete("/v1/health/sessions/{session_id}", summary="删除一次训练", tags=tag,
                description="只能删还没开始的训练，它的各项一起删除。")
    def delete_session(session_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (plan_edit.delete(session_id, s), None))

    # MARK: 饮食

    def portions(items: list[PortionBody]) -> list[PortionItem]:
        return [PortionItem(ingredientId=i.ingredientId, qty=i.qty) for i in items]

    @app.put("/v1/health/meals/{meal_id}", summary="改一餐的食材", tags=tag,
             description="meal_id 形如 2026-11-26:dinner。给出这一餐的全部食材；log=true 同时记为已吃。")
    def save_meal(meal_id: str, body: MealBody, call: W) -> dict[str, Any]:
        return run(call, body, lambda s, now: (diet.save(meal_id, portions(body.items), body.log, s, now.today, now.stamp), None))

    @app.post("/v1/health/meals/{meal_id}/replace-ingredient", summary="把一餐里的一种食材换成另一种", tags=tag,
              description="例如晚餐把牛肉换成鸡胸肉。数量默认沿用；单位不同（如 g → 个）时要给 qty。已记录的餐会按新内容重新记录。")
    def replace_ingredient(meal_id: str, body: ReplaceBody, call: W) -> dict[str, Any]:
        def rule(s: HealthState, now: Now) -> tuple[HealthChanges, Any]:
            m = _meal(meal_id, s)
            i = next((k for k, it in enumerate(m.items) if it.ingredientId == body.from_), None)
            if i is None:
                raise RuleError(f"这一餐里没有这个食材：{body.from_}")
            new, old = s.ingredient(body.to), s.ingredient(body.from_)
            if new is None:
                raise RuleError(f"找不到这个食材：{body.to}")
            if body.to != body.from_ and any(it.ingredientId == body.to for it in m.items):
                raise RuleError(f"这一餐里已经有这个食材：{body.to}")
            if "qty" in body.model_fields_set:
                qty = body.qty
            elif old is not None and old.unit.kind == new.unit.kind:
                qty = m.items[i].qty
            else:
                a = diet.UNIT_TEXT[old.unit.kind] if old else "?"
                raise RuleError(f"单位不同（{a} → {diet.UNIT_TEXT[new.unit.kind]}），请给出新的数量")
            items = list(m.items)
            items[i] = PortionItem(ingredientId=body.to, qty=qty)
            return diet.save(meal_id, items, m.is_logged, s, now.today, now.stamp), None
        return run(call, body, rule)

    @app.post("/v1/health/meals/{meal_id}/log", summary="记为已吃（按计划的食材）", tags=tag,
              description="只能记今天或以前的餐。")
    def log_meal(meal_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (diet.log(meal_id, s, now.today, now.stamp), None))

    @app.post("/v1/health/meals/{meal_id}/undo", summary="撤销已吃", tags=tag, description="回到计划状态，食材不变。")
    def undo_meal(meal_id: str, call: W, body: WriteBody | None = None) -> dict[str, Any]:
        return run(call, body, lambda s, now: (diet.undo(meal_id, s), None))

    @app.post("/v1/health/meals/{meal_id}/skip", summary="不吃 / 恢复", tags=tag,
              description="skipped=true 标为不吃，false 恢复；已经是这个状态就不改。已记录的餐要先撤销。")
    def skip_meal(meal_id: str, body: SkipBody, call: W) -> dict[str, Any]:
        def rule(s: HealthState, now: Now) -> tuple[HealthChanges, Any]:
            m = _meal(meal_id, s)
            return (HealthChanges() if (m.skipped is True) == body.skipped else diet.toggle_skip(meal_id, s)), None
        return run(call, body, rule)

    # MARK: 导入 / 导出

    @app.post("/v1/health/import", summary="导入动作库或训练 / 饮食计划", tags=tag,
              description="先用 ?dryRun=true 看预览（result.preview：新增、冲突、覆盖的日期、手动修改提醒），再正式导入。"
                          "文件有问题时返回 invalid_file，missing 列出找不到的引用。")
    def import_file(body: ImportBody, call: W) -> dict[str, Any]:
        def rule(s: HealthState, now: Now) -> tuple[HealthChanges, Any]:
            p = exchange.preview(exchange.parse(body.file.encode(), s), s, now.today, DateRange(body.from_, body.to),
                                 exchange.ImportOptions(body.overwriteLibrary, body.replaceMacroTarget))
            return exchange.changes(p, s), {"preview": exchange.preview_json(p)}
        return run(call, body, rule)

    @app.get("/v1/health/export", summary="导出记录（prp_records）", tags=tag,
             description="file 是导出的文件内容，fileName 是建议的文件名，summary 是预览的几行。")
    def export(user: Annotated[Any, Depends(current_user)],
               from_: Annotated[str | None, Query(alias="from", description="从这天（YYYY-MM-DD），不填 = 不限")] = None,
               to: Annotated[str | None, Query(description="到这天，不填 = 不限")] = None) -> dict[str, Any]:
        st = writer.state(user.id)
        r = DateRange(from_, to)
        f = exchange.records(st, r, writer.now("Asia/Tokyo").stamp)
        return {"file": f, "fileName": exchange.file_name(r), "summary": [list(x) for x in exchange.summary(f)]}

