// POST /functions/v1/admin  { action, ... }  (Authorization: Bearer <access token of an admin>)
// Used by admin/index.html. Only users with profiles.is_admin = true get past the check.
//   me                                   → { isAdmin, name }
//   users                                → { users: [{ id, email, name, isAdmin, createdAt, lastSignInAt }] }
//   setPassword  { userId, password }    → { ok }
//   setName      { userId, name }        → { ok }
//   deleteUser   { userId }              → { ok }        (not yourself)
//   invites                              → { invites: [{ code, note, createdAt, claimedAt, usedEmail, usedBy }] }
//   createInvite { note }                → { code }
//   revokeInvite { code }                → { ok }        (unused codes only)
//   setBanned    { userId, banned }      → { ok }        (停用 / 恢复; not yourself; a banned user cannot log in)
//   userData     { userId }              → { items: [{ module, kind, id, date, payload, updatedAt }] }   Health + 一念, read only
//   changes      { userId }              → { changes: [{ at, module, actor, upserts, deletes, clears }] }  last 100
//   proposals    { userId }              → { proposals: [{ id, area, status, method, path, note, message, reason, commitId, createdAt,
//                                            decidedAt, changes, key }], commits: [{ commitId, ops, before }] }
//                                          what the AI proposed, newest 200, and what was written for the approved ones; read only
import { adminClient, body, caller, cors, fail, json } from "../_shared/http.ts";
import { checkName, checkPassword, newCode, normalizeCode } from "../_shared/rules.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return fail("method_not_allowed", 405);
  const db = adminClient();
  const user = await caller(req, db);
  if (!user) return fail("signed_out", 401);
  const { data: me } = await db.from("profiles").select("name, is_admin").eq("id", user.id).maybeSingle();
  const b = (await body(req)) ?? {};

  if (b.action === "me") return json({ isAdmin: me?.is_admin === true, name: me?.name ?? null });
  if (me?.is_admin !== true) return fail("not_admin", 403);

  const userId = typeof b.userId === "string" ? b.userId : "";

  switch (b.action) {
    case "users": {
      const { data, error } = await db.auth.admin.listUsers({ page: 1, perPage: 200 });
      if (error) return fail("server_error", 500);
      const { data: profiles } = await db.from("profiles").select("id, name, is_admin");
      const byId = new Map((profiles ?? []).map((p) => [p.id, p]));
      return json({
        users: data.users.map((u) => ({
          id: u.id, email: u.email, name: byId.get(u.id)?.name ?? null, isAdmin: byId.get(u.id)?.is_admin === true,
          createdAt: u.created_at, lastSignInAt: u.last_sign_in_at ?? null,
          bannedUntil: (u as { banned_until?: string }).banned_until ?? null,
        })),
      });
    }
    case "setPassword": {
      const e = checkPassword(b.password);
      if (e || !userId) return fail(e ?? "invalid_input");
      const { error } = await db.auth.admin.updateUserById(userId, { password: b.password as string });
      return error ? fail(error.message, 400) : json({ ok: true });
    }
    case "setName": {
      if (checkName(b.name) || !userId) return fail("invalid_input");
      const { error } = await db.from("profiles").update({ name: (b.name as string).trim() }).eq("id", userId);
      return error ? fail("server_error", 500) : json({ ok: true });
    }
    case "deleteUser": {
      if (!userId) return fail("invalid_input");
      if (userId === user.id) return fail("cannot_delete_self");
      const { error } = await db.auth.admin.deleteUser(userId);
      return error ? fail("server_error", 500) : json({ ok: true });
    }
    case "invites": {
      const { data, error } = await db.from("invite_codes").select("*").order("created_at", { ascending: false });
      if (error) return fail("server_error", 500);
      return json({
        invites: data.map((c) => ({
          code: c.code, note: c.note, createdAt: c.created_at, claimedAt: c.claimed_at, usedEmail: c.used_email, usedBy: c.used_by,
        })),
      });
    }
    case "createInvite": {
      const note = typeof b.note === "string" ? b.note.trim().slice(0, 40) : null;
      for (let i = 0; i < 5; i++) {
        const code = newCode(() => crypto.getRandomValues(new Uint32Array(1))[0] / 2 ** 32);
        const { error } = await db.from("invite_codes").insert({ code, note: note || null });
        if (!error) return json({ code });
      }
      return fail("server_error", 500);
    }
    case "revokeInvite": {
      const code = normalizeCode(b.code);
      const { data, error } = await db.from("invite_codes").delete().eq("code", code).is("claimed_at", null).select("code");
      if (error) return fail("server_error", 500);
      return data && data.length ? json({ ok: true }) : fail("already_used");
    }
    case "setBanned": {
      if (!userId) return fail("invalid_input");
      if (userId === user.id) return fail("cannot_ban_self");
      const { error } = await db.auth.admin.updateUserById(userId, { ban_duration: b.banned === true ? "876000h" : "none" });
      return error ? fail(error.message, 400) : json({ ok: true });
    }
    case "userData": {
      if (!userId) return fail("invalid_input");
      const items: unknown[] = [];
      for (let from = 0; ; from += 1000) {                  // PostgREST returns at most 1000 rows per call
        const { data, error } = await db.from("items").select("module, kind, id, date, payload, updated_at")
          .eq("user_id", userId).order("module").order("kind").order("id").range(from, from + 999);
        if (error) return fail("server_error", 500);
        for (const r of data) {
          items.push({ module: r.module, kind: r.kind, id: r.id, date: r.date, payload: r.payload, updatedAt: r.updated_at });
        }
        if (data.length < 1000) break;
      }
      return json({ items });
    }
    case "changes": {
      if (!userId) return fail("invalid_input");
      const { data, error } = await db.from("change_log").select("at, module, actor, ops").eq("user_id", userId)
        .order("at", { ascending: false }).limit(100);
      if (error) return fail("server_error", 500);
      return json({
        changes: data.map((c) => ({
          at: c.at, module: c.module, actor: c.actor,
          upserts: (c.ops?.upsert ?? []).map((u: { kind: string; id: string }) => `${u.kind}/${u.id}`),
          deletes: (c.ops?.delete ?? []).map((d: { kind: string; id: string }) => `${d.kind}/${d.id}`),
          clears: c.ops?.clear ?? [],
        })),
      });
    }
    case "proposals": {
      if (!userId) return fail("invalid_input");
      const { data, error } = await db.from("agent_proposals")
        .select("id, area, status, method, path, note, message, reason, commit_id, created_at, decided_at, changes, token_id")
        .eq("user_id", userId).order("seq", { ascending: false }).limit(200);
      if (error) return fail("server_error", 500);
      const { data: tokens, error: tokenError } = await db.from("agent_tokens").select("id, name").eq("user_id", userId);
      if (tokenError) return fail("server_error", 500);
      const names = new Map(tokens.map((t) => [t.id, t.name]));
      const ids = [...new Set(data.filter((p) => p.status === "approved" && p.commit_id).map((p) => `proposals:${p.commit_id}`))];
      const commits: unknown[] = [];
      for (let i = 0; i < ids.length; i += 50) {              // the ids go in the URL, so not all at once
        const { data: log, error: logError } = await db.from("change_log").select("request_id, ops, before")
          .eq("user_id", userId).in("request_id", ids.slice(i, i + 50));
        if (logError) return fail("server_error", 500);
        for (const c of log) commits.push({ commitId: c.request_id.slice("proposals:".length), ops: c.ops, before: c.before });
      }
      return json({
        proposals: data.map((p) => ({
          id: p.id, area: p.area, status: p.status, method: p.method, path: p.path, note: p.note, message: p.message,
          reason: p.reason, commitId: p.commit_id, createdAt: p.created_at, decidedAt: p.decided_at, changes: p.changes,
          key: names.get(p.token_id) ?? null,
        })),
        commits,
      });
    }
    default:
      return fail("unknown_action");
  }
});
