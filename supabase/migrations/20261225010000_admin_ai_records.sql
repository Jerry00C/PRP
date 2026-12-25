-- The admin page shows what the AI proposed and what became of it (Edge Function `admin`, action `proposals`).
-- Read only, and never the keys' hashes.
grant select on public.agent_proposals to service_role;
grant select (id, user_id, name, created_at, last_used_at, revoked_at) on public.agent_tokens to service_role;
