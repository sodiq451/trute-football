import { useCallback, useEffect, useRef, useState } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { useSession } from './lib/auth';
import { isSupabaseConfigured } from './lib/supabase';
import { leaveRoom } from './lib/rooms';
import {
  finalizeAnimeAuction,
  getAnimeMatchResult,
  getAnimeRoomState,
  passAnimeAuction,
  placeAnimeBid,
  resetAnimeRoom,
  startNextAnimeAuction,
  subscribeAnimeRoom,
} from './lib/anime';

const GAME_BG = '/game-bg.jpg';

const STYLES = `
.anime-page { height: 100vh; position: relative; background: transparent; }
.bid-char {
  width: 72px; height: 72px; margin: 0 auto; border-radius: 8px; overflow: hidden;
  background: #b9b9be; display: flex; align-items: center; justify-content: center;
  flex-shrink: 0; box-shadow: 0 3px 8px rgba(0,0,0,.35);
}
.bid-char img { width: 100%; height: 100%; object-fit: cover; display: block; }
.bid-char span { font-size: 30px; font-weight: 700; color: #fff; line-height: 1; }
.live-lead { text-align: center; font-size: 12px; font-weight: 600; margin-top: 3px; min-height: 17px; animation: bidFlash .35s ease; }
.live-lead b { color: #33c95b; }
.live-lead.opponent { color: #ffd400; }
.live-lead.opponent b { color: #ffd400; }
@keyframes bidFlash { from { transform: scale(1.12); opacity: .55; } to { transform: scale(1); opacity: 1; } }
.live-clock { text-align: center; font-size: 11px; font-weight: 700; margin-top: 2px; }
.live-center { flex: 1; min-height: 60vh; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 14px; padding: 24px; text-align: center; font-weight: 600; }
.live-wait { justify-content: center; }
.live-wait-title { font-size: 18px; font-weight: 700; text-transform: uppercase; letter-spacing: .5px; margin-bottom: 8px; text-align: center; }
.live-members { text-align: center; font-size: 12px; font-weight: 600; color: rgba(255,255,255,.85); margin-top: 2px; }
.live-share { text-align: center; font-size: 11.5px; font-weight: 600; color: rgba(255,255,255,.75); margin-top: 2px; }

.anime-board {
  flex: 1; min-height: 0; display: flex; justify-content: space-between; align-items: center;
  gap: 16px; padding: 8px 46px 6px; overflow-y: auto;
}
.anime-col { display: flex; flex-direction: column; justify-content: center; gap: 10px; }
.anime-slot { width: clamp(52px, 17vw, 86px); display: flex; flex-direction: column; align-items: center; gap: 4px; }
.anime-tile {
  width: 100%; aspect-ratio: 1; border-radius: 2px; background: #b9b9be;
  box-shadow: 0 2px 6px rgba(0,0,0,.28); overflow: hidden;
  display: flex; align-items: center; justify-content: center;
  animation: animePop .3s ease;
}
.anime-tile.filled { background: #242428; }
.anime-tile img { width: 100%; height: 100%; object-fit: cover; display: block; }
.anime-tile-initial { font-size: 28px; font-weight: 700; color: rgba(255,255,255,.85); line-height: 1; }
.anime-tile-name {
  width: 100%; height: 14px; font-size: 11px; font-weight: 600; line-height: 1.2;
  text-align: center; color: #fff; text-shadow: 0 1px 2px rgba(0,0,0,.85);
  white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
}
@keyframes animePop { from { transform: scale(.82); opacity: .4; } to { transform: scale(1); opacity: 1; } }

.ft-top { display: flex; padding: 12px 0 0; flex-shrink: 0; }
.ft-back { width: 40px; height: 40px; border-radius: 50%; border: 2.5px solid rgba(255,255,255,.9); background: transparent; color: #fff; display: flex; align-items: center; justify-content: center; cursor: pointer; }
.ft-back:disabled { opacity: .55; cursor: default; }
.ft-back svg { width: 20px; height: 20px; stroke: #fff; stroke-width: 2.5; fill: none; stroke-linecap: round; stroke-linejoin: round; }
.ft-error { margin: 0; text-align: center; color: #ffb3b3; font-size: 13px; font-weight: 600; }
.anime-ft-wrap { flex: 1; min-height: 0; display: flex; flex-direction: column; justify-content: center; gap: 22px; padding: 8px 18px 48px; }
.anime-result-card {
  background: #118a3a; border-radius: 14px; padding: 24px 14px; display: grid;
  grid-template-columns: 1fr auto 1fr; align-items: center; gap: 8px;
  box-shadow: 0 10px 24px rgba(0,0,0,.35); text-align: center;
}
.anime-result-side h3 { font-size: 14px; font-weight: 700; text-transform: uppercase; overflow-wrap: anywhere; }
.anime-result-side p { margin-top: 4px; font-size: 12px; font-weight: 600; color: rgba(255,255,255,.9); }
.anime-result-score { font-size: 38px; font-weight: 800; white-space: nowrap; padding: 0 4px; }
.anime-result-score span { margin: 0 4px; }
.anime-result-note { grid-column: 1 / -1; margin-top: 8px; font-size: 16px; font-weight: 700; text-transform: uppercase; letter-spacing: .5px; color: #ffd400; }
.anime-result-squads { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; }
.anime-result-squad { background: rgba(0,25,5,.55); border: 1px solid rgba(255,255,255,.45); padding: 12px; }
.anime-result-squad h4 { font-size: 12px; text-transform: uppercase; letter-spacing: .4px; color: rgba(255,255,255,.8); margin-bottom: 8px; }
.anime-result-squad li { list-style: none; font-size: 12px; font-weight: 600; padding: 3px 0; display: flex; justify-content: space-between; gap: 8px; }
.anime-result-squad li span:last-child { color: var(--green); }

@media (min-width: 960px) {
  .anime-page { max-width: none; }
  .anime-live {
    display: grid; grid-template-columns: minmax(0, 1fr) minmax(340px, 480px) minmax(0, 1fr);
    grid-template-rows: auto auto auto minmax(0, 1fr);
    grid-template-areas: "top top top" "line line line" "info info info" "left panel right";
    column-gap: 24px; width: 100%; max-width: none; height: 100vh;
    padding: 20px 40px 24px; overflow-y: auto;
  }
  .anime-live .game-top { grid-area: top; padding: 0; justify-content: center; }
  .anime-live .bank svg { width: 48px; height: 48px; }
  .anime-live .bank span { font-size: 46px; }
  .anime-live .burger { right: 0; top: 6px; width: 42px; }
  .anime-live .game-menu { right: 0; top: 58px; }
  .anime-live .game-line { grid-area: line; margin: 12px 0 0; height: 3px; }
  .anime-live .game-info { grid-area: info; padding: 12px 2px 0; font-size: 15px; }
  .anime-live .anime-board { display: contents; }
  .anime-live .anime-col { align-self: center; gap: clamp(6px, 1.2vh, 12px); }
  .anime-live .anime-col-left { grid-area: left; justify-self: start; }
  .anime-live .anime-col-right { grid-area: right; justify-self: end; }
  .anime-live .anime-slot { width: clamp(48px, 11.5vh, 116px); }
  .anime-live .anime-tile-name { font-size: 13px; height: 17px; }
  .anime-live .bid-panel {
    grid-area: panel; align-self: center; justify-self: center;
    width: 100%; max-width: 480px; margin: 0; flex-shrink: 0;
    padding: 16px 26px 14px; gap: 6px; border-radius: 14px;
    border: 1px solid rgba(255,255,255,.35); background: rgba(0,20,5,.72);
  }
  .anime-live .bid-char { width: 88px; height: 88px; }
  .anime-live .bid-name { font-size: 24px; }
  .anime-live .price-row strong { font-size: 46px; }
  .anime-live .price-row button svg { width: 18px; height: 25px; }
  .anime-live .live-lead { font-size: 14px; }
  .anime-live .bid-buttons { gap: 14px; margin-top: 8px; }
  .anime-live .bid-btn { height: 42px; min-width: 96px; font-size: 16px; padding: 0 20px; border-radius: 12px; }
  .anime-live .bid-status { font-size: 14px; min-height: 30px; margin-top: 8px; }
  .anime-live .timer { height: 7px; margin-top: 8px; }
  .anime-live .live-clock { font-size: 12px; }
  .anime-live .live-wait-title { font-size: 22px; }
  .anime-live .live-members, .anime-live .live-share { font-size: 13px; }

  .anime-ft { display: flex; flex-direction: column; width: 100%; max-width: none; height: 100vh; overflow-y: auto; }
  .anime-ft .ft-top { padding: 24px 44px 0; }
  .anime-ft .ft-back { width: 48px; height: 48px; }
  .anime-ft .ft-back svg { width: 24px; height: 24px; }
  .anime-ft .anime-ft-wrap { flex: 1; width: 100%; max-width: 820px; margin: 0 auto; padding: 4px 24px 44px; gap: 24px; justify-content: center; }
  .anime-result-card { padding: 34px 28px; }
  .anime-result-side h3 { font-size: 18px; }
  .anime-result-score { font-size: 58px; }
  .anime-result-note { font-size: 20px; }
  .anime-result-squad h4 { font-size: 14px; }
  .anime-result-squad li { font-size: 14px; }
}
`;

