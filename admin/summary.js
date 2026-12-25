// Turns a user's cloud rows (admin action `userData`) into what the admin page shows: 训练, 饮食, 一念.
// Plain functions, no DOM, so they are tested with Node (supabase/tests/admin_summary.test.ts).

const MEAL_NAMES = { wakeup: "起床", breakfast: "早餐", lunch: "午餐", preWorkout: "练前", postWorkout: "练后", dinner: "晚餐" };
export const TYPE_NAMES = { weight: "力量", yoga: "瑜伽", run: "跑步" };
const STATUS_NAMES = { planned: "计划", inProgress: "进行中", done: "完成", skipped: "跳过", logged: "已吃" };
const UNITS = { per100g: "g", piece: "个", scoop: " scoop" };
const FEEL_NAMES = { easy: "轻松", steady: "正好", hard: "吃力" };
/// Swift encodes Date as seconds since 2001-01-01.
export const SWIFT_EPOCH = 978307200;

export const statusName = (s) => STATUS_NAMES[s] ?? s ?? "";

function group(items) {
  const by = {};
  for (const r of items) (by[`${r.module}.${r.kind}`] ??= []).push(r.payload);
  return by;
}

const fmt = (n) => (Math.round(n * 10) / 10).toString();

/// One workout's records as a short line, e.g. "60×8 · 60×8" or "45s · 45s" or "30:00 · 5 km".
export function recordLine(actual) {
  return (actual ?? []).map((a) => {
    if (a.type === "timed") return (a.sets ?? []).map((s) => `${fmt(s.seconds)}s`).join(" · ");
    if (a.type === "run") {
      const min = Math.floor((a.durationSec ?? 0) / 60), sec = Math.round((a.durationSec ?? 0) % 60);
      return `${min}:${String(sec).padStart(2, "0")}${a.distanceKm ? ` · ${fmt(a.distanceKm)} km` : ""}`;
    }
    return (a.sets ?? []).map((s) => `${fmt(s.weightKg)}×${s.reps}`).join(" · ");
  }).filter(Boolean).join(" / ");
}

/// 训练: sessions newest first, each with its exercises in order.
export function training(items) {
  const g = group(items);
  const ex = new Map((g["health.exercises"] ?? []).map((e) => [e.id, e.name]));
  const ss = new Map((g["health.supersets"] ?? []).map((s) => [s.id, s.name]));
  const workouts = g["health.workouts"] ?? [];
  return (g["health.sessions"] ?? [])
    .sort((a, b) => (a.date === b.date ? a.order - b.order : a.date < b.date ? 1 : -1))
    .map((s) => ({
      id: s.id, date: s.date, title: s.title || TYPE_NAMES[s.type] || s.type, type: TYPE_NAMES[s.type] ?? s.type,
      status: statusName(s.status), feel: FEEL_NAMES[s.feel] ?? "", minutes: s.activeSec ? Math.round(s.activeSec / 60) : null,
      note: s.note ?? "",
      exercises: workouts.filter((w) => w.sessionId === s.id).sort((a, b) => a.order - b.order).map((w) => ({
        name: (w.supersetExerciseId ? ss.get(w.supersetExerciseId) : ex.get(w.exerciseId)) ?? "（已删除的动作）",
        status: statusName(w.status), record: recordLine(w.actual),
      })),
    }));
}

/// One portion, e.g. "鸡胸 150g", "鸡蛋 2个", "盐 适量".
export const portion = (p, food) =>
  `${food?.name ?? "（已删除的食材）"}${p.qty == null ? " 适量" : ` ${fmt(p.qty)}${UNITS[food?.unit?.kind] ?? ""}`}`;

const mealTypes = (items) => [...(items.find((r) => r.module === "health" && r.kind === "meta" && r.id === "mealTypes")?.payload ?? [])]
  .sort((a, b) => a.order - b.order);

/// 餐次 id → the user's name for it.
export const mealNames = (items) => ({ ...MEAL_NAMES, ...Object.fromEntries(mealTypes(items).map((t) => [t.id, t.name])) });

/// 饮食: days newest first, meals in the user's 餐次 order.
export function diet(items) {
  const g = group(items);
  const food = new Map((g["health.ingredients"] ?? []).map((i) => [i.id, i]));
  const types = mealTypes(items), names = mealNames(items);
  const order = (id) => { const i = types.findIndex((t) => t.id === id); return i < 0 ? Object.keys(MEAL_NAMES).indexOf(id) + 100 : i; };
  const days = new Map();
  for (const m of g["health.meals"] ?? []) {
    const list = m.logged?.items ?? m.items ?? [];
    const meal = {
      session: m.mealSession, name: names[m.mealSession] ?? m.mealSession,
      status: m.skipped ? "不吃" : statusName(m.status), note: m.note ?? "",
      items: list.map((p) => portion(p, food.get(p.ingredientId))),
    };
    (days.get(m.date) ?? days.set(m.date, []).get(m.date)).push(meal);
  }
  return [...days.entries()].sort((a, b) => (a[0] < b[0] ? 1 : -1))
    .map(([date, meals]) => ({ date, meals: meals.sort((a, b) => order(a.session) - order(b.session)) }));
}

/// 一念: records newest first, with the mood's symbol and name.
export function mind(items) {
  const g = group(items);
  const moods = new Map((g["mind.moods"] ?? []).map((m) => [m.id, m]));
  return (g["mind.entries"] ?? [])
    .map((e) => ({ ...e, ms: (e.at + SWIFT_EPOCH) * 1000 }))
    .sort((a, b) => b.ms - a.ms)
    .map((e) => {
      const m = moods.get(e.moodId);
      const time = new Date(e.ms).toLocaleTimeString("zh-CN", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: e.timeZone || undefined });
      return { date: e.date, time, mood: m ? `${m.symbol} ${m.name}` : e.moodId, text: e.text ?? "" };
    });
}
