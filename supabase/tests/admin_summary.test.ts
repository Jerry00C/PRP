import { test } from "node:test";
import assert from "node:assert/strict";
// @ts-ignore plain JS module served to the browser
import { diet, mind, recordLine, training } from "../../admin/summary.js";

const row = (module: string, kind: string, payload: any, id = payload.id) => ({ module, kind, id, date: payload.date ?? null, payload });

const items = [
  row("health", "exercises", { id: "x1", name: "深蹲" }),
  row("health", "supersets", { id: "ss1", name: "核心组" }),
  row("health", "sessions", { id: "s1", date: "2026-12-17", order: 0, type: "weight", title: "腿", status: "done", feel: "hard", activeSec: 3000 }),
  row("health", "sessions", { id: "s2", date: "2026-12-18", order: 0, type: "run", status: "planned" }),
  row("health", "workouts", { id: "w2", sessionId: "s1", order: 1, supersetExerciseId: "ss1", status: "skipped" }),
  row("health", "workouts", { id: "w1", sessionId: "s1", order: 0, exerciseId: "x1", status: "done",
    actual: [{ type: "setsReps", exerciseId: "x1", sets: [{ setIndex: 0, weightKg: 60, reps: 8, restSec: 90 }, { setIndex: 1, weightKg: 62.5, reps: 6, restSec: 0 }] }] }),
  row("health", "ingredients", { id: "i1", name: "鸡胸", unit: { kind: "per100g", label: "100 g" } }),
  row("health", "ingredients", { id: "i2", name: "鸡蛋", unit: { kind: "piece", label: "1 个" } }),
  row("health", "meta", [{ id: "dinner", name: "晚饭", order: 0 }, { id: "breakfast", name: "早饭", order: 1 }], "mealTypes"),
  row("health", "meals", { id: "2026-12-18:breakfast", date: "2026-12-18", mealSession: "breakfast", status: "logged",
    items: [{ ingredientId: "i2", qty: 1 }], logged: { items: [{ ingredientId: "i2", qty: 2 }] } }),
  row("health", "meals", { id: "2026-12-18:dinner", date: "2026-12-18", mealSession: "dinner", status: "planned",
    items: [{ ingredientId: "i1", qty: 150 }, { ingredientId: "gone", qty: null }] }),
  row("health", "meals", { id: "2026-12-17:lunch", date: "2026-12-17", mealSession: "lunch", status: "planned", skipped: true, items: [] }),
  row("mind", "moods", { id: "calm", symbol: "🌿", name: "平静" }),
  // 2026-12-18 09:30 Tokyo = 00:30 UTC; Swift seconds since 2001-01-01
  row("mind", "entries", { id: "e1", at: Date.UTC(2026, 11, 18, 0, 30) / 1000 - 978307200, timeZone: "Asia/Tokyo", date: "2026-12-18", moodId: "calm", text: "早上跑了步" }),
  row("mind", "entries", { id: "e2", at: Date.UTC(2026, 11, 17, 0, 30) / 1000 - 978307200, timeZone: "Asia/Tokyo", date: "2026-12-17", moodId: "gone" }),
];

test("training: newest first, exercises in order with their records", () => {
  const t = training(items);
  assert.deepEqual(t.map((s: any) => s.id), ["s2", "s1"]);
  assert.equal(t[0].title, "跑步");
  assert.equal(t[1].title, "腿"); assert.equal(t[1].status, "完成"); assert.equal(t[1].feel, "吃力"); assert.equal(t[1].minutes, 50);
  assert.deepEqual(t[1].exercises, [
    { name: "深蹲", status: "完成", record: "60×8 · 62.5×6" },
    { name: "核心组", status: "跳过", record: "" },
  ]);
});

test("record lines for timed and run", () => {
  assert.equal(recordLine([{ type: "timed", sets: [{ seconds: 45 }, { seconds: 40 }] }]), "45s · 40s");
  assert.equal(recordLine([{ type: "run", durationSec: 1805, distanceKm: 5.04 }]), "30:05 · 5 km");
});

test("diet: days newest first, meals in the user's order, logged items win", () => {
  const d = diet(items);
  assert.deepEqual(d.map((x: any) => x.date), ["2026-12-18", "2026-12-17"]);
  assert.deepEqual(d[0].meals.map((m: any) => m.name), ["晚饭", "早饭"]);
  assert.deepEqual(d[0].meals[0].items, ["鸡胸 150g", "（已删除的食材） 适量"]);
  assert.deepEqual(d[0].meals[1].items, ["鸡蛋 2个"]);
  assert.equal(d[0].meals[1].status, "已吃");
  assert.equal(d[1].meals[0].status, "不吃");
});

test("mind: newest first, local time of the record", () => {
  const m = mind(items);
  assert.deepEqual(m.map((e: any) => e.date), ["2026-12-18", "2026-12-17"]);
  assert.equal(m[0].time, "09:30");
  assert.equal(m[0].mood, "🌿 平静"); assert.equal(m[0].text, "早上跑了步");
  assert.equal(m[1].mood, "gone");
});
