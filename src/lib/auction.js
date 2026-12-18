import { supabase } from './supabase';

const requireClient = () => {
  if (!supabase) throw new Error('Supabase is not configured');
  return supabase;
};

export async function getRoomState(code) {
  const { data, error } = await requireClient().rpc('get_room_state', {
    p_code: code,
  });
  if (error) throw error;
  return data;
}

export async function startNextAuction(roomId) {
  const { data, error } = await requireClient().rpc('start_next_auction', {
    p_room_id: roomId,
  });
  if (error) throw error;
  return data;
}

export async function placeBid(auctionId, amount) {
  const { data, error } = await requireClient().rpc('place_bid', {
    p_auction_id: auctionId,
    p_amount: amount,
  });
  if (error) throw error;
  return data;
}

export async function passAuction(auctionId) {
  const { data, error } = await requireClient().rpc('pass_auction', {
    p_auction_id: auctionId,
  });
  if (error) throw error;
  return data;
}

export async function finalizeAuction(auctionId) {
  const { data, error } = await requireClient().rpc('finalize_auction', {
    p_auction_id: auctionId,
  });
  if (error) throw error;
  return data;
}

export async function getMatchResult(code) {
  const { data, error } = await requireClient().rpc('get_match_result', {
    p_code: code,
  });
  if (error) throw error;
  return data;
}

export async function resetRoom(code) {
  const { data, error } = await requireClient().rpc('reset_room', {
    p_code: code,
  });
  if (error) throw error;
  return data;
}

export async function assignSquadPlayer(squadId, slot) {  const { data, error } = await requireClient().rpc('assign_squad_player', {
    p_squad_id: squadId,
    p_slot: slot,
  });
  if (error) throw error;
  return data;
}

export async function getRoomSquad(roomId, userId) {
  const client = requireClient();
  const { data, error } = await client
    .from('squad_players')
    .select('id, player_id, assigned_slot, won_at')
    .eq('room_id', roomId)
    .eq('user_id', userId)
    .order('won_at', { ascending: true });
  if (error) throw error;
  const rows = data || [];
  if (rows.length === 0) return [];
  const ids = [...new Set(rows.map((row) => row.player_id))];
  const { data: players, error: playersError } = await client
    .from('players')
    .select('id, display_name')
    .in('id', ids);
  if (playersError) throw playersError;
  const nameById = new Map((players || []).map((p) => [p.id, p.display_name]));
  return rows.map((row) => ({
    id: row.id,
    player_id: row.player_id,
    display_name: nameById.get(row.player_id) || 'Player',
    assigned_slot: row.assigned_slot,
  }));
}

// Calls `onChange` whenever this room's auction, squads or membership change.
export function subscribeRoom(roomId, onChange) {
  if (!supabase || !roomId) return () => {};
  const channel = supabase
    .channel(`room-game-${roomId}`)
    .on(
      'postgres_changes',
      { event: '*', schema: 'public', table: 'room_auctions', filter: `room_id=eq.${roomId}` },
      onChange
    )
    .on(
      'postgres_changes',
      { event: '*', schema: 'public', table: 'squad_players', filter: `room_id=eq.${roomId}` },
      onChange
    )
    .on(
      'postgres_changes',
      { event: '*', schema: 'public', table: 'room_players', filter: `room_id=eq.${roomId}` },
      onChange
    )
    .on(
      'postgres_changes',
      { event: '*', schema: 'public', table: 'rooms', filter: `id=eq.${roomId}` },
      onChange
    )
    .subscribe();

  return () => {
    supabase.removeChannel(channel);
  };
}
