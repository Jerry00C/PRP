// POST /functions/v1/delete-account  (Authorization: Bearer <access token>)  →  { ok: true }
// The signed-in user deletes their own account (App Store rule). The profile goes with it (on delete cascade);
// the invite code keeps its record with used_by = null.
import { adminClient, caller, cors, fail, json } from "../_shared/http.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return fail("method_not_allowed", 405);
  const db = adminClient();
  const user = await caller(req, db);
  if (!user) return fail("signed_out", 401);
  const { error } = await db.auth.admin.deleteUser(user.id);
  if (error) return fail("server_error", 500);
  return json({ ok: true });
});
