-- Cue mastery finishes (Gold, Platinum, Diamond, Dark Matter): progress is kept per cue, from the same frames as
-- the rest of the stats. stats.mastery holds { "<cue>": { "w": wins, "s": wins in a row now, "bs": best run of wins,
-- "big": wins against the hard computer or online, "clears": clearances } }.
-- record_frame takes the cue the frame was played with (optional, so an older copy of the game still works).
-- Run after 20261203160000_frame_stats.sql. Safe to run again.

alter table public.stats add column if not exists mastery jsonb not null default '{}'::jsonb;

drop function if exists public.record_frame(text, boolean, int, int, int, int, int, int, int);
drop function if exists public.record_frame(text, boolean, int, int, int, int, int, int, int, text);
create or replace function public.record_frame(kind text, won boolean, shots int default 0, potshots int default 0, pots int default 0,
  fouls int default 0, best_visit int default 0, clears int default 0, secs int default 0, cue text default null) returns boolean
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); n int; m jsonb; c jsonb; s int;
begin
  if uid is null then raise exception 'Not signed in'; end if;
  if kind not in ('cpu_easy', 'cpu_medium', 'cpu_hard', 'online') then raise exception 'Unknown kind'; end if;
  shots := least(greatest(coalesce(shots, 0), 0), 300);
  potshots := least(greatest(coalesce(potshots, 0), 0), shots);
  pots := least(greatest(coalesce(pots, 0), 0), 16);
  fouls := least(greatest(coalesce(fouls, 0), 0), shots);
  best_visit := least(greatest(coalesce(best_visit, 0), 0), pots);
  clears := case when won and coalesce(clears, 0) > 0 and best_visit >= 8 then 1 else 0 end;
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
        'big', coalesce((c ->> 'big')::int, 0) + case when won and kind in ('cpu_hard', 'online') then 1 else 0 end,
        'clears', coalesce((c ->> 'clears')::int, 0) + clears);
      update stats set mastery = jsonb_set(m, array[cue], c) where user_id = uid;
    end if;
  end if;
  return n > 0;
end $$;
revoke execute on function public.record_frame(text, boolean, int, int, int, int, int, int, int, text) from public;
grant execute on function public.record_frame(text, boolean, int, int, int, int, int, int, int, text) to authenticated;
