-- AI 提议 → 用户确认 (2026-12-25). An AI (MCP) never writes `items`: it signs in with an agent token, can read, and can
-- only *propose* a write. Proposals wait in `agent_proposals` until the user approves or rejects a whole area
-- (训练 / 饮食 / 目标 / 一念) in the App; approving runs the proposals again on the current data and writes the result
-- as one change set. Rows are never deleted: the status is marked, and the table is kept for later training.
-- Deleting the account deletes them (on delete cascade), like every other user row.

create table if not exists public.agent_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null default '',
  token_hash text not null unique,          -- sha256 of the token; the token itself is shown once and never stored
  created_at timestamptz not null default now(),
  last_used_at timestamptz,
  revoked_at timestamptz
);
create index if not exists agent_tokens_user on public.agent_tokens (user_id);

create table if not exists public.agent_proposals (
  id uuid primary key,
  seq bigint generated always as identity,  -- order of proposing
  user_id uuid not null references auth.users(id) on delete cascade,
  token_id uuid references public.agent_tokens(id),
  area text not null check (area in ('train', 'diet', 'target', 'mind')),
  module text not null check (module in ('health', 'mind')),
  method text not null check (method in ('POST', 'PUT', 'DELETE')),
  path text not null,
  body jsonb,
  note text not null default '',            -- what the AI says the change is for
  conversation_id text,
  request_id text,                          -- Idempotency-Key of the proposing request
  tz text not null,                         -- replayed with the proposal's time zone and time
  epoch double precision not null,
  result jsonb,                             -- the write's result when it was proposed
  changes jsonb,                            -- its rows when it was proposed
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'failed', 'refused')),
  message text,                             -- refused / failed: why
  reason text,                              -- rejected: the user's reason, if any
  commit_id uuid,                           -- approved together (change_log.request_id = 'proposals:' || commit_id)
  created_at timestamptz not null default now(),
  decided_at timestamptz
);
create index if not exists agent_proposals_open on public.agent_proposals (user_id, status, area, seq);
create unique index if not exists agent_proposals_request on public.agent_proposals (user_id, request_id)
  where request_id is not null;

alter table public.agent_tokens enable row level security;
alter table public.agent_proposals enable row level security;

-- Only the backend reads and writes them; no delete.
grant select, insert, update on public.agent_tokens to prp_backend;
grant select, insert, update on public.agent_proposals to prp_backend;
drop policy if exists backend_agent_tokens on public.agent_tokens;
create policy backend_agent_tokens on public.agent_tokens for all to prp_backend using (true) with check (true);
drop policy if exists backend_agent_proposals on public.agent_proposals;
create policy backend_agent_proposals on public.agent_proposals for all to prp_backend using (true) with check (true);
