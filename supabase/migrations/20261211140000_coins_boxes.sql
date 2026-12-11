-- Coins and boxes (Main menu → Shop). Run after the earlier migrations. Safe to run again.
--
-- How it fits together
--   Coins are never stored: they're worked out from your saved stats (coins_earned), so every frame you've ever saved
--   counts, and they can only go up the way stats do (record_frame / record_train). The game works them out the same
--   way to show them (coinsFrom in index.html): keep the two the same.
--   wallets    one row per player: coins given (100 to start, daily rewards, duplicates) and spent, and the box items
--              they have. Only open_box and claim_daily change it.
--   box_items  everything a box can give and how rare it is (0 common, 1 rare, 2 epic, 3 legendary). The game has
--              the same list (BOX_ITEMS in index.html): add new items to both.
--   The box is opened here, so the browser can't choose what comes out.

create table if not exists public.box_items (
  id text primary key,
  rarity int not null check (rarity between 0 and 3)
);
insert into public.box_items (id, rarity) values
  ('cloth:navy', 0), ('cloth:orange', 0), ('cloth:rose', 0), ('cloth:char', 0), ('cloth:sand', 0),
  ('cloth:oak', 1), ('cloth:ebony', 1), ('cloth:arctic', 1), ('cloth:mahog', 1),
  ('cloth:tartan', 2), ('cloth:camo', 2), ('cloth:galaxy', 2),
  ('cloth:gilded', 3), ('cloth:molten', 3),
  ('cue:walnut', 0), ('cue:maple', 0), ('cue:midnight', 0),
  ('cue:cobalt', 1), ('cue:jade', 1), ('cue:crimson', 1),
  ('cue:tiger', 2), ('cue:carbon', 2), ('cue:sakura', 2),
  ('cue:dragon', 3), ('cue:inferno', 3),
  ('chalk:green', 0), ('chalk:red', 0), ('chalk:white', 0),
  ('chalk:pink', 1), ('chalk:purple', 1), ('chalk:orange', 1),
  ('chalk:black', 2), ('chalk:gold', 3),
  ('hat:8', 0), ('hat:9', 1), ('hat:10', 1), ('hat:11', 2), ('hat:12', 2), ('hat:13', 3)
on conflict (id) do update set rarity = excluded.rarity;

create table if not exists public.wallets (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  bonus int not null default 100,          -- coins given: 100 to start, daily rewards, coins back for duplicates
  spent int not null default 0,            -- coins spent on boxes
  items text[] not null default '{}',      -- box items you have
  boxes int not null default 0,            -- boxes opened
  last_daily date,                         -- when you last took the daily reward (UTC)
  updated_at timestamptz not null default now()
);

alter table public.box_items enable row level security;
alter table public.wallets enable row level security;
drop policy if exists "anyone can read box items" on public.box_items;
create policy "anyone can read box items" on public.box_items for select using (true);
drop policy if exists "read your own wallet" on public.wallets;
create policy "read your own wallet" on public.wallets for select using (auth.uid() = user_id);
revoke insert, update, delete, truncate on public.box_items, public.wallets from anon, authenticated;
grant select on public.box_items, public.wallets to anon, authenticated;

-- Coins earned from a player's stats.
--   a win: 30 online, 25 hard computer, 15 medium, 8 easy   a loss: 5 online or hard, 4 medium, 2 easy
--   every ball potted: 1   a clearance: 25   training: 1 for every 5 pots
create or replace function public.coins_earned(uid uuid) returns int
language sql stable security definer set search_path = public as $$
  select coalesce((select
      online_w * 30 + online_l * 5 + cpu_hard_w * 25 + cpu_hard_l * 5
    + cpu_medium_w * 15 + cpu_medium_l * 4 + cpu_easy_w * 8 + cpu_easy_l * 2
    + online_pots + cpu_hard_pots + cpu_medium_pots + cpu_easy_pots
    + 25 * (online_clears + cpu_hard_clears + cpu_medium_clears + cpu_easy_clears)
    + (train_easy_made + train_medium_made + train_hard_made) / 5
    from stats where user_id = uid), 0);
$$;

-- A wallet as the game reads it
create or replace function public.wallet_json(uid uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('earned', e, 'bonus', w.bonus, 'spent', w.spent, 'coins', greatest(0, e + w.bonus - w.spent),
                            'items', to_jsonb(w.items), 'boxes', w.boxes, 'daily_ready', w.last_daily is distinct from current_date)
  from wallets w, coins_earned(uid) e where w.user_id = uid;
$$;

-- Your wallet (made the first time, with 100 coins to start you off)
create or replace function public.wallet() returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'Not signed in'; end if;
  if not exists (select 1 from profiles where id = uid) then raise exception 'No profile yet'; end if;
  insert into wallets (user_id) values (uid) on conflict do nothing;
  return wallet_json(uid);
end $$;

-- The daily reward: 50 coins, once a day
create or replace function public.claim_daily() returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'Not signed in'; end if;
  if not exists (select 1 from profiles where id = uid) then raise exception 'No profile yet'; end if;
  insert into wallets (user_id) values (uid) on conflict do nothing;
  update wallets set bonus = bonus + 50, last_daily = current_date, updated_at = now()
    where user_id = uid and last_daily is distinct from current_date;
  return wallet_json(uid);
end $$;

-- Open a box: 'standard' (100 coins) or 'premium' (300). Rolls a rarity, then gives an item of that rarity you don't
-- have yet; if you have them all, a random one of them as a duplicate, and some coins back.
create or replace function public.open_box(box text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid(); cost int; odds int[]; w wallets; roll double precision; r int := 0;
  pick text; dup boolean := false; refund int := 0;
begin
  if uid is null then raise exception 'Not signed in'; end if;
  if box = 'standard' then cost := 100; odds := array[60, 28, 10, 2];
  elsif box = 'premium' then cost := 300; odds := array[0, 55, 33, 12];
  else raise exception 'Unknown box'; end if;
  if not exists (select 1 from profiles where id = uid) then raise exception 'No profile yet'; end if;
  insert into wallets (user_id) values (uid) on conflict do nothing;
  select * into w from wallets where user_id = uid for update;   -- one box at a time
  if coins_earned(uid) + w.bonus - w.spent < cost then raise exception 'Not enough coins'; end if;
  roll := random() * 100;
  while r < 3 and roll >= odds[r + 1] loop roll := roll - odds[r + 1]; r := r + 1; end loop;
  select id into pick from box_items where rarity = r and not (id = any (w.items)) order by random() limit 1;
  if pick is null then
    dup := true; refund := (array[25, 50, 100, 250])[r + 1];
    select id into pick from box_items where rarity = r order by random() limit 1;
  end if;
  update wallets set spent = spent + cost, bonus = bonus + refund, boxes = boxes + 1, updated_at = now(),
                     items = case when dup then items else items || pick end
    where user_id = uid;
  return jsonb_build_object('item', pick, 'rarity', r, 'dup', dup, 'refund', refund, 'wallet', wallet_json(uid));
end $$;

revoke execute on function public.coins_earned(uuid), public.wallet_json(uuid), public.wallet(), public.claim_daily(),
  public.open_box(text) from public;
grant execute on function public.wallet(), public.claim_daily(), public.open_box(text) to authenticated;
