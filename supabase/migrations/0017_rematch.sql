-- ============================================================
-- TRUTE ONLINE - Rematch from the full-time score screen
-- Keeps old match results for stats and resets the room.
-- ============================================================

create table if not exists public.match_history (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null,
  home_user_id uuid not null,
  away_user_id uuid not null,
  home_score integer not null,
  away_score integer not null,
  home_scorers jsonb not null default '[]'::jsonb,
  away_scorers jsonb not null default '[]'::jsonb,
  commentary text not null default '',
  created_at timestamptz not null default now()
);

alter table public.match_history enable row level security;
revoke all on public.match_history from anon, authenticated;
grant all on public.match_history to service_role;

-- Reset a finished room so both managers can draft a new squad.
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
  update public.rooms set status = 'waiting', updated_at = now() where id = r.id;

  return jsonb_build_object('status', 'waiting');
end;
$$;

revoke execute on function public.reset_room(text) from public, anon;
grant execute on function public.reset_room(text) to authenticated;

-- Stats and leaderboard now include archived matches too.
create or replace function public.get_my_stats()
returns jsonb
language sql
security definer
set search_path = public
stable
as $$
  with me as (
    select auth.uid() as uid
  ),
  all_results as (
    select room_id, home_user_id, away_user_id, home_score, away_score from public.room_results
    union all
    select room_id, home_user_id, away_user_id, home_score, away_score from public.match_history
  ),
  mine as (
    select
      count(rr.room_id)::int as played,
      count(*) filter (
        where (rr.home_user_id = (select uid from me) and rr.home_score > rr.away_score)
           or (rr.away_user_id = (select uid from me) and rr.away_score > rr.home_score)
      )::int as wins
    from all_results rr
    where rr.home_user_id = (select uid from me)
       or rr.away_user_id = (select uid from me)
  ),
  board as (
    select
      p.id,
      p.username,
      count(rr.room_id) as played,
      count(*) filter (
        where (rr.home_user_id = p.id and rr.home_score > rr.away_score)
           or (rr.away_user_id = p.id and rr.away_score > rr.home_score)
      ) as wins
    from public.profiles p
    left join all_results rr
      on rr.home_user_id = p.id or rr.away_user_id = p.id
    group by p.id, p.username
  ),
  ranked as (
    select id, row_number() over (
      order by wins desc, played desc, username asc
    ) as rnk
    from board
    where played > 0
  )
  select jsonb_build_object(
    'played', (select played from mine),
    'wins', (select wins from mine),
    'rank', coalesce((select rnk from ranked where id = (select uid from me)), 0)
  );
$$;

revoke execute on function public.get_my_stats() from public, anon;
grant execute on function public.get_my_stats() to authenticated;

create or replace function public.get_leaderboard()
returns table (rank int, user_id uuid, username text, wins int, played int)
language sql
security definer
set search_path = public
stable
as $$
  with all_results as (
    select room_id, home_user_id, away_user_id, home_score, away_score from public.room_results
    union all
    select room_id, home_user_id, away_user_id, home_score, away_score from public.match_history
  ),
  board as (
    select
      p.id,
      p.username,
      count(rr.room_id)::int as played,
      count(*) filter (
        where (rr.home_user_id = p.id and rr.home_score > rr.away_score)
           or (rr.away_user_id = p.id and rr.away_score > rr.home_score)
      )::int as wins
    from public.profiles p
    left join all_results rr
      on rr.home_user_id = p.id or rr.away_user_id = p.id
    group by p.id, p.username
  ),
  ranked as (
    select
      row_number() over (
        order by wins desc, played desc, username asc
      )::int as rnk,
      id,
      username,
      wins,
      played
    from board
    where played > 0
  )
  select rnk as rank, id as user_id, username, wins, played
  from ranked
  order by rnk
  limit 16;
$$;

revoke execute on function public.get_leaderboard() from public, anon;
grant execute on function public.get_leaderboard() to authenticated;
