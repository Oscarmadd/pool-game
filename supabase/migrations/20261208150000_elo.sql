-- Elo ratings for online frames. Run after the other migrations. Safe to run again.
--
-- Everyone starts at 1000. After an online frame between two signed-in players, BOTH games report the result
-- (report_match). A rating only changes once both reports are in and name the same winner, so nobody can make up
-- a win on their own. Beating someone rated higher earns more points than beating someone rated lower; the loser
-- loses exactly what the winner gains.
--
--   stats.elo        the rating (1000 to start)
--   stats.elo_games  rated frames played (0 = not rated yet)
--   matches          one row per online frame: the two players (p1 < p2), the winner each of them reported,
--                    and, once both agree, how far each rating moved. Everyone can read it (head-to-head history).

alter table public.stats add column if not exists elo int not null default 1000;
alter table public.stats add column if not exists elo_games int not null default 0;

create table if not exists public.matches (
  id bigint generated always as identity primary key,
  game text not null check (game ~ '^[0-9]{1,12}$'),   -- the frame's id, shared by both games (its random seed)
  p1 uuid not null references public.profiles (id) on delete cascade,
  p2 uuid not null references public.profiles (id) on delete cascade,
  w1 uuid,              -- the winner p1's game reported (null = no report yet)
  w2 uuid,              -- the winner p2's game reported
  r1_at timestamptz,    -- when each report came in
  r2_at timestamptz,
  status text not null default 'pending' check (status in ('pending', 'rated', 'disputed')),
  winner uuid,          -- set when rated
  d1 int, d2 int,       -- how far p1's and p2's ratings moved
  e1 int, e2 int,       -- their ratings after this frame
  created_at timestamptz not null default now(),
  rated_at timestamptz,
  check (p1 < p2),
  unique (game, p1, p2)
);
create index if not exists matches_p1 on public.matches (p1, created_at desc);
create index if not exists matches_p2 on public.matches (p2, created_at desc);

alter table public.matches enable row level security;
drop policy if exists "anyone can read matches" on public.matches;
create policy "anyone can read matches" on public.matches for select using (true);
revoke insert, update, delete, truncate on public.matches from anon, authenticated;
grant select on public.matches to anon, authenticated;

-- An online frame ended. game: the frame's id (both games know it), opp: the other player's account id,
-- won: whether YOU won. Returns where things stand, as json:
--   { status: 'pending' }                       waiting for the other player's game to report
--   { status: 'rated', elo, delta, opp_elo }    both agreed: your new rating and how far it moved
--   { status: 'disputed' }                      the two reports named different winners: nothing changed
--   { status: 'too_quick' }                     you reported another frame less than 15 seconds ago
-- Asking again about the same frame just returns where it stands now (your first answer can't be changed).
create or replace function public.report_match(game text, opp uuid, won boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
#variable_conflict use_variable
declare
  uid uuid := auth.uid();
  a uuid; b uuid; m matches; mine uuid; ra int; rb int; ea float8; d int; w uuid; l uuid;
begin
  if uid is null then raise exception 'Not signed in'; end if;
  if game !~ '^[0-9]{1,12}$' then raise exception 'Not a frame id'; end if;
  if opp is null or opp = uid then raise exception 'Not an opponent'; end if;
  if not exists (select 1 from stats where user_id = uid) or not exists (select 1 from stats where user_id = opp) then
    raise exception 'Both players need an account';
  end if;
  a := least(uid, opp); b := greatest(uid, opp);
  mine := case when won then uid else opp end;

  -- Old reports that never got an answer go after two days
  delete from matches where status = 'pending' and created_at < now() - interval '2 days';

  insert into matches (game, p1, p2) values (game, a, b) on conflict do nothing;
  select * into m from matches where matches.game = report_match.game and p1 = a and p2 = b for update;

  if (uid = a and m.w1 is null) or (uid = b and m.w2 is null) then
    -- A new report: at most one every 15 seconds (no frame is that short)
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
        select elo into ra from stats where user_id = w for update;
        select elo into rb from stats where user_id = l for update;
        ea := 1.0 / (1.0 + power(10.0, (rb - ra) / 400.0));   -- the winner's expected score
        d := greatest(1, round(32 * (1 - ea))::int);           -- K = 32
        update stats set elo = elo + d, elo_games = elo_games + 1, updated_at = now() where user_id = w;
        update stats set elo = elo - d, elo_games = elo_games + 1, updated_at = now() where user_id = l;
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

revoke execute on function public.report_match(text, uuid, boolean) from public;
grant execute on function public.report_match(text, uuid, boolean) to authenticated;
