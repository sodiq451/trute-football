-- ============================================================
-- TRUTE ONLINE - Anime Draft roster
-- Replaces the placeholder roster with the real character list.
-- Images live in public/anime/ and are served from /anime/.
-- ============================================================

delete from public.anime_players
where slug in (
  'kaito', 'yuki', 'ren', 'akira', 'sora', 'mika',
  'rin', 'haru', 'nova', 'zane', 'emi', 'kuro'
);

insert into public.anime_players (slug, name, series, role, rating, image_url)
values
  -- 10/10 - God-tier
  ('zeno', 'Zeno', 'Dragon Ball Super', 'God-tier', 10, '/anime/zeno.jpg'),
  ('saitama', 'Saitama', 'One Punch Man', 'God-tier', 10, '/anime/saitama.jpg'),
  ('anos-voldigoad', 'Anos Voldigoad', 'The Misfit of Demon King Academy', 'God-tier', 10, '/anime/anos-voldigoad.jpg'),
  ('simon', 'Simon', 'Gurren Lagann', 'God-tier', 10, '/anime/simon.jpg'),
  ('shinra', 'Shinra', 'Fire Force', 'God-tier', 10, '/anime/shinra.jpg'),

  -- 9/10 - Extremely powerful
  ('yhwach', 'Yhwach', 'Bleach', 'Extremely powerful', 9, null),
  ('kaguya', 'Kaguya', 'Naruto', 'Extremely powerful', 9, null),
  ('sailor-moon', 'Sailor Moon', 'Sailor Moon', 'Extremely powerful', 9, null),
  ('giorno-giovanna', 'Giorno Giovanna', 'JoJo''s Bizarre Adventure', 'Extremely powerful', 9, null),
  ('seiya', 'Seiya', 'Saint Seiya', 'Extremely powerful', 9, null),

  -- 8/10 - Very powerful
  ('goku', 'Goku', 'Dragon Ball Super', 'Very powerful', 8, null),
  ('meliodas', 'Meliodas', 'Seven Deadly Sins', 'Very powerful', 8, null),
  ('sinbad', 'Sinbad', 'Magi', 'Very powerful', 8, null),
  ('ainz-o-oal-gown', 'Ainz Ooal Gown', 'Overlord', 'Very powerful', 8, null),
  ('acnologia', 'Acnologia', 'Fairy Tail', 'Very powerful', 8, null),

  -- 7.5/10 - Powerful
  ('luffy', 'Luffy', 'One Piece', 'Powerful', 7.5, null),
  ('sukuna', 'Sukuna', 'Jujutsu Kaisen', 'Powerful', 7.5, null),
  ('asta', 'Asta', 'Black Clover', 'Powerful', 7.5, null),
  ('meruem', 'Meruem', 'Hunter x Hunter', 'Powerful', 7.5, null),
  ('alucard', 'Alucard', 'Hellsing Ultimate', 'Powerful', 7.5, null),

  -- 6.5/10 - Strong
  ('eren-yeager', 'Eren Yeager', 'Attack on Titan', 'Strong', 6.5, null),
  ('yoriichi', 'Yoriichi', 'Demon Slayer', 'Strong', 6.5, null),
  ('kaneki', 'Kaneki', 'Tokyo Ghoul', 'Strong', 6.5, null),
  ('mob', 'Mob', 'Mob Psycho 100', 'Strong', 6.5, null),
  ('kenshiro', 'Kenshiro', 'Fist of the North Star', 'Strong', 6.5, null),

  -- 5.5/10 - Above average
  ('shinichi-izumi', 'Shinichi Izumi', 'Parasyte', 'Above average', 5.5, null),
  ('baki-hanma', 'Baki Hanma', 'Baki', 'Above average', 5.5, null),
  ('edward-elric', 'Edward Elric', 'Fullmetal Alchemist', 'Above average', 5.5, null),
  ('yusuke-urameshi', 'Yusuke Urameshi', 'Yu Yu Hakusho', 'Above average', 5.5, null),
  ('denji', 'Denji', 'Chainsaw Man', 'Above average', 5.5, null)
on conflict (slug) do update set
  name = excluded.name,
  series = excluded.series,
  role = excluded.role,
  rating = excluded.rating,
  image_url = excluded.image_url;
