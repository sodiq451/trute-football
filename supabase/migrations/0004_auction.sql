-- ============================================================
-- TRUTE ONLINE - Live auction, wallets, squads, pitch
-- ============================================================

-- Wallet per manager per room (values in EUR millions).
alter table public.room_players
  add column if not exists budget integer not null default 200 check (budget >= 0);

-- One auction lot per player per room (a player can never be auctioned twice).
create table if not exists public.room_auctions (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms (id) on delete cascade,
  player_id uuid not null references public.players (id) on delete cascade,
  status text not null default 'active' check (status in ('active', 'sold', 'unsold')),
  current_bid integer not null default 0 check (current_bid >= 0),
  current_bidder uuid references auth.users (id) on delete set null,
  started_at timestamptz not null default now(),
  ends_at timestamptz not null,
  ended_at timestamptz,
  unique (room_id, player_id)
);

-- At most one active lot at a time per room.
create unique index if not exists room_auctions_one_active
  on public.room_auctions (room_id) where status = 'active';

create index if not exists room_auctions_room_idx
  on public.room_auctions (room_id, started_at desc);

-- Bid history (server-only audit trail).
create table if not exists public.room_bids (
  id uuid primary key default gen_random_uuid(),
  auction_id uuid not null references public.room_auctions (id) on delete cascade,
  room_id uuid not null references public.rooms (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  amount integer not null check (amount > 0),
  created_at timestamptz not null default now()
);

-- Players owned by a manager in a room.
create table if not exists public.squad_players (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms (id) on delete cascade,
  player_id uuid not null references public.players (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  price_paid integer not null check (price_paid > 0),
  assigned_slot text check (
    assigned_slot is null or assigned_slot in ('gk','lb','cb1','cb2','rb','cm1','cm2','cm3','lw','cf','rw')
  ),
  won_at timestamptz not null default now(),
  unique (room_id, player_id),
  unique (room_id, user_id, assigned_slot)
);

create index if not exists squad_players_room_user_idx
  on public.squad_players (room_id, user_id);

-- 4-3-3 slot definitions.
create or replace function public.auction_slot_order()
returns text[]
language sql
immutable
as $$
  select array['gk','lb','cb1','cb2','rb','cm1','cm2','cm3','lw','cf','rw'];
$$;

create or replace function public.auction_slot_eligible(p_slot text)
returns text[]
language sql
immutable
as $$
  select case p_slot
    when 'gk' then array['GK']
    when 'lb' then array['LB']
    when 'cb1' then array['CB']
    when 'cb2' then array['CB']
    when 'rb' then array['RB']
    when 'cm1' then array['CDM','CM']
    when 'cm2' then array['CM','CAM']
    when 'cm3' then array['CDM','CM','CAM']
    when 'lw' then array['LW','LM']
    when 'cf' then array['CF']
    when 'rw' then array['RW','RM']
    else array[]::text[]
  end;
$$;

-- ---------- RLS + grants ----------
alter table public.room_auctions enable row level security;
alter table public.squad_players enable row level security;
alter table public.room_bids enable row level security;

revoke all on public.room_auctions from anon, authenticated;
grant select on public.room_auctions to authenticated;
revoke all on public.squad_players from anon, authenticated;
grant select on public.squad_players to authenticated;
revoke all on public.room_bids from anon, authenticated;

grant all on public.room_auctions, public.squad_players, public.room_bids to service_role;

drop policy if exists "Room auctions viewable by members" on public.room_auctions;
create policy "Room auctions viewable by members"
  on public.room_auctions for select to authenticated
  using (
    exists (
      select 1 from public.room_players rp
      where rp.room_id = room_auctions.room_id and rp.user_id = auth.uid()
    )
  );

drop policy if exists "Squad players viewable by members" on public.squad_players;
create policy "Squad players viewable by members"
  on public.squad_players for select to authenticated
  using (
    exists (
      select 1 from public.room_players rp
      where rp.room_id = squad_players.room_id and rp.user_id = auth.uid()
    )
  );

-- Membership can only change while the room is still in the lobby.
drop policy if exists "Users can join a room" on public.room_players;
create policy "Users can join a room"
  on public.room_players for insert to authenticated
  with check (
    auth.uid() = user_id
    and exists (
      select 1 from public.rooms r
      where r.id = room_players.room_id and r.status = 'waiting'
    )
  );

drop policy if exists "Users can leave a room" on public.room_players;
create policy "Users can leave a room"
  on public.room_players for delete to authenticated
  using (
    auth.uid() = user_id
    and exists (
      select 1 from public.rooms r
      where r.id = room_players.room_id and r.status = 'waiting'
    )
  );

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
  select count(*) into v_full_count
  from public.room_players rp
  where rp.room_id = r.id
    and (
      select count(*) from public.squad_players sp
      where sp.room_id = r.id and sp.user_id = rp.user_id
    ) >= 11;

  if v_member_count > 0 and v_full_count = v_member_count then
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

  insert into public.room_auctions (room_id, player_id, status, current_bid, current_bidder, started_at, ends_at)
  values (r.id, v_next_player, 'active', 0, null, now(), now() + interval '15 seconds')
  returning * into v_new;

  if r.status = 'waiting' then
    update public.rooms set status = 'playing' where id = r.id;
  end if;

  return jsonb_build_object('status', 'active', 'auction_id', v_new.id);
end;
$$;

-- ---------- RPC: place a bid ----------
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
  v_player public.players;
  v_min integer;
  v_squad_count integer;
  v_nick text;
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
  if now() >= a.ends_at then
    raise exception 'Auction has ended';
  end if;

  select * into v_member from public.room_players
  where room_id = a.room_id and user_id = uid
  for update;
  if v_member.user_id is null then
    raise exception 'You are not in this room';
  end if;

  select * into v_player from public.players where id = a.player_id;

  v_min := greatest(v_player.starting_price, a.current_bid + 1);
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

  update public.room_auctions
  set current_bid = p_amount,
      current_bidder = uid,
      ends_at = greatest(a.ends_at, now() + interval '10 seconds')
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
    'ends_at', a.ends_at
  );
end;
$$;

-- ---------- RPC: finalize an expired auction ----------
create or replace function public.finalize_auction(p_auction_id uuid)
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
  if now() < a.ends_at then
    raise exception 'Auction has not ended yet';
  end if;

  if a.current_bidder is null then
    update public.room_auctions
    set status = 'unsold', ended_at = now()
    where id = a.id
    returning * into a;
    return jsonb_build_object('status', 'unsold', 'auction_id', a.id);
  end if;

  select * into v_member from public.room_players
  where room_id = a.room_id and user_id = a.current_bidder
  for update;

  if v_member.user_id is null or v_member.budget < a.current_bid then
    update public.room_auctions
    set status = 'unsold', ended_at = now()
    where id = a.id
    returning * into a;
    return jsonb_build_object('status', 'unsold', 'auction_id', a.id);
  end if;

  select count(*) into v_count from public.squad_players
  where room_id = a.room_id and user_id = a.current_bidder;
  if v_count >= 11 then
    update public.room_auctions
    set status = 'unsold', ended_at = now()
    where id = a.id
    returning * into a;
    return jsonb_build_object('status', 'unsold', 'auction_id', a.id);
  end if;

  update public.room_players
  set budget = budget - a.current_bid
  where room_id = a.room_id and user_id = a.current_bidder;

  insert into public.squad_players (room_id, player_id, user_id, price_paid)
  values (a.room_id, a.player_id, a.current_bidder, a.current_bid)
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
          and x.user_id = a.current_bidder
          and x.assigned_slot = u.slot
      )
    order by u.ord
    limit 1
  ) pick
  where sp.id = v_squad.id;

  update public.room_auctions
  set status = 'sold', ended_at = now()
  where id = a.id
  returning * into a;

  return jsonb_build_object(
    'status', 'sold',
    'auction_id', a.id,
    'player_id', a.player_id,
    'winner', a.current_bidder,
    'price', a.current_bid,
    'assigned_slot', (
      select sp.assigned_slot from public.squad_players sp where sp.id = v_squad.id
    )
  );
