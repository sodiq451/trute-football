-- ============================================================
-- TRUTE ONLINE - Turn-based 1v1 bidding, $1 opening bids, $50 wallets
-- ============================================================

-- Wallet: $50M per manager per room.
alter table public.room_players
  alter column budget set default 50;

update public.room_players rp
set budget = 50
from public.rooms r
where r.id = rp.room_id
  and r.status = 'waiting'
  and rp.budget <> 50;

-- Every player opens at $1M.
create or replace function public.trute_starting_price(p_rating numeric)
returns integer
language sql
immutable
as $$
  select 1;
$$;

update public.players set starting_price = 1 where starting_price <> 1;

-- Whose turn it is to bid or let go.
alter table public.room_auctions
  add column if not exists turn_user_id uuid references auth.users (id) on delete set null;

-- 1v1 rooms only: create_room always makes a 2-player room.
create or replace function public.create_room(
  p_name text,
  p_max_players integer default 2,
  p_is_private boolean default false
)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  new_room public.rooms;
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;

  insert into public.rooms (code, name, host_id, max_players, is_private)
  values (
    public.generate_room_code(),
    coalesce(nullif(trim(p_name), ''), 'Room'),
    uid,
    2,
    coalesce(p_is_private, false)
  )
  returning * into new_room;

  insert into public.room_players (room_id, user_id)
  values (new_room.id, uid)
  on conflict do nothing;

  return new_room;
end;
$$;

