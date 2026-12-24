// node --test supabase/tests   (Node ≥ 23 runs TypeScript directly)
import { test } from "node:test";
import assert from "node:assert/strict";
import { normalizeCode, checkRegister, checkPassword, checkName, newCode, CODE_ALPHABET } from "../functions/_shared/rules.ts";

test("codes: case, spaces, dashes and the PRP prefix do not matter (same as AccountRules.normalizeCode)", () => {
  assert.equal(normalizeCode(" prp-7k3q-m9 "), "PRP-7K3Q-M9");
  assert.equal(normalizeCode("prp 7k3q m9"), "PRP-7K3Q-M9");
  assert.equal(normalizeCode("PRP7K3QM9"), "PRP-7K3Q-M9");
  assert.equal(normalizeCode("7k3qm9"), "PRP-7K3Q-M9");
  assert.equal(normalizeCode("abc"), "ABC");
  assert.equal(normalizeCode(undefined), "");
});

test("register input", () => {
  const ok = { code: "PRP-7K3Q-M9", name: " 小林 ", email: " Lin@Example.com ", password: "12345678" };
  assert.deepEqual(checkRegister(ok), { ok: true, value: { code: "PRP-7K3Q-M9", name: "小林", email: "lin@example.com", password: "12345678" } });
  assert.deepEqual(checkRegister({ ...ok, password: "1234567" }), { ok: false, error: "weak_password" });
  assert.deepEqual(checkRegister({ ...ok, code: "  " }), { ok: false, error: "invalid_code" });
  assert.deepEqual(checkRegister({ ...ok, email: "lin" }), { ok: false, error: "invalid_input" });
  assert.deepEqual(checkRegister({ ...ok, name: "" }), { ok: false, error: "invalid_input" });
  assert.deepEqual(checkRegister({ ...ok, name: "名".repeat(21) }), { ok: false, error: "invalid_input" });
  assert.deepEqual(checkRegister(null), { ok: false, error: "invalid_input" });
  assert.deepEqual(checkRegister({ ...ok, password: 12345678 }), { ok: false, error: "invalid_input" });
});

test("admin checks", () => {
  assert.equal(checkPassword("12345678"), null);
  assert.equal(checkPassword("1234567"), "weak_password");
  assert.equal(checkName(" Jerry "), null);
  assert.equal(checkName("  "), "invalid_input");
});

test("new codes: PRP-XXXX-XX from an alphabet without look-alikes", () => {
  for (const ch of "01OIL") assert.ok(!CODE_ALPHABET.includes(ch));
  let i = 0;
  const seq = [0, 1, 2, 3, 4, 5];
  assert.equal(newCode(() => seq[i++ % 6] / CODE_ALPHABET.length), "PRP-" + CODE_ALPHABET.slice(0, 4) + "-" + CODE_ALPHABET.slice(4, 6));
  const c = newCode();
  assert.match(c, /^PRP-[A-Z2-9]{4}-[A-Z2-9]{2}$/);
  assert.equal(normalizeCode(c.toLowerCase()), c);
});
