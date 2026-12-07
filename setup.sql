-- The Daily List: database setup for Supabase
-- Paste all of this into Supabase → SQL Editor → New query, then click "Run".
-- Safe to run more than once.

-- One row per person per day (tasks, hourly log, notes are stored together as JSON)
create table if not exists public.days (
  user_id    uuid        not null references auth.users(id) on delete cascade default auth.uid(),
  day        date        not null,
  data       jsonb       not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (user_id, day)
);

-- One row per person for their settings (which hours to show)
create table if not exists public.settings (
  user_id    uuid        primary key references auth.users(id) on delete cascade default auth.uid(),
  data       jsonb       not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

-- Row Level Security: every person can only ever see and change their OWN rows
alter table public.days     enable row level security;
alter table public.settings enable row level security;

drop policy if exists "own days: read"   on public.days;
drop policy if exists "own days: add"    on public.days;
drop policy if exists "own days: change" on public.days;
drop policy if exists "own days: remove" on public.days;
create policy "own days: read"   on public.days for select to authenticated using (auth.uid() = user_id);
create policy "own days: add"    on public.days for insert to authenticated with check (auth.uid() = user_id);
create policy "own days: change" on public.days for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own days: remove" on public.days for delete to authenticated using (auth.uid() = user_id);

drop policy if exists "own settings: read"   on public.settings;
drop policy if exists "own settings: add"    on public.settings;
drop policy if exists "own settings: change" on public.settings;
create policy "own settings: read"   on public.settings for select to authenticated using (auth.uid() = user_id);
create policy "own settings: add"    on public.settings for insert to authenticated with check (auth.uid() = user_id);
create policy "own settings: change" on public.settings for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- Signed-out visitors get no access at all
revoke all on public.days, public.settings from anon;
grant select, insert, update, delete on public.days     to authenticated;
grant select, insert, update         on public.settings to authenticated;
