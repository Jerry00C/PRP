-- Python backend (docs/backend/backend-plan.md, 2026-12-19). Applied on Supabase by the user, 2026-12-19.
-- items.version: every write of a row adds 1, so a writer can say which version it saw (409 when it changed).
-- change_log: request_id (one request runs once; a repeat gets the stored response), before (the rows as they were),
-- response. The backend connects as a database role and always filters by the user id from the verified token.

alter table public.items add column if not exists version bigint not null default 1;
alter table public.change_log add column if not exists request_id text;
alter table public.change_log add column if not exists before jsonb;
alter table public.change_log add column if not exists response jsonb;
create unique index if not exists change_log_request on public.change_log (user_id, request_id) where request_id is not null;

-- The App's write function (until the App uses the API): same as before, plus the version.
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

  insert into public.items as i (user_id, module, kind, id, date, payload, updated_at)
  select uid, p_module, u.kind, u.id, u.date, u.payload, now()
  from jsonb_to_recordset(coalesce(p_ops->'upsert', '[]'::jsonb)) as u(kind text, id text, date text, payload jsonb)
  on conflict (user_id, module, kind, id)
  do update set date = excluded.date, payload = excluded.payload, updated_at = now(), version = i.version + 1;

  insert into public.change_log (user_id, module, actor, ops) values (uid, p_module, 'user', p_ops);
end $$;