end;
$$;

-- ---------- RPC: assign a squad player to a pitch slot ----------
create or replace function public.assign_squad_player(p_squad_id uuid, p_slot text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  sp public.squad_players;
  v_positions text[];
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into sp from public.squad_players where id = p_squad_id for update;
  if sp.id is null then
    raise exception 'Squad player not found';
  end if;
  if sp.user_id <> uid then
    raise exception 'Not your player';
  end if;

  perform 1 from public.room_players
  where room_id = sp.room_id and user_id = uid
  for update;

  if p_slot is null then
    update public.squad_players set assigned_slot = null where id = sp.id;
    return jsonb_build_object('id', sp.id, 'assigned_slot', null);
  end if;

  if not (p_slot = any(public.auction_slot_order())) then
    raise exception 'Invalid slot';
  end if;

  select positions into v_positions from public.players where id = sp.player_id;
  if not (public.auction_slot_eligible(p_slot) && v_positions) then
    raise exception 'Player cannot play in that slot';
  end if;

  if exists (
    select 1 from public.squad_players x
    where x.room_id = sp.room_id
      and x.user_id = uid
      and x.assigned_slot = p_slot
      and x.id <> sp.id
  ) then
    raise exception 'Slot is occupied';
  end if;

  update public.squad_players set assigned_slot = p_slot where id = sp.id;
  return jsonb_build_object('id', sp.id, 'assigned_slot', p_slot);
end;
$$;

-- ---------- Function grants ----------
revoke execute on function public.get_room_state(text) from public;
grant execute on function public.get_room_state(text) to authenticated;
revoke execute on function public.start_next_auction(uuid) from public;
grant execute on function public.start_next_auction(uuid) to authenticated;
revoke execute on function public.place_bid(uuid, integer) from public;
grant execute on function public.place_bid(uuid, integer) to authenticated;
revoke execute on function public.finalize_auction(uuid) from public;
grant execute on function public.finalize_auction(uuid) to authenticated;
revoke execute on function public.assign_squad_player(uuid, text) from public;
grant execute on function public.assign_squad_player(uuid, text) to authenticated;

-- ---------- Realtime ----------
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'room_auctions'
  ) then
    execute 'alter publication supabase_realtime add table public.room_auctions';
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'squad_players'
  ) then
    execute 'alter publication supabase_realtime add table public.squad_players';
  end if;
end $$;
