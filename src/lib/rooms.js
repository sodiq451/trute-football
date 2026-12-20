import { useCallback, useEffect, useState } from 'react';
import { supabase } from './supabase';

const ROOM_COLUMNS =
  'id, code, name, host_id, max_players, is_private, status, game_type, anime_slots, anime_budget, anime_turn_seconds, created_at, room_players(count)';

const normalizeRoom = (row) => ({
  id: row.id,
  code: row.code,
  name: row.name,
  hostId: row.host_id,
  max: row.max_players,
  isPrivate: row.is_private,
  status: row.status,
  gameType: row.game_type || 'football',
  animeSlots: row.anime_slots ?? 5,
  animeBudget: row.anime_budget ?? 50,
  animeTurnSeconds: row.anime_turn_seconds ?? 15,
  players: row.room_players?.[0]?.count ?? 0,
});

// Public rooms waiting for players.
export async function listRooms() {
  if (!supabase) return [];
  const { data, error } = await supabase
    .from('rooms')
    .select(ROOM_COLUMNS)
    .eq('status', 'waiting')
    .eq('is_private', false)
    .order('created_at', { ascending: false })
    .limit(50);
  if (error) throw error;
  return (data || [])
    .map(normalizeRoom)
    .filter((r) => r.players < r.max);
}

export async function findRoomByCode(code) {
  if (!supabase) return null;
  const { data, error } = await supabase
    .from('rooms')
    .select(ROOM_COLUMNS)
    .eq('code', code.trim().toUpperCase())
    .maybeSingle();
  if (error) throw error;
  return data ? normalizeRoom(data) : null;
}

export async function createRoom({ name, maxPlayers, isPrivate }) {
  if (!supabase) throw new Error('Supabase is not configured');
  const { data, error } = await supabase.rpc('create_room', {
    p_name: name,
    p_max_players: maxPlayers,
    p_is_private: isPrivate,
  });
  if (error) throw error;
  return data;
}

export async function createAnimeRoom({ name, isPrivate, slots, budget, turnSeconds }) {
  if (!supabase) throw new Error('Supabase is not configured');
  const { data, error } = await supabase.rpc('create_anime_room', {
    p_name: name,
    p_is_private: isPrivate,
    p_slots: slots,
    p_budget: budget,
    p_turn_seconds: turnSeconds,
  });
  if (error) throw error;
  return data;
}

export async function joinRoomByCode(code) {
  if (!supabase) throw new Error('Supabase is not configured');
  const { data, error } = await supabase.rpc('join_room_by_code', {
    p_code: code,
  });
  if (error) throw error;
  return data;
}

export async function leaveRoom(roomId, userId) {
  if (!supabase) return;
  const { error } = await supabase
    .from('room_players')
    .delete()
    .eq('room_id', roomId)
    .eq('user_id', userId);
  if (error) throw error;
}

// Most recent rooms the user has hosted or joined.
export async function listRecentRooms(userId) {
  if (!supabase || !userId) return [];
  const { data, error } = await supabase
    .from('room_players')
    .select('joined_at, rooms(id, code, name, game_type)')
    .eq('user_id', userId)
    .order('joined_at', { ascending: false })
    .limit(5);
  if (error) throw error;
  return (data || [])
    .filter((row) => row.rooms)
    .map((row) => ({
      id: row.rooms.id,
      code: row.rooms.code,
      name: row.rooms.name,
      gameType: row.rooms.game_type || 'football',
    }));
}

// Calls `onChange` whenever a room or membership changes.
export function subscribeRooms(onChange) {
  if (!supabase) return () => {};
  const channel = supabase
    .channel('rooms-changes')
    .on('postgres_changes', { event: '*', schema: 'public', table: 'rooms' }, onChange)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'room_players' }, onChange)
    .subscribe();
  return () => {
    supabase.removeChannel(channel);
  };
}

// Loads the public lobby and keeps it updated in realtime.
export function useRooms() {
  const [rooms, setRooms] = useState([]);
  const [loading, setLoading] = useState(Boolean(supabase));
  const [error, setError] = useState('');

  const refresh = useCallback(async () => {
    if (!supabase) {
      setRooms([]);
      setLoading(false);
      return;
    }
    try {
      const next = await listRooms();
      setRooms(next);
      setError('');
    } catch (err) {
      setError(err.message || 'Could not load rooms');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    let cancelled = false;
    refresh();
    const unsubscribe = subscribeRooms(() => {
      if (!cancelled) refresh();
    });
    const id = setInterval(() => {
      if (!cancelled) refresh();
    }, 2000);
    return () => {
      cancelled = true;
      clearInterval(id);
      unsubscribe();
    };
  }, [refresh]);

  return { rooms, loading, error, refresh };
}
