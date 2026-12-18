import { useEffect, useState } from 'react';
import { read, write } from '../utils';

const SRC = '/music/home-loop.wav';
const VOLUME = 0.32;
const FADE_MS = 1200;
const FADE_STEP = 40;

let audio = null;
let muted = read('musicMuted', false);
let wantsPlay = false;
let gestureAttached = false;
let fadeTimer = null;
const listeners = new Set();

function notify() {
  for (const fn of listeners) fn(muted);
}

function ensureAudio() {
  if (audio || typeof Audio === 'undefined') return audio;
  audio = new Audio(SRC);
  audio.loop = true;
  audio.preload = 'auto';
  audio.volume = 0;
  audio.muted = muted;
  return audio;
}

function clearFade() {
  if (fadeTimer) {
    clearInterval(fadeTimer);
    fadeTimer = null;
  }
}

function fadeIn() {
  const el = audio;
  if (!el) return;
  clearFade();
  const startedAt = Date.now();
  const from = el.volume;
  fadeTimer = setInterval(() => {
    if (!wantsPlay || muted) {
      clearFade();
      return;
    }
    const p = Math.min(1, (Date.now() - startedAt) / FADE_MS);
    el.volume = Math.min(VOLUME, from + (VOLUME - from) * p);
    if (p >= 1) clearFade();
  }, FADE_STEP);
}

function detachGesture() {
  if (!gestureAttached) return;
  gestureAttached = false;
  document.removeEventListener('pointerdown', retryPlay);
  document.removeEventListener('keydown', retryPlay);
  document.removeEventListener('touchstart', retryPlay);
}

function retryPlay() {
  if (!wantsPlay || muted) {
    detachGesture();
    return;
  }
  const el = ensureAudio();
  if (!el) return;
  el.play()
    .then(() => {
      detachGesture();
      fadeIn();
    })
    .catch(() => {});
}

function attachGesture() {
  if (gestureAttached) return;
  gestureAttached = true;
  document.addEventListener('pointerdown', retryPlay, { passive: true });
  document.addEventListener('keydown', retryPlay);
  document.addEventListener('touchstart', retryPlay, { passive: true });
}

function play() {
  const el = ensureAudio();
  if (!el || muted) return;
  el.play()
    .then(() => {
      detachGesture();
      fadeIn();
    })
    .catch(() => {
      // Autoplay blocked: wait for the next tap or key press, then start.
      attachGesture();
    });
}

export function startMusic() {
  if (wantsPlay) return;
  wantsPlay = true;
  if (!muted) play();
}

export function stopMusic() {
  wantsPlay = false;
  detachGesture();
  clearFade();
  if (!audio) return;
  audio.pause();
  audio.currentTime = 0;
  audio.volume = 0;
}

export function setMusicMuted(next) {
  muted = Boolean(next);
  write('musicMuted', muted);
  if (audio) audio.muted = muted;
  notify();
  if (!wantsPlay) return;
  if (muted) {
    clearFade();
    if (audio) audio.pause();
  } else {
    play();
  }
}

export function useMusicMuted() {
  const [state, setState] = useState(muted);
  useEffect(() => {
    listeners.add(setState);
    setState(muted);
    return () => {
      listeners.delete(setState);
    };
  }, []);
  return [state, setMusicMuted];
}
