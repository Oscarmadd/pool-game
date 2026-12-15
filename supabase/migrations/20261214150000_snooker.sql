-- Snooker (Oscar, 2026-12-14): its own leaderboards, kept apart from pool's. Run after the other migrations.
-- Safe to run again. Needs stats.mastery (20261204170000_cue_mastery.sql or 20261215110000_mastery_column.sql).
--
--   stats   snooker frames by kind (snk_online, snk_cpu_easy, snk_cpu_medium, snk_cpu_hard) with the same numbers as
--           pool's; best_visit is the highest break in points and clears counts century breaks. Snooker training by
--           level (train_snk_easy...). A snooker rating (snk_elo, snk_elo_games), separate from the pool one.
--   matches a kind column ('pool' or 'snooker'), so report_match moves the right rating.

do $$
declare k text; c text;
begin
  foreach k in array array['snk_online', 'snk_cpu_easy', 'snk_cpu_medium', 'snk_cpu_hard'] loop
    foreach c in array array['w', 'l', 'shots', 'potshots', 'pots', 'fouls', 'best_visit', 'clears', 'streak', 'best_streak', 'secs'] loop
      execute format('alter table public.stats add column if not exists %I int not null default 0', k || '_' || c);
    end loop;
  end loop;
  foreach k in array array['train_snk_easy', 'train_snk_medium', 'train_snk_hard'] loop
    foreach c in array array['made', 'tries', 'best', 'run'] loop
      execute format('alter table public.stats add column if not exists %I int not null default 0', k || '_' || c);
    end loop;
  end loop;
end $$;
alter table public.stats add column if not exists snk_elo int not null default 1000;
alter table public.stats add column if not exists snk_elo_games int not null default 0;
alter table public.matches add column if not exists kind text not null default 'pool';
do $$ begin
  alter table public.matches add constraint matches_kind_check check (kind in ('pool', 'snooker'));
exception when duplicate_object then null; end $$;

-- record_frame: the same as 20261208110000_diamond_hard_only.sql, plus the snooker kinds. A snooker frame can pot up to
-- 40 balls (a free ball or two on top of the 36), its best visit is a break of up to 155 points, and a 'clearance' is
-- a century. Snooker wins count towards the cue's mastery (wins and runs), but never its clearances.
create or replace function public.record_frame(kind text, won boolean, shots int default 0, potshots int default 0, pots int default 0,
  fouls int default 0, best_visit int default 0, clears int default 0, secs int default 0, cue text default null) returns boolean
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); n int; m jsonb; c jsonb; s int; snk boolean;
begin
  if uid is null then raise exception 'Not signed in'; end if;
  if kind not in ('cpu_easy', 'cpu_medium', 'cpu_hard', 'online', 'snk_cpu_easy', 'snk_cpu_medium', 'snk_cpu_hard', 'snk_online') then
    raise exception 'Unknown kind';
  end if;
  snk := kind like 'snk\_%';
  shots := least(greatest(coalesce(shots, 0), 0), case when snk then 600 else 300 end);
  potshots := least(greatest(coalesce(potshots, 0), 0), shots);
  pots := least(greatest(coalesce(pots, 0), 0), case when snk then 40 else 16 end);
  fouls := least(greatest(coalesce(fouls, 0), 0), shots);
  if snk then
    best_visit := least(greatest(coalesce(best_visit, 0), 0), 155);
    clears := case when coalesce(clears, 0) > 0 and best_visit >= 100 then 1 else 0 end;
  else
    best_visit := least(greatest(coalesce(best_visit, 0), 0), pots);
    clears := case when won and coalesce(clears, 0) > 0 and best_visit >= 8 then 1 else 0 end;
  end if;
  secs := least(greatest(coalesce(secs, 0), 0), 7200);
  execute format('update stats set
      %1$I = %1$I + 1,
      %2$I = %2$I + $2, %3$I = %3$I + $3, %4$I = %4$I + $4, %5$I = %5$I + $5,
      %6$I = greatest(%6$I, $6), %7$I = %7$I + $7,
      %8$I = case when $8 then %8$I + 1 else 0 end,
      %9$I = greatest(%9$I, case when $8 then %8$I + 1 else 0 end),
      %10$I = %10$I + $9,
      last_frame = now(), updated_at = now()
    where user_id = $1 and (last_frame is null or last_frame < now() - interval ''15 seconds'')',
    kind || case when won then '_w' else '_l' end,
    kind || '_shots', kind || '_potshots', kind || '_pots', kind || '_fouls',
    kind || '_best_visit', kind || '_clears', kind || '_streak', kind || '_best_streak', kind || '_secs')
    using uid, shots, potshots, pots, fouls, best_visit, clears, won, secs;
  get diagnostics n = row_count;
  -- The cue's mastery numbers (cue names are short lowercase words; at most 40 cues kept per player)
  if n > 0 and cue ~ '^[a-z]{1,16}$' then
    select coalesce(st.mastery, '{}'::jsonb) into m from stats st where st.user_id = uid;
    if m ? cue or (select count(*) from jsonb_object_keys(m)) < 40 then
      c := coalesce(m -> cue, '{}'::jsonb);
      s := case when won then coalesce((c ->> 's')::int, 0) + 1 else 0 end;
      c := jsonb_build_object(
        'w', coalesce((c ->> 'w')::int, 0) + case when won then 1 else 0 end,
        's', s,
        'bs', greatest(coalesce((c ->> 'bs')::int, 0), s),
        'big', coalesce((c ->> 'big')::int, 0) + case when won and kind = 'cpu_hard' then 1 else 0 end,
        'clears', coalesce((c ->> 'clears')::int, 0) + case when snk then 0 else clears end);
      update stats set mastery = jsonb_set(m, array[cue], c) where user_id = uid;
    end if;
  end if;
  return n > 0;
