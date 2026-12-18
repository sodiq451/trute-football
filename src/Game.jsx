import { useCallback, useEffect, useRef, useState } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { useSession } from './lib/auth';
import { isSupabaseConfigured } from './lib/supabase';
import { leaveRoom } from './lib/rooms';
import {
  assignSquadPlayer,
  finalizeAuction,
  getMatchResult,
  getRoomSquad,
  getRoomState,
  passAuction,
  placeBid,
  resetRoom,
  startNextAuction,
  subscribeRoom,
} from './lib/auction';

const GAME_BG = '/game-bg.jpg';
const LOT_MS = 15000;

const formatMinute = (minute) => (minute > 90 ? `90+${minute - 90}'` : `${minute}'`);

const AVATAR_SVG = (
  <svg viewBox="0 0 24 24" aria-hidden="true">
    <circle cx="12" cy="8" r="4" />
    <path d="M4 21c0-3.9 3.6-6 8-6s8 2.1 8 6v1H4z" />
  </svg>
);

// 4-3-3 slots in % of the pitch (x from left, y from top).
const SLOTS = [
  { id: 'cf', label: 'CF', x: 50, y: 20 },
  { id: 'lw', label: 'LW', x: 18, y: 30 },
  { id: 'rw', label: 'RW', x: 82, y: 30 },
  { id: 'cm1', label: 'CM', x: 30, y: 50 },
  { id: 'cm2', label: 'CM', x: 50, y: 56 },
  { id: 'cm3', label: 'CM', x: 70, y: 50 },
  { id: 'lb', label: 'LB', x: 16, y: 72 },
  { id: 'cb1', label: 'CB', x: 38, y: 78 },
  { id: 'cb2', label: 'CB', x: 62, y: 78 },
  { id: 'rb', label: 'RB', x: 84, y: 72 },
  { id: 'gk', label: 'GK', x: 50, y: 90 },
];

const SLOT_ELIGIBLE = {
  gk: ['GK'],
  lb: ['LB'],
  cb1: ['CB'],
  cb2: ['CB'],
  rb: ['RB'],
  cm1: ['CDM', 'CM'],
  cm2: ['CM', 'CAM'],
  cm3: ['CDM', 'CM', 'CAM'],
  lw: ['LW', 'LM'],
  cf: ['CF'],
  rw: ['RW', 'RM'],
};

