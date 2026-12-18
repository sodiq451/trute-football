-- ============================================================
-- TRUTE ONLINE - Add team rating columns to room_results
-- ============================================================

alter table public.room_results
  add column if not exists home_rating numeric(3,1),
  add column if not exists away_rating numeric(3,1);

delete from public.room_results;