end $$;
revoke execute on function public.record_frame(text, boolean, int, int, int, int, int, int, int, text) from public;
grant execute on function public.record_frame(text, boolean, int, int, int, int, int, int, int, text) to authenticated;

-- record_train: the same as setup.sql, plus snooker's levels (snk_easy, snk_medium, snk_hard)
create or replace function public.record_train(level text, potted boolean) returns boolean
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p text; n int;
begin
  if uid is null then raise exception 'Not signed in'; end if;
  if level not in ('easy', 'medium', 'hard', 'snk_easy', 'snk_medium', 'snk_hard') then raise exception 'Unknown level'; end if;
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
revoke execute on function public.record_train(text, boolean) from public;
grant execute on function public.record_train(text, boolean) to authenticated;

-- Coins (keep in step with coinsFrom in index.html): snooker frames pay the same for a win or a loss as pool's, a coin
-- for every 2 balls potted, 25 for a century; snooker training pots count with pool's (1 coin for every 5)
create or replace function public.coins_earned(uid uuid) returns int
language sql stable security definer set search_path = public as $$
  select coalesce((select
      online_w * 30 + online_l * 5 + cpu_hard_w * 25 + cpu_hard_l * 5
    + cpu_medium_w * 15 + cpu_medium_l * 4 + cpu_easy_w * 8 + cpu_easy_l * 2
    + online_pots + cpu_hard_pots + cpu_medium_pots + cpu_easy_pots
    + 25 * (online_clears + cpu_hard_clears + cpu_medium_clears + cpu_easy_clears)
    + snk_online_w * 30 + snk_online_l * 5 + snk_cpu_hard_w * 25 + snk_cpu_hard_l * 5
    + snk_cpu_medium_w * 15 + snk_cpu_medium_l * 4 + snk_cpu_easy_w * 8 + snk_cpu_easy_l * 2
    + (snk_online_pots + snk_cpu_hard_pots + snk_cpu_medium_pots + snk_cpu_easy_pots) / 2
    + 25 * (snk_online_clears + snk_cpu_hard_clears + snk_cpu_medium_clears + snk_cpu_easy_clears)
    + (train_easy_made + train_medium_made + train_hard_made + train_snk_easy_made + train_snk_medium_made + train_snk_hard_made) / 5
    from stats where user_id = uid), 0);
$$;
revoke execute on function public.coins_earned(uuid) from public;

