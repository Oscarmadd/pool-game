-- Reading feedback in the game, for admins only. The feedback table still has no read access for anyone;
-- these two functions check that the caller is an admin account on the server, so hiding the button isn't the
-- only thing keeping players out. Admins: Oscar's account id, and the account named stefacious
-- (usernames can't be changed, so a name is as fixed as an id). Keep this list in step with ADMIN_IDS /
-- ADMIN_NAMES in index.html. Safe to run again.

create or replace function public.is_pool_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles p where p.id = auth.uid()
    and (p.id = '850bf96b-84c9-4575-885d-75349cffa52a' or lower(p.name) in ('stefacious')));
$$;

-- The newest messages first (up to 500)
create or replace function public.read_feedback(lim int default 200)
returns table (id bigint, created_at timestamptz, kind text, message text, name text, version text, context text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_pool_admin() then raise exception 'Not allowed'; end if;
  return query select f.id, f.created_at, f.kind, f.message, f.name, f.version, f.context
    from feedback f order by f.created_at desc limit least(greatest(coalesce(lim, 200), 1), 500);
end $$;

create or replace function public.delete_feedback(fid bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_pool_admin() then raise exception 'Not allowed'; end if;
  delete from feedback where id = fid;
end $$;

revoke execute on function public.is_pool_admin(), public.read_feedback(int), public.delete_feedback(bigint) from public, anon;
grant execute on function public.read_feedback(int), public.delete_feedback(bigint) to authenticated;