function CharacterSlot({ character }) {
  return (
    <div className="anime-slot">
      <div className={`anime-tile${character ? ' filled' : ''}`}>
        {character?.image_url ? (
          <img src={character.image_url} alt={character.name} />
        ) : character ? (
          <span className="anime-tile-initial">{character.name.slice(0, 1)}</span>
        ) : null}
      </div>
      <span className="anime-tile-name">{character?.name || '\u00a0'}</span>
    </div>
  );
}

export default function AnimeGame() {
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const code = (params.get('code') || '').trim().toUpperCase();
  const { session, loading: sessionLoading } = useSession();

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
      const next = await getAnimeRoomState(code);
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
  const turnSeconds = state?.room?.turn_seconds ?? 15;
  const lotMs = turnSeconds * 1000;
  const remainingMs = active ? Math.max(0, new Date(active.ends_at).getTime() - serverNow) : 0;
  const expired = Boolean(active) && remainingMs <= 0;
  const myBudget = state?.me?.budget ?? 0;
  const mySquad = state?.squad || [];
  const opponentSquad = state?.opponent_squad || [];
  const members = state?.members || [];
  const myId = state?.me?.user_id || userId;
  const isHost = Boolean(state?.room?.host_id) && state.room.host_id === myId;
  const roomStatus = state?.room?.status || '';
  const slots = state?.room?.slots ?? 5;
  const minBid = active ? Math.max(1, active.starting_price || 1, active.current_bid + 1) : 1;
  const leadingMe = Boolean(active) && active.current_bidder === myId;
  const myTurn = Boolean(active) && active.turn_user_id === myId;
  const turnName =
    active?.turn_user_name || members.find((m) => m.user_id === active?.turn_user_id)?.username || 'Opponent';
  const squadFull = mySquad.length >= slots;
  const canBid =
    Boolean(active) &&
    !expired &&
    myTurn &&
    !leadingMe &&
    !squadFull &&
    bidAmount >= minBid &&
    bidAmount <= myBudget &&
    !bidding;
  const canPass = Boolean(active) && !expired && myTurn && !bidding;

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
    getAnimeRoomState(code)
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

  useEffect(() => {
    const roomId = state?.room?.id;
    if (!roomId) return undefined;
    const unsubscribe = subscribeAnimeRoom(roomId, () => {
      loadState();
    });
    return unsubscribe;
  }, [state?.room?.id, loadState]);

  useEffect(() => {
    if (!state?.room?.id) return undefined;
    const id = setInterval(() => {
      loadState();
    }, 1000);
    return () => clearInterval(id);
  }, [state?.room?.id, loadState]);

  useEffect(() => {
    const id = setInterval(() => setNowMs(Date.now()), 100);
    return () => clearInterval(id);
  }, []);

  useEffect(() => {
    if (roomStatus !== 'finished' || !code || !userId) return undefined;
    let alive = true;
    setResultError('');
    getAnimeMatchResult(code)
      .then((res) => {
        if (alive) setMatchResult(res);
      })
      .catch((err) => {
        if (alive) setResultError(err.message || 'Could not generate the result');
      });
    return () => {
      alive = false;
    };
  }, [roomStatus, code, userId]);

  useEffect(() => {
    if (!roomStatus || roomStatus === 'finished') return;
    setMatchResult(null);
    setResultError('');
    setResetError('');
  }, [roomStatus]);

  useEffect(() => {
    if (!active) return;
    setBidAmount(Math.max(1, active.starting_price || 1, active.current_bid + 1));
    setMessage('');
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [active?.id]);

  useEffect(() => {
    if (!active) return;
    const min = Math.max(1, active.starting_price || 1, active.current_bid + 1);
    setBidAmount((amount) => Math.max(amount, min));
  }, [active?.current_bid, active?.starting_price]);

  useEffect(() => {
    if (!active || !expired) return undefined;
    if (finalizingRef.current === active.id) return undefined;
    finalizingRef.current = active.id;
    const id = setTimeout(async () => {
      try {
        await finalizeAnimeAuction(active.id);
        finalizingRef.current = null;
        loadState();
      } catch {
        finalizingRef.current = null;
        setRetryTick((n) => n + 1);
      }
    }, 350);
    return () => clearTimeout(id);
  }, [active?.id, expired, retryTick, loadState]);

  useEffect(() => {
    if (!state) return undefined;
    if (roomStatus === 'finished') return undefined;
    if (active) return undefined;
    if (!state.last_auction) return undefined;
    const roomId = state.room.id;
    const id = setTimeout(() => {
      startNextAnimeAuction(roomId)
        .then(() => loadState())
        .catch(() => {});
    }, 2600);
    return () => clearTimeout(id);
  }, [roomStatus, active?.id, state?.last_auction?.id, state?.room?.id, loadState]);

  const handleStart = async () => {
    if (!state?.room?.id) return;
    setMessage('');
    try {
      await startNextAnimeAuction(state.room.id);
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
      await resetAnimeRoom(code);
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
      await placeAnimeBid(active.id, bidAmount);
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
      await passAnimeAuction(active.id);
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
      <main className="app anime-page" style={{ background: 'transparent' }}>
        <style>{STYLES}</style>
        <div className="live-center">Loading room…</div>
      </main>
    );
  }

  if (error && !state) {
    return (
      <main className="app anime-page" style={{ background: 'transparent' }}>
        <style>{STYLES}</style>
        <div className="live-center">
          <p>{error}</p>
          <button className="bid-btn" onClick={() => navigate('/start')}>Back</button>
        </div>
      </main>
    );
  }

  if (!state) {
    return (
      <main className="app anime-page" style={{ background: 'transparent' }}>
        <style>{STYLES}</style>
        <div className="live-center">Loading room…</div>
      </main>
    );
  }

  if (roomStatus === 'finished') {
    const res = matchResult;
    return (
      <main className="app anime-page anime-ft" style={{ background: 'transparent' }}>
        <style>{STYLES}</style>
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
        <section className="anime-ft-wrap">
          {resetError && <p className="ft-error">{resetError}</p>}
          {!res ? (
            <div className="live-center">{resultError || 'Tallying the draft…'}</div>
          ) : (
            <>
              <div className="anime-result-card">
                <div className="anime-result-side">
                  <h3>{res.home_name}</h3>
                  <p>Power {Number(res.home_power).toFixed(1)}</p>
                </div>
                <div className="anime-result-score">
                  {Number(res.home_power).toFixed(1)}<span>-</span>{Number(res.away_power).toFixed(1)}
                </div>
                <div className="anime-result-side">
                  <h3>{res.away_name}</h3>
                  <p>Power {Number(res.away_power).toFixed(1)}</p>
                </div>
                <p className="anime-result-note">
                  {res.is_draw
                    ? 'Draw'
                    : res.winner_user_id === myId
                      ? 'You win'
                      : `${res.winner_name || 'Opponent'} wins`}
                </p>
              </div>
              <div className="anime-result-squads">
                <div className="anime-result-squad">
                  <h4>{res.home_name}</h4>
                  <ul>
                    {(res.home_squad || []).map((p, i) => (
                      <li key={`${p.name}-${i}`}><span>{p.name}</span><span>{Number(p.rating).toFixed(1)}</span></li>
                    ))}
                  </ul>
                </div>
                <div className="anime-result-squad">
                  <h4>{res.away_name}</h4>
                  <ul>
                    {(res.away_squad || []).map((p, i) => (
                      <li key={`${p.name}-${i}`}><span>{p.name}</span><span>{Number(p.rating).toFixed(1)}</span></li>
                    ))}
                  </ul>
                </div>
              </div>
            </>
          )}
        </section>
      </main>
    );
  }

  return (
    <main className="app anime-page anime-live" style={{ background: 'transparent' }}>
      <style>{STYLES}</style>
      {topBar}

      <div className="game-info">
        <span>Room {state.room.code}</span>
        <span>Characters {mySquad.length}/{slots}</span>
        <span>Opponent {opponentSquad.length}/{slots}</span>
      </div>

      <section className="anime-board">
        <div className="anime-col anime-col-left">
          {Array.from({ length: slots }, (_, i) => (
            <CharacterSlot key={`me-${i + 1}`} character={mySquad.find((p) => p.slot_index === i + 1)} />
          ))}
        </div>
        <div className="anime-col anime-col-right">
          {Array.from({ length: slots }, (_, i) => (
            <CharacterSlot key={`opp-${i + 1}`} character={opponentSquad.find((p) => p.slot_index === i + 1)} />
          ))}
        </div>
      </section>

      {active ? (
        <section className="bid-panel anime-bid-panel">
          <div className="bid-char">
            {active.character.image_url ? (
              <img src={active.character.image_url} alt={active.character.name} />
            ) : (
              <span>{active.character.name.slice(0, 1)}</span>
            )}
          </div>
          <div className="bid-name">{active.character.name}</div>

          <div className="bid-main">
            <div className="price-row">
              <button
                disabled={expired || !myTurn || bidAmount <= minBid}
                onClick={() => setBidAmount((a) => Math.max(minBid, a - 1))}
                aria-label="Lower bid"
              >
                <svg viewBox="0 0 10 14"><path d="M10 0v14L0 7z" /></svg>
              </button>
              <strong>${bidAmount}</strong>
              <button
                disabled={expired || !myTurn || bidAmount >= myBudget || myBudget < minBid}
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
                <>No bids yet — starting at ${active.starting_price || 1}</>
              )}
            </div>

            <div className="bid-buttons">
              <button className="bid-btn" onClick={handleBid} disabled={!canBid}>
                {bidding
                  ? 'Bidding…'
                  : myTurn
                    ? 'Bid'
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
              <i style={{ width: `${Math.min(100, (remainingMs / lotMs) * 100)}%` }} />
            </div>
            <div className="live-clock">{Math.ceil(remainingMs / 1000)}s</div>
          </div>
        </section>
      ) : (
        <section className="bid-panel anime-bid-panel live-wait">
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
                  <button className="bid-btn" onClick={handleStart}>Start</button>
                )}
              </>
            )}

            {roomStatus === 'playing' && state.last_auction && (
              <>
                <p className="live-wait-title">
                  {state.last_auction.status === 'sold' ? 'DRAFTED' : 'UNSOLD'}
                </p>
                <p className="bid-status result">
                  {state.last_auction.character.name}
                  {state.last_auction.status === 'sold'
                    ? ` — $${state.last_auction.current_bid} to ${state.last_auction.current_bidder_name || 'Player'}`
                    : ' — could not be drafted'}
                </p>
                <p className="bid-status">Next character coming…</p>
              </>
            )}

            {roomStatus === 'playing' && !state.last_auction && (
              <p className="bid-status">Preparing next character…</p>
            )}

            {message && <p className="bid-status result">{message}</p>}
          </div>
        </section>
      )}
    </main>
  );
}