-- Internal: award the active lot to a winner at a price.
create or replace function public.auction_award(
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
  a public.room_auctions;
  v_member public.room_players;
  v_squad public.squad_players;
  v_positions text[];
  v_count integer;
begin
  select * into a from public.room_auctions where id = p_auction_id for update;
  if a.id is null then
    raise exception 'Auction not found';
  end if;
  if a.status <> 'active' then
    return jsonb_build_object('status', a.status, 'auction_id', a.id, 'already', true);
  end if;

  if p_winner is null then
    update public.room_auctions
    set status = 'unsold', ended_at = now(), turn_user_id = null
    where id = a.id
    returning * into a;
    return jsonb_build_object('status', 'unsold', 'auction_id', a.id);
  end if;

  select * into v_member from public.room_players
  where room_id = a.room_id and user_id = p_winner
  for update;

  if v_member.user_id is null or v_member.budget < p_price then
    update public.room_auctions
    set status = 'unsold', ended_at = now(), turn_user_id = null
    where id = a.id
    returning * into a;
    return jsonb_build_object('status', 'unsold', 'auction_id', a.id);
  end if;

  select count(*) into v_count from public.squad_players
  where room_id = a.room_id and user_id = p_winner;
  if v_count >= 11 then
    update public.room_auctions
    set status = 'unsold', ended_at = now(), turn_user_id = null
    where id = a.id
    returning * into a;
    return jsonb_build_object('status', 'unsold', 'auction_id', a.id);
  end if;

  update public.room_players
  set budget = budget - p_price
  where room_id = a.room_id and user_id = p_winner;

  insert into public.squad_players (room_id, player_id, user_id, price_paid)
  values (a.room_id, a.player_id, p_winner, p_price)
  returning * into v_squad;

  select positions into v_positions from public.players where id = a.player_id;

  -- Auto-assign to the first eligible empty slot.
  update public.squad_players sp
  set assigned_slot = pick.slot
  from (
    select u.slot
    from unnest(public.auction_slot_order()) with ordinality as u(slot, ord)
    where public.auction_slot_eligible(u.slot) && v_positions
      and not exists (
        select 1 from public.squad_players x
        where x.room_id = a.room_id
          and x.user_id = p_winner
          and x.assigned_slot = u.slot
      )
    order by u.ord
    limit 1
  ) pick
  where sp.id = v_squad.id;

  update public.room_auctions
  set status = 'sold',
      current_bid = p_price,
      current_bidder = p_winner,
      ended_at = now(),
      turn_user_id = null
  where id = a.id
  returning * into a;

  return jsonb_build_object(
    'status', 'sold',
    'auction_id', a.id,
    'player_id', a.player_id,
    'winner', p_winner,
    'price', p_price,
    'assigned_slot', (
      select sp.assigned_slot from public.squad_players sp where sp.id = v_squad.id
    )
  );
end;
$$;

-- ---------- RPC: full room state ----------
create or replace function public.get_room_state(p_code text)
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

  select * into v_member from public.room_players where room_id = r.id and user_id = uid;
  if v_member.user_id is null then
    raise exception 'You are not in this room';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'user_id', rp.user_id,
    'username', coalesce(pr.username, 'Player'),
    'budget', rp.budget,
    'squad_count', (
      select count(*) from public.squad_players sp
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
    'player', jsonb_build_object(
      'id', p.id,
      'display_name', p.display_name,
      'club', p.club,
      'positions', p.positions,
      'starting_price', p.starting_price
    ),
    'current_bid', a.current_bid,
    'current_bidder', a.current_bidder,
    'current_bidder_name', (select pr.username from public.profiles pr where pr.id = a.current_bidder),
    'turn_user_id', a.turn_user_id,
    'turn_user_name', (select pr.username from public.profiles pr where pr.id = a.turn_user_id),
    'started_at', a.started_at,
    'ends_at', a.ends_at
  )
  into v_active
  from public.room_auctions a
  join public.players p on p.id = a.player_id
  where a.room_id = r.id and a.status = 'active'
  limit 1;

  select jsonb_build_object(
    'id', a.id,
    'status', a.status,
    'player', jsonb_build_object(
      'id', p.id,
      'display_name', p.display_name,
      'club', p.club,
      'positions', p.positions,
      'starting_price', p.starting_price
    ),
    'current_bid', a.current_bid,
    'current_bidder', a.current_bidder,
    'current_bidder_name', (select pr.username from public.profiles pr where pr.id = a.current_bidder),
    'ended_at', a.ended_at
  )
  into v_last
  from public.room_auctions a
  join public.players p on p.id = a.player_id
  where a.room_id = r.id and a.status <> 'active'
  order by a.ended_at desc nulls last
  limit 1;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', sp.id,
    'player_id', sp.player_id,
    'display_name', p.display_name,
    'club', p.club,
    'positions', p.positions,
    'price_paid', sp.price_paid,
    'assigned_slot', sp.assigned_slot,
    'won_at', sp.won_at
  ) order by sp.won_at), '[]'::jsonb)
  into v_squad
  from public.squad_players sp
  join public.players p on p.id = sp.player_id
  where sp.room_id = r.id and sp.user_id = uid;

  select count(*) into v_total from public.players;
  select count(*) into v_auctioned from public.room_auctions where room_id = r.id;

  return jsonb_build_object(
    'server_now', now(),
    'room', jsonb_build_object(
      'id', r.id,
      'code', r.code,
      'name', r.name,
      'host_id', r.host_id,
      'status', r.status,
      'max_players', r.max_players
    ),
    'me', jsonb_build_object('user_id', uid, 'budget', v_member.budget),
    'members', v_members,
    'active_auction', v_active,
    'last_auction', v_last,
    'squad', v_squad,
    'auctioned_count', v_auctioned,
    'total_players', v_total
  );
end;
$$;

