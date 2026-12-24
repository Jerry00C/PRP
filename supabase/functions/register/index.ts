// POST /functions/v1/register  { code, name, email, password }  →  { ok: true }  |  400 { error }
// Public sign-up is off in Supabase; this is the only way to create an account. The code is claimed first (so two
// people can't use it at the same time) and released again if the account can't be created.
// Errors: invalid_input · invalid_code · email_taken · weak_password
import { adminClient, body, cors, fail, json } from "../_shared/http.ts";
import { checkRegister } from "../_shared/rules.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return fail("method_not_allowed", 405);

  const checked = checkRegister(await body(req));
  if (!checked.ok) return fail(checked.error);
  const { code, name, email, password } = checked.value;
  const db = adminClient();

  const { data: claimed, error: claimError } = await db.from("invite_codes")
    .update({ claimed_at: new Date().toISOString(), used_email: email })
    .eq("code", code).is("claimed_at", null).select("code");
  if (claimError) return fail("server_error", 500);
  if (!claimed || claimed.length === 0) return fail("invalid_code");

  const release = () => db.from("invite_codes").update({ claimed_at: null, used_email: null }).eq("code", code);

  const { data: created, error } = await db.auth.admin.createUser({
    email, password, email_confirm: true, user_metadata: { name },
  });
  if (error || !created.user) {
    await release();
    const c = (error as { code?: string } | null)?.code ?? "";
    if (c === "email_exists" || /already (been )?registered/i.test(error?.message ?? "")) return fail("email_taken");
    if (c === "weak_password") return fail("weak_password");
    return fail("server_error", 500);
  }

  const id = created.user.id;
  const { error: profileError } = await db.from("profiles").insert({ id, name });
  if (profileError) {
    await db.auth.admin.deleteUser(id);
    await release();
    return fail("server_error", 500);
  }
  await db.from("invite_codes").update({ used_by: id }).eq("code", code);
  return json({ ok: true });
});
