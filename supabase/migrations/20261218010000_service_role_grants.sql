-- New Supabase projects no longer grant tables in `public` to service_role by default, so the Edge Functions
-- (register / delete-account / admin, which use the service role) could not read or write these tables.
-- The App's roles (anon / authenticated) keep the narrow access from 20261218000000_account.sql.

grant select, insert, update, delete on public.profiles to service_role;
grant select, insert, update, delete on public.invite_codes to service_role;