const LIVE_STYLES = `
.live-slot { border: none; cursor: pointer; font-family: inherit; }
.slot.live-empty { border: 1px dashed rgba(17,17,17,.6); }
.slot.filled.live-slot { width: auto; min-width: 36px; max-width: 82px; padding: 5px 5px; }
.slot.filled.live-slot small { max-width: 74px; font-size: 8.5px; }
.slot.filled.live-slot.selected { outline: 2px solid #ffd400; }
.live-pos { text-align: center; font-size: 11px; font-weight: 600; color: rgba(255,255,255,.85); margin-bottom: 2px; }
.live-lead { text-align: center; font-size: 12px; font-weight: 600; margin-top: 3px; min-height: 17px; animation: bidFlash .35s ease; }
.live-lead b { color: #33c95b; }
.live-lead.opponent { color: #ffd400; }
.live-lead.opponent b { color: #ffd400; }
@keyframes bidFlash { from { transform: scale(1.12); opacity: .55; } to { transform: scale(1); opacity: 1; } }
.live-clock { text-align: center; font-size: 11px; font-weight: 700; margin-top: 2px; }
.live-center { flex: 1; min-height: 60vh; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 14px; padding: 24px; text-align: center; font-weight: 600; }
.ft-top { display: flex; padding: 12px 0 0; flex-shrink: 0; }
.ft-back { width: 40px; height: 40px; border-radius: 50%; border: 2.5px solid rgba(255,255,255,.9); background: transparent; color: #fff; display: flex; align-items: center; justify-content: center; cursor: pointer; }
.ft-back:disabled { opacity: .55; cursor: default; }
.ft-error { margin: 0; text-align: center; color: #ffb3b3; font-size: 13px; font-weight: 600; }
.ft-back svg { width: 20px; height: 20px; stroke: #fff; stroke-width: 2.5; fill: none; stroke-linecap: round; stroke-linejoin: round; }
.ft-wrap { flex: 1; min-height: 0; display: flex; flex-direction: column; justify-content: center; gap: 26px; padding: 8px 18px 48px; }
.ft-card { background: #118a3a; border-radius: 14px; padding: 20px 12px; display: grid; grid-template-columns: 1fr auto 1fr; align-items: start; gap: 4px; box-shadow: 0 10px 24px rgba(0,0,0,.35); }
.ft-side { display: flex; flex-direction: column; align-items: center; min-width: 0; }
.ft-avatar { width: 56px; height: 56px; border-radius: 8px; background: #fff; display: flex; align-items: center; justify-content: center; }
.ft-avatar svg { width: 30px; height: 30px; fill: #111; }
.ft-side h3 { margin-top: 8px; font-size: 12.5px; font-weight: 800; letter-spacing: .4px; text-transform: uppercase; text-align: center; max-width: 100%; overflow-wrap: anywhere; }
.ft-rating { margin-top: 2px; font-size: 10.5px; font-weight: 700; letter-spacing: .5px; text-transform: uppercase; color: rgba(255,255,255,.92); }
.ft-scorers { list-style: none; margin: 8px 0 0; padding: 0; font-size: 10.5px; font-weight: 700; line-height: 1.6; text-transform: uppercase; text-align: left; align-self: stretch; }
.ft-scorers li { overflow-wrap: anywhere; }
.ft-score { align-self: center; font-family: 'Jua', sans-serif; font-size: 30px; font-weight: 800; white-space: nowrap; padding: 0 4px; }
.ft-score span { margin: 0 4px; }
.ft-commentary { background: rgba(20,28,22,.62); border-left: 4px solid var(--green); padding: 12px 14px; font-size: 12px; line-height: 1.55; font-weight: 600; color: rgba(255,255,255,.92); border-radius: 4px; }
.live-empty { font-size: 12px; color: rgba(255,255,255,.8); text-align: center; }
.live-wait { justify-content: center; }
.live-wait-title { font-size: 18px; font-weight: 700; text-transform: uppercase; letter-spacing: .5px; margin-bottom: 8px; text-align: center; }
.live-members { text-align: center; font-size: 12px; font-weight: 600; color: rgba(255,255,255,.85); margin-top: 2px; }
.live-share { text-align: center; font-size: 11.5px; font-weight: 600; color: rgba(255,255,255,.75); margin-top: 2px; }

@media (min-width: 960px) {
  .game-live {
    display: grid; grid-template-columns: minmax(0, 1fr) clamp(320px, 27vw, 410px);
    grid-template-rows: auto auto auto minmax(0, 1fr);
    grid-template-areas: "top top" "line line" "info info" "pitch panel";
    column-gap: 32px; width: 100%; max-width: none; height: 100vh; padding: 20px 40px 28px; overflow: hidden;
  }
  .game-live .game-top { grid-area: top; padding: 0; justify-content: center; }
  .game-live .bank svg { width: 48px; height: 48px; }
  .game-live .bank span { font-size: 46px; }
  .game-live .burger { right: 0; top: 6px; width: 42px; }
  .game-live .game-menu { right: 0; top: 58px; }
  .game-live .game-line { grid-area: line; margin: 12px 0 0; height: 3px; }
  .game-live .game-info { grid-area: info; padding: 12px 2px 0; font-size: 15px; }
  .game-live .pitch-wrap { grid-area: pitch; padding: 14px 0 0; min-height: 0; min-width: 0; }
  .game-live .pitch { width: auto; height: 100%; max-width: 100%; max-height: 100%; }
  .game-live .pitch-label { top: 12px; font-size: 13px; padding: 4px 14px; }
  .game-live .slot { min-width: 46px; height: 32px; padding: 0 9px; font-size: 11px; border-radius: 5px; }
  .game-live .slot.filled.live-slot { min-width: 54px; max-width: 112px; padding: 6px 7px; border-radius: 11px; }
  .game-live .slot.filled.live-slot b { font-size: 15px; }
  .game-live .slot.filled.live-slot small { font-size: 10px; max-width: 98px; }
  .game-live .bid-panel {
    grid-area: panel; margin: 0; align-self: center; width: 100%; max-height: calc(100vh - 48px);
    overflow-y: auto; padding: 26px 26px 22px; gap: 10px; border-radius: 16px;
    border: 1px solid rgba(255,255,255,.35); background: rgba(0,20,5,.72);
  }
  .game-live .bid-name { font-size: 28px; }
  .game-live .live-pos { font-size: 13px; }
  .game-live .price-row strong { font-size: 58px; }
  .game-live .price-row button svg { width: 20px; height: 28px; }
  .game-live .live-lead { font-size: 14px; }
  .game-live .bid-buttons { gap: 14px; margin-top: 14px; }
  .game-live .bid-btn { height: 46px; min-width: 96px; font-size: 17px; padding: 0 20px; border-radius: 12px; }
  .game-live .bid-status { font-size: 14px; min-height: 40px; }
  .game-live .timer { height: 8px; margin-top: 12px; }
  .game-live .live-clock { font-size: 12px; }
  .game-live .live-wait-title { font-size: 24px; }
  .game-live .live-members, .game-live .live-share { font-size: 13px; }

  .game-ft { display: flex; flex-direction: column; max-width: none; width: 100%; height: 100vh; overflow-y: auto; }
  .game-ft .ft-top { padding: 24px 44px 0; }
  .game-ft .ft-back { width: 48px; height: 48px; }
  .game-ft .ft-back svg { width: 24px; height: 24px; }
  .game-ft .ft-error { font-size: 15px; }
  .game-ft .ft-wrap { flex: 1; width: 100%; max-width: 920px; margin: 0 auto; padding: 4px 24px 44px; gap: 28px; justify-content: center; }
  .game-ft .ft-card { padding: 30px 26px; border-radius: 18px; gap: 12px; }
  .game-ft .ft-avatar { width: 76px; height: 76px; border-radius: 12px; }
  .game-ft .ft-avatar svg { width: 40px; height: 40px; }
  .game-ft .ft-side h3 { font-size: 17px; margin-top: 12px; }
  .game-ft .ft-rating { font-size: 13px; margin-top: 4px; }
  .game-ft .ft-scorers { font-size: 13px; margin-top: 12px; line-height: 1.8; }
  .game-ft .ft-score { font-size: 58px; }
  .game-ft .ft-commentary { font-size: 15px; padding: 16px 20px; line-height: 1.6; }
}
`;