-- ---------- RPC: start / advance the auction ----------
create or replace function public.start_next_auction(p_room_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  r public.rooms;
  a public.room_auctions;
  v_member_count integer;
  v_full_count integer;
  v_next_player uuid;
  v_starter uuid;
  v_lot_index integer;
  v_new public.room_auctions;
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into r from public.rooms where id = p_room_id for update;
  if r.id is null then
    raise exception 'Room not found';
  end if;
  if not exists (
    select 1 from public.room_players where room_id = r.id and user_id = uid
  ) then
    raise exception 'You are not in this room';
  end if;
  if r.status = 'finished' then
    return jsonb_build_object('status', 'finished');
  end if;

  select * into a from public.room_auctions
  where room_id = r.id and status = 'active'
  limit 1;

  if a.id is not null then
    if now() < a.ends_at then
      return jsonb_build_object('status', 'active', 'auction_id', a.id);
    end if;
    perform public.finalize_auction(a.id);
    return jsonb_build_object('status', 'finalized', 'auction_id', a.id);
  end if;

  select count(*) into v_member_count from public.room_players where room_id = r.id;
  if v_member_count < 2 then
    raise exception 'Waiting for an opponent to join';
  end if;
  if v_member_count > 2 then
    raise exception 'This game is for 2 players';
  end if;

  select count(*) into v_full_count
  from public.room_players rp
  where rp.room_id = r.id
    and (
      select count(*) from public.squad_players sp
      where sp.room_id = r.id and sp.user_id = rp.user_id
    ) >= 11;

  if v_full_count >= 2 then
    update public.rooms set status = 'finished' where id = r.id;
    return jsonb_build_object('status', 'finished');
  end if;

  select p.id into v_next_player
  from public.players p
  where not exists (
    select 1 from public.room_auctions ra
    where ra.room_id = r.id and ra.player_id = p.id
  )
  order by random()
  limit 1;

  if v_next_player is null then
    update public.rooms set status = 'finished' where id = r.id;
    return jsonb_build_object('status', 'finished');
  end if;

  -- Alternate who bids first on each lot.
  select count(*) into v_lot_index from public.room_auctions where room_id = r.id;
  select rp.user_id into v_starter
  from public.room_players rp
  where rp.room_id = r.id
  order by rp.joined_at, rp.user_id
  offset (v_lot_index % v_member_count)
  limit 1;

  insert into public.room_auctions (
    room_id, player_id, status, current_bid, current_bidder, turn_user_id, started_at, ends_at
  )
  values (r.id, v_next_player, 'active', 0, null, v_starter, now(), now() + interval '15 seconds')
  returning * into v_new;

  if r.status = 'waiting' then
    update public.rooms set status = 'playing' where id = r.id;
  end if;

  return jsonb_build_object('status', 'active', 'auction_id', v_new.id, 'turn_user_id', v_starter);
end;
$$;

-- ---------- RPC: place a bid (alternating turns) ----------
create or replace function public.place_bid(p_auction_id uuid, p_amount integer)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  a public.room_auctions;
  v_member public.room_players;
  v_min integer;
  v_squad_count integer;
  v_nick text;
  v_next_turn uuid;
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'Invalid bid';
  end if;

  select * into a from public.room_auctions where id = p_auction_id for update;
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

  select count(*) into v_squad_count from public.squad_players
  where room_id = a.room_id and user_id = uid;
  if v_squad_count >= 11 then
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

  update public.room_auctions
  set current_bid = p_amount,
      current_bidder = uid,
      turn_user_id = v_next_turn,
      ends_at = now() + interval '15 seconds'
  where id = a.id
  returning * into a;

  insert into public.room_bids (auction_id, room_id, user_id, amount)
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
-- The player whose turn it is lets go; the opponent signs the player
-- at the current bid (or $1 if nobody has bid yet).
create or replace function public.pass_auction(p_auction_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  a public.room_auctions;
  v_winner uuid;
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into a from public.room_auctions where id = p_auction_id for update;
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

  return public.auction_award(a.id, v_winner, greatest(1, a.current_bid));
end;
$$;

-- ---------- RPC: finalize an expired turn (timeout = let go) ----------
create or replace function public.finalize_auction(p_auction_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  a public.room_auctions;
  v_winner uuid;
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into a from public.room_auctions where id = p_auction_id for update;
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

  return public.auction_award(a.id, v_winner, greatest(1, a.current_bid));
end;
$$;

-- ---------- Function grants ----------
revoke execute on function public.auction_award(uuid, uuid, integer) from public, anon, authenticated;
revoke execute on function public.pass_auction(uuid) from public, anon;
grant execute on function public.pass_auction(uuid) to authenticated;
grant execute on function public.get_room_state(text) to authenticated;
grant execute on function public.start_next_auction(uuid) to authenticated;
grant execute on function public.place_bid(uuid, integer) to authenticated;
grant execute on function public.finalize_auction(uuid) to authenticated;
grant execute on function public.create_room(text, integer, boolean) to authenticated;
