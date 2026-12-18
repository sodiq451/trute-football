-- ============================================================
-- TRUTE ONLINE - Player database, hidden ratings, starting prices
-- ============================================================

-- Starting auction price (in EUR millions) derived from the hidden rating.
create or replace function public.trute_starting_price(p_rating numeric)
returns integer
language sql
immutable
as $$
  select case
    when p_rating >= 9 then round(25 + (p_rating - 9) * 15)::int
    when p_rating >= 6 then round(8 + (p_rating - 6) * 6)::int
    when p_rating >= 3 then round(2 + (p_rating - 3) * 2.5)::int
    else 1
  end;
$$;

-- Public player data (NO rating column).
create table if not exists public.players (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  full_name text not null,
  display_name text not null,
  club text not null,
  positions text[] not null,
  starting_price integer not null check (starting_price > 0),
  created_at timestamptz not null default now()
);

create index if not exists players_positions_idx on public.players using gin (positions);

-- Hidden ratings. Never exposed to anon/authenticated; only server-side
-- security-definer functions (auction logic) may read this table.
create table if not exists public.player_ratings (
  player_id uuid primary key references public.players (id) on delete cascade,
  rating numeric(3,1) not null check (rating >= 0 and rating <= 10)
);

alter table public.players enable row level security;
alter table public.player_ratings enable row level security;

-- Public players list is read-only; ratings are not exposed at all.
grant usage on schema public to anon, authenticated;
revoke all on public.players from anon, authenticated;
grant select on public.players to anon, authenticated;
revoke all on public.player_ratings from anon, authenticated;
grant all on public.players, public.player_ratings to service_role;

-- Price helper is server-only (not callable through the API).
revoke execute on function public.trute_starting_price(numeric) from public;

drop policy if exists "Players are viewable" on public.players;
create policy "Players are viewable"
  on public.players for select
  using (true);

-- No policies on player_ratings => no API role can read it.

