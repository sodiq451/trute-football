-- ============================================================
-- TRUTE ONLINE - Auto-place every signed player on the pitch
-- ============================================================

-- Prefer an eligible empty slot; if none is left, take any empty slot
-- so a signed player is never left unassigned.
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

  update public.squad_players sp
  set assigned_slot = pick.slot
  from (
    select u.slot
    from unnest(public.auction_slot_order()) with ordinality as u(slot, ord)
    where not exists (
      select 1 from public.squad_players x
      where x.room_id = a.room_id
        and x.user_id = p_winner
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

revoke execute on function public.auction_award(uuid, uuid, integer) from public, anon, authenticated;
