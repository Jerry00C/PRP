# PRP on Supabase: accounts and data

This folder holds everything the server needs: login, registration with an invite code, logout, account deletion, the admin page, and (since 2026-12-18) all Health and 一念 data. The App keeps no local Health / 一念 database; only the in-progress training draft stays on the phone. Finance stays on the phone and is hidden in the first release. The app and the admin page only ever use the **public** key. The service role key exists only inside Supabase.

```
supabase/
  migrations/20261218000000_account.sql   tables: profiles, invite_codes (+ RLS)
  migrations/20261218010000_service_role_grants.sql
  migrations/20261218020000_items.sql     Health + 一念 data: items, change_log, items_load(), items_apply()
  functions/register/        sign up with an invite code (public sign-up is off)
  functions/delete-account/  a user deletes their own account
  functions/admin/           used by admin/index.html (users, password reset, disable, invite codes, view data)
  functions/_shared/         input rules (rules.ts, tested with Node) and HTTP helpers
  tests/rules.test.ts        node --test supabase/tests
```

## 1. Dashboard settings (once)

1. **Turn off public sign-up.** Go to Authentication → Sign In / Providers. Leave **Email** enabled and switch **Allow new users to sign up** off. Accounts are then created only by the `register` function.
2. **Get the two values for `.env`.** Copy `.env.example` to `.env` in the repo root and fill in:
   - `SUPABASE_URL`: Project Settings → Data API → Project URL
   - `SUPABASE_ANON_KEY`: Project Settings → API Keys → **Publishable key** (`sb_publishable_…`), or the legacy **anon public** key

   Never put the service_role / secret key in `.env`.
3. Run `python3 scripts/sync_env.py`. It writes `PRP/Platform/SupabaseEnv.generated.swift` and `admin/config.js`. Neither file is committed.

No email or SMS provider is needed. Nothing is sent, because registration needs no confirmation and only the admin resets passwords.

## 2. Database

Paste the files in `migrations/` into **SQL Editor** and run them in order: `20261218000000_account.sql`, `20261218010000_service_role_grants.sql`, then `20261218020000_items.sql`. New Supabase projects no longer grant tables to `service_role` automatically, and without the second file the functions fail with `server_error`. With the CLI linked (see step 3), `supabase db push` runs them.

### How Health and 一念 are stored

- `items`: one row per record: `(user_id, module, kind, id)`, plus `date` and `payload` (the record's JSON as the App encodes it).
  - `module` is `health` or `mind`.
  - `kind` is the old local table name: categories, exercises, supersets, ingredients, sessions, workouts, meals, day_targets, weights, session_templates … macro_week_templates, meta; for 一念, moods and entries.
- `change_log`: every write, with who made it (`user` now; `admin` / `ai` later).
- The App cannot touch the tables. It calls two functions, which always use the caller's own id:
  - `rpc/items_load { p_module }` returns `[{kind, id, payload}]`.
  - `rpc/items_apply { p_module, p_ops: {clear: [kind], delete: [{kind, id}], upsert: [{kind, id, date, payload}]} }` runs in one transaction: clear first, then delete, then upsert.
- Deleting a user deletes their rows (`on delete cascade`).
- The App shows a change at once and sends it in the background. If sending fails, it says 「没连上网…刚才的修改没有保存」 and reloads.
  - Starting a training and every set work offline: the draft is a file on the phone.
  - 完成 needs the network; if it fails, the training stays in progress.
  - Import and 🗑 Clear wait for the server.
  - When the App comes back to the front it reloads, so changes made elsewhere (admin, later AI) show up.

## 3. Edge Functions (CLI)

```sh
brew install supabase/tap/supabase
supabase login                                   # opens the browser
supabase link --project-ref <project-ref>        # the part before .supabase.co in SUPABASE_URL
supabase functions deploy register --no-verify-jwt
supabase functions deploy delete-account --no-verify-jwt
supabase functions deploy admin --no-verify-jwt
```

`--no-verify-jwt` is needed because `register` is called before anyone has signed in. `delete-account` and `admin` check the caller's token themselves (`_shared/http.ts → caller`), and `admin` also checks `profiles.is_admin`. If `supabase link` asks you to run `supabase init` first, run it. It only adds `supabase/config.toml`.

## 4. The first account (you)

1. Create your own invite code in SQL Editor:
   ```sql
   insert into public.invite_codes (code, note)
   select 'PRP-' || substr(c, 1, 4) || '-' || substr(c, 5, 2), '我自己'
   from (select string_agg(substr('ABCDEFGHJKMNPQRSTUVWXYZ23456789', 1 + floor(random() * 31)::int, 1), '') as c
         from generate_series(1, 6)) s
   returning code;
   ```
2. Register in the app with that code.
3. Make yourself the admin:
   ```sql
   update public.profiles set is_admin = true
   where id = (select id from auth.users where email = 'your@email.com');
   ```

## 5. Admin page

```sh
python3 scripts/sync_env.py
cd admin && python3 -m http.server 8787          # then open http://localhost:8787
```

Sign in with your admin account. The page has two tabs:
- **用户**: lists every user. You can:
  - 查看 their 训练, 饮食, 一念 and 修改记录 (read only).
  - Reset a password (type one or click 随机, then tell the person).
  - 停用 / 恢复: a disabled user cannot log in; their data stays.
  - Delete the user, together with all their cloud data.
- **邀请码**: creates a one-use code per person (write who it is for), lists the codes as 未使用 or 已用 with the email that used them, and lets you revoke a code that is still unused.

If the admin page is not available, you can still set a password in SQL Editor:
```sql
update auth.users set encrypted_password = extensions.crypt('new-password', extensions.gen_salt('bf'))
where email = 'their@email.com';
```

## API

| Call | Who | Body | Answer |
| --- | --- | --- | --- |
| `POST /functions/v1/register` | anyone | `{ code, name, email, password }` | `{ ok }` or 400 `{ error: invalid_input \| invalid_code \| email_taken \| weak_password }` |
| `POST /functions/v1/delete-account` | signed in | — | `{ ok }` |
| `POST /functions/v1/admin` | admin | `{ action: me \| users \| setPassword \| setName \| deleteUser \| setBanned \| userData \| changes \| proposals \| invites \| createInvite \| revokeInvite, … }` | see the header of `functions/admin/index.ts` |
| `POST /rest/v1/rpc/items_load` | signed in, own data | `{ p_module: "health" \| "mind" }` | `[{ kind, id, payload }]` |
| `POST /rest/v1/rpc/items_apply` | signed in, own data | `{ p_module, p_ops }` | — |
| `POST /auth/v1/token?grant_type=password \| refresh_token` | anyone | Supabase Auth | session |
| `GET / PATCH /rest/v1/profiles?id=eq.<uid>` | signed in, own row only | `{ name }` | — |
