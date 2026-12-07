-- Avatars: each player's face from the avatar maker (Main menu → Avatar). It's a handful of small numbers, one per
-- part (face shape, skin, hair, eyes and so on), kept in profiles.avatar so everyone can see it next to the name on
-- the leaderboards and in online games. Players change only their own, through set_avatar. Safe to run again.

alter table public.profiles add column if not exists avatar jsonb;

-- Save (or with null, clear) your avatar. Only an object of short lower-case keys, each a whole number from 0 to 40.
create or replace function public.set_avatar(a jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'Not signed in'; end if;
  if a is not null and (jsonb_typeof(a) <> 'object' or octet_length(a::text) > 600
     or exists (select 1 from jsonb_each(a) e where e.key !~ '^[a-z]{1,4}$' or jsonb_typeof(e.value) <> 'number'
                or (e.value)::text::numeric not between 0 and 40 or (e.value)::text::numeric <> trunc((e.value)::text::numeric))) then
    raise exception 'That avatar is not valid';
  end if;
  update profiles set avatar = a where id = uid;
end $$;

revoke execute on function public.set_avatar(jsonb) from public;
grant execute on function public.set_avatar(jsonb) to authenticated;
