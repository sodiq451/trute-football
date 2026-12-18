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

export async function assignSquadPlayer(squadId, slot) {  const { data, error } = await requireClient().rpc('assign_squad_player', {
    p_squad_id: squadId,
    p_slot: slot,
  });
  if (error) throw error;
  return data;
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
