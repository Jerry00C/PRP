-- The Python backend's own database login (docs/backend/backend-plan.md, 2026-12-19). It reads and writes `items`
-- and adds to `change_log`, for any user: the backend takes the user id only from the verified login token and puts
-- it in every query. Nothing else: no profiles, invite codes, auth, other tables or schema changes.
-- No password here: the user sets it in the SQL editor (alter role prp_backend with password '…') and puts it only
-- in the host's secrets.

do $$
begin
  if not exists (select from pg_roles where rolname = 'prp_backend') then
    create role prp_backend login noinherit;
  end if;
end $$;

grant usage on schema public to prp_backend;
grant select, insert, update, delete on public.items to prp_backend;
grant select, insert on public.change_log to prp_backend;

drop policy if exists backend_items on public.items;
create policy backend_items on public.items for all to prp_backend using (true) with check (true);
drop policy if exists backend_log_read on public.change_log;
create policy backend_log_read on public.change_log for select to prp_backend using (true);
drop policy if exists backend_log_add on public.change_log;
create policy backend_log_add on public.change_log for insert to prp_backend with check (true);
