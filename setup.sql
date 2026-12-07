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

-- =====================================================================
-- FRIENDS: send a request by email; once BOTH agree (request accepted),
-- each can read the other's days. Nobody else can.
-- =====================================================================

-- Public-ish profile so friends see a name instead of an id
create table if not exists public.profiles (
  user_id      uuid primary key references auth.users(id) on delete cascade,
  email        text,
  display_name text,
  updated_at   timestamptz not null default now()
);
alter table public.profiles enable row level security;

-- Create a profile automatically for every new account (and for existing ones)
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (user_id, email) values (new.id, lower(new.email))
  on conflict (user_id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();
insert into public.profiles (user_id, email)
  select id, lower(email) from auth.users on conflict (user_id) do nothing;

-- Friend requests
create table if not exists public.friendships (
  id         bigint generated always as identity primary key,
  requester  uuid not null references auth.users(id) on delete cascade,
  addressee  uuid not null references auth.users(id) on delete cascade,
  status     text not null default 'pending' check (status in ('pending','accepted')),
  created_at timestamptz not null default now(),
  check (requester <> addressee)
);
create unique index if not exists friendships_pair
  on public.friendships (least(requester, addressee), greatest(requester, addressee));
alter table public.friendships enable row level security;

-- true only when a and b have an ACCEPTED friendship
create or replace function public.are_friends(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.friendships
    where status = 'accepted'
      and ((requester = a and addressee = b) or (requester = b and addressee = a))
  )
$$;

-- Send a request by email (or accept theirs if they already asked you)
create or replace function public.send_friend_request(target_email text) returns text
language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  them uuid;
  f public.friendships%rowtype;
begin
  if me is null then return 'not_signed_in'; end if;
  select user_id into them from public.profiles where email = lower(trim(target_email));
  if them is null then return 'not_found'; end if;
  if them = me then return 'self'; end if;
  select * into f from public.friendships
   where least(requester, addressee) = least(me, them)
     and greatest(requester, addressee) = greatest(me, them);
  if found then
    if f.status = 'accepted' then return 'already_friends'; end if;
    if f.addressee = me then
      update public.friendships set status = 'accepted' where id = f.id;
      return 'accepted';
    end if;
    return 'already_sent';
  end if;
  insert into public.friendships (requester, addressee) values (me, them);
  return 'sent';
end $$;

-- Rules for profiles: see your own, and people you have a request with
drop policy if exists "profiles: read"   on public.profiles;
drop policy if exists "profiles: add"    on public.profiles;
drop policy if exists "profiles: change" on public.profiles;
create policy "profiles: read" on public.profiles for select to authenticated using (
  user_id = auth.uid() or exists (
    select 1 from public.friendships f
    where (f.requester = auth.uid() and f.addressee = profiles.user_id)
       or (f.addressee = auth.uid() and f.requester = profiles.user_id)));
create policy "profiles: add"    on public.profiles for insert to authenticated with check (user_id = auth.uid());
create policy "profiles: change" on public.profiles for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Rules for requests: only the two people involved see a request;
-- only the receiver can accept; either can decline / cancel / unfriend
drop policy if exists "friends: read"   on public.friendships;
drop policy if exists "friends: accept" on public.friendships;
drop policy if exists "friends: remove" on public.friendships;
create policy "friends: read"   on public.friendships for select to authenticated using (auth.uid() in (requester, addressee));
create policy "friends: accept" on public.friendships for update to authenticated
  using (addressee = auth.uid() and status = 'pending')
  with check (addressee = auth.uid() and status = 'accepted');
create policy "friends: remove" on public.friendships for delete to authenticated using (auth.uid() in (requester, addressee));


revoke all on public.profiles, public.friendships from anon;
grant select, insert, update on public.profiles to authenticated;
grant select, update, delete on public.friendships to authenticated;
revoke all on function public.send_friend_request(text) from public, anon;
grant execute on function public.send_friend_request(text) to authenticated;
revoke all on function public.are_friends(uuid, uuid) from public, anon;
grant execute on function public.are_friends(uuid, uuid) to authenticated;

-- =====================================================================
-- V3: diaries live in "diary". Friends' days are only available through
-- friend_days(), which checks the friendship. The old "days" table is
-- frozen so outdated open copies of the page can't read or write anything.
-- =====================================================================
create table if not exists public.diary (
  user_id    uuid        not null references auth.users(id) on delete cascade default auth.uid(),
  day        date        not null,
  data       jsonb       not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (user_id, day)
);
alter table public.diary enable row level security;
drop policy if exists "own diary: read"   on public.diary;
drop policy if exists "own diary: add"    on public.diary;
drop policy if exists "own diary: change" on public.diary;
drop policy if exists "own diary: remove" on public.diary;
create policy "own diary: read"   on public.diary for select to authenticated using (auth.uid() = user_id);
create policy "own diary: add"    on public.diary for insert to authenticated with check (auth.uid() = user_id);
create policy "own diary: change" on public.diary for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own diary: remove" on public.diary for delete to authenticated using (auth.uid() = user_id);
revoke all on public.diary from anon;
grant select, insert, update, delete on public.diary to authenticated;

-- carry over existing entries (only once; later runs skip rows already there)
insert into public.diary (user_id, day, data, updated_at)
  select user_id, day, data, updated_at from public.days
  on conflict (user_id, day) do nothing;

-- the only way to read a friend's days: checks the friendship is ACCEPTED
create or replace function public.friend_days(friend uuid)
returns table (day date, data jsonb)
language sql stable security definer set search_path = public as $$
  select d.day, d.data from public.diary d
  where d.user_id = friend and public.are_friends(auth.uid(), friend)
  order by d.day
$$;
revoke all on function public.friend_days(uuid) from public, anon;
grant execute on function public.friend_days(uuid) to authenticated;

-- freeze the old table
drop policy if exists "friends can read days" on public.days;
revoke insert, update, delete on public.days from authenticated;

notify pgrst, 'reload schema';
