import { useEffect, useState } from 'react';
import { supabase } from './supabase';

export const EMPTY_PROFILE = { username: '', games_played: 0, wins: 0, rank: 0 };

export async function fetchProfile(userId) {
  if (!supabase || !userId) return null;
  const { data, error } = await supabase
    .from('profiles')
    .select('*')
    .eq('id', userId)
    .maybeSingle();
  if (error) throw error;
  return data;
}

export async function updateProfile(userId, patch) {
  if (!supabase || !userId) return null;
  const { data, error } = await supabase
    .from('profiles')
    .update(patch)
    .eq('id', userId)
    .select()
    .maybeSingle();
  if (error) throw error;
  return data;
}

export async function fetchMyStats() {
  if (!supabase) return null;
  const { data, error } = await supabase.rpc('get_my_stats');
  if (error) throw error;
  return data;
}

export async function fetchLeaderboard() {
  if (!supabase) return [];
  const { data, error } = await supabase.rpc('get_leaderboard');
  if (error) throw error;
  return data || [];
}

// Loads the signed-in user's profile row (username + stats).
export function useProfile(session) {
  const [profile, setProfile] = useState(null);
  const [loading, setLoading] = useState(Boolean(session));

  useEffect(() => {
    const userId = session?.user?.id;
    if (!supabase || !userId) {
      setProfile(null);
      setLoading(false);
      return undefined;
    }

    let active = true;
    setLoading(true);
    fetchProfile(userId)
      .then((next) => {
        if (active) {
          setProfile(next);
          setLoading(false);
        }
      })
      .catch(() => {
        if (active) setLoading(false);
      });

    return () => {
      active = false;
    };
  }, [session?.user?.id]);

  return { profile, loading };
}
