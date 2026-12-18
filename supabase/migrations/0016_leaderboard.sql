-- ============================================================
-- TRUTE ONLINE - Leaderboard
-- ============================================================

create or replace function public.get_leaderboard()
returns table (rank int, user_id uuid, username text, wins int, played int)
language sql
security definer
set search_path = public
stable
as $$
  with board as (
    select
      p.id,
      p.username,
      count(rr.room_id)::int as played,
      count(*) filter (
        where (rr.home_user_id = p.id and rr.home_score > rr.away_score)
           or (rr.away_user_id = p.id and rr.away_score > rr.home_score)
      )::int as wins
    from public.profiles p
    left join public.room_results rr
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
