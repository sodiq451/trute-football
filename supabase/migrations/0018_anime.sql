-- ============================================================
-- TRUTE ONLINE - Anime Draft mode
-- Separate 1v1 rooms with host-configurable slots, budget and
-- turn timer. Reuses room membership and room codes.
-- ============================================================

-- Room game type + anime settings (football rooms keep using defaults).
alter table public.rooms
  add column if not exists game_type text not null default 'football',
  add column if not exists anime_slots integer not null default 5,
  add column if not exists anime_budget integer not null default 50,
  add column if not exists anime_turn_seconds integer not null default 15;

alter table public.rooms drop constraint if exists rooms_game_type_check;
alter table public.rooms
  add constraint rooms_game_type_check check (game_type in ('football', 'anime'));

alter table public.rooms drop constraint if exists rooms_anime_slots_check;
alter table public.rooms
  add constraint rooms_anime_slots_check check (anime_slots between 1 and 10);

alter table public.rooms drop constraint if exists rooms_anime_budget_check;
alter table public.rooms
  add constraint rooms_anime_budget_check check (anime_budget between 5 and 1000);

alter table public.rooms drop constraint if exists rooms_anime_turn_seconds_check;
alter table public.rooms
  add constraint rooms_anime_turn_seconds_check check (anime_turn_seconds between 5 and 120);

-- Global anime character roster. Images are optional (grey tile fallback).
create table if not exists public.anime_players (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  name text not null,
  series text not null default '',
  role text not null default '',
  rating numeric(3,1) not null default 5.0 check (rating between 0 and 10),
  image_url text,
  created_at timestamptz not null default now()
);

-- One auction lot per character per room.
create table if not exists public.anime_room_auctions (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms (id) on delete cascade,
  anime_player_id uuid not null references public.anime_players (id) on delete cascade,
  status text not null default 'active' check (status in ('active', 'sold', 'unsold')),
  current_bid integer not null default 0 check (current_bid >= 0),
  current_bidder uuid references auth.users (id) on delete set null,
  turn_user_id uuid references auth.users (id) on delete set null,
  started_at timestamptz not null default now(),
  ends_at timestamptz not null,
  ended_at timestamptz,
  unique (room_id, anime_player_id)
);

create unique index if not exists anime_room_auctions_one_active
  on public.anime_room_auctions (room_id) where status = 'active';

create index if not exists anime_room_auctions_room_idx
  on public.anime_room_auctions (room_id, started_at desc);

