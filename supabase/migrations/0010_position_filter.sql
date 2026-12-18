-- ============================================================
-- TRUTE ONLINE - Only auction players someone can still field
-- ============================================================

-- True when the manager has an empty pitch slot this player can play in.
create or replace function public.trute_player_fits(
  p_room_id uuid,
  p_user_id uuid,
  p_player_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from unnest(public.auction_slot_order()) as s(slot)
    where public.auction_slot_eligible(s.slot) && (
        select positions from public.players where id = p_player_id
      )
      and not exists (
        select 1 from public.squad_players sp
        where sp.room_id = p_room_id
          and sp.user_id = p_user_id
          and sp.assigned_slot = s.slot
      )
  );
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

  -- Only pick a player at least one manager can still field in a free slot.
  select p.id into v_next_player
  from public.players p
  where not exists (
    select 1 from public.room_auctions ra
    where ra.room_id = r.id and ra.player_id = p.id
  )
  and exists (
    select 1 from public.room_players rp
    where rp.room_id = r.id
      and public.trute_player_fits(r.id, rp.user_id, p.id)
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
  if not public.trute_player_fits(a.room_id, uid, a.player_id) then
    raise exception 'You already have this position filled';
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

-- ---------- Internal: award the lot (prefer a manager who can field them) ----------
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
  v_price integer := greatest(1, coalesce(p_price, 0));
  v_winner uuid := p_winner;
  v_member public.room_players;
  v_other public.room_players;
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

  select * into v_other from public.room_players
  where room_id = a.room_id and user_id is distinct from v_winner
  order by joined_at, user_id
  limit 1
  for update;

  if v_winner is not null then
    select * into v_member from public.room_players
    where room_id = a.room_id and user_id = v_winner
    for update;
    select count(*) into v_count from public.squad_players
    where room_id = a.room_id and user_id = v_winner;
    if v_member.user_id is null
      or v_member.budget < v_price
      or v_count >= 11
      or not public.trute_player_fits(a.room_id, v_winner, a.player_id) then
      v_winner := null;
    end if;
  end if;

  -- Prefer the other manager when they can field the player.
  if v_winner is null and v_other.user_id is not null then
    select * into v_member from public.room_players
    where room_id = a.room_id and user_id = v_other.user_id
    for update;
    select count(*) into v_count from public.squad_players
    where room_id = a.room_id and user_id = v_other.user_id;
    if v_member.budget >= 1
      and v_count < 11
      and public.trute_player_fits(a.room_id, v_other.user_id, a.player_id) then
      v_winner := v_other.user_id;
      v_price := least(v_price, v_member.budget);
    end if;
  end if;

  -- Last resort: sign to the intended winner even out of position so the
  -- player is never left unassigned.
  if v_winner is null and p_winner is not null then
    select * into v_member from public.room_players
    where room_id = a.room_id and user_id = p_winner
    for update;
    select count(*) into v_count from public.squad_players
    where room_id = a.room_id and user_id = p_winner;
    if v_member.user_id is not null and v_member.budget >= 1 and v_count < 11 then
      v_winner := p_winner;
      v_price := least(v_price, v_member.budget);
    end if;
  end if;

  if v_winner is null then
    update public.room_auctions
    set status = 'unsold', ended_at = now(), turn_user_id = null
    where id = a.id
    returning * into a;
    return jsonb_build_object('status', 'unsold', 'auction_id', a.id);
  end if;

  update public.room_players
  set budget = budget - v_price
  where room_id = a.room_id and user_id = v_winner;

  insert into public.squad_players (room_id, player_id, user_id, price_paid)
  values (a.room_id, a.player_id, v_winner, v_price)
  returning * into v_squad;

  select positions into v_positions from public.players where id = a.player_id;

  update public.squad_players sp
  set assigned_slot = pick.slot
  from (
    select u.slot
    from unnest(public.auction_slot_order()) with ordinality as u(slot, ord)
    where not exists (
      select 1 from public.squad_players x
      where x.room_id = a.room_id
        and x.user_id = v_winner
        and x.assigned_slot = u.slot
    )
    order by
      case when public.auction_slot_eligible(u.slot) && v_positions then 0 else 1 end,
      u.ord
    limit 1
  ) pick
  where sp.id = v_squad.id;

  update public.room_auctions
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
    'player_id', a.player_id,
    'winner', v_winner,
    'price', v_price,
    'assigned_slot', (
      select sp.assigned_slot from public.squad_players sp where sp.id = v_squad.id
    )
  );
end;
$$;

revoke execute on function public.trute_player_fits(uuid, uuid, uuid) from public, anon, authenticated;
revoke execute on function public.auction_award(uuid, uuid, integer) from public, anon, authenticated;
grant execute on function public.start_next_auction(uuid) to authenticated;
grant execute on function public.place_bid(uuid, integer) to authenticated;
