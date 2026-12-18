import { useEffect } from 'react';
import grassImage from './assets/game-bg.jpg';

// ---- small localStorage helpers (safe if storage is blocked) ----
export const read = (key, fallback) => {
  try {
    return JSON.parse(localStorage.getItem(key)) ?? fallback;
  } catch {
    return fallback;
  }
};

export const write = (key, value) => {
  try {
    localStorage.setItem(key, JSON.stringify(value));
  } catch {
    /* storage unavailable, ignore */
  }
};

// The player's game name. Creates one like "Player239" the first time.
export const getUsername = () => {
  const saved = read('username', null);
  if (saved && String(saved).trim()) return String(saved);
  const generated = `Player${100 + Math.floor(Math.random() * 900)}`;
  write('username', generated);
  return generated;
};

// Puts your grass image behind the whole page while the component is shown.
export function useGrassBackground(tint = 0.55) {
  useEffect(() => {
    document.body.style.background =
      `linear-gradient(rgba(0,20,5,${tint}), rgba(0,20,5,${tint})), url(${grassImage}) center / cover no-repeat fixed #04210a`;
    return () => {
      document.body.style.background = '';
    };
  }, [tint]);
}