-- Bid audit trail (server-only).
create table if not exists public.anime_room_bids (
  id uuid primary key default gen_random_uuid(),
  auction_id uuid not null references public.anime_room_auctions (id) on delete cascade,
  room_id uuid not null references public.rooms (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  amount integer not null check (amount > 0),
  created_at timestamptz not null default now()
);

-- Characters drafted by a manager, stored in square slot_index (1..slots).
create table if not exists public.anime_squad_players (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms (id) on delete cascade,
  anime_player_id uuid not null references public.anime_players (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  price_paid integer not null check (price_paid > 0),
  slot_index integer not null check (slot_index between 1 and 10),
  won_at timestamptz not null default now(),
  unique (room_id, anime_player_id),
  unique (room_id, user_id, slot_index)
);

create index if not exists anime_squad_players_room_user_idx
  on public.anime_squad_players (room_id, user_id);

-- Stored battle result for a finished anime room.
create table if not exists public.anime_results (
  room_id uuid primary key references public.rooms (id) on delete cascade,
  home_user_id uuid not null,
  away_user_id uuid not null,
  home_power numeric(6,1) not null default 0,
  away_power numeric(6,1) not null default 0,
  winner_user_id uuid,
  created_at timestamptz not null default now()
);

-- ---------- RLS + grants ----------
alter table public.anime_players enable row level security;
alter table public.anime_room_auctions enable row level security;
alter table public.anime_squad_players enable row level security;
alter table public.anime_room_bids enable row level security;
alter table public.anime_results enable row level security;

grant select on public.anime_players to anon, authenticated;
grant select on public.anime_room_auctions to authenticated;
grant select on public.anime_squad_players to authenticated;
revoke all on public.anime_room_bids from anon, authenticated;
revoke all on public.anime_results from anon, authenticated;
grant all on public.anime_players, public.anime_room_auctions, public.anime_squad_players,
  public.anime_room_bids, public.anime_results to service_role;

drop policy if exists "Anime players are viewable" on public.anime_players;
create policy "Anime players are viewable"
  on public.anime_players for select
  using (true);

drop policy if exists "Anime auctions are viewable by room members" on public.anime_room_auctions;
create policy "Anime auctions are viewable by room members"
  on public.anime_room_auctions for select to authenticated
  using (exists (
    select 1 from public.room_players rp
    where rp.room_id = anime_room_auctions.room_id
      and rp.user_id = auth.uid()
  ));

drop policy if exists "Anime squads are viewable by room members" on public.anime_squad_players;
create policy "Anime squads are viewable by room members"
  on public.anime_squad_players for select to authenticated
  using (exists (
    select 1 from public.room_players rp
    where rp.room_id = anime_squad_players.room_id
      and rp.user_id = auth.uid()
  ));

-- Placeholder roster so the mode is playable before real assets are supplied.
insert into public.anime_players (slug, name, series, role, rating, image_url)
values
  ('kaito', 'Kaito', 'Original', 'Duelist', 9.2, null),
  ('yuki', 'Yuki', 'Original', 'Strategist', 8.8, null),
  ('ren', 'Ren', 'Original', 'Striker', 8.5, null),
  ('akira', 'Akira', 'Original', 'Guardian', 8.1, null),
  ('sora', 'Sora', 'Original', 'Trickster', 7.9, null),
  ('mika', 'Mika', 'Original', 'Healer', 7.6, null),
  ('rin', 'Rin', 'Original', 'Assassin', 7.4, null),
  ('haru', 'Haru', 'Original', 'Brawler', 7.1, null),
  ('nova', 'Nova', 'Original', 'Sniper', 6.9, null),
  ('zane', 'Zane', 'Original', 'Summoner', 6.7, null),
  ('emi', 'Emi', 'Original', 'Support', 6.4, null),
  ('kuro', 'Kuro', 'Original', 'Berserker', 6.2, null)
on conflict (slug) do nothing;

-- ---------- Create an anime room ----------
create or replace function public.create_anime_room(
  p_name text,
  p_is_private boolean default false,
  p_slots integer default 5,
  p_budget integer default 50,
  p_turn_seconds integer default 15
)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  v_slots integer := greatest(1, least(coalesce(p_slots, 5), 10));
  v_budget integer := greatest(5, least(coalesce(p_budget, 50), 1000));
  v_turn integer := greatest(5, least(coalesce(p_turn_seconds, 15), 120));
  new_room public.rooms;
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;

  insert into public.rooms (
    code, name, host_id, max_players, is_private,
    game_type, anime_slots, anime_budget, anime_turn_seconds
  )
  values (
    public.generate_room_code(),
    coalesce(nullif(trim(p_name), ''), 'Room'),
    uid,
    2,
    coalesce(p_is_private, false),
    'anime',
    v_slots,
    v_budget,
    v_turn
  )
  returning * into new_room;

  insert into public.room_players (room_id, user_id, budget)
  values (new_room.id, uid, v_budget)
  on conflict do nothing;

  return new_room;
end;
$$;

-- Joining an anime room starts the guest with that room's budget.
create or replace function public.join_room_by_code(p_code text)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  target public.rooms;
  member_count integer;
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into target from public.rooms where code = upper(trim(p_code));
  if target.id is null then
    raise exception 'Room not found';
  end if;

  if exists (
    select 1 from public.room_players where room_id = target.id and user_id = uid
  ) then
    return target;
  end if;

  if target.status <> 'waiting' then
    raise exception 'Room is not accepting players';
  end if;

  select count(*) into member_count from public.room_players where room_id = target.id;
  if member_count >= target.max_players then
    raise exception 'Room is full';
  end if;

  insert into public.room_players (room_id, user_id, budget)
  values (
    target.id,
    uid,
    case when target.game_type = 'anime' then target.anime_budget else 50 end
  )
  on conflict do nothing;

  return target;
end;
$$;

-- ---------- Internal: award an anime lot ----------
create or replace function public.anime_auction_award(
  p_auction_id uuid,
  p_winner uuid,
  p_price integer
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  a public.anime_room_auctions;
  r public.rooms;
  v_price integer := greatest(1, coalesce(p_price, 0));
  v_winner uuid := p_winner;
  v_member public.room_players;
  v_other public.room_players;
  v_squad public.anime_squad_players;
  v_count integer;
  v_slots integer;
  v_slot integer;
begin
  select * into a from public.anime_room_auctions where id = p_auction_id for update;
  if a.id is null then
    raise exception 'Auction not found';
  end if;
  if a.status <> 'active' then
    return jsonb_build_object('status', a.status, 'auction_id', a.id, 'already', true);
  end if;

  select * into r from public.rooms where id = a.room_id;
  v_slots := greatest(1, least(coalesce(r.anime_slots, 5), 10));

  select * into v_other from public.room_players
  where room_id = a.room_id and user_id is distinct from v_winner
  order by joined_at, user_id
  limit 1
  for update;

  if v_winner is not null then
    select * into v_member from public.room_players
    where room_id = a.room_id and user_id = v_winner
    for update;
    select count(*) into v_count from public.anime_squad_players
    where room_id = a.room_id and user_id = v_winner;
    if v_member.user_id is null or v_member.budget < v_price or v_count >= v_slots then
      v_winner := null;
    end if;
  end if;

  if v_winner is null and v_other.user_id is not null then
    select * into v_member from public.room_players
    where room_id = a.room_id and user_id = v_other.user_id
    for update;
    select count(*) into v_count from public.anime_squad_players
    where room_id = a.room_id and user_id = v_other.user_id;
    if v_member.budget >= 1 and v_count < v_slots then
      v_winner := v_other.user_id;
      v_price := least(v_price, v_member.budget);
    end if;
  end if;

  if v_winner is null then
    update public.anime_room_auctions
    set status = 'unsold', ended_at = now(), turn_user_id = null
    where id = a.id
    returning * into a;
    return jsonb_build_object('status', 'unsold', 'auction_id', a.id);
  end if;

  update public.room_players
  set budget = budget - v_price
  where room_id = a.room_id and user_id = v_winner;

  select min(s.n) into v_slot
  from generate_series(1, v_slots) as s(n)
  where not exists (
    select 1 from public.anime_squad_players x
    where x.room_id = a.room_id
      and x.user_id = v_winner
      and x.slot_index = s.n
  );
  v_slot := coalesce(v_slot, 1);

  insert into public.anime_squad_players (
    room_id, anime_player_id, user_id, price_paid, slot_index
  )
  values (a.room_id, a.anime_player_id, v_winner, v_price, v_slot)
  returning * into v_squad;

  update public.anime_room_auctions
  set status = 'sold',
      current_bid = v_price,
      current_bidder = v_winner,
      ended_at = now(),
      turn_user_id = null
  where id = a.id
  returning * into a;

  return jsonb_build_object(
    'status', 'sold',
    'auction_id', a.id,
    'anime_player_id', a.anime_player_id,
    'winner', v_winner,
    'price', v_price,
    'slot_index', v_squad.slot_index
  );
end;
$$;

-- ---------- RPC: full anime room state ----------
create or replace function public.get_anime_room_state(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  r public.rooms;
  v_member public.room_players;
  v_active jsonb;
  v_last jsonb;
  v_members jsonb;
  v_squad jsonb;
  v_opponent_squad jsonb;
  v_total integer;
  v_auctioned integer;
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into r from public.rooms where code = upper(trim(p_code));
  if r.id is null then
    raise exception 'Room not found';
  end if;
  if r.game_type <> 'anime' then
    raise exception 'This is not an anime room';
  end if;

  select * into v_member from public.room_players where room_id = r.id and user_id = uid;
  if v_member.user_id is null then
    raise exception 'You are not in this room';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'user_id', rp.user_id,
    'username', coalesce(pr.username, 'Player'),
    'budget', rp.budget,
    'squad_count', (
      select count(*) from public.anime_squad_players sp
      where sp.room_id = r.id and sp.user_id = rp.user_id
    ),
    'is_host', rp.user_id = r.host_id,
    'is_me', rp.user_id = uid
  ) order by rp.joined_at), '[]'::jsonb)
  into v_members
  from public.room_players rp
  left join public.profiles pr on pr.id = rp.user_id
  where rp.room_id = r.id;

  select jsonb_build_object(
    'id', a.id,
    'character', jsonb_build_object(
      'id', p.id,
      'name', p.name,
      'series', p.series,
      'role', p.role,
      'rating', p.rating,
      'image_url', p.image_url
    ),
    'starting_price', 1,
    'current_bid', a.current_bid,
    'current_bidder', a.current_bidder,
    'current_bidder_name', (select pr.username from public.profiles pr where pr.id = a.current_bidder),
    'turn_user_id', a.turn_user_id,
    'turn_user_name', (select pr.username from public.profiles pr where pr.id = a.turn_user_id),
    'started_at', a.started_at,
    'ends_at', a.ends_at
  )
  into v_active
  from public.anime_room_auctions a
  join public.anime_players p on p.id = a.anime_player_id
  where a.room_id = r.id and a.status = 'active'
  limit 1;

  select jsonb_build_object(
    'id', a.id,
    'status', a.status,
    'character', jsonb_build_object(
      'id', p.id,
      'name', p.name,
      'series', p.series,
      'role', p.role,
      'rating', p.rating,
      'image_url', p.image_url
    ),
    'current_bid', a.current_bid,
    'current_bidder', a.current_bidder,
    'current_bidder_name', (select pr.username from public.profiles pr where pr.id = a.current_bidder),
    'ended_at', a.ended_at
  )
  into v_last
  from public.anime_room_auctions a
  join public.anime_players p on p.id = a.anime_player_id
  where a.room_id = r.id and a.status <> 'active'
  order by a.ended_at desc nulls last
  limit 1;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', sp.id,
    'anime_player_id', sp.anime_player_id,
    'name', p.name,
    'series', p.series,
    'role', p.role,
    'rating', p.rating,
    'image_url', p.image_url,
    'price_paid', sp.price_paid,
    'slot_index', sp.slot_index,
    'won_at', sp.won_at
  ) order by sp.slot_index), '[]'::jsonb)
  into v_squad
  from public.anime_squad_players sp
  join public.anime_players p on p.id = sp.anime_player_id
  where sp.room_id = r.id and sp.user_id = uid;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', sp.id,
    'anime_player_id', sp.anime_player_id,
    'name', p.name,
    'series', p.series,
    'role', p.role,
    'rating', p.rating,
    'image_url', p.image_url,
    'price_paid', sp.price_paid,
    'slot_index', sp.slot_index,
    'won_at', sp.won_at
  ) order by sp.slot_index), '[]'::jsonb)
  into v_opponent_squad
  from public.anime_squad_players sp
  join public.anime_players p on p.id = sp.anime_player_id
  where sp.room_id = r.id and sp.user_id <> uid;

  select count(*) into v_total from public.anime_players;
  select count(*) into v_auctioned from public.anime_room_auctions where room_id = r.id;

  return jsonb_build_object(
    'server_now', now(),
    'room', jsonb_build_object(
      'id', r.id,
      'code', r.code,
      'name', r.name,
      'host_id', r.host_id,
      'status', r.status,
      'max_players', r.max_players,
      'game_type', r.game_type,
      'slots', greatest(1, least(coalesce(r.anime_slots, 5), 10)),
      'budget', greatest(5, least(coalesce(r.anime_budget, 50), 1000)),
      'turn_seconds', greatest(5, least(coalesce(r.anime_turn_seconds, 15), 120))
    ),
    'me', jsonb_build_object('user_id', uid, 'budget', v_member.budget),
    'members', v_members,
    'active_auction', v_active,
    'last_auction', v_last,
    'squad', v_squad,
    'opponent_squad', v_opponent_squad,
    'auctioned_count', v_auctioned,
    'total_characters', v_total
  );
