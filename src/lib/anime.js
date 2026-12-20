import { supabase } from './supabase';

const requireClient = () => {
  if (!supabase) throw new Error('Supabase is not configured');
  return supabase;
};

export async function getAnimeRoomState(code) {
  const { data, error } = await requireClient().rpc('get_anime_room_state', {
    p_code: code,
  });
  if (error) throw error;
  return data;
}

export async function startNextAnimeAuction(roomId) {
  const { data, error } = await requireClient().rpc('start_next_anime_auction', {
    p_room_id: roomId,
  });
  if (error) throw error;
  return data;
}

export async function placeAnimeBid(auctionId, amount) {
  const { data, error } = await requireClient().rpc('place_anime_bid', {
    p_auction_id: auctionId,
    p_amount: amount,
  });
  if (error) throw error;
  return data;
}

export async function passAnimeAuction(auctionId) {
  const { data, error } = await requireClient().rpc('pass_anime_auction', {
    p_auction_id: auctionId,
  });
  if (error) throw error;
  return data;
}

export async function finalizeAnimeAuction(auctionId) {
  const { data, error } = await requireClient().rpc('finalize_anime_auction', {
    p_auction_id: auctionId,
  });
  if (error) throw error;
  return data;
}

export async function getAnimeMatchResult(code) {
  const { data, error } = await requireClient().rpc('get_anime_match_result', {
    p_code: code,
  });
  if (error) throw error;
  return data;
}

export async function resetAnimeRoom(code) {
  const { data, error } = await requireClient().rpc('reset_room', {
    p_code: code,
  });
  if (error) throw error;
  return data;
}

export function subscribeAnimeRoom(roomId, onChange) {
  if (!supabase || !roomId) return () => {};
  const channel = supabase
    .channel(`anime-game-${roomId}`)
    .on(
      'postgres_changes',
      { event: '*', schema: 'public', table: 'anime_room_auctions', filter: `room_id=eq.${roomId}` },
      onChange
    )
    .on(
      'postgres_changes',
      { event: '*', schema: 'public', table: 'anime_squad_players', filter: `room_id=eq.${roomId}` },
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
