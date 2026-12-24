-- PRP 账号 (docs/mocks/PRP_UI_Mock_v8_Auth.html, 2026-12-18)
-- profiles: one row per user (name, admin flag). Users read their own row and may change only `name`.
-- invite_codes: one code per person, used once. No client access at all; only the Edge Functions (service role).

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 20),
  is_admin boolean not null default false,
  created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

drop policy if exists "read own profile" on public.profiles;
create policy "read own profile" on public.profiles
  for select to authenticated using ((select auth.uid()) = id);

drop policy if exists "update own profile" on public.profiles;
create policy "update own profile" on public.profiles
  for update to authenticated using ((select auth.uid()) = id) with check ((select auth.uid()) = id);

revoke all on public.profiles from anon, authenticated;
grant select on public.profiles to authenticated;
grant update (name) on public.profiles to authenticated;      -- is_admin can't be changed from the App

create table if not exists public.invite_codes (
  code text primary key,
  note text,                                                   -- who it is for, e.g. 「小林」
  created_at timestamptz not null default now(),
  claimed_at timestamptz,                                      -- set when someone registers with it
  used_email text,
  used_by uuid references auth.users(id) on delete set null
);

alter table public.invite_codes enable row level security;    -- no policies: invisible to anon / authenticated
revoke all on public.invite_codes from anon, authenticated;
