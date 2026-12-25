// The AI's proposals (admin action `proposals`) as records a person can read: what the AI wanted, what the user decided,
// and what was written. Approving an area writes all its proposals as one change, so they are one record, taken from
// change_log (the rows before and after). Everything else is one record per proposal, with the rows it asked for.
// Plain functions, no DOM; tested with Node (supabase/tests/admin_ai.test.ts).
import { mealNames, portion, recordLine, statusName, SWIFT_EPOCH, TYPE_NAMES } from "./summary.js";

export const AREAS = { train: "训练", diet: "饮食", target: "营养目标", mind: "一念" };
export const STATUSES = { pending: "待确认", approved: "已写入", rejected: "用户拒绝", failed: "执行失败", refused: "不符合规则" };
const KINDS = {
  sessions: "训练", workouts: "训练动作", categories: "动作", exercises: "动作变体", supersets: "超级组", meals: "餐", ingredients: "食物",
  day_targets: "某天目标", weights: "体重", session_templates: "训练模板", meal_templates: "一餐模板", day_templates: "一天模板",
  week_templates: "一周模板", macro_week_templates: "一周热量模板", entries: "一念记录", moods: "心情",
};
const META = { macroTarget: "总目标", mealTypes: "餐次" };

const macro = (m) => (m ? `${m.kcal} kcal · P ${m.protein} · C ${m.carb} · F ${m.fat}` : "");

/// A row's title and details. `ctx.get(kind, id)` finds the rows it points to.
function describe(kind, id, x, ctx) {
  if (x == null || typeof x !== "object") return { label: id, lines: [] };
  const name = (k, i) => ctx.get(k, i)?.name;
  const exercise = (i) => { const e = ctx.get("exercises", i), c = e && name("categories", e.categoryId); return e ? (c ? `${c} · ${e.name}` : e.name) : "（已删除的动作）"; };
  switch (kind) {
    case "meals": return {
      label: `${x.date} ${ctx.meals[x.mealSession] ?? x.mealSession}`,
      lines: [x.skipped && "不吃", x.logged && "已吃", ...(x.logged?.items ?? x.items ?? []).map((p) => portion(p, ctx.get("ingredients", p.ingredientId))), macro(x.logged?.macro)],
    };
    case "sessions": return {
      label: `${x.date} ${x.title || TYPE_NAMES[x.type] || x.type}`,
      lines: [statusName(x.status), x.plannedStart && `${x.plannedStart} 开始`, x.plannedMin != null && `计划 ${x.plannedMin} min`, x.note && `备注：${x.note}`],
    };
    case "workouts": return {
      label: `${ctx.get("sessions", x.sessionId)?.date ?? ""} ${x.exerciseId ? exercise(x.exerciseId) : name("supersets", x.supersetExerciseId) ?? "超级组"}`.trim(),
      lines: [statusName(x.status), recordLine(x.actual)],
    };
    case "exercises": return { label: exercise(id), lines: [] };
    case "ingredients": return { label: x.name, lines: [`每 ${x.unit?.label ?? ""}：${macro(x.macro)}`] };
    case "day_targets": return { label: x.date ?? id, lines: [macro(x.macro), x.note && `备注：${x.note}`] };
    case "entries": {
      const m = ctx.get("moods", x.moodId);
      const time = new Date((x.at + SWIFT_EPOCH) * 1000).toLocaleTimeString("zh-CN", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: x.timeZone || undefined });
      return { label: x.date, lines: [`${m ? `${m.symbol} ${m.name}` : x.moodId} · ${time}`, x.text] };
    }
    case "meta": return { label: META[id] ?? id, lines: id === "macroTarget" ? [macro(x.macro)] : [] };
    default: return { label: x.name || x.title || id, lines: [] };
  }
}

/// `before` is null for a proposal that was not written: the rows as they were are not known.
function changesOf(items, ops, before) {
  if (!ops) return [];
  const was = new Map((before ?? []).map((r) => [`${r.kind}/${r.id}`, r]));
  const now = new Map((ops.upsert ?? []).map((r) => [`${r.kind}/${r.id}`, r]));
  const current = new Map(items.map((r) => [`${r.kind}/${r.id}`, r]));
  const meals = mealNames(items);
  const reader = (...maps) => ({ meals, get: (k, i) => maps.map((m) => m.get(`${k}/${i}`)?.payload).find(Boolean) });
  const lines = (r, ctx) => { if (!r) return null; const d = describe(r.kind, r.id, r.payload, ctx); return { label: d.label, lines: d.lines.filter(Boolean) }; };
  return [...new Set([...was.keys(), ...now.keys(), ...(ops.delete ?? []).map((d) => `${d.kind}/${d.id}`)])]
    .filter((k) => k !== "meta/manualDietDays")                                      // bookkeeping of a meal change
    .map((k) => {
      const [kind, ...rest] = k.split("/"), id = rest.join("/");
      const a = lines(was.get(k), reader(was, now, current)), b = lines(now.get(k), reader(now, current, was));
      const known = a ?? b ?? lines(current.get(k), reader(current));
      return {
        action: !b ? "删除" : !before ? "提议" : a ? "修改" : "新增",
        kind: kind === "meta" ? "设置" : KINDS[kind] ?? kind, label: (b ?? known)?.label ?? id,
        gone: a ? a.lines.filter((l) => !b?.lines.includes(l)) : [], added: b ? b.lines.filter((l) => !a?.lines.includes(l)) : [],
      };
    });
}

/// Newest first. `proposals` come newest first; `commits` are the change_log rows of the approved ones.
export function aiRecords(items, proposals, commits) {
  const out = [], approved = new Map();
  for (const p of proposals) {
    if (p.status === "approved" && approved.has(p.commitId)) {
      const r = approved.get(p.commitId);
      if (p.note) r.notes.unshift(p.note);
      if (p.key && !r.keys.includes(p.key)) r.keys.push(p.key);
      continue;
    }
    const commit = p.status === "approved" ? commits.find((c) => c.commitId === p.commitId) : null;
    const r = {
      status: p.status, statusName: STATUSES[p.status] ?? p.status, area: AREAS[p.area] ?? p.area, at: p.decidedAt ?? p.createdAt,
      keys: p.key ? [p.key] : [], notes: p.note ? [p.note] : [], reason: p.reason ?? "", message: p.message ?? "",
      changes: commit ? changesOf(items, commit.ops, commit.before ?? []) : changesOf(items, p.changes, null),
    };
    if (p.status === "approved") approved.set(p.commitId, r);
    out.push(r);
  }
  return out.sort((a, b) => new Date(b.at) - new Date(a.at));                         // stable: same time keeps the order
}
