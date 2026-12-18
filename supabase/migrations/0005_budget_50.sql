-- ============================================================
-- TRUTE ONLINE - Starting wallet of $50M per manager
-- ============================================================

alter table public.room_players
  alter column budget set default 50;

-- Reset wallets for rooms that are still in the lobby (not started yet).
update public.room_players rp
set budget = 50
from public.rooms r
where r.id = rp.room_id
  and r.status = 'waiting'
  and rp.budget <> 50;