-- report_match: the same as 20261208150000_elo.sql, plus kind ('pool' or 'snooker'), which says which rating moves
-- (elo or snk_elo). An older copy of the game leaves it out and gets pool's.
drop function if exists public.report_match(text, uuid, boolean);
create or replace function public.report_match(game text, opp uuid, won boolean, kind text default 'pool') returns jsonb
language plpgsql security definer set search_path = public as $$
#variable_conflict use_variable
declare
  uid uuid := auth.uid();
  a uuid; b uuid; m matches; mine uuid; ra int; rb int; ea float8; d int; w uuid; l uuid;
begin
  if uid is null then raise exception 'Not signed in'; end if;
  if game !~ '^[0-9]{1,12}$' then raise exception 'Not a frame id'; end if;
  if kind is null or kind not in ('pool', 'snooker') then raise exception 'Unknown game'; end if;
  if opp is null or opp = uid then raise exception 'Not an opponent'; end if;
  if not exists (select 1 from stats where user_id = uid) or not exists (select 1 from stats where user_id = opp) then
    raise exception 'Both players need an account';
  end if;
  a := least(uid, opp); b := greatest(uid, opp);
  mine := case when won then uid else opp end;

  delete from matches where status = 'pending' and created_at < now() - interval '2 days';

  insert into matches (game, p1, p2, kind) values (game, a, b, kind) on conflict do nothing;
  select * into m from matches where matches.game = report_match.game and p1 = a and p2 = b for update;

  if (uid = a and m.w1 is null) or (uid = b and m.w2 is null) then
    if exists (select 1 from matches x where x.id <> m.id and
               ((x.p1 = uid and x.r1_at > now() - interval '15 seconds') or (x.p2 = uid and x.r2_at > now() - interval '15 seconds'))) then
      if m.w1 is null and m.w2 is null then delete from matches where id = m.id; end if;
      return jsonb_build_object('status', 'too_quick');
    end if;
    if uid = a then update matches set w1 = mine, r1_at = now() where id = m.id returning * into m;
    else update matches set w2 = mine, r2_at = now() where id = m.id returning * into m; end if;

    if m.w1 is not null and m.w2 is not null and m.status = 'pending' then
      if m.w1 <> m.w2 then
        update matches set status = 'disputed' where id = m.id returning * into m;
      else
        w := m.w1; l := case when w = a then b else a end;
        if m.kind = 'snooker' then
          select snk_elo into ra from stats where user_id = w for update;
          select snk_elo into rb from stats where user_id = l for update;
        else
          select elo into ra from stats where user_id = w for update;
          select elo into rb from stats where user_id = l for update;
        end if;
        ea := 1.0 / (1.0 + power(10.0, (rb - ra) / 400.0));   -- the winner's expected score
        d := greatest(1, round(32 * (1 - ea))::int);           -- K = 32
        if m.kind = 'snooker' then
          update stats set snk_elo = snk_elo + d, snk_elo_games = snk_elo_games + 1, updated_at = now() where user_id = w;
          update stats set snk_elo = snk_elo - d, snk_elo_games = snk_elo_games + 1, updated_at = now() where user_id = l;
        else
          update stats set elo = elo + d, elo_games = elo_games + 1, updated_at = now() where user_id = w;
          update stats set elo = elo - d, elo_games = elo_games + 1, updated_at = now() where user_id = l;
        end if;
        update matches set status = 'rated', winner = w, rated_at = now(),
          d1 = case when w = a then d else -d end, d2 = case when w = b then d else -d end,
          e1 = case when w = a then ra + d else rb - d end, e2 = case when w = b then ra + d else rb - d end
          where id = m.id returning * into m;
      end if;
    end if;
  end if;

  if m.status = 'rated' then
    return jsonb_build_object('status', 'rated',
      'elo', case when uid = a then m.e1 else m.e2 end, 'delta', case when uid = a then m.d1 else m.d2 end,
      'opp_elo', case when uid = a then m.e2 else m.e1 end);
  end if;
  return jsonb_build_object('status', m.status);
end $$;

revoke execute on function public.report_match(text, uuid, boolean, text) from public;
grant execute on function public.report_match(text, uuid, boolean, text) to authenticated;
