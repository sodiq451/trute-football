import { useEffect, useState } from 'react';
import { supabase, isSupabaseConfigured, requireSupabase } from './supabase';

// Public URL of the deployed frontend (e.g. https://your-app.vercel.app).
// Falls back to the current origin when the env var is not set.
function frontendUrl() {
  const raw = (import.meta.env.VITE_PUBLIC_FRONTEND_URL || '').trim().replace(/\/+$/, '');
  if (raw) {
    try {
      const url = new URL(raw);
      if (url.protocol === 'https:' || url.protocol === 'http:') return raw;
    } catch {
      /* invalid URL: use current origin */
    }
  }
  return window.location.origin;
}

const authRedirect = (path) => `${frontendUrl()}${path}`;

export async function signInWithEmail(email, password) {
  const client = requireSupabase();
  const { data, error } = await client.auth.signInWithPassword({ email, password });
  if (error) throw error;
  return data;
}

export async function signUpWithEmail(email, password, username) {
  const client = requireSupabase();
  const { data, error } = await client.auth.signUp({
    email,
    password,
    options: {
      data: { username },
      emailRedirectTo: authRedirect('/start'),
    },
  });
  if (error) throw error;
  return data;
}

export async function resendSignupEmail(email) {
  const client = requireSupabase();
  const { error } = await client.auth.resend({
    type: 'signup',
    email: email.trim(),
    options: { emailRedirectTo: authRedirect('/start') },
  });
  if (error) throw error;
}

export async function signInWithGoogle() {
  const client = requireSupabase();
  const { error } = await client.auth.signInWithOAuth({
    provider: 'google',
    options: { redirectTo: authRedirect('/start') },
  });
  if (error) throw error;
}

export async function signOut() {
  if (!supabase) return;
  const { error } = await supabase.auth.signOut();
  if (error) throw error;
}

// Tracks the current Supabase session (and keeps it in sync across tabs).
export function useSession() {
  const [session, setSession] = useState(null);
  const [loading, setLoading] = useState(isSupabaseConfigured);

  useEffect(() => {
    if (!supabase) return undefined;
    let active = true;

    supabase.auth.getSession().then(({ data }) => {
      if (!active) return;
      setSession(data.session);
      setLoading(false);
    });

    const { data } = supabase.auth.onAuthStateChange((_event, next) => {
      setSession(next);
    });

    return () => {
      active = false;
      data.subscription.unsubscribe();
    };
  }, []);

  return { session, loading };
}
