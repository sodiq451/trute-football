-- Rooms + membership for the multiplayer lobby.
create table if not exists public.rooms (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  host_id uuid not null references auth.users (id) on delete cascade,
  max_players integer not null default 6 check (max_players between 2 and 10),
  is_private boolean not null default false,
  status text not null default 'waiting' check (status in ('waiting', 'playing', 'finished')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.room_players (
  room_id uuid not null references public.rooms (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (room_id, user_id)
);

alter table public.rooms enable row level security;
alter table public.room_players enable row level security;

-- Grants (RLS still controls which rows are visible/editable).
grant usage on schema public to anon, authenticated;
grant select on public.rooms to anon, authenticated;
grant insert, update on public.rooms to authenticated;
grant select on public.room_players to anon, authenticated;
grant insert, delete on public.room_players to authenticated;
grant all on public.rooms, public.room_players to service_role;

-- RLS: rooms
drop policy if exists "Rooms are viewable" on public.rooms;
create policy "Rooms are viewable"
  on public.rooms for select
  using (true);

drop policy if exists "Hosts can create rooms" on public.rooms;
create policy "Hosts can create rooms"
  on public.rooms for insert to authenticated
  with check (auth.uid() = host_id);

drop policy if exists "Hosts can update rooms" on public.rooms;
create policy "Hosts can update rooms"
  on public.rooms for update to authenticated
  using (auth.uid() = host_id)
  with check (auth.uid() = host_id);

-- RLS: room_players
drop policy if exists "Room players are viewable" on public.room_players;
create policy "Room players are viewable"
  on public.room_players for select
  using (true);

drop policy if exists "Users can join a room" on public.room_players;
create policy "Users can join a room"
  on public.room_players for insert to authenticated
  with check (auth.uid() = user_id);

drop policy if exists "Users can leave a room" on public.room_players;
create policy "Users can leave a room"
  on public.room_players for delete to authenticated
  using (auth.uid() = user_id);

-- Keep rooms.updated_at fresh.
drop trigger if exists rooms_touch_updated_at on public.rooms;
create trigger rooms_touch_updated_at
  before update on public.rooms
  for each row execute function public.touch_updated_at();

-- Generate a unique 5-character room code.
create or replace function public.generate_room_code()
returns text
language plpgsql
set search_path = public
as $$
declare
  chars constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  candidate text;
  i integer;
begin
  loop
    candidate := '';
    for i in 1..5 loop
      candidate := candidate || substr(chars, (floor(random() * length(chars)) + 1)::int, 1);
    end loop;
    exit when not exists (select 1 from public.rooms where code = candidate);
  end loop;
  return candidate;
end;
$$;

-- Create a room and add the host as its first player (atomic).
create or replace function public.create_room(
  p_name text,
  p_max_players integer default 6,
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
    greatest(2, least(coalesce(p_max_players, 6), 10)),
    coalesce(p_is_private, false)
  )
  returning * into new_room;

  insert into public.room_players (room_id, user_id)
  values (new_room.id, uid)
  on conflict do nothing;

  return new_room;
end;
$$;

-- Join a room by its code, enforcing capacity and waiting status.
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

  insert into public.room_players (room_id, user_id)
  values (target.id, uid)
  on conflict do nothing;

  return target;
end;
$$;

grant execute on function public.generate_room_code() to authenticated;
grant execute on function public.create_room(text, integer, boolean) to authenticated;
grant execute on function public.join_room_by_code(text) to authenticated;

-- Enable Realtime so the lobby updates live.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'rooms'
  ) then
    execute 'alter publication supabase_realtime add table public.rooms';
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'room_players'
  ) then
    execute 'alter publication supabase_realtime add table public.room_players';
  end if;
end $$;
