-- Daily shot (main menu → Daily shot): one set-up a day, the same for everyone. Three tries; the best counts.
-- Paste this into the Supabase SQL Editor and run it once.
create table if not exists public.daily_scores (
  user_id uuid not null references public.profiles (id) on delete cascade,
  day date not null,
  tries int not null default 0,
  best int not null default 0,
  updated_at timestamptz not null default now(),
  primary key (user_id, day)
);
alter table public.daily_scores enable row level security;
drop policy if exists "anyone can read daily scores" on public.daily_scores;
create policy "anyone can read daily scores" on public.daily_scores for select using (true);
grant select on public.daily_scores to anon, authenticated;

-- One try: today (UTC) or yesterday's (a try started just before midnight), at most three a day, a score of 0-1000,
-- and not twice within 2 seconds. Keeps the best.
create or replace function public.record_daily(p_day date, p_score int) returns json
language plpgsql security definer set search_path = public as $$
declare r public.daily_scores; today date := (now() at time zone 'utc')::date;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if p_day < today - 1 or p_day > today then raise exception 'wrong day'; end if;
  if p_score < 0 or p_score > 1000 then raise exception 'bad score'; end if;
  insert into public.daily_scores (user_id, day) values (auth.uid(), p_day) on conflict do nothing;
  select * into r from public.daily_scores where user_id = auth.uid() and day = p_day for update;
  if r.tries >= 3 then raise exception 'no tries left today'; end if;
  if r.tries > 0 and r.updated_at > now() - interval '2 seconds' then raise exception 'too quick'; end if;
  update public.daily_scores set tries = tries + 1, best = greatest(best, p_score), updated_at = now()
    where user_id = auth.uid() and day = p_day returning * into r;
  return json_build_object('tries', r.tries, 'best', r.best);
end $$;
revoke all on function public.record_daily(date, int) from public;
grant execute on function public.record_daily(date, int) to authenticated;
