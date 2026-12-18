-- ============================================================
-- TRUTE ONLINE - Overall team rating on the scoreline
-- ============================================================

-- ============================================================
-- TRUTE ONLINE - Fix commentary separator (ASCII-safe SQL)
-- ============================================================

-- ============================================================
-- TRUTE ONLINE - Realistic scorers + varied match commentary
-- ============================================================

-- Overall team rating columns (numeric 0.0 - 10.0).
alter table public.room_results
  add column if not exists home_rating numeric(3,1),
  add column if not exists away_rating numeric(3,1);

-- Scorers now respect real football: forwards score most, midfielders
-- sometimes, defenders rarely, goalkeepers effectively never.
create or replace function public.trute_scorers(
  p_room_id uuid,
  p_user_id uuid,
  p_goals integer,
  p_seed text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_names text[];
  v_weights double precision[];
  v_total double precision;
  v_pick double precision;
  v_idx integer;
  v_minute integer;
  v_out jsonb := '[]'::jsonb;
  i integer;
  j integer;
begin
  if p_goals is null or p_goals <= 0 then
    return '[]'::jsonb;
  end if;

  select
    array_agg(p.display_name order by p.display_name),
    array_agg(w.att::double precision * pr.rating::double precision order by p.display_name)
  into v_names, v_weights
  from public.squad_players sp
  join public.players p on p.id = sp.player_id
  join public.player_ratings pr on pr.player_id = sp.player_id
  cross join lateral (
    select max(case pos
      when 'CF' then 1.35 when 'LW' then 1.20 when 'RW' then 1.20
      when 'CAM' then 1.10 when 'LM' then 0.95 when 'RM' then 0.95
      when 'CM' then 0.75 when 'CDM' then 0.35
      when 'LB' then 0.25 when 'RB' then 0.25
      when 'CB' then 0.12
      when 'GK' then 0.0
      else 0.05 end) as att
    from unnest(p.positions) as pos
  ) w
  where sp.room_id = p_room_id and sp.user_id = p_user_id;

  if v_names is null then
    return '[]'::jsonb;
  end if;
  select coalesce(sum(x), 0) into v_total from unnest(v_weights) x;
  if v_total <= 0 then
    return '[]'::jsonb;
  end if;

  for i in 1..p_goals loop
    v_pick := public.trute_rand01(p_seed || ':scorer:' || i::text) * v_total;
    v_idx := 1;
    for j in 1..array_length(v_weights, 1) loop
      v_idx := j;
      v_pick := v_pick - v_weights[j];
      exit when v_pick <= 0;
    end loop;
    v_minute := 1 + floor(public.trute_rand01(p_seed || ':minute:' || i::text) * 94)::int;
    v_out := v_out || jsonb_build_array(
      jsonb_build_object('name', v_names[v_idx], 'minute', v_minute)
    );
  end loop;

  select coalesce(jsonb_agg(e order by (e->>'minute')::int), '[]'::jsonb)
  into v_out
  from jsonb_array_elements(v_out) e;

  return v_out;
end;
$$;

-- Full-time score + scorers + commentary for a finished room.
create or replace function public.get_match_result(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  r public.rooms;
  v_res public.room_results;
  v_home uuid;
  v_away uuid;
  v_home_name text;
  v_away_name text;
  v_home_att double precision;
  v_home_def double precision;
  v_away_att double precision;
  v_away_def double precision;
  v_home_xg double precision;
  v_away_xg double precision;
  v_home_score integer;
  v_away_score integer;
  v_home_scorers jsonb;
  v_away_scorers jsonb;
  v_home_rating numeric(3,1);
  v_away_rating numeric(3,1);
  v_home_top text;
  v_away_top text;
  v_home_gk text;
  v_away_gk text;
  v_home_mid text;
  v_away_mid text;
  v_home_star text;
  v_away_star text;
  v_home_star_goals integer;
  v_away_star_goals integer;
  v_home_phrase text;
  v_away_phrase text;
  v_commentary text;
  v_win_name text;
  v_lose_name text;
  v_win_star text;
  v_lose_star text;
  v_win_phrase text;
  v_win_mid text;
  v_win_gk text;
  v_win_score integer;
  v_lose_score integer;
  v_tpl integer;
  v_l double precision;
  v_p double precision;
  v_k integer;
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into r from public.rooms where code = upper(trim(p_code));
  if r.id is null then
    raise exception 'Room not found';
  end if;
  if not exists (
    select 1 from public.room_players where room_id = r.id and user_id = uid
  ) then
    raise exception 'You are not in this room';
  end if;
  if r.status <> 'finished' then
    raise exception 'The match has not ended yet';
  end if;

  select * into v_res from public.room_results where room_id = r.id;
  if v_res.room_id is not null then
    return jsonb_build_object(
      'room_id', v_res.room_id,
      'home_user_id', v_res.home_user_id,
      'away_user_id', v_res.away_user_id,
      'home_name', coalesce((select pr.username from public.profiles pr where pr.id = v_res.home_user_id), 'Player 1'),
      'away_name', coalesce((select pr.username from public.profiles pr where pr.id = v_res.away_user_id), 'Player 2'),
      'home_score', v_res.home_score,
      'away_score', v_res.away_score,
      'home_scorers', v_res.home_scorers,
      'away_scorers', v_res.away_scorers,
      'home_rating', v_res.home_rating,
      'away_rating', v_res.away_rating,
      'commentary', v_res.commentary,
      'created_at', v_res.created_at
    );
  end if;

  select user_id into v_home from public.room_players
  where room_id = r.id order by joined_at, user_id limit 1;
  select user_id into v_away from public.room_players
  where room_id = r.id and user_id <> v_home order by joined_at, user_id limit 1;
  if v_away is null then
    raise exception 'Opponent not found';
  end if;

  select username into v_home_name from public.profiles where id = v_home;
  v_home_name := coalesce(v_home_name, 'Player 1');
  select username into v_away_name from public.profiles where id = v_away;
  v_away_name := coalesce(v_away_name, 'Player 2');

  -- Weighted attack / defence strength from the hidden ratings.
  select
    coalesce(sum(pr.rating * w.att) / nullif(sum(w.att), 0), 5.0)::double precision,
    coalesce(sum(pr.rating * w.def) / nullif(sum(w.def), 0), 5.0)::double precision
  into v_home_att, v_home_def
  from public.squad_players sp
  join public.players p on p.id = sp.player_id
  join public.player_ratings pr on pr.player_id = sp.player_id
  cross join lateral (
    select
      max(case pos
        when 'CF' then 1.35 when 'LW' then 1.20 when 'RW' then 1.20
        when 'CAM' then 1.10 when 'LM' then 0.95 when 'RM' then 0.95
        when 'CM' then 0.75 when 'CDM' then 0.45
        when 'LB' then 0.35 when 'RB' then 0.35
        when 'CB' then 0.10 else 0.30 end) as att,
      max(case pos
        when 'GK' then 1.60 when 'CB' then 1.30 when 'LB' then 1.05 when 'RB' then 1.05
        when 'CDM' then 1.05 when 'CM' then 0.65 when 'CAM' then 0.30
        when 'LM' then 0.45 when 'RM' then 0.45 when 'LW' then 0.25 when 'RW' then 0.25
        else 0.10 end) as def
    from unnest(p.positions) as pos
  ) w
  where sp.room_id = r.id and sp.user_id = v_home;

  select
    coalesce(sum(pr.rating * w.att) / nullif(sum(w.att), 0), 5.0)::double precision,
    coalesce(sum(pr.rating * w.def) / nullif(sum(w.def), 0), 5.0)::double precision
  into v_away_att, v_away_def
  from public.squad_players sp
  join public.players p on p.id = sp.player_id
  join public.player_ratings pr on pr.player_id = sp.player_id
  cross join lateral (
    select
      max(case pos
        when 'CF' then 1.35 when 'LW' then 1.20 when 'RW' then 1.20
        when 'CAM' then 1.10 when 'LM' then 0.95 when 'RM' then 0.95
        when 'CM' then 0.75 when 'CDM' then 0.45
        when 'LB' then 0.35 when 'RB' then 0.35
        when 'CB' then 0.10 else 0.30 end) as att,
      max(case pos
        when 'GK' then 1.60 when 'CB' then 1.30 when 'LB' then 1.05 when 'RB' then 1.05
        when 'CDM' then 1.05 when 'CM' then 0.65 when 'CAM' then 0.30
        when 'LM' then 0.45 when 'RM' then 0.45 when 'LW' then 0.25 when 'RW' then 0.25
        else 0.10 end) as def
    from unnest(p.positions) as pos
  ) w
  where sp.room_id = r.id and sp.user_id = v_away;

  -- Overall team rating: average of the signed players, one decimal.
  select coalesce(round(avg(pr.rating), 1), 0) into v_home_rating
  from public.squad_players sp
  join public.player_ratings pr on pr.player_id = sp.player_id
  where sp.room_id = r.id and sp.user_id = v_home;

  select coalesce(round(avg(pr.rating), 1), 0) into v_away_rating
  from public.squad_players sp
  join public.player_ratings pr on pr.player_id = sp.player_id
  where sp.room_id = r.id and sp.user_id = v_away;

  -- Expected goals: attack vs opponent defence, small home edge.
  v_home_xg := least(4.5, greatest(0.15,
    1.30 * power(v_home_att / greatest(v_away_def, 3.0), 2.0) * 1.06));
  v_away_xg := least(4.5, greatest(0.15,
    1.30 * power(v_away_att / greatest(v_home_def, 3.0), 2.0)));

  -- Poisson sample (deterministic per room).
  v_l := exp(-v_home_xg);
  v_p := 1.0;
  v_k := 0;
  loop
    v_k := v_k + 1;
    v_p := v_p * public.trute_rand01(r.id::text || ':hgoal:' || v_k::text);
    exit when v_p <= v_l or v_k > 7;
  end loop;
  v_home_score := greatest(0, v_k - 1);

  v_l := exp(-v_away_xg);
  v_p := 1.0;
  v_k := 0;
  loop
    v_k := v_k + 1;
    v_p := v_p * public.trute_rand01(r.id::text || ':agoal:' || v_k::text);
    exit when v_p <= v_l or v_k > 7;
  end loop;
  v_away_score := greatest(0, v_k - 1);

  v_home_scorers := public.trute_scorers(r.id, v_home, v_home_score, r.id::text || ':home');
  v_away_scorers := public.trute_scorers(r.id, v_away, v_away_score, r.id::text || ':away');

  -- Best outfield player (goalkeepers are not the story of the match).
  select p.display_name into v_home_top
  from public.squad_players sp
  join public.players p on p.id = sp.player_id
  join public.player_ratings pr on pr.player_id = sp.player_id
  where sp.room_id = r.id and sp.user_id = v_home
    and not (p.positions && array['GK']::text[])
  order by pr.rating desc, p.display_name limit 1;

  select p.display_name into v_away_top
  from public.squad_players sp
  join public.players p on p.id = sp.player_id
  join public.player_ratings pr on pr.player_id = sp.player_id
  where sp.room_id = r.id and sp.user_id = v_away
    and not (p.positions && array['GK']::text[])
  order by pr.rating desc, p.display_name limit 1;

  select p.display_name into v_home_gk
  from public.squad_players sp
  join public.players p on p.id = sp.player_id
  join public.player_ratings pr on pr.player_id = sp.player_id
  where sp.room_id = r.id and sp.user_id = v_home
    and p.positions && array['GK']::text[]
  order by pr.rating desc limit 1;

  select p.display_name into v_away_gk
  from public.squad_players sp
  join public.players p on p.id = sp.player_id
  join public.player_ratings pr on pr.player_id = sp.player_id
  where sp.room_id = r.id and sp.user_id = v_away
    and p.positions && array['GK']::text[]
  order by pr.rating desc limit 1;

  -- Midfield engine for each side.
  select p.display_name into v_home_mid
  from public.squad_players sp
  join public.players p on p.id = sp.player_id
  join public.player_ratings pr on pr.player_id = sp.player_id
  where sp.room_id = r.id and sp.user_id = v_home
    and p.positions && array['CAM','CM','LM','RM']::text[]
  order by pr.rating desc, p.display_name limit 1;

  select p.display_name into v_away_mid
  from public.squad_players sp
  join public.players p on p.id = sp.player_id
  join public.player_ratings pr on pr.player_id = sp.player_id
  where sp.room_id = r.id and sp.user_id = v_away
    and p.positions && array['CAM','CM','LM','RM']::text[]
  order by pr.rating desc, p.display_name limit 1;

  -- Main man: the scorer with the most goals, else the best outfielder.
  select e->>'name', count(*) into v_home_star, v_home_star_goals
  from jsonb_array_elements(v_home_scorers) e
  group by e->>'name'
  order by count(*) desc, min((e->>'minute')::int)
  limit 1;
  v_home_star := coalesce(v_home_star, v_home_top, 'the home attack');
  v_home_star_goals := coalesce(v_home_star_goals, 0);

  select e->>'name', count(*) into v_away_star, v_away_star_goals
  from jsonb_array_elements(v_away_scorers) e
  group by e->>'name'
  order by count(*) desc, min((e->>'minute')::int)
  limit 1;
  v_away_star := coalesce(v_away_star, v_away_top, 'the away attack');
  v_away_star_goals := coalesce(v_away_star_goals, 0);

  v_home_phrase := case
    when v_home_star_goals >= 3 then 'a hat-trick from ' || v_home_star
    when v_home_star_goals = 2 then 'a brace from ' || v_home_star
    else v_home_star
  end;
  v_away_phrase := case
    when v_away_star_goals >= 3 then 'a hat-trick from ' || v_away_star
    when v_away_star_goals = 2 then 'a brace from ' || v_away_star
    else v_away_star
  end;

  if v_home_score = v_away_score then
    if v_home_score = 0 then
      v_commentary :=
        'Goalless between ' || v_home_name || ' and ' || v_away_name || ' | ' ||
        coalesce(v_home_mid, 'the home midfield') || ' and ' ||
        coalesce(v_away_mid, 'the away midfield') ||
        ' cancelled each other out, with clear chances at a premium.';
    else
      v_tpl := least(2, floor(public.trute_rand01(r.id::text || ':drawcomment') * 3)::int);
      v_commentary := case v_tpl
        when 0 then
          v_home_star || ' and ' || v_away_star || ' cancelled each other out in a ' ||
          v_home_score || '-' || v_away_score || ' draw | ' ||
          coalesce(v_home_gk, 'the home keeper') || ' and ' ||
          coalesce(v_away_gk, 'the away keeper') || ' made the saves that mattered.'
        when 1 then
          'Honours even at ' || v_home_score || '-' || v_away_score || ' | ' ||
          coalesce(v_home_mid, v_home_name) || ' and ' || coalesce(v_away_mid, v_away_name) ||
          ' fought for control, with ' || v_home_star || ' and ' || v_away_star ||
          ' trading chances.'
        else
          v_home_score || '-' || v_away_score || '. ' || v_home_star ||
          ' impressed for ' || v_home_name || ', ' || v_away_star ||
          ' responded for ' || v_away_name || ', and both keepers held firm.'
      end;
    end if;
  else
    if v_home_score > v_away_score then
      v_win_name := v_home_name; v_lose_name := v_away_name;
      v_win_star := v_home_star; v_lose_star := v_away_star;
      v_win_phrase := v_home_phrase;
      v_win_mid := coalesce(v_home_mid, 'the midfield');
      v_win_gk := coalesce(v_home_gk, 'the defence');
      v_win_score := v_home_score; v_lose_score := v_away_score;
    else
      v_win_name := v_away_name; v_lose_name := v_home_name;
      v_win_star := v_away_star; v_lose_star := v_home_star;
      v_win_phrase := v_away_phrase;
      v_win_mid := coalesce(v_away_mid, 'the midfield');
      v_win_gk := coalesce(v_away_gk, 'the defence');
      v_win_score := v_away_score; v_lose_score := v_home_score;
    end if;

    v_tpl := least(4, floor(public.trute_rand01(r.id::text || ':wincomment') * 5)::int);
    v_commentary := case v_tpl
      when 0 then
        v_win_phrase || ' powered ' || v_win_name || ' to a ' ||
        v_win_score || '-' || v_lose_score || ' win over ' || v_lose_name || ' | ' ||
        v_win_mid || ' ran the midfield and ' || v_win_gk || ' kept the door shut.'
      when 1 then
        v_win_name || ' beat ' || v_lose_name || ' ' || v_win_score || '-' || v_lose_score ||
        ', with ' || v_win_star || ' the difference | ' || v_lose_star ||
        ' threatened for ' || v_lose_name || ', but ' || v_win_gk || ' stood firm.'
      when 2 then
        v_win_phrase || ' decided it as ' || v_win_name || ' edged ' || v_lose_name ||
        ' ' || v_win_score || '-' || v_lose_score || ' | ' || v_win_mid ||
        ' dictated the tempo from midfield.'
      when 3 then
        'A ' || v_win_score || '-' || v_lose_score || ' win for ' || v_win_name ||
        ', inspired by ' || v_win_star || ' | ' || v_win_gk ||
        ' made the crucial saves when ' || v_lose_name || ' pushed.'
      else
        v_win_name || ' took over after ' || v_win_phrase || ' broke the game open | ' ||
        v_lose_star || ' had chances for ' || v_lose_name || ', but ' || v_win_gk ||
        ' held on for the ' || v_win_score || '-' || v_lose_score || ' win.'
    end;
  end if;

  insert into public.room_results (
    room_id, home_user_id, away_user_id,
    home_score, away_score, home_scorers, away_scorers,
    home_rating, away_rating, commentary
  )
  values (
    r.id, v_home, v_away,
    v_home_score, v_away_score, v_home_scorers, v_away_scorers,
    v_home_rating, v_away_rating, v_commentary
  )
  on conflict (room_id) do update set room_id = excluded.room_id
  returning * into v_res;

  return jsonb_build_object(
    'room_id', v_res.room_id,
    'home_user_id', v_res.home_user_id,
    'away_user_id', v_res.away_user_id,
    'home_name', v_home_name,
    'away_name', v_away_name,
    'home_score', v_res.home_score,
    'away_score', v_res.away_score,
    'home_scorers', v_res.home_scorers,
    'away_scorers', v_res.away_scorers,
    'home_rating', v_res.home_rating,
    'away_rating', v_res.away_rating,
    'commentary', v_res.commentary,
    'created_at', v_res.created_at
  );
end;
$$;

-- Regenerate any stored results with the new scorer/commentary rules.
delete from public.room_results;

revoke execute on function public.trute_rand01(text) from public, anon, authenticated;
revoke execute on function public.trute_scorers(uuid, uuid, integer, text) from public, anon, authenticated;
revoke execute on function public.get_match_result(text) from public, anon;
grant execute on function public.get_match_result(text) to authenticated;
