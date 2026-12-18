-- ============================================================
-- TRUTE ONLINE - Let Go always signs the player
-- If the normal winner cannot sign (squad full / no budget),
-- award the player to the other manager instead of UNSOLD.
-- ============================================================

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

  -- Other manager in the room (fallback recipient).
  select * into v_other from public.room_players
  where room_id = a.room_id and user_id is distinct from v_winner
  order by joined_at, user_id
  limit 1
  for update;

  -- Check whether the intended winner can actually sign the player.
  if v_winner is not null then
    select * into v_member from public.room_players
    where room_id = a.room_id and user_id = v_winner
    for update;
    select count(*) into v_count from public.squad_players
    where room_id = a.room_id and user_id = v_winner;
    if v_member.user_id is null or v_member.budget < v_price or v_count >= 11 then
      v_winner := null;
    end if;
  end if;

  -- Fall back to the other manager so the lot is never left unsold
  -- while someone can still sign the player.
  if v_winner is null and v_other.user_id is not null then
    select * into v_member from public.room_players
    where room_id = a.room_id and user_id = v_other.user_id
    for update;
    select count(*) into v_count from public.squad_players
    where room_id = a.room_id and user_id = v_other.user_id;
    if v_member.budget >= 1 and v_count < 11 then
      v_winner := v_other.user_id;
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

  -- Prefer an eligible empty slot; otherwise take any empty slot so
  -- a signed player is never left unassigned.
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

-- ---------- RPC: let go (pass) ----------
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

revoke execute on function public.auction_award(uuid, uuid, integer) from public, anon, authenticated;
revoke execute on function public.pass_auction(uuid) from public, anon;
grant execute on function public.pass_auction(uuid) to authenticated;
grant execute on function public.finalize_auction(uuid) to authenticated;
