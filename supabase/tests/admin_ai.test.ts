import { test } from "node:test";
import assert from "node:assert/strict";
// @ts-ignore plain JS module served to the browser
import { aiRecords } from "../../admin/ai.js";

const item = (module: string, kind: string, id: string, payload: any) => ({ module, kind, id, payload });
const items = [
  item("health", "ingredients", "egg", { id: "egg", name: "鸡蛋", unit: { kind: "piece", label: "1 个" } }),
  item("health", "ingredients", "rice", { id: "rice", name: "米饭", unit: { kind: "per100g", label: "100 g" } }),
  item("mind", "moods", "calm", { id: "calm", symbol: "🌿", name: "平静" }),
];
const meal = (list: any[], extra = {}) => ({ id: "2026-12-25:dinner", date: "2026-12-25", mealSession: "dinner", status: "planned", items: list, ...extra });
const up = (kind: string, id: string, payload: any) => ({ kind, id, date: payload?.date ?? null, payload });
const p = (id: string, status: string, extra: any = {}) => ({
  id, area: "diet", status, method: "PUT", path: "/v1/health/meals/2026-12-25:dinner", note: "加蛋白质", key: "Mac", message: null, reason: null,
  commitId: null, createdAt: "2026-12-25T10:00:00Z", decidedAt: null, body: null, changes: null, ...extra,
});

test("approved proposals of one confirmation are one record, with what was really written, before and after", () => {
  const was = meal([{ ingredientId: "rice", qty: 200 }]), now = meal([{ ingredientId: "rice", qty: 150 }, { ingredientId: "egg", qty: 1 }]);
  const r = aiRecords(items, [
    p("b", "approved", { commitId: "c1", decidedAt: "2026-12-25T11:00:00Z", note: "米饭减一点" }),
    p("a", "approved", { commitId: "c1", decidedAt: "2026-12-25T11:00:00Z" }),
    p("f", "failed", { commitId: "c1", decidedAt: "2026-12-25T11:00:00Z", message: "找不到这个食物" }),
  ], [{ commitId: "c1", before: [{ kind: "meals", id: was.id, payload: was, version: 1 }], ops: { clear: [], delete: [], upsert: [up("meals", now.id, now)] } }]);
  assert.deepEqual(r.map((x: any) => x.status), ["approved", "failed"]);
  assert.equal(r[0].statusName, "已写入"); assert.equal(r[0].area, "饮食"); assert.equal(r[0].at, "2026-12-25T11:00:00Z");
  assert.deepEqual(r[0].keys, ["Mac"]); assert.deepEqual(r[0].notes, ["加蛋白质", "米饭减一点"]);          // in proposing order
  assert.deepEqual(r[0].changes, [{ action: "修改", kind: "餐", label: "2026-12-25 晚餐", gone: ["米饭 200g"], added: ["米饭 150g", "鸡蛋 1个"] }]);
  assert.equal(r[1].message, "找不到这个食物");
});

test("others are one record each: what was proposed, and why it was not written", () => {
  const ops = { clear: [], delete: [], upsert: [up("meals", "2026-12-25:dinner", meal([{ ingredientId: "egg", qty: 1 }]))] };
  const r = aiRecords(items, [
    p("r", "rejected", { changes: ops, reason: "今天不想吃", decidedAt: "2026-12-25T12:00:00Z" }),
    p("w", "pending", { changes: ops, createdAt: "2026-12-25T13:00:00Z" }),
    p("x", "refused", { message: "这一餐已经记录了", key: null }),
  ], []);
  assert.deepEqual(r.map((x: any) => x.status), ["pending", "rejected", "refused"]);                       // newest first
  assert.equal(r[1].reason, "今天不想吃");
  assert.deepEqual(r[1].changes, [{ action: "提议", kind: "餐", label: "2026-12-25 晚餐", gone: [], added: ["鸡蛋 1个"] }]);
  assert.deepEqual(r[2].changes, []); assert.equal(r[2].message, "这一餐已经记录了"); assert.deepEqual(r[2].keys, []);
});

test("texts of the other rows; deleted, added and unreadable rows", () => {
  const target = { date: "2026-12-26", macro: { kcal: 2000, protein: 150, carb: 200, fat: 60 } };
  const session = { id: "s1", date: "2026-12-26", type: "run", status: "planned", plannedMin: 30, note: "慢跑" };
  const entry = { id: "e1", at: Date.UTC(2026, 11, 25, 1, 30) / 1000 - 978307200, timeZone: "Asia/Tokyo", date: "2026-12-25", moodId: "calm", text: "不错" };
  const food = { id: "tofu", name: "豆腐", unit: { kind: "per100g", label: "100 g" }, macro: { kcal: 80, protein: 8, carb: 2, fat: 4 } };
  const r = aiRecords(items, [p("a", "approved", { commitId: "c", decidedAt: "2026-12-25T11:00:00Z" })], [{
    commitId: "c", before: [{ kind: "sessions", id: "s1", payload: session }],
    ops: { clear: [], delete: [{ kind: "sessions", id: "s1" }], upsert: [
      up("day_targets", "2026-12-26", target), up("entries", "e1", entry), up("ingredients", "tofu", food),
      up("meals", "2026-12-25:dinner", meal([{ ingredientId: "tofu", qty: 100 }], { skipped: true })),   // a food made in the same change
      up("meta", "manualDietDays", ["2026-12-25"]), up("newkind", "z", null)] },
  }]);
  assert.deepEqual(r[0].changes, [
    { action: "删除", kind: "训练", label: "2026-12-26 跑步", gone: ["计划", "计划 30 min", "备注：慢跑"], added: [] },
    { action: "新增", kind: "某天目标", label: "2026-12-26", gone: [], added: ["2000 kcal · P 150 · C 200 · F 60"] },
    { action: "新增", kind: "一念记录", label: "2026-12-25", gone: [], added: ["🌿 平静 · 10:30", "不错"] },
    { action: "新增", kind: "食物", label: "豆腐", gone: [], added: ["每 100 g：80 kcal · P 8 · C 2 · F 4"] },
    { action: "新增", kind: "餐", label: "2026-12-25 晚餐", gone: [], added: ["不吃", "豆腐 100g"] },
    { action: "新增", kind: "newkind", label: "z", gone: [], added: [] },
  ]);
});
