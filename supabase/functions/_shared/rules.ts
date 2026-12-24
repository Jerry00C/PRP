// Input rules shared by the Edge Functions. No imports, so Deno (Supabase) and Node (tests) both run it.
// Keep in step with Packages/PRPAccount/Sources/AccountDomain/Account.swift (AccountRules).

export const MIN_PASSWORD = 8;
export const MAX_NAME = 20;
/** No 0/O, 1/I/L, so a code read aloud or copied by hand is not misread. */
export const CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";

/** 「PRP-XXXX-XX」: case, spaces and dashes do not matter; the PRP prefix may be left out. */
export function normalizeCode(raw: unknown): string {
  if (typeof raw !== "string") return "";
  const s = raw.toUpperCase().replace(/[^A-Z0-9]/g, "");
  const body = s.startsWith("PRP") && s.length === 9 ? s.slice(3) : s;
  if (body.length !== 6) return s;
  return `PRP-${body.slice(0, 4)}-${body.slice(4)}`;
}

export function newCode(random: () => number = Math.random): string {
  let b = "";
  for (let i = 0; i < 6; i++) b += CODE_ALPHABET[Math.floor(random() * CODE_ALPHABET.length) % CODE_ALPHABET.length];
  return `PRP-${b.slice(0, 4)}-${b.slice(4)}`;
}

export function isEmail(s: string): boolean {
  return /^[^\s@]+@[^\s@.][^\s@]*\.[^\s@]*[^\s@.]$/.test(s);
}

export function checkPassword(p: unknown): string | null {
  if (typeof p !== "string") return "invalid_input";
  return p.length >= MIN_PASSWORD ? null : "weak_password";
}

export function checkName(n: unknown): string | null {
  if (typeof n !== "string") return "invalid_input";
  const t = n.trim();
  return t.length >= 1 && [...t].length <= MAX_NAME ? null : "invalid_input";
}

export type RegisterInput = { code: string; name: string; email: string; password: string };
export type Checked = { ok: true; value: RegisterInput } | { ok: false; error: string };

/** Errors: invalid_input · invalid_code · weak_password (the App shows its own message for each). */
export function checkRegister(body: unknown): Checked {
  if (!body || typeof body !== "object") return { ok: false, error: "invalid_input" };
  const b = body as Record<string, unknown>;
  if (typeof b.email !== "string" || typeof b.name !== "string") return { ok: false, error: "invalid_input" };
  const code = normalizeCode(b.code);
  if (!code) return { ok: false, error: "invalid_code" };
  const email = b.email.trim().toLowerCase();
  if (!isEmail(email) || checkName(b.name)) return { ok: false, error: "invalid_input" };
  const p = checkPassword(b.password);
  if (p) return { ok: false, error: p };
  return { ok: true, value: { code, name: b.name.trim(), email, password: b.password as string } };
}
