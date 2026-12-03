-- Username accounts: people sign in with a username and password. Supabase still needs an email for each
-- account, so the game uses a made-up one built from the username: 'p' + the lower-case username in hex
-- + '@pool.local' (Oscar -> p6f73636172@pool.local). Nothing is ever sent to it.
-- This moves every existing account over to the address for its leaderboard name, so everyone signs in with
-- their leaderboard name from now on. Their user id, stats and everything else stay the same. Safe to run again.

update auth.users u
set email = 'p' || encode(convert_to(lower(p.name), 'UTF8'), 'hex') || '@pool.local',
    email_confirmed_at = coalesce(u.email_confirmed_at, now()),
    updated_at = now()
from public.profiles p
where p.id = u.id
  and u.email is distinct from 'p' || encode(convert_to(lower(p.name), 'UTF8'), 'hex') || '@pool.local';

update auth.identities i
set identity_data = i.identity_data || jsonb_build_object('email', 'p' || encode(convert_to(lower(p.name), 'UTF8'), 'hex') || '@pool.local'),
    updated_at = now()
from public.profiles p
where p.id = i.user_id and i.provider = 'email';

-- Leaderboard names are now also usernames, so they can't be changed (that would change how you sign in)
revoke execute on function public.set_name(text) from authenticated;
create or replace function public.set_name(n text) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'Not signed in'; end if;
  if exists (select 1 from profiles where id = uid) then raise exception 'Usernames can''t be changed'; end if;
  n := btrim(n);
  if n !~ '^[A-Za-z0-9_. -]{2,16}$' then raise exception 'Names are 2-16 letters, numbers, spaces, _ . or -'; end if;
  if exists (select 1 from profiles where lower(name) = lower(n)) then raise exception 'That name is taken'; end if;
  insert into profiles (id, name) values (uid, n);
  insert into stats (user_id) values (uid) on conflict do nothing;
end $$;
grant execute on function public.set_name(text) to authenticated;
