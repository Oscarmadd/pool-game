-- More stats for every saved frame (online and against each computer level): shots, shots that potted,
-- balls potted, fouls, best visit (most balls in one visit), clearances (8+ balls in the winning visit),
-- win streak (now and best) and time played. Run after setup.sql. Safe to run again.

do $$
declare k text; c text;
begin
  foreach k in array array['online', 'cpu_easy', 'cpu_medium', 'cpu_hard'] loop
    foreach c in array array['shots', 'potshots', 'pots', 'fouls', 'best_visit', 'clears', 'streak', 'best_streak', 'secs'] loop
      execute format('alter table public.stats add column if not exists %I int not null default 0', k || '_' || c);
    end loop;
  end loop;
end $$;

-- record_frame now takes the frame's numbers too (all optional, so an older copy of the game still works).
-- Each number is capped to what one frame could really produce.
drop function if exists public.record_frame(text, boolean);
create or replace function public.record_frame(kind text, won boolean, shots int default 0, potshots int default 0, pots int default 0,
  fouls int default 0, best_visit int default 0, clears int default 0, secs int default 0) returns boolean
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); n int;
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
  return n > 0;
end $$;
revoke execute on function public.record_frame(text, boolean, int, int, int, int, int, int, int) from public;
grant execute on function public.record_frame(text, boolean, int, int, int, int, int, int, int) to authenticated;
