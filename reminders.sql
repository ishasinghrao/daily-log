-- =====================================================================
-- The Daily List: EMAIL REMINDERS, 15 minutes before a task's "by" time
--
-- Before running: fill in the 3 values in STEP 1 below.
-- Paste this whole file into Supabase → SQL Editor → New query → Run.
-- Safe to run again (e.g. to change a value).
-- =====================================================================

-- STEP 1: your settings -------------------------------------------------
-- Put your values between the quotes on the 3 lines marked <<<.
-- Your Brevo key is saved inside your Supabase project's encrypted vault.
do $setup$
declare
  brevo_key  text := 'PASTE_YOUR_BREVO_API_KEY';                    -- <<< starts with xkeysib-
  from_email text := 'PASTE_YOUR_VERIFIED_SENDER_EMAIL';            -- <<< the sender you verified in Brevo
  site       text := 'https://ishasinghrao.github.io/daily-log/';   -- <<< your website
  names text[] := array['brevo_api_key','reminder_from_email','site_url'];
  vals  text[];
  sid uuid;
begin
  vals := array[trim(brevo_key), trim(from_email), trim(site)];
  for i in 1..3 loop
    select id into sid from vault.decrypted_secrets where name = names[i] limit 1;
    if sid is null then
      perform vault.create_secret(vals[i], names[i]);
    else
      perform vault.update_secret(sid, vals[i]);
    end if;
  end loop;
end $setup$;

-- STEP 2: tools for scheduling and sending (built into Supabase) --------
create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net  with schema extensions;

-- STEP 3: each person's time zone and reminder on/off (the site fills these in)
alter table public.profiles add column if not exists tz text;
alter table public.profiles add column if not exists remind boolean not null default true;

-- a record of reminders already sent, so nobody gets the same email twice
create table if not exists public.reminder_log (
  user_id uuid not null references auth.users(id) on delete cascade,
  day     date not null,
  key     text not null,
  sent_at timestamptz not null default now(),
  primary key (user_id, day, key)
);
alter table public.reminder_log enable row level security;   -- no policies: only the job below uses it
revoke all on public.reminder_log from anon, authenticated;

-- STEP 4: the job that finds tasks due in the next 15 minutes and emails them
create or replace function public.send_due_reminders() returns integer
language plpgsql security definer set search_path = public, extensions as $$
declare
  api_key text; sender text; site text; n integer := 0; r record; safe_title text; nice_time text;
begin
  select decrypted_secret into api_key from vault.decrypted_secrets where name = 'brevo_api_key';
  select decrypted_secret into sender  from vault.decrypted_secrets where name = 'reminder_from_email';
  select decrypted_secret into site    from vault.decrypted_secrets where name = 'site_url';
  if api_key is null or sender is null or api_key like 'PASTE%' or sender like 'PASTE%' then
    return 0;
  end if;

  for r in
    with people as (
      select p.user_id, a.email, (now() at time zone p.tz) as local_now,
             (now() at time zone p.tz)::date as local_day
      from public.profiles p
      join auth.users a on a.id = p.user_id
      where p.remind and a.email is not null
        and p.tz in (select name from pg_timezone_names)
    ),
    one_off as (   -- tasks written on today's page
      select pe.user_id, pe.email, pe.local_now, pe.local_day,
             t->>'id' as key, t->>'t' as title, t->>'due' as due
      from people pe
      join public.diary y on y.user_id = pe.user_id and y.day = pe.local_day
      cross join lateral jsonb_array_elements(coalesce(y.data->'todos', '[]'::jsonb)) t
      where t ? 'due' and not (t ? 'rid')
        and not coalesce((t->>'done')::boolean, false)
        and not coalesce((t->>'moved')::boolean, false)
    ),
    repeating as (   -- repeating tasks that apply today and aren't ticked or skipped
      select pe.user_id, pe.email, pe.local_now, pe.local_day,
             'r:' || (x->>'id') as key, x->>'t' as title, x->>'due' as due
      from people pe
      join public.settings s on s.user_id = pe.user_id
      cross join lateral jsonb_array_elements(coalesce(s.data->'recurring', '[]'::jsonb)) x
      left join public.diary y on y.user_id = pe.user_id and y.day = pe.local_day
      where x ? 'due'
        and pe.local_day >= (x->>'start')::date
        and (x->>'end' is null or pe.local_day <= (x->>'end')::date)
        and (   (x->>'rule') = 'daily'
             or ((x->>'rule') = 'weekdays' and extract(isodow from pe.local_day) between 1 and 5)
             or ((x->>'rule') = 'weekly'   and extract(dow from pe.local_day) = (x->>'dow')::int))
        and not (coalesce(y.data->'skip', '[]'::jsonb) ? (x->>'id'))
        and not exists (
          select 1 from jsonb_array_elements(coalesce(y.data->'todos', '[]'::jsonb)) t
          where t->>'rid' = x->>'id' and coalesce((t->>'done')::boolean, false))
    ),
    items as (
      select * from one_off union all select * from repeating
    )
    select * from items i
    where i.due ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
      and i.local_now >= (i.local_day + i.due::time) - interval '15 minutes'
      and i.local_now <  (i.local_day + i.due::time)
      and not exists (select 1 from public.reminder_log l
                      where l.user_id = i.user_id and l.day = i.local_day and l.key = i.key)
  loop
    insert into public.reminder_log (user_id, day, key) values (r.user_id, r.local_day, r.key)
      on conflict do nothing;
    safe_title := replace(replace(replace(left(r.title, 200), '&', '&amp;'), '<', '&lt;'), '>', '&gt;');
    nice_time  := to_char(r.due::time, 'FMHH12:MI AM');
    perform net.http_post(
      url     := 'https://api.brevo.com/v3/smtp/email',
      headers := jsonb_build_object('api-key', api_key, 'content-type', 'application/json', 'accept', 'application/json'),
      body    := jsonb_build_object(
        'sender',  jsonb_build_object('name', 'The Daily List', 'email', sender),
        'to',      jsonb_build_array(jsonb_build_object('email', r.email)),
        'subject', 'Reminder: ' || left(r.title, 120) || ' (by ' || nice_time || ')',
        'htmlContent',
          '<div style="font-family:Arial,sans-serif;font-size:16px;line-height:1.5;color:#1a1a1a">'
          || '<p style="margin:0 0 6px;color:#757569">Due in about 15 minutes</p>'
          || '<p style="margin:0 0 16px;font-size:22px;font-weight:bold">' || safe_title || '</p>'
          || '<p style="margin:0 0 20px">Should be done by <b>' || nice_time || '</b>.</p>'
          || '<p><a href="' || coalesce(site, '#') || '" style="background:#ff6600;color:#fff;padding:10px 16px;border-radius:8px;text-decoration:none">Open The Daily List</a></p>'
          || '<p style="margin-top:24px;font-size:13px;color:#757569">You can turn these emails off in the site under Friends → Your profile.</p></div>'
      )
    );
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.send_due_reminders() from public, anon, authenticated;

-- STEP 5: run the job every minute -----------------------------------------
select cron.unschedule(jobid) from cron.job where jobname = 'daily-list-reminders';
select cron.schedule('daily-list-reminders', '* * * * *', 'select public.send_due_reminders()');

notify pgrst, 'reload schema';
