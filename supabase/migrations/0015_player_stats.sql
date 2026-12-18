-- ============================================================
-- TRUTE ONLINE - Played, wins and leaderboard rank
-- ============================================================

-- Stats are derived from finished matches (room_results), so they
-- always match what the full-time screens show.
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
  mine as (
    select
      count(rr.room_id)::int as played,
      count(*) filter (
        where (rr.home_user_id = (select uid from me) and rr.home_score > rr.away_score)
           or (rr.away_user_id = (select uid from me) and rr.away_score > rr.home_score)
      )::int as wins
    from public.room_results rr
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
    left join public.room_results rr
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
