-- Pool: accounts, stats and leaderboards.
-- Paste all of this into Supabase (SQL Editor -> New query) and press Run. It's safe to run again.
--
-- How it fits together
--   profiles  one row per player: their display name (unique, 2-16 letters, numbers, spaces, _ . -)
--   stats     one row per player: frames won/lost against each computer level and online, and training pots
--   Everyone can read both (that's the leaderboard). Nobody can write to them directly: the game calls the
--   functions below, which only ever add one result at a time, for the signed-in player, and not too fast.
--   It's light anti-cheat for friends, not a fortress: a determined player could still send fake results.

create table if not exists public.profiles (
  id uuid primary key references auth.users on delete cascade,
  name text not null check (name ~ '^[A-Za-z0-9_. -]{2,16}$' and name = btrim(name)),
  created_at timestamptz not null default now()
);
create unique index if not exists profiles_name_key on public.profiles (lower(name));

create table if not exists public.stats (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  cpu_easy_w int not null default 0,   cpu_easy_l int not null default 0,
  cpu_medium_w int not null default 0, cpu_medium_l int not null default 0,
  cpu_hard_w int not null default 0,   cpu_hard_l int not null default 0,
  online_w int not null default 0,     online_l int not null default 0,
  -- training, per level: pots made, shots tried, best run of pots in a row, the run going now
  train_easy_made int not null default 0,   train_easy_tries int not null default 0,   train_easy_best int not null default 0,   train_easy_run int not null default 0,
  train_medium_made int not null default 0, train_medium_tries int not null default 0, train_medium_best int not null default 0, train_medium_run int not null default 0,
  train_hard_made int not null default 0,   train_hard_tries int not null default 0,   train_hard_best int not null default 0,   train_hard_run int not null default 0,
  last_frame timestamptz,
  last_train timestamptz,
  updated_at timestamptz not null default now()
);

alter table public.profiles enable row level security;
alter table public.stats enable row level security;
drop policy if exists "anyone can read profiles" on public.profiles;
create policy "anyone can read profiles" on public.profiles for select using (true);
drop policy if exists "anyone can read stats" on public.stats;
create policy "anyone can read stats" on public.stats for select using (true);
revoke insert, update, delete, truncate on public.profiles, public.stats from anon, authenticated;
grant select on public.profiles, public.stats to anon, authenticated;

-- Is this name free? (asked before making an account)
create or replace function public.name_free(n text) returns boolean
language sql stable security definer set search_path = public as $$
  select not exists (select 1 from profiles where lower(name) = lower(btrim(n)));
$$;

-- Pick or change your name. Also makes your stats row the first time.
create or replace function public.set_name(n text) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'Not signed in'; end if;
  n := btrim(n);
  if n !~ '^[A-Za-z0-9_. -]{2,16}$' then raise exception 'Names are 2-16 letters, numbers, spaces, _ . or -'; end if;
  if exists (select 1 from profiles where lower(name) = lower(n) and id <> uid) then raise exception 'That name is taken'; end if;
  insert into profiles (id, name) values (uid, n) on conflict (id) do update set name = excluded.name;
  insert into stats (user_id) values (uid) on conflict do nothing;
end $$;

-- A frame finished. kind: cpu_easy / cpu_medium / cpu_hard / online. At most one every 15 seconds.
-- Returns true if it was counted.
create or replace function public.record_frame(kind text, won boolean) returns boolean
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); col text; n int;
begin
  if uid is null then raise exception 'Not signed in'; end if;
  if kind not in ('cpu_easy', 'cpu_medium', 'cpu_hard', 'online') then raise exception 'Unknown kind'; end if;
  col := kind || case when won then '_w' else '_l' end;
  execute format('update stats set %1$I = %1$I + 1, last_frame = now(), updated_at = now()
                  where user_id = $1 and (last_frame is null or last_frame < now() - interval ''15 seconds'')', col)
    using uid;
  get diagnostics n = row_count;
  return n > 0;
end $$;

-- A training shot. level: easy / medium / hard. At most one a second. Returns true if it was counted.
create or replace function public.record_train(level text, potted boolean) returns boolean
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p text; n int;
begin
  if uid is null then raise exception 'Not signed in'; end if;
  if level not in ('easy', 'medium', 'hard') then raise exception 'Unknown level'; end if;
  p := 'train_' || level;
  execute format('update stats set %1$I = %1$I + $2::int, %2$I = %2$I + 1,
                    %3$I = case when $2 then %3$I + 1 else 0 end,
                    %4$I = greatest(%4$I, case when $2 then %3$I + 1 else 0 end),
                    last_train = now(), updated_at = now()
                  where user_id = $1 and (last_train is null or last_train < now() - interval ''1 second'')',
                 p || '_made', p || '_tries', p || '_run', p || '_best')
    using uid, potted;
  get diagnostics n = row_count;
  return n > 0;
end $$;

revoke execute on function public.name_free(text), public.set_name(text), public.record_frame(text, boolean),
  public.record_train(text, boolean) from public;
grant execute on function public.name_free(text) to anon, authenticated;
grant execute on function public.set_name(text), public.record_frame(text, boolean), public.record_train(text, boolean) to authenticated;
