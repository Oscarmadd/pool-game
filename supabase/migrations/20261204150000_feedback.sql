-- Feedback box: players (signed in or not) can send a bug report, idea or comment from the main menu.
-- Nobody can read the table through the game: it has no read policy, so only you see it, in the Supabase dashboard
-- (Table Editor -> feedback). Players can only add one message at a time through send_feedback, which checks the
-- length and limits how often it can be used. Safe to run again.

create table if not exists public.feedback (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  kind text not null default 'other',          -- bug, idea or other
  message text not null,
  name text,                                    -- leaderboard name if signed in, otherwise whatever they typed (optional)
  user_id uuid references auth.users (id) on delete set null,
  version text,                                 -- the game's build id when it was sent
  context text,                                 -- what they were doing (mode, online or not), browser and screen size
  sender text                                   -- hash of who sent it (account, or the address it came from), only for the limits
);
alter table public.feedback enable row level security;
revoke all on public.feedback from anon, authenticated;
create index if not exists feedback_sender_time on public.feedback (sender, created_at);
create index if not exists feedback_time on public.feedback (created_at);

create or replace function public.send_feedback(k text, msg text, nick text default null,
  ver text default null, ctx text default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  ip text := split_part(coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1);
  who text;
  nm text;
begin
  msg := btrim(coalesce(msg, ''));
  if length(msg) < 3 then raise exception 'Write a little more first'; end if;
  if length(msg) > 1000 then raise exception 'That''s too long: keep it under 1000 characters'; end if;
  if k is null or k not in ('bug', 'idea', 'other') then k := 'other'; end if;
  who := md5(coalesce(uid::text, 'ip:' || btrim(ip)));
  -- One message a minute and 10 a day from each person or address, and at most 300 a day in all
  if exists (select 1 from feedback f where f.sender = who and f.created_at > now() - interval '1 minute') then
    raise exception 'Thanks! Please wait a minute before sending another'; end if;
  if (select count(*) from feedback f where f.sender = who and f.created_at > now() - interval '1 day') >= 10 then
    raise exception 'That''s the most messages for today. Thanks for all of them!'; end if;
  if (select count(*) from feedback f where f.created_at > now() - interval '1 day') >= 300 then
    raise exception 'The feedback box is full for today. Try again tomorrow'; end if;
  if uid is not null then select p.name into nm from profiles p where p.id = uid; end if;
  if nm is null then nm := nullif(left(btrim(coalesce(nick, '')), 32), ''); end if;
  insert into feedback (kind, message, name, user_id, version, context, sender)
  values (k, msg, nm, uid, left(ver, 40), left(ctx, 400), who);
end $$;
revoke execute on function public.send_feedback(text, text, text, text, text) from public;
grant execute on function public.send_feedback(text, text, text, text, text) to anon, authenticated;