end;
$$;

-- ---------- RPC: start / advance the anime auction ----------
create or replace function public.start_next_anime_auction(p_room_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  r public.rooms;
  a public.anime_room_auctions;
  v_member_count integer;
  v_full_count integer;
  v_next_player uuid;
  v_starter uuid;
  v_lot_index integer;
  v_new public.anime_room_auctions;
  v_slots integer;
  v_turn integer;
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into r from public.rooms where id = p_room_id for update;
  if r.id is null then
    raise exception 'Room not found';
  end if;
  if r.game_type <> 'anime' then
    raise exception 'This is not an anime room';
  end if;
  if not exists (
    select 1 from public.room_players where room_id = r.id and user_id = uid
  ) then
    raise exception 'You are not in this room';
  end if;
  if r.status = 'finished' then
    return jsonb_build_object('status', 'finished');
  end if;

  select * into a from public.anime_room_auctions
  where room_id = r.id and status = 'active'
  limit 1;

  if a.id is not null then
    if now() < a.ends_at then
      return jsonb_build_object('status', 'active', 'auction_id', a.id);
    end if;
    perform public.finalize_anime_auction(a.id);
    return jsonb_build_object('status', 'finalized', 'auction_id', a.id);
  end if;

  select count(*) into v_member_count from public.room_players where room_id = r.id;
  if v_member_count < 2 then
    raise exception 'Waiting for an opponent to join';
  end if;
  if v_member_count > 2 then
    raise exception 'This game is for 2 players';
  end if;

  v_slots := greatest(1, least(coalesce(r.anime_slots, 5), 10));
  v_turn := greatest(5, least(coalesce(r.anime_turn_seconds, 15), 120));

  select count(*) into v_full_count
  from public.room_players rp
  where rp.room_id = r.id
    and (
      select count(*) from public.anime_squad_players sp
      where sp.room_id = r.id and sp.user_id = rp.user_id
    ) >= v_slots;

  if v_full_count >= 2 then
    update public.rooms set status = 'finished' where id = r.id;
    return jsonb_build_object('status', 'finished');
  end if;

  select p.id into v_next_player
  from public.anime_players p
  where not exists (
    select 1 from public.anime_room_auctions ra
    where ra.room_id = r.id and ra.anime_player_id = p.id
  )
  order by random()
  limit 1;

  if v_next_player is null then
    update public.rooms set status = 'finished' where id = r.id;
    return jsonb_build_object('status', 'finished');
  end if;

  select count(*) into v_lot_index from public.anime_room_auctions where room_id = r.id;
  select rp.user_id into v_starter
  from public.room_players rp
  where rp.room_id = r.id
  order by rp.joined_at, rp.user_id
  offset (v_lot_index % v_member_count)
  limit 1;

  insert into public.anime_room_auctions (
    room_id, anime_player_id, status, current_bid, current_bidder, turn_user_id, started_at, ends_at
  )
  values (
    r.id, v_next_player, 'active', 0, null, v_starter,
    now(), now() + make_interval(secs => v_turn)
  )
  returning * into v_new;

  if r.status = 'waiting' then
    update public.rooms set status = 'playing' where id = r.id;
  end if;

  return jsonb_build_object('status', 'active', 'auction_id', v_new.id, 'turn_user_id', v_starter);
end;
$$;

-- ---------- RPC: place an anime bid (alternating turns) ----------
create or replace function public.place_anime_bid(p_auction_id uuid, p_amount integer)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  a public.anime_room_auctions;
  r public.rooms;
  v_member public.room_players;
  v_min integer;
  v_squad_count integer;
  v_slots integer;
  v_turn integer;
  v_nick text;
  v_next_turn uuid;
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'Invalid bid';
  end if;

  select * into a from public.anime_room_auctions where id = p_auction_id for update;
  if a.id is null then
    raise exception 'Auction not found';
  end if;
  if a.status <> 'active' then
    raise exception 'Auction is not active';
  end if;
  if a.turn_user_id is distinct from uid then
    raise exception 'It is not your turn';
  end if;
  if now() >= a.ends_at then
    raise exception 'Turn has expired';
  end if;

  select * into r from public.rooms where id = a.room_id;
  v_slots := greatest(1, least(coalesce(r.anime_slots, 5), 10));
  v_turn := greatest(5, least(coalesce(r.anime_turn_seconds, 15), 120));

  select * into v_member from public.room_players
  where room_id = a.room_id and user_id = uid
  for update;
  if v_member.user_id is null then
    raise exception 'You are not in this room';
  end if;

  v_min := greatest(1, a.current_bid + 1);
  if p_amount < v_min then
    raise exception 'Bid must be at least %', v_min;
  end if;
  if p_amount > v_member.budget then
    raise exception 'Not enough budget';
  end if;
  if a.current_bidder = uid then
    raise exception 'You already hold the highest bid';
  end if;

  select count(*) into v_squad_count from public.anime_squad_players
  where room_id = a.room_id and user_id = uid;
  if v_squad_count >= v_slots then
    raise exception 'Your squad is full';
  end if;

  select rp.user_id into v_next_turn
  from public.room_players rp
  where rp.room_id = a.room_id and rp.user_id <> uid
  order by rp.joined_at, rp.user_id
  limit 1;
  if v_next_turn is null then
    raise exception 'Opponent not found';
  end if;

  update public.anime_room_auctions
  set current_bid = p_amount,
      current_bidder = uid,
      turn_user_id = v_next_turn,
      ends_at = now() + make_interval(secs => v_turn)
  where id = a.id
  returning * into a;

  insert into public.anime_room_bids (auction_id, room_id, user_id, amount)
  values (a.id, a.room_id, uid, p_amount);

  select username into v_nick from public.profiles where id = uid;

  return jsonb_build_object(
    'auction_id', a.id,
    'current_bid', a.current_bid,
    'current_bidder', a.current_bidder,
    'current_bidder_name', v_nick,
    'turn_user_id', a.turn_user_id,
    'ends_at', a.ends_at
  );
end;
$$;

-- ---------- RPC: let go (pass) ----------
create or replace function public.pass_anime_auction(p_auction_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  a public.anime_room_auctions;
  v_winner uuid;
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into a from public.anime_room_auctions where id = p_auction_id for update;
  if a.id is null then
    raise exception 'Auction not found';
  end if;
  if a.status <> 'active' then
    return jsonb_build_object('status', a.status, 'auction_id', a.id, 'already', true);
  end if;
  if a.turn_user_id is distinct from uid then
    raise exception 'It is not your turn';
  end if;

  if a.current_bidder is not null and a.current_bidder <> uid then
    v_winner := a.current_bidder;
  else
    select rp.user_id into v_winner
    from public.room_players rp
    where rp.room_id = a.room_id and rp.user_id <> uid
    order by rp.joined_at, rp.user_id
    limit 1;
  end if;

  return public.anime_auction_award(a.id, v_winner, greatest(1, a.current_bid));
end;
$$;

-- ---------- RPC: finalize an expired anime turn (timeout = let go) ----------
create or replace function public.finalize_anime_auction(p_auction_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  a public.anime_room_auctions;
  v_winner uuid;
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into a from public.anime_room_auctions where id = p_auction_id for update;
  if a.id is null then
    raise exception 'Auction not found';
  end if;
  if a.status <> 'active' then
    return jsonb_build_object('status', a.status, 'auction_id', a.id, 'already', true);
  end if;
  if not exists (
    select 1 from public.room_players where room_id = a.room_id and user_id = uid
  ) then
    raise exception 'You are not in this room';
  end if;
  if now() < a.ends_at then
    raise exception 'Auction has not ended yet';
  end if;

  if a.current_bidder is not null then
    v_winner := a.current_bidder;
  else
    select rp.user_id into v_winner
    from public.room_players rp
    where rp.room_id = a.room_id and rp.user_id is distinct from a.turn_user_id
    order by rp.joined_at, rp.user_id
    limit 1;
  end if;

  return public.anime_auction_award(a.id, v_winner, greatest(1, a.current_bid));
end;
$$;

-- ---------- RPC: anime battle result (higher total rating wins) ----------
create or replace function public.get_anime_match_result(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  r public.rooms;
  v_res public.anime_results;
  v_home uuid;
  v_away uuid;
  v_home_name text;
  v_away_name text;
  v_home_power numeric(6,1);
  v_away_power numeric(6,1);
  v_winner uuid;
  v_winner_name text;
  v_home_squad jsonb;
  v_away_squad jsonb;
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into r from public.rooms where code = upper(trim(p_code));
  if r.id is null then
    raise exception 'Room not found';
  end if;
  if r.game_type <> 'anime' then
    raise exception 'This is not an anime room';
  end if;
  if not exists (
    select 1 from public.room_players where room_id = r.id and user_id = uid
  ) then
    raise exception 'You are not in this room';
  end if;
  if r.status <> 'finished' then
    raise exception 'The draft has not ended yet';
  end if;

  select * into v_res from public.anime_results where room_id = r.id;
  if v_res.room_id is null then
    select rp.user_id into v_home from public.room_players rp
    where rp.room_id = r.id order by rp.joined_at, rp.user_id limit 1;
    select rp.user_id into v_away from public.room_players rp
    where rp.room_id = r.id and rp.user_id <> v_home
    order by rp.joined_at, rp.user_id limit 1;

    if v_away is null then
      raise exception 'Opponent not found';
    end if;

    select coalesce(sum(ap.rating), 0)::numeric(6,1) into v_home_power
    from public.anime_squad_players sp
    join public.anime_players ap on ap.id = sp.anime_player_id
    where sp.room_id = r.id and sp.user_id = v_home;

    select coalesce(sum(ap.rating), 0)::numeric(6,1) into v_away_power
    from public.anime_squad_players sp
    join public.anime_players ap on ap.id = sp.anime_player_id
    where sp.room_id = r.id and sp.user_id = v_away;

    if v_home_power > v_away_power then
      v_winner := v_home;
    elsif v_away_power > v_home_power then
      v_winner := v_away;
    else
      v_winner := null;
    end if;

    insert into public.anime_results (
      room_id, home_user_id, away_user_id, home_power, away_power, winner_user_id
    )
    values (r.id, v_home, v_away, v_home_power, v_away_power, v_winner)
    on conflict (room_id) do update set room_id = excluded.room_id
    returning * into v_res;
  end if;

  select username into v_home_name from public.profiles where id = v_res.home_user_id;
  v_home_name := coalesce(v_home_name, 'Player 1');
  select username into v_away_name from public.profiles where id = v_res.away_user_id;
  v_away_name := coalesce(v_away_name, 'Player 2');
  if v_res.winner_user_id is not null then
    select username into v_winner_name from public.profiles where id = v_res.winner_user_id;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'name', p.name,
    'rating', p.rating,
    'image_url', p.image_url,
    'slot_index', sp.slot_index
  ) order by sp.slot_index), '[]'::jsonb)
  into v_home_squad
  from public.anime_squad_players sp
  join public.anime_players p on p.id = sp.anime_player_id
  where sp.room_id = r.id and sp.user_id = v_res.home_user_id;

  select coalesce(jsonb_agg(jsonb_build_object(
    'name', p.name,
    'rating', p.rating,
    'image_url', p.image_url,
    'slot_index', sp.slot_index
  ) order by sp.slot_index), '[]'::jsonb)
  into v_away_squad
  from public.anime_squad_players sp
  join public.anime_players p on p.id = sp.anime_player_id
  where sp.room_id = r.id and sp.user_id = v_res.away_user_id;

  return jsonb_build_object(
    'room_id', v_res.room_id,
    'home_user_id', v_res.home_user_id,
    'away_user_id', v_res.away_user_id,
    'home_name', v_home_name,
    'away_name', v_away_name,
    'home_power', v_res.home_power,
    'away_power', v_res.away_power,
    'winner_user_id', v_res.winner_user_id,
    'winner_name', v_winner_name,
    'is_draw', v_res.winner_user_id is null,
    'home_squad', v_home_squad,
    'away_squad', v_away_squad,
    'created_at', v_res.created_at
  );
end;
$$;

-- ---------- Rematch reset now handles both game types ----------
create or replace function public.reset_room(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  r public.rooms;
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into r from public.rooms where code = upper(trim(p_code)) for update;
  if r.id is null then
    raise exception 'Room not found';
  end if;

  if not exists (
    select 1 from public.room_players where room_id = r.id and user_id = uid
  ) then
    raise exception 'You are not in this room';
  end if;

  if r.status <> 'finished' then
    return jsonb_build_object('status', r.status);
  end if;

  if r.game_type = 'anime' then
    delete from public.anime_results where room_id = r.id;
    delete from public.anime_room_bids where room_id = r.id;
    delete from public.anime_room_auctions where room_id = r.id;
    delete from public.anime_squad_players where room_id = r.id;
    update public.room_players
    set budget = greatest(5, least(coalesce(r.anime_budget, 50), 1000))
    where room_id = r.id;
  else
    insert into public.match_history (
      room_id, home_user_id, away_user_id, home_score, away_score,
      home_scorers, away_scorers, commentary, created_at
    )
    select room_id, home_user_id, away_user_id, home_score, away_score,
           home_scorers, away_scorers, commentary, created_at
    from public.room_results
    where room_id = r.id;

    delete from public.room_results where room_id = r.id;
    delete from public.room_bids where room_id = r.id;
    delete from public.room_auctions where room_id = r.id;
    delete from public.squad_players where room_id = r.id;
    update public.room_players set budget = 50 where room_id = r.id;
  end if;

  update public.rooms set status = 'waiting', updated_at = now() where id = r.id;

  return jsonb_build_object('status', 'waiting');
end;
$$;

-- ---------- Grants ----------
revoke execute on function public.anime_auction_award(uuid, uuid, integer) from public, anon, authenticated;
revoke execute on function public.create_anime_room(text, boolean, integer, integer, integer) from public, anon;
grant execute on function public.create_anime_room(text, boolean, integer, integer, integer) to authenticated;
grant execute on function public.join_room_by_code(text) to authenticated;
revoke execute on function public.get_anime_room_state(text) from public, anon;
grant execute on function public.get_anime_room_state(text) to authenticated;
revoke execute on function public.start_next_anime_auction(uuid) from public, anon;
grant execute on function public.start_next_anime_auction(uuid) to authenticated;
revoke execute on function public.place_anime_bid(uuid, integer) from public, anon;
grant execute on function public.place_anime_bid(uuid, integer) to authenticated;
revoke execute on function public.pass_anime_auction(uuid) from public, anon;
grant execute on function public.pass_anime_auction(uuid) to authenticated;
revoke execute on function public.finalize_anime_auction(uuid) from public, anon;
grant execute on function public.finalize_anime_auction(uuid) to authenticated;
revoke execute on function public.get_anime_match_result(text) from public, anon;
grant execute on function public.get_anime_match_result(text) to authenticated;
revoke execute on function public.reset_room(text) from public, anon;
grant execute on function public.reset_room(text) to authenticated;

-- Enable Realtime for live anime rooms.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'anime_room_auctions'
  ) then
    execute 'alter publication supabase_realtime add table public.anime_room_auctions';
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'anime_squad_players'
  ) then
    execute 'alter publication supabase_realtime add table public.anime_squad_players';
  end if;
end $$;