export default function Game() {
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const code = (params.get('code') || '').trim().toUpperCase();
  const { session, loading: sessionLoading } = useSession();

  // let the grass image fill the whole browser window on this page
  useEffect(() => {
    document.body.classList.add('game-bg');
    document.body.style.background =
      `linear-gradient(rgba(0,20,5,0.45), rgba(0,20,5,0.45)), url(${GAME_BG}) center / cover no-repeat fixed #04210a`;
    return () => {
      document.body.classList.remove('game-bg');
      document.body.style.background = '';
    };
  }, []);

  const [state, setState] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [message, setMessage] = useState('');
  const [menuOpen, setMenuOpen] = useState(false);
  const [bidAmount, setBidAmount] = useState(1);
  const [bidding, setBidding] = useState(false);
  const [selectedSquadId, setSelectedSquadId] = useState(null);
  const [showOpponent, setShowOpponent] = useState(false);
  const [opponentPlayers, setOpponentPlayers] = useState([]);
  const [opponentLoaded, setOpponentLoaded] = useState(false);
  const [opponentError, setOpponentError] = useState('');
  const [nowMs, setNowMs] = useState(0);
  const [offsetMs, setOffsetMs] = useState(0);
  const [retryTick, setRetryTick] = useState(0);
  const [matchResult, setMatchResult] = useState(null);
  const [resultError, setResultError] = useState('');
  const [resetting, setResetting] = useState(false);
  const [resetError, setResetError] = useState('');
  const finalizingRef = useRef(null);

  const userId = session?.user?.id || null;

  const loadState = useCallback(async () => {
    if (!isSupabaseConfigured || !code || !userId) return;
    try {
      const next = await getRoomState(code);
      setOffsetMs(new Date(next.server_now).getTime() - Date.now());
      setState(next);
      setNowMs(Date.now());
      setError('');
    } catch (err) {
      setError(err.message || 'Could not load room');
    }
  }, [code, userId]);

  const active = state?.active_auction || null;
  const serverNow = nowMs + offsetMs;
  const remainingMs = active ? Math.max(0, new Date(active.ends_at).getTime() - serverNow) : 0;
  const expired = Boolean(active) && remainingMs <= 0;
  const myBudget = state?.me?.budget ?? 0;
  const mySquad = state?.squad || [];
  const members = state?.members || [];
  const myId = state?.me?.user_id || userId;
  const isHost = Boolean(state?.room?.host_id) && state.room.host_id === myId;
  const opponent = members.find((m) => m.user_id !== myId);
  const opponentSquad = opponent?.squad_count ?? 0;
  const roomStatus = state?.room?.status || '';
  const minBid = active ? Math.max(1, active.player.starting_price, active.current_bid + 1) : 1;
  const leadingMe = Boolean(active) && active.current_bidder === myId;
  const myTurn = Boolean(active) && active.turn_user_id === myId;
  const turnName =
    members.find((m) => m.user_id === active?.turn_user_id)?.username || 'Opponent';
  const squadFull = mySquad.length >= 11;
  const filledSlots = new Set(mySquad.map((p) => p.assigned_slot).filter(Boolean));
  const activeFitsMe =
    Boolean(active) &&
    SLOTS.some((s) => {
      if (filledSlots.has(s.id)) return false;
      const eligible = SLOT_ELIGIBLE[s.id] || [];
      return (active.player.positions || []).some((pos) => eligible.includes(pos));
    });
  const canBid =
    Boolean(active) &&
    !expired &&
    myTurn &&
    !leadingMe &&
    !squadFull &&
    activeFitsMe &&
    bidAmount >= minBid &&
    bidAmount <= myBudget &&
    !bidding;
  const canPass = Boolean(active) && !expired && myTurn && !bidding;

  // Initial load (and whenever the signed-in user changes).
  useEffect(() => {
    if (sessionLoading) return undefined;
    if (!isSupabaseConfigured) {
      setLoading(false);
      setError('Multiplayer is not configured.');
      return undefined;
    }
    if (!code) {
      setLoading(false);
      setError('No room code provided.');
      return undefined;
    }
    if (!userId) {
      setLoading(false);
      setError('Please log in to play.');
      return undefined;
    }

    let alive = true;
    setLoading(true);
    getRoomState(code)
      .then((next) => {
        if (!alive) return;
        setOffsetMs(new Date(next.server_now).getTime() - Date.now());
        setState(next);
        setNowMs(Date.now());
        setError('');
      })
      .catch((err) => {
        if (alive) setError(err.message || 'Could not load room');
      })
      .finally(() => {
        if (alive) setLoading(false);
      });

    return () => {
      alive = false;
    };
  }, [code, userId, sessionLoading]);

  // Live updates: refetch the full state whenever the room changes.
  useEffect(() => {
    const roomId = state?.room?.id;
    if (!roomId) return undefined;
    const unsubscribe = subscribeRoom(roomId, () => {
      loadState();
    });
    return unsubscribe;
  }, [state?.room?.id, loadState]);

  // Fallback poll so joins, room status, opponent bids and rematches always show up live.
  useEffect(() => {
    if (!state?.room?.id) return undefined;
    const id = setInterval(() => {
      loadState();
    }, 1000);
    return () => clearInterval(id);
  }, [state?.room?.id, loadState]);

  // Ticking clock for the countdown.
  useEffect(() => {
    const id = setInterval(() => setNowMs(Date.now()), 100);
    return () => clearInterval(id);
  }, []);

  // Full-time result (score, scorers, commentary) once the draft is done.
  useEffect(() => {
    if (roomStatus !== 'finished' || !code || !userId) return undefined;
    let alive = true;
    setResultError('');
    getMatchResult(code)
      .then((res) => {
        if (alive) setMatchResult(res);
      })
      .catch((err) => {
        if (alive) setResultError(err.message || 'Could not generate the full-time score');
      });
    return () => {
      alive = false;
    };
  }, [roomStatus, code, userId]);

  // Clear the previous match result when a rematch starts.
  useEffect(() => {
    if (!roomStatus || roomStatus === 'finished') return;
    setMatchResult(null);
    setResultError('');
    setShowOpponent(false);
    setResetError('');
  }, [roomStatus]);

  // Reset the suggested bid whenever a new player is auctioned.
  useEffect(() => {
    if (!active) return;
    setBidAmount(Math.max(1, active.player.starting_price, active.current_bid + 1));
    setMessage('');
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [active?.id]);

  // Keep the suggested bid at or above the current minimum.
  useEffect(() => {
    if (!active) return;
    const min = Math.max(1, active.player.starting_price, active.current_bid + 1);
    setBidAmount((amount) => Math.max(amount, min));
  }, [active?.current_bid, active?.player?.starting_price]);

  // Finalize the lot once the server-side deadline passes.
  useEffect(() => {
    if (!active || !expired) return undefined;
    if (finalizingRef.current === active.id) return undefined;
    finalizingRef.current = active.id;
    const id = setTimeout(async () => {
      try {
        await finalizeAuction(active.id);
        finalizingRef.current = null;
        loadState();
      } catch {
        finalizingRef.current = null;
        setRetryTick((n) => n + 1);
      }
    }, 350);
    return () => clearTimeout(id);
  }, [active?.id, expired, retryTick, loadState]);

  // Keep the opponent's squad loaded so opening their pitch is instant.
  useEffect(() => {
    if (!state?.room?.id || !opponent?.user_id || roomStatus === 'finished') return undefined;
    let alive = true;
    getRoomSquad(state.room.id, opponent.user_id)
      .then((list) => {
        if (!alive) return;
        setOpponentPlayers(list);
        setOpponentError('');
        setOpponentLoaded(true);
      })
      .catch((err) => {
        if (alive) setOpponentError(err.message || 'Could not load opponent squad');
      });
    return () => {
      alive = false;
    };
  }, [state?.room?.id, opponent?.user_id, state?.last_auction?.id, opponentSquad, roomStatus]);

  // After a result is shown, move on to the next player.
  useEffect(() => {
    if (!state) return undefined;
    if (roomStatus === 'finished') return undefined;
    if (active) return undefined;
    if (!state.last_auction) return undefined;
    const roomId = state.room.id;
    const id = setTimeout(() => {
      startNextAuction(roomId)
        .then(() => loadState())
        .catch(() => {});
    }, 2600);
    return () => clearTimeout(id);
  }, [roomStatus, active?.id, state?.last_auction?.id, state?.room?.id, loadState]);

  const handleStart = async () => {
    if (!state?.room?.id) return;
    setMessage('');
    try {
      await startNextAuction(state.room.id);
      await loadState();
    } catch (err) {
      setMessage(err.message || 'Could not start auction');
    }
  };

  const handleRematch = async () => {
    if (!code || resetting) return;
    setResetting(true);
    setResetError('');
    try {
      await resetRoom(code);
      setShowOpponent(false);
      await loadState();
    } catch (err) {
      setResetError(err.message || 'Could not start a new game');
    } finally {
      setResetting(false);
    }
  };

  const handleBid = async () => {
    if (!active || !canBid) return;
    setBidding(true);
    setMessage('');
    try {
      await placeBid(active.id, bidAmount);
      await loadState();
    } catch (err) {
      setMessage(err.message || 'Bid failed');
    } finally {
      setBidding(false);
    }
  };

  const handlePass = async () => {
    if (!active || !canPass) return;
    setBidding(true);
    setMessage('');
    try {
      await passAuction(active.id);
      await loadState();
    } catch (err) {
      setMessage(err.message || 'Could not let go');
    } finally {
      setBidding(false);
    }
  };

  const handleLeave = async () => {
    try {
      if (state?.room?.id && roomStatus === 'waiting' && myId) {
        await leaveRoom(state.room.id, myId);
      }
    } catch {
      /* ignore: leaving the page still works */
    }
    navigate('/start');
  };

  const handleSlotClick = async (slot) => {
    const occupant = mySquad.find((p) => p.assigned_slot === slot.id);
    if (occupant) {
      setMessage('');
      setSelectedSquadId((cur) => (cur === occupant.id ? null : occupant.id));
      return;
    }
    if (!selectedSquadId) {
      setMessage(`Select a player below to fill ${slot.label}.`);
      return;
    }
    const player = mySquad.find((p) => p.id === selectedSquadId);
    if (!player) {
      setSelectedSquadId(null);
      return;
    }
    const eligible = SLOT_ELIGIBLE[slot.id] || [];
    if (!player.positions.some((pos) => eligible.includes(pos))) {
      setMessage(`${player.display_name} can't play ${slot.label}.`);
      return;
    }
    try {
      await assignSquadPlayer(player.id, slot.id);
      setSelectedSquadId(null);
      setMessage('');
      await loadState();
    } catch (err) {
      setMessage(err.message || 'Could not assign player');
    }
  };

  const topBar = (
    <>
      <header className="game-top">
        <div className="bank">
          <svg viewBox="0 0 64 64"><path d="M32 6L6 20v4h52v-4L32 6z" /><path d="M10 28v22M22 28v22M34 28v22M46 28v22M54 28v22" /><path d="M6 54h52M2 60h60" /></svg>
          <span>${myBudget}</span>
        </div>
        <button className="burger" aria-label="Menu" onClick={() => setMenuOpen(!menuOpen)}>
          <i /><i /><i />
        </button>
        {menuOpen && (
          <div className="game-menu">
            <button onClick={() => setMenuOpen(false)}>Resume</button>
            <button onClick={handleLeave}>Leave game</button>
          </div>
        )}
      </header>
      <div className="game-line" />
    </>
  );

  if (loading && !state) {
    return (
      <main className="app game-page" style={{ background: 'transparent' }}>
        <style>{LIVE_STYLES}</style>
        <div className="live-center">Loading room…</div>
      </main>
    );
  }

  if (error && !state) {
    return (
      <main className="app game-page" style={{ background: 'transparent' }}>
        <style>{LIVE_STYLES}</style>
        <div className="live-center">
          <p>{error}</p>
          <button className="bid-btn" onClick={() => navigate('/start')}>Back</button>
        </div>
      </main>
    );
  }

  if (!state) {
    return (
      <main className="app game-page" style={{ background: 'transparent' }}>
        <style>{LIVE_STYLES}</style>
        <div className="live-center">Loading room…</div>
      </main>
    );
  }

  if (roomStatus === 'finished') {
    const ft = matchResult;
    return (
      <main className="app game-page game-ft" style={{ background: 'transparent' }}>
        <style>{LIVE_STYLES}</style>
        <header className="ft-top">
          <button
            className="ft-back"
            onClick={handleRematch}
            disabled={resetting}
            aria-label="Back to game for a new match"
            title="Start a new game"
          >
            <svg viewBox="0 0 24 24"><path d="M15 5l-7 7 7 7" /></svg>
          </button>
        </header>
        <section className="ft-wrap">
          {resetError && <p className="ft-error">{resetError}</p>}
          {!ft ? (
            <div className="live-center">{resultError || 'Generating full-time score…'}</div>
          ) : (
            <>
              <div className="ft-card">
                <div className="ft-side">
                  <div className="ft-avatar">{AVATAR_SVG}</div>
                  <h3>{ft.home_name}</h3>
                  {ft.home_rating != null && (
                    <p className="ft-rating">OVR {Number(ft.home_rating).toFixed(1)}</p>
                  )}
                  <ul className="ft-scorers">
                    {(ft.home_scorers || []).map((s, i) => (
                      <li key={`${s.name}-${i}`}>{s.name} {formatMinute(s.minute)}</li>
                    ))}
                  </ul>
                </div>
                <div className="ft-score">
                  {ft.home_score}<span>-</span>{ft.away_score}
                </div>
                <div className="ft-side">
                  <div className="ft-avatar">{AVATAR_SVG}</div>
                  <h3>{ft.away_name}</h3>
                  {ft.away_rating != null && (
                    <p className="ft-rating">OVR {Number(ft.away_rating).toFixed(1)}</p>
                  )}
                  <ul className="ft-scorers">
                    {(ft.away_scorers || []).map((s, i) => (
                      <li key={`${s.name}-${i}`}>{s.name} {formatMinute(s.minute)}</li>
                    ))}
                  </ul>
                </div>
              </div>
              {ft.commentary && (
                <p className="ft-commentary">{ft.commentary.replace(/ \| /g, ' \u2022 ')}</p>
              )}
            </>
          )}
        </section>
      </main>
    );
  }

  return (
    <main className="app game-page game-live" style={{ background: 'transparent' }}>
      <style>{LIVE_STYLES}</style>
      {topBar}

      <div className="game-info">
        <span>Room {state.room.code}</span>
        <span>Squad {mySquad.length}/11</span>
        <button
          type="button"
          className={`game-info-opponent${showOpponent ? ' active' : ''}`}
          onClick={() => setShowOpponent((v) => !v)}
          aria-pressed={showOpponent}
          title="View opponent squad"
        >
          Opponent {opponentSquad}/11
        </button>
      </div>

      {/* PITCH */}
      <section className="pitch-wrap">
        <div className={`pitch${showOpponent ? ' opponent-pitch' : ''}`}>
          {showOpponent && <div className="pitch-label">Opponent Squad</div>}
          {showOpponent && !opponent && (
            <div className="pitch-message">Waiting for an opponent to join</div>
          )}
          {showOpponent && opponent && opponentError && (
            <div className="pitch-message">{opponentError}</div>
          )}
          {showOpponent && opponent && !opponentError && !opponentLoaded && (
            <div className="pitch-message">Loading opponent squad…</div>
          )}
          {showOpponent && opponent && opponentLoaded && opponentPlayers.length === 0 && (
            <div className="pitch-message">Opponent has not signed any players yet</div>
          )}
          <svg className="pitch-lines" viewBox="0 0 374 534" preserveAspectRatio="none">
            <rect x="30" y="35" width="314" height="464" />
            <line x1="30" y1="266" x2="344" y2="266" />
            <circle cx="187" cy="266" r="41" />
            <rect x="98" y="35" width="178" height="72" />
            <rect x="147" y="35" width="80" height="24" />
            <path d="M160 107 A41 41 0 0 0 214 107" />
            <rect x="98" y="428" width="178" height="71" />
            <rect x="147" y="475" width="80" height="24" />
            <path d="M160 428 A41 41 0 0 1 214 428" />
          </svg>

          {SLOTS.map((s) => {
            const occupant = (showOpponent ? opponentPlayers : mySquad).find(
              (p) => p.assigned_slot === s.id
            );
            const selected = !showOpponent && occupant && selectedSquadId === occupant.id;
            return (
              <div key={s.id} className="slot-wrap" style={{ left: `${s.x}%`, top: `${s.y}%` }}>
                {occupant ? (
                  showOpponent ? (
                    <div className="slot filled live-slot opponent-slot">
                      <small>{occupant.display_name}</small>
                    </div>
                  ) : (
                    <button
                      className={`slot filled live-slot ${selected ? 'selected' : ''}`}
                      onClick={() => handleSlotClick(s)}
                    >
                      <small>{occupant.display_name}</small>
                    </button>
                  )
                ) : showOpponent ? (
                  <div className="slot live-empty live-slot">{s.label}</div>
                ) : (
                  <button className="slot live-empty live-slot" onClick={() => handleSlotClick(s)}>
                    {s.label} +
                  </button>
                )}
              </div>
            );
          })}
        </div>
      </section>

      {/* BID PANEL / STATUS */}
      {active ? (
        <section className="bid-panel">
          <div className="bid-name">{active.player.display_name}</div>

          <div className="bid-main">
            <div className="live-pos">
              {active.player.positions.join(' / ')} • Start ${active.player.starting_price}
            </div>

            <div className="price-row">
              <button
                disabled={expired || !myTurn || !activeFitsMe || bidAmount <= minBid}
                onClick={() => setBidAmount((a) => Math.max(minBid, a - 1))}
                aria-label="Lower bid"
              >
                <svg viewBox="0 0 10 14"><path d="M10 0v14L0 7z" /></svg>
              </button>
              <strong>${bidAmount}</strong>
              <button
                disabled={expired || !myTurn || !activeFitsMe || bidAmount >= myBudget || myBudget < minBid}
                onClick={() => setBidAmount((a) => a + 1)}
                aria-label="Raise bid"
              >
                <svg viewBox="0 0 10 14"><path d="M0 0v14l10-7z" /></svg>
              </button>
            </div>

            <div
              key={`${active.current_bid}-${active.current_bidder || 'none'}`}
              className={`live-lead ${active.current_bid > 0 && !leadingMe ? 'opponent' : ''}`}
            >
              {active.current_bid > 0 ? (
                leadingMe ? (
                  <>You are leading with <b>${active.current_bid}</b></>
                ) : (
                  <>{active.current_bidder_name || 'Opponent'} is bidding — <b>${active.current_bid}</b></>
                )
              ) : (
                <>No bids yet — starting at ${active.player.starting_price}</>
              )}
            </div>

            <div className="bid-buttons">
              <button className="bid-btn" onClick={handleBid} disabled={!canBid}>
                {bidding
                  ? 'Bidding…'
                  : myTurn
                    ? activeFitsMe
                      ? 'Bid'
                      : 'Filled'
                    : leadingMe
                      ? 'Leading'
                      : 'Wait'}
              </button>
              <button className="bid-btn letgo" onClick={handlePass} disabled={!canPass}>
                Let Go
              </button>
            </div>

            {message ? (
              <p className="bid-status result">{message}</p>
            ) : squadFull ? (
              <p className="bid-status">Squad is full{myTurn ? ' — let go to pass' : ''}</p>
            ) : myBudget < minBid ? (
              <p className="bid-status">Not enough budget{myTurn ? ' — let go to pass' : ''}</p>
            ) : myTurn && !activeFitsMe ? (
              <p className="bid-status">You already have this position — let go to pass</p>
            ) : myTurn ? (
              <p className="bid-status turn">
                {active.current_bid > 0
                  ? `${active.current_bidder_name || 'Opponent'} bid $${active.current_bid} — raise or let go`
                  : 'Your turn — bid $1 or let go'}
              </p>
            ) : leadingMe ? (
              <p className="bid-status">You are leading — waiting for {turnName}…</p>
            ) : (
              <p className="bid-status">Waiting for {turnName} to bid…</p>
            )}

            <div className="timer">
              <i style={{ width: `${Math.min(100, (remainingMs / LOT_MS) * 100)}%` }} />
            </div>
            <div className="live-clock">{Math.ceil(remainingMs / 1000)}s</div>
          </div>
        </section>
      ) : (
        <section className="bid-panel live-wait">
          <div className="bid-main" style={{ textAlign: 'center' }}>
            {roomStatus === 'waiting' && (
              <>
                <p className="live-wait-title">
                  {members.length < 2
                    ? 'Waiting for opponent'
                    : isHost
                      ? 'Start the draft'
                      : 'Waiting for the host'}
                </p>
                <p className="bid-status">
                  {members.length}/2 managers in the room
                </p>
                <p className="live-members">
                  {members.map((m) => `${m.username}${m.is_me ? ' (you)' : ''}`).join(' vs ')}
                </p>
                {members.length < 2 && (
                  <p className="live-share">
                    Room code {state.room.code} — your opponent must join this exact code
                    (use a private window or another device if you test with a second account).
                  </p>
                )}
                {isHost && members.length >= 2 && (
                  <button className="bid-btn" onClick={handleStart}>Start auction</button>
                )}
              </>
            )}

            {roomStatus === 'playing' && state.last_auction && (
              <>
                <p className="live-wait-title">
                  {state.last_auction.status === 'sold' ? 'SOLD' : 'UNSOLD'}
                </p>
                <p className="bid-status result">
                  {state.last_auction.player.display_name}
                  {state.last_auction.status === 'sold'
                    ? ` — $${state.last_auction.current_bid} to ${state.last_auction.current_bidder_name || 'Player'}`
                    : ' — could not be signed'}
                </p>
                <p className="bid-status">Next player coming…</p>
              </>
            )}

            {roomStatus === 'playing' && !state.last_auction && (
              <p className="bid-status">Preparing next player…</p>
            )}

            {message && <p className="bid-status result">{message}</p>}
          </div>
        </section>
      )}
    </main>
  );
}
