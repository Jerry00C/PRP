-- Health + 一念 data in the cloud (2026-12-18). The App keeps no local Health / 一念 database any more: it loads
-- everything with items_load and writes every change with items_apply. Finance stays on the phone.
--
-- items: one row per record. module 'health' | 'mind'; kind = the local table it came from
--   health: categories exercises supersets ingredients sessions workouts meals day_targets weights templates meta
--   mind:   moods entries meta
-- id = the record id (day_targets / weights: the date; meta: the key). date = the day, for sessions / meals /
-- day_targets / weights / entries (filtering in the admin page and later the AI). payload = the record's JSON as the
-- App encodes it.
-- change_log: every items_apply call with who made it ('user' now; 'admin' / 'ai' later).
--
-- No direct table access for the App: RLS on, no policies, no grants. The App only calls the two functions, which
-- always use the caller's own id (auth.uid()). Deleting the account deletes everything (on delete cascade).

create table if not exists public.items (
  user_id uuid not null references auth.users(id) on delete cascade,
  module text not null check (module in ('health', 'mind')),
  kind text not null check (char_length(kind) between 1 and 40),
  id text not null check (char_length(id) between 1 and 200),
  date text,
  payload jsonb not null,
  updated_at timestamptz not null default now(),
  primary key (user_id, module, kind, id)
);
create index if not exists items_by_date on public.items (user_id, module, kind, date);

create table if not exists public.change_log (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  module text not null,
  actor text not null default 'user' check (actor in ('user', 'admin', 'ai')),
  ops jsonb not null,
  at timestamptz not null default now()
);
create index if not exists change_log_by_user on public.change_log (user_id, at desc);

alter table public.items enable row level security;
alter table public.change_log enable row level security;
revoke all on public.items from anon, authenticated;
revoke all on public.change_log from anon, authenticated;
grant select, insert, update, delete on public.items to service_role;
grant select, insert, update, delete on public.change_log to service_role;

-- Everything of one module for the caller: [{kind, id, payload}]. One JSON value, so no row limit applies.
create or replace function public.items_load(p_module text)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then raise exception 'signed_out' using errcode = '28000'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('kind', i.kind, 'id', i.id, 'payload', i.payload) order by i.kind, i.id)
    from public.items i where i.user_id = uid and i.module = p_module
  ), '[]'::jsonb);
end $$;

-- One change set, in one transaction: {clear: [kind…], delete: [{kind, id}…], upsert: [{kind, id, date, payload}…]}.
-- clear first (every row of those kinds), then deletes, then upserts. Logged in change_log.
create or replace function public.items_apply(p_module text, p_ops jsonb)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then raise exception 'signed_out' using errcode = '28000'; end if;
  if p_module not in ('health', 'mind') then raise exception 'bad_module' using errcode = '22023'; end if;
  if jsonb_typeof(p_ops) is distinct from 'object' then raise exception 'bad_ops' using errcode = '22023'; end if;

  delete from public.items i
  using jsonb_array_elements_text(coalesce(p_ops->'clear', '[]'::jsonb)) as c(kind)
  where i.user_id = uid and i.module = p_module and i.kind = c.kind;

  delete from public.items i
  using jsonb_to_recordset(coalesce(p_ops->'delete', '[]'::jsonb)) as d(kind text, id text)
  where i.user_id = uid and i.module = p_module and i.kind = d.kind and i.id = d.id;

  insert into public.items (user_id, module, kind, id, date, payload, updated_at)
  select uid, p_module, u.kind, u.id, u.date, u.payload, now()
  from jsonb_to_recordset(coalesce(p_ops->'upsert', '[]'::jsonb)) as u(kind text, id text, date text, payload jsonb)
  on conflict (user_id, module, kind, id)
  do update set date = excluded.date, payload = excluded.payload, updated_at = now();

  insert into public.change_log (user_id, module, actor, ops) values (uid, p_module, 'user', p_ops);
end $$;

revoke all on function public.items_load(text) from public, anon;
revoke all on function public.items_apply(text, jsonb) from public, anon;
grant execute on function public.items_load(text) to authenticated;
grant execute on function public.items_apply(text, jsonb) to authenticated;