-- Seed unique players (deduplicated; multi-position players merged) and their
-- hidden ratings. Re-runnable: updates existing rows by slug.
with seed (slug, full_name, display_name, club, positions, rating) as (
  values
    -- GOALKEEPERS
    ('courtois', 'Thibaut Courtois', 'Courtois', 'Real Madrid', '{GK}'::text[], 9.8),
    ('donnarumma', 'Gianluigi Donnarumma', 'Donnarumma', 'Paris Saint-Germain', '{GK}', 9.6),
    ('alisson', 'Alisson Becker', 'Alisson', 'Liverpool', '{GK}', 9.4),
    ('raya', 'David Raya', 'Raya', 'Arsenal', '{GK}', 7.8),
    ('martinez', 'Emiliano Martínez', 'Martínez', 'Aston Villa', '{GK}', 7.2),
    ('pickford', 'Jordan Pickford', 'Pickford', 'Everton', '{GK}', 6.5),
    ('kepa', 'Kepa Arrizabalaga', 'Kepa', 'Chelsea', '{GK}', 4.8),
    ('onana', 'André Onana', 'Onana', 'Manchester United', '{GK}', 4.0),
    ('lunin', 'Andriy Lunin', 'Lunin', 'Real Madrid', '{GK}', 3.5),
    ('karius', 'Loris Karius', 'Karius', 'Free Agent', '{GK}', 2.0),

    -- LEFT BACKS
    ('nuno-mendes', 'Nuno Mendes', 'Nuno Mendes', 'Paris Saint-Germain', '{LB}', 9.8),
    ('theo-hernandez', 'Theo Hernández', 'Theo Hernández', 'AC Milan', '{LB}', 9.5),
    ('davies', 'Alphonso Davies', 'Davies', 'Bayern Munich', '{LB}', 9.3),
    ('robertson', 'Andrew Robertson', 'Robertson', 'Liverpool', '{LB}', 7.8),
    ('cucurella', 'Marc Cucurella', 'Cucurella', 'Chelsea', '{LB}', 7.2),
    ('udogie', 'Destiny Udogie', 'Udogie', 'Tottenham', '{LB}', 6.5),
    ('chilwell', 'Ben Chilwell', 'Chilwell', 'Chelsea', '{LB}', 4.8),
    ('reguilon', 'Sergio Reguilón', 'Reguilón', 'Tottenham', '{LB}', 4.0),
    ('tagliafico', 'Nicolás Tagliafico', 'Tagliafico', 'Lyon', '{LB}', 3.5),
    ('marcos-alonso', 'Marcos Alonso', 'Marcos Alonso', 'Celta Vigo', '{LB}', 2.0),

    -- CENTRE BACKS
    ('van-dijk', 'Virgil van Dijk', 'Van Dijk', 'Liverpool', '{CB}', 9.9),
    ('saliba', 'William Saliba', 'Saliba', 'Arsenal', '{CB}', 9.7),
    ('rudiger', 'Antonio Rüdiger', 'Rüdiger', 'Real Madrid', '{CB}', 9.4),
    ('gabriel', 'Gabriel Magalhães', 'Gabriel', 'Arsenal', '{CB}', 7.8),
    ('konate', 'Ibrahima Konaté', 'Konaté', 'Liverpool', '{CB}', 7.4),
    ('romero', 'Cristian Romero', 'Romero', 'Tottenham', '{CB}', 6.5),
    ('maguire', 'Harry Maguire', 'Maguire', 'Manchester United', '{CB}', 4.8),
    ('lindelof', 'Victor Lindelöf', 'Lindelöf', 'Manchester United', '{CB}', 4.0),
    ('eric-garcia', 'Eric García', 'Eric García', 'Barcelona', '{CB}', 3.5),
    ('harry-souttar', 'Harry Souttar', 'Harry Souttar', 'Sheffield United', '{CB}', 2.0),

    -- RIGHT BACKS
    ('hakimi', 'Achraf Hakimi', 'Hakimi', 'Paris Saint-Germain', '{RB}', 9.9),
    ('alexander-arnold', 'Trent Alexander-Arnold', 'Alexander-Arnold', 'Liverpool', '{RB}', 9.7),
    ('kounde', 'Jules Koundé', 'Koundé', 'Barcelona', '{RB}', 9.3),
    ('pedro-porro', 'Pedro Porro', 'Pedro Porro', 'Tottenham', '{RB}', 7.8),
    ('dalot', 'Diogo Dalot', 'Dalot', 'Manchester United', '{RB}', 7.2),
    ('walker', 'Kyle Walker', 'Walker', 'Manchester City', '{RB}', 6.5),
    ('wan-bissaka', 'Aaron Wan-Bissaka', 'Wan-Bissaka', 'West Ham', '{RB}', 4.8),
    ('trippier', 'Kieran Trippier', 'Trippier', 'Newcastle', '{RB}', 4.2),
    ('aurier', 'Serge Aurier', 'Aurier', 'Galatasaray', '{RB}', 3.5),
    ('cedric-soares', 'Cédric Soares', 'Cédric Soares', 'Arsenal', '{RB}', 2.0),

    -- DEFENSIVE MIDFIELDERS
    ('rodri', 'Rodri', 'Rodri', 'Manchester City', '{CDM}', 9.9),
    ('rice', 'Declan Rice', 'Rice', 'Arsenal', '{CDM}', 9.7),
    ('caicedo', 'Moisés Caicedo', 'Caicedo', 'Chelsea', '{CDM}', 9.4),
    ('tchouameni', 'Aurélien Tchouaméni', 'Tchouaméni', 'Real Madrid', '{CDM}', 7.8),
    ('palhinha', 'João Palhinha', 'Palhinha', 'Bayern Munich', '{CDM}', 7.2),
    ('ugarte', 'Manuel Ugarte', 'Ugarte', 'Manchester United', '{CDM}', 6.5),
    ('casemiro', 'Casemiro', 'Casemiro', 'Manchester United', '{CDM}', 4.8),
    ('amrabat', 'Sofyan Amrabat', 'Amrabat', 'Fenerbahçe', '{CDM}', 4.0),
    ('partey', 'Thomas Partey', 'Partey', 'Arsenal', '{CDM}', 3.5),
    ('nemanja-matic', 'Nemanja Matić', 'Nemanja Matić', 'Lyon', '{CDM}', 2.0),

    -- CENTRAL MIDFIELDERS
    ('bellingham', 'Jude Bellingham', 'Bellingham', 'Real Madrid', '{CM}', 9.9),
    ('valverde', 'Federico Valverde', 'Valverde', 'Real Madrid', '{CM}', 9.7),
    ('pedri', 'Pedri', 'Pedri', 'Barcelona', '{CM}', 9.5),
    ('barella', 'Nicolò Barella', 'Barella', 'Inter Milan', '{CM}', 7.8),
    ('gundogan', 'İlkay Gündoğan', 'Gündoğan', 'Barcelona', '{CM}', 7.2),
    ('kovacic', 'Mateo Kovačić', 'Kovačić', 'Manchester City', '{CM}', 6.5),
    ('fred', 'Fred', 'Fred', 'Fenerbahçe', '{CM}', 4.8),
    ('henderson', 'Jordan Henderson', 'Henderson', 'Ajax', '{CM}', 4.0),
    ('loftus-cheek', 'Ruben Loftus-Cheek', 'Loftus-Cheek', 'AC Milan', '{CM}', 3.5),
    ('jesse-lingard', 'Jesse Lingard', 'Jesse Lingard', 'FC Seoul', '{CM}', 2.0),

    -- ATTACKING MIDFIELDERS
    ('wirtz', 'Florian Wirtz', 'Wirtz', 'Bayer Leverkusen', '{CAM}', 9.9),
    ('musiala', 'Jamal Musiala', 'Musiala', 'Bayern Munich', '{CAM}', 9.7),
    ('odegaard', 'Martin Ødegaard', 'Ødegaard', 'Arsenal', '{CAM}', 9.5),
    ('bruno-fernandes', 'Bruno Fernandes', 'Bruno Fernandes', 'Manchester United', '{CAM}', 7.8),
    ('palmer', 'Cole Palmer', 'Palmer', 'Chelsea', '{CAM}', 7.5),
    ('maddison', 'James Maddison', 'Maddison', 'Tottenham', '{CAM}', 6.5),
    ('mount', 'Mason Mount', 'Mount', 'Manchester United', '{CAM}', 4.8),
    ('ziyech', 'Hakim Ziyech', 'Ziyech', 'Galatasaray', '{CAM}', 4.0),
    ('fekir', 'Nabil Fekir', 'Fekir', 'Real Betis', '{CAM}', 3.5),
    ('james-rodriguez', 'James Rodríguez', 'James Rodríguez', 'Rayo Vallecano', '{CAM}', 2.0),

    -- LEFT MIDFIELDERS / WINGERS (merged)
    ('vinicius', 'Vinícius Júnior', 'Vinícius', 'Real Madrid', '{LM,LW}', 9.9),
    ('luis-diaz', 'Luis Díaz', 'Luis Díaz', 'Liverpool', '{LM}', 9.5),
    ('leao', 'Rafael Leão', 'Leão', 'AC Milan', '{LM,LW}', 9.4),
    ('gakpo', 'Cody Gakpo', 'Gakpo', 'Liverpool', '{LM}', 7.8),
    ('mitoma', 'Kaoru Mitoma', 'Mitoma', 'Brighton', '{LM,LW}', 7.2),
    ('grealish', 'Jack Grealish', 'Grealish', 'Manchester City', '{LM,LW}', 6.5),
    ('rashford', 'Marcus Rashford', 'Rashford', 'Manchester United', '{LM}', 4.8),
    ('sterling', 'Raheem Sterling', 'Sterling', 'Chelsea', '{LM,LW}', 4.0),
    ('werner', 'Timo Werner', 'Werner', 'Tottenham', '{LM}', 3.5),
    ('martial', 'Anthony Martial', 'Martial', 'Free Agent', '{LM}', 2.0),
    ('kvaratskhelia', 'Khvicha Kvaratskhelia', 'Kvaratskhelia', 'Paris Saint-Germain', '{LW}', 9.7),
    ('martinelli', 'Gabriel Martinelli', 'Martinelli', 'Arsenal', '{LW}', 7.8),
    ('garnacho', 'Alejandro Garnacho', 'Garnacho', 'Manchester United', '{LW}', 6.5),
    ('ansu-fati', 'Ansu Fati', 'Ansu Fati', 'Barcelona', '{LW}', 3.5),
    ('memphis-depay', 'Memphis Depay', 'Memphis Depay', 'Corinthians', '{LW}', 2.0),

    -- RIGHT MIDFIELDERS / WINGERS (merged)
    ('salah', 'Mohamed Salah', 'Salah', 'Liverpool', '{RM}', 9.9),
    ('saka', 'Bukayo Saka', 'Saka', 'Arsenal', '{RM,RW}', 9.7),
    ('olise', 'Michael Olise', 'Olise', 'Bayern Munich', '{RM}', 9.5),
    ('raphinha', 'Raphinha', 'Raphinha', 'Barcelona', '{RM}', 7.8),
    ('bowen', 'Jarrod Bowen', 'Bowen', 'West Ham', '{RM}', 7.2),
    ('kulusevski', 'Dejan Kulusevski', 'Kulusevski', 'Tottenham', '{RM}', 6.5),
    ('antony', 'Antony', 'Antony', 'Manchester United', '{RM,RW}', 4.8),
    ('sancho', 'Jadon Sancho', 'Sancho', 'Chelsea', '{RM}', 4.0),
    ('ferran-torres', 'Ferran Torres', 'Ferran Torres', 'Barcelona', '{RM,RW}', 4.0),
    ('nicolas-pepe', 'Nicolas Pépé', 'Nicolas Pépé', 'Villarreal', '{RM}', 2.0),
    ('yamal', 'Lamine Yamal', 'Yamal', 'Barcelona', '{RW}', 9.9),
    ('dembele', 'Ousmane Dembélé', 'Dembélé', 'Paris Saint-Germain', '{RW}', 9.5),
    ('mbeumo', 'Bryan Mbeumo', 'Mbeumo', 'Brentford', '{RW}', 7.8),
    ('madueke', 'Noni Madueke', 'Madueke', 'Chelsea', '{RW}', 7.2),
    ('foden', 'Phil Foden', 'Foden', 'Manchester City', '{RW}', 6.5),
    ('adama-traore', 'Adama Traoré', 'Adama Traoré', 'Fulham', '{RW}', 3.5),
    ('lucas-moura', 'Lucas Moura', 'Lucas Moura', 'São Paulo', '{RW}', 2.0),

    -- CENTRE FORWARDS
    ('mbappe', 'Kylian Mbappé', 'Mbappé', 'Real Madrid', '{CF}', 9.9),
    ('haaland', 'Erling Haaland', 'Haaland', 'Manchester City', '{CF}', 9.9),
    ('kane', 'Harry Kane', 'Kane', 'Bayern Munich', '{CF}', 9.7),
    ('osimhen', 'Victor Osimhen', 'Osimhen', 'Napoli', '{CF}', 7.8),
    ('isak', 'Alexander Isak', 'Isak', 'Newcastle', '{CF}', 7.5),
    ('watkins', 'Ollie Watkins', 'Watkins', 'Aston Villa', '{CF}', 6.5),
    ('lukaku', 'Romelu Lukaku', 'Lukaku', 'Napoli', '{CF}', 4.8),
    ('vlahovic', 'Dušan Vlahović', 'Vlahović', 'Juventus', '{CF}', 4.0),
    ('morata', 'Álvaro Morata', 'Morata', 'AC Milan', '{CF}', 3.5),
    ('origi', 'Divock Origi', 'Origi', 'AC Milan', '{CF}', 2.0)
),
upserted as (
  insert into public.players (slug, full_name, display_name, club, positions, starting_price)
  select slug, full_name, display_name, club, positions, public.trute_starting_price(rating)
  from seed
  on conflict (slug) do update set
    full_name = excluded.full_name,
    display_name = excluded.display_name,
    club = excluded.club,
    positions = excluded.positions,
    starting_price = excluded.starting_price
  returning id, slug
)
insert into public.player_ratings (player_id, rating)
select upserted.id, seed.rating
from seed
join upserted on upserted.slug = seed.slug
on conflict (player_id) do update set rating = excluded.rating;
