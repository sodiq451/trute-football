import { useEffect, useState } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import Logo from './Logo';
import { read, write, getUsername, useGrassBackground } from './utils';
import { useSession } from './lib/auth';
import { useProfile, fetchMyStats } from './lib/profile';
import { isSupabaseConfigured } from './lib/supabase';
import { createAnimeRoom as createAnimeRoomApi, createRoom as createRoomApi, listRecentRooms } from './lib/rooms';

const makeCode = () => {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  let code = '';
  for (let i = 0; i < 5; i++) code += chars[Math.floor(Math.random() * chars.length)];
  return code;
};

const STYLES = `
.hp { min-height: 100vh; position: relative; background: transparent; }

.hp-head { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 44px 30px 24px; width: 100vw; margin-left: calc(50% - 50vw); }
.hp-logo { width: 46px; height: auto; flex-shrink: 0; }
.hp-user { display: flex; align-items: center; gap: 12px; min-width: 0; }
.hp-name { font-size: 28px; font-weight: 700; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; min-width: 0; text-align: right; }
.hp-gear { width: 50px; height: 50px; border-radius: 50%; border: none; background: #1fbf4a; display: grid; place-items: center; cursor: pointer; flex-shrink: 0; }
.hp-gear svg { width: 28px; height: 28px; stroke: #0b3d1a; fill: none; stroke-width: 1.8; stroke-linecap: round; stroke-linejoin: round; }

.hp-stats { display: grid; grid-template-columns: repeat(3, 1fr); gap: 30px; padding: 0 36px; }
.hp-stat-card { background: #aaa9ae; color: #111; border-radius: 8px; padding: 14px 6px 10px; text-align: center; min-height: 78px; display: flex; flex-direction: column; justify-content: center; }
.hp-stat-card strong { font-size: 26px; font-weight: 700; line-height: 1.1; }
.hp-stat-card span { font-size: 11px; font-weight: 500; text-transform: uppercase; line-height: 1.15; }
.hp-stat-card span.small { font-size: 8.5px; }
.hp-stat-btn { width: 100%; border: none; cursor: pointer; font-family: inherit; transition: filter .2s, transform .1s; }
.hp-stat-btn:hover { filter: brightness(1.06); }
.hp-stat-btn:active { transform: scale(.98); }
.hp-stat-bar { height: 4px; background: var(--green, #33c95b); margin-top: 3px; }

.hp-actions { display: flex; flex-direction: column; gap: 14px; padding: 40px 42px 0; }
.hp-btn { position: relative; display: flex; align-items: center; justify-content: center; height: 80px; border: none; border-radius: 8px; width: 100%; padding: 0 58px;
  font: 700 18px 'Jua', sans-serif; letter-spacing: 1px; text-transform: uppercase; cursor: pointer; transition: transform .1s, filter .2s; }
.hp-btn:hover { filter: brightness(1.08); }
.hp-btn:active { transform: scale(.98); }
.hp-btn .ic { position: absolute; left: 24px; width: 26px; height: 26px; }
.hp-btn.host { background: #0f8a2f; color: #fff; }
.hp-btn.host .ic { fill: #fff; }
.hp-btn.search { background: #aaa9ae; color: #111; }
.hp-btn.search .ic { stroke: #111; fill: none; stroke-width: 2.6; stroke-linecap: round; }

.hp-recent { margin-top: 24px; padding: 0 20px 28px; }
.hp-recent h3 { font-size: 15px; font-weight: 600; text-transform: uppercase; margin: 0 0 8px 6px; letter-spacing: .4px; }
.hp-recent-box { border: 1px solid rgba(255,255,255,.75); padding: 14px; min-height: 100px; }
.hp-list { border-left: 4px solid var(--green, #33c95b); background: rgba(170,169,174,.5); padding: 4px 14px; }
.hp-room { display: flex; align-items: center; justify-content: space-between; width: 100%; background: none; border: none; color: #fff; text-align: left; padding: 10px 0; cursor: pointer; font-family: inherit; }
.hp-room b { display: block; font-size: 16px; font-weight: 600; }
.hp-room small { font-size: 10px; font-weight: 500; }
.hp-room em { font-style: normal; font-size: 10px; font-weight: 600; color: var(--green, #33c95b); text-transform: uppercase; }
.hp-empty { font-size: 13px; color: rgba(255,255,255,.8); padding: 18px 4px; }

/* host modal */
.hp-overlay { position: absolute; inset: 0; background: rgba(0,0,0,.55); display: flex; align-items: flex-end; z-index: 10; }
.hp-modal { width: 100%; background: #aaa9ae; color: #111; padding: 22px 28px 28px; max-height: 92%; overflow-y: auto; animation: hpUp .25s ease; }
@keyframes hpUp { from { transform: translateY(40px); opacity: 0; } to { transform: none; opacity: 1; } }
.hp-modal h3 { font-size: 22px; font-weight: 700; text-transform: uppercase; letter-spacing: .5px; margin: 0 0 4px; color: #111; }
.hp-label { display: block; font-size: 16px; font-weight: 600; color: #4a4a4f; margin: 12px 0 8px; }
.hp-input { width: 100%; height: 56px; border-radius: 6px; border: none; outline: none; background: rgba(15,138,47,.5); color: #111; padding: 0 16px; font: 600 17px 'Jua', sans-serif; }
.hp-input::placeholder { color: rgba(20,20,20,.55); }
.hp-chips { display: flex; gap: 14px; }
.hp-chip { flex: 1; height: 56px; border-radius: 6px; border: none; background: rgba(15,138,47,.5); color: #2e2e32; font: 600 17px 'Jua', sans-serif; cursor: pointer; }
.hp-chip.on { background: #0f8a2f; color: #fff; }
.hp-toggle { display: flex; align-items: center; justify-content: space-between; gap: 12px; background: rgba(15,138,47,.5); border-radius: 6px; padding: 12px 16px; margin: 18px 0 22px; cursor: pointer; }
.hp-toggle b { display: block; font-size: 17px; font-weight: 600; color: #2e2e32; }
.hp-toggle small { font-size: 12px; font-weight: 500; color: #2e2e32; }
.hp-switch { width: 38px; height: 20px; border-radius: 10px; border: 2px solid #111; position: relative; flex-shrink: 0; transition: background .2s, border-color .2s; }
.hp-switch i { position: absolute; top: 3px; left: 3px; width: 10px; height: 10px; border-radius: 50%; background: #111; transition: transform .2s, background .2s; }
.hp-switch.on { background: #0f8a2f; border-color: #0f8a2f; }
.hp-switch.on i { transform: translateX(18px); background: #fff; }
.hp-btnrow { display: flex; gap: 14px; }
.hp-primary, .hp-secondary, .hp-dark { display: flex; align-items: center; justify-content: center; flex: 1; width: 100%; height: 56px; border: none; border-radius: 6px; font: 600 18px 'Jua', sans-serif; letter-spacing: .5px; cursor: pointer; color: #fff; }
.hp-primary { background: #0f8a2f; }
.hp-secondary { background: #5e5e63; }
.hp-dark { background: #000; }
.hp-link { display: block; width: 100%; margin-top: 16px; background: none; border: none; color: #fff; font: 600 18px 'Jua', sans-serif; cursor: pointer; }
.hp-created { text-align: center; }
.hp-muted { color: #55555a; font-size: 16px; font-weight: 600; }
.hp-code { margin: 14px 0 8px; padding: 20px 16px; border-radius: 8px; background: rgba(15,138,47,.5); font-size: 58px; font-weight: 700; letter-spacing: 4px; line-height: 1.1; color: #b9e8c5; }
.hp-hint { font-size: 14px; font-weight: 500; color: #3a3a3f; margin: 0 0 22px; }
.hp-error { color: #ff6b6b; font-size: 13px; font-weight: 600; margin: 0 0 12px; }
.hp-grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 10px; }
.hp-field { display: flex; flex-direction: column; gap: 6px; font-size: 12px; font-weight: 600; color: #3a3a3f; }
.hp-num { padding: 0 10px; text-align: center; }

@media (min-width: 960px) {
  .hp {
    display: grid; grid-template-columns: 1.1fr .9fr; grid-template-rows: auto auto minmax(0, 1fr);
    grid-template-areas: "head head" "stats stats" "actions recent";
    gap: 26px 44px; width: 100%; max-width: 1160px; height: 100vh; margin: 0 auto;
    padding: 36px 40px 36px; overflow-y: auto;
  }
  .hp-head { grid-area: head; padding: 0; width: auto; margin-left: 0; }
  .hp-logo { width: 54px; }
  .hp-name { font-size: 32px; }
  .hp-gear { width: 54px; height: 54px; }
  .hp-gear svg { width: 30px; height: 30px; }
  .hp-stats { grid-area: stats; padding: 0; gap: 20px; }
  .hp-stat-card { min-height: 92px; padding: 16px 10px 12px; }
  .hp-stat-card strong { font-size: 34px; }
  .hp-stat-card span { font-size: 13px; }
  .hp-stat-card span.small { font-size: 10px; }
  .hp-stat-bar { height: 5px; margin-top: 4px; }
  .hp-actions { grid-area: actions; padding: 0; gap: 18px; align-self: start; }
  .hp-btn { height: 96px; font-size: 22px; }
  .hp-btn .ic { width: 30px; height: 30px; left: 28px; }
  .hp-recent { grid-area: recent; margin: 0; padding: 0; min-height: 0; display: flex; flex-direction: column; }
  .hp-recent h3 { font-size: 16px; margin: 0 0 10px 4px; }
  .hp-recent-box { flex: 1; min-height: 0; overflow-y: auto; padding: 16px; }
  .hp-room { padding: 12px 0; }
  .hp-room b { font-size: 18px; }
  .hp-room small { font-size: 12px; }
  .hp-room em { font-size: 12px; }
  .hp-overlay { position: fixed; align-items: center; justify-content: center; padding: 24px; }
  .hp-modal { width: 100%; max-width: 480px; border-radius: 18px; padding: 28px 32px 32px; max-height: 88vh; }
  .hp-modal h3 { font-size: 26px; }
  .hp-code { font-size: 64px; }
}
`;

export default function StartGame() {
  const navigate = useNavigate();
  const [params, setParams] = useSearchParams();
  useGrassBackground(0.55);

  const [username] = useState(getUsername);
  const { session } = useSession();
  const { profile } = useProfile(session);

  // When signed in, show the profile name/stats; otherwise fall back to local data.
  const displayName = profile?.username || username;
  const baseStats = profile
    ? { played: profile.games_played, wins: profile.wins, rank: profile.rank }
    : read('stats', { played: 0, wins: 0, rank: 0 });

  // Live stats come from finished matches, so they stay in sync with results.
  const [liveStats, setLiveStats] = useState(null);
  useEffect(() => {
    const userId = session?.user?.id;
    if (!isSupabaseConfigured || !userId) {
      setLiveStats(null);
      return undefined;
    }
    let active = true;
    fetchMyStats()
      .then((next) => {
        if (active && next) setLiveStats(next);
      })
      .catch(() => {});
    return () => {
      active = false;
    };
  }, [session?.user?.id]);

  const stats = liveStats || baseStats;

  const [recent, setRecent] = useState(() => read('recentRooms', []));
  const [hostError, setHostError] = useState('');
  const [creating, setCreating] = useState(false);

  const refreshRecent = async () => {
    if (!isSupabaseConfigured || !session?.user) return;
    try {
      setRecent(await listRecentRooms(session.user.id));
    } catch {
      /* keep the existing list */
    }
  };

  useEffect(() => {
    const userId = session?.user?.id;
    if (!isSupabaseConfigured || !userId) {
      setRecent(read('recentRooms', []));
      return undefined;
    }
    let active = true;
    listRecentRooms(userId)
      .then((rows) => {
        if (active) setRecent(rows);
      })
      .catch(() => {});
    return () => {
      active = false;
    };
  }, [session?.user?.id]);

  // host modal
  const [showHost, setShowHost] = useState(params.get('host') === '1');
  const [roomName, setRoomName] = useState('');
  const [isPrivate, setIsPrivate] = useState(false);
  const [gameType, setGameType] = useState('football');
  const [animeSlots, setAnimeSlots] = useState(5);
  const [animeBudget, setAnimeBudget] = useState(50);
  const [animeTurnSeconds, setAnimeTurnSeconds] = useState(15);
  const [created, setCreated] = useState(null);
  const [copied, setCopied] = useState(false);

  const closeHost = () => {
    setShowHost(false);
    setHostError('');
    if (params.get('host')) setParams({}, { replace: true });
  };

  const createRoom = async (e) => {
    e.preventDefault();
    setHostError('');

    const name = roomName.trim() || `${displayName}'s Room`;
    const slots = Math.max(1, Math.min(10, Number(animeSlots) || 5));
    const budget = Math.max(5, Math.min(1000, Number(animeBudget) || 50));
    const turnSeconds = Math.max(5, Math.min(120, Number(animeTurnSeconds) || 15));

    // Local demo fallback while Supabase is not configured.
    if (!isSupabaseConfigured) {
      const room = {
        code: makeCode(),
        name,
        players: 1,
        max: 2,
        isPrivate,
        host: true,
        gameType,
        animeSlots: slots,
        animeBudget: budget,
        animeTurnSeconds: turnSeconds,
      };
      write('hostedRooms', [room, ...read('hostedRooms', [])]);
      const others = read('recentRooms', []).filter((r) => r.code !== room.code);
      write('recentRooms', [{ code: room.code, name: room.name, gameType: room.gameType }, ...others].slice(0, 5));
      setCreated(room);
      return;
    }

    if (!session?.user) {
      setHostError('Please log in to host a room.');
      return;
    }

    setCreating(true);
    try {
      const row = gameType === 'anime'
        ? await createAnimeRoomApi({ name, isPrivate, slots, budget, turnSeconds })
        : await createRoomApi({ name, maxPlayers: 2, isPrivate });
      setCreated({
        code: row.code,
        name: row.name,
        players: 1,
        max: row.max_players,
        isPrivate: row.is_private,
        host: true,
        gameType: row.game_type || gameType,
        animeSlots: row.anime_slots ?? slots,
        animeBudget: row.anime_budget ?? budget,
        animeTurnSeconds: row.anime_turn_seconds ?? turnSeconds,
      });
      refreshRecent();
    } catch (err) {
      setHostError(err.message || 'Could not create room');
    } finally {
      setCreating(false);
    }
  };

  const copyCode = async () => {
    try {
      await navigator.clipboard.writeText(created.code);
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
    } catch {
      /* clipboard not available (e.g. plain http on a phone) */
    }
  };

  return (
    <main className="app hp" style={{ background: 'transparent' }}>
      <style>{STYLES}</style>

      {/* HEADER */}
      <header className="hp-head">
        <Logo className="hp-logo" />
        <div className="hp-user">
          <h2 className="hp-name">{displayName}</h2>
          <button className="hp-gear" onClick={() => navigate('/settings')} aria-label="Settings">
            <svg viewBox="0 0 24 24">
              <circle cx="12" cy="12" r="3.2" />
              <path d="M19.4 15a1.7 1.7 0 00.3 1.8l.1.1a2 2 0 11-2.8 2.8l-.1-.1a1.7 1.7 0 00-1.8-.3 1.7 1.7 0 00-1 1.5V21a2 2 0 11-4 0v-.1a1.7 1.7 0 00-1.1-1.5 1.7 1.7 0 00-1.8.3l-.1.1a2 2 0 11-2.8-2.8l.1-.1a1.7 1.7 0 00.3-1.8 1.7 1.7 0 00-1.5-1H3a2 2 0 110-4h.1a1.7 1.7 0 001.5-1.1 1.7 1.7 0 00-.3-1.8l-.1-.1a2 2 0 112.8-2.8l.1.1a1.7 1.7 0 001.8.3H9a1.7 1.7 0 001-1.5V3a2 2 0 114 0v.1a1.7 1.7 0 001 1.5 1.7 1.7 0 001.8-.3l.1-.1a2 2 0 112.8 2.8l-.1.1a1.7 1.7 0 00-.3 1.8V9a1.7 1.7 0 001.5 1H21a2 2 0 110 4h-.1a1.7 1.7 0 00-1.5 1z" />
            </svg>
          </button>
        </div>
      </header>

      {/* STATS */}
      <section className="hp-stats">
        <div>
          <div className="hp-stat-card"><strong>{stats.played}</strong><span>Played</span></div>
          <div className="hp-stat-bar" />
        </div>
        <div>
          <div className="hp-stat-card"><strong>{stats.wins}</strong><span>Wins</span></div>
          <div className="hp-stat-bar" />
        </div>
        <div>
          <button className="hp-stat-card hp-stat-btn" onClick={() => navigate('/leaderboard')}>
            <strong>{stats.rank || 0}</strong><span className="small">Leaderboard<br />Rank</span>
          </button>
          <div className="hp-stat-bar" />
        </div>
      </section>

      {/* MAIN ACTIONS */}
      <section className="hp-actions">
        <button className="hp-btn host" onClick={() => { setCreated(null); setCopied(false); setHostError(''); setGameType('football'); setShowHost(true); }}>
          <svg className="ic" viewBox="0 0 24 24"><circle cx="12" cy="12" r="11" fill="#111" /><path d="M12 7v10M7 12h10" stroke="#fff" strokeWidth="2.6" strokeLinecap="round" /></svg>
          Host Room
        </button>
        <button className="hp-btn search" onClick={() => navigate('/rooms')}>
          <svg className="ic" viewBox="0 0 24 24"><path d="M4 7h16M4 12h16M4 17h16" /></svg>
          Search Room
        </button>
      </section>

      {/* RECENT ROOMS */}
      <section className="hp-recent">
        <h3>Recent rooms</h3>
        <div className="hp-recent-box">
          {recent.length === 0 ? (
            <p className="hp-empty">Rooms you host or join will show up here.</p>
          ) : (
            <div className="hp-list">
              {recent.slice(0, 3).map((r) => (
                <button key={r.code} className="hp-room" onClick={() => navigate(`${r.gameType === 'anime' ? '/anime-game' : '/game'}?code=${r.code}`)}>
                  <span><b>{r.name}</b><small>Code: {r.code}{r.gameType === 'anime' ? ' • Anime' : ''}</small></span>
                  <em>Rejoin</em>
                </button>
              ))}
            </div>
          )}
        </div>
      </section>

      {/* HOST ROOM MODAL */}
      {showHost && (
        <div className="hp-overlay" onClick={closeHost}>
          <div className="hp-modal" onClick={(e) => e.stopPropagation()}>
            {!created ? (
              <form onSubmit={createRoom}>
                <h3>Host a room</h3>

                <label className="hp-label">Draft Type</label>
                <div className="hp-chips">
                  <button
                    type="button"
                    className={`hp-chip ${gameType === 'football' ? 'on' : ''}`}
                    onClick={() => setGameType('football')}
                  >
                    Football Draft
                  </button>
                  <button
                    type="button"
                    className={`hp-chip ${gameType === 'anime' ? 'on' : ''}`}
                    onClick={() => setGameType('anime')}
                  >
                    Anime Draft
                  </button>
                </div>

                <label className="hp-label">Room Name</label>
                <input
                  className="hp-input"
                  type="text"
                  placeholder={`${displayName}'s Room`}
                  maxLength={24}
                  value={roomName}
                  onChange={(e) => setRoomName(e.target.value)}
                />

                {gameType === 'anime' && (
                  <>
                    <label className="hp-label">Anime Draft Settings</label>
                    <div className="hp-grid">
                      <label className="hp-field">
                        <span>Characters</span>
                        <input
                          className="hp-input hp-num"
                          type="number"
                          min="1"
                          max="10"
                          value={animeSlots}
                          onChange={(e) => setAnimeSlots(e.target.value)}
                        />
                      </label>
                      <label className="hp-field">
                        <span>Balance</span>
                        <input
                          className="hp-input hp-num"
                          type="number"
                          min="5"
                          max="1000"
                          value={animeBudget}
                          onChange={(e) => setAnimeBudget(e.target.value)}
                        />
                      </label>
                      <label className="hp-field">
                        <span>Timer (s)</span>
                        <input
                          className="hp-input hp-num"
                          type="number"
                          min="5"
                          max="120"
                          value={animeTurnSeconds}
                          onChange={(e) => setAnimeTurnSeconds(e.target.value)}
                        />
                      </label>
                    </div>
                  </>
                )}

                <div className="hp-toggle" onClick={() => setIsPrivate(!isPrivate)}>
                  <span>
                    <b>Private room</b>
                    <small>Only people with the code can find it</small>
                  </span>
                  <span className={`hp-switch ${isPrivate ? 'on' : ''}`}><i /></span>
                </div>

                {hostError && <p className="hp-error">{hostError}</p>}

                <div className="hp-btnrow">
                  <button type="submit" className="hp-primary" disabled={creating}>
                    {creating ? 'Creating…' : 'Create Room'}
                  </button>
                  <button type="button" className="hp-dark" onClick={closeHost}>Cancel</button>
                </div>
              </form>
            ) : (
              <div className="hp-created">
                <h3>Room Ready</h3>
                <p className="hp-muted">{created.name} - {created.gameType === 'anime' ? 'Anime Draft' : 'Football Draft'} - 1v1{created.isPrivate ? ' - private' : ''}</p>
                <div className="hp-code">{created.code}</div>
                <p className="hp-hint">Share this code so players can join</p>
                <button className="hp-secondary" onClick={copyCode}>{copied ? 'Copied!' : 'Copy Code'}</button>
                <button className="hp-primary" style={{ marginTop: 12 }} onClick={() => navigate(`${created.gameType === 'anime' ? '/anime-game' : '/game'}?code=${created.code}`)}>
                  To Room
                </button>
                <button type="button" className="hp-link" onClick={closeHost}>Cancel</button>
              </div>
            )}
          </div>
        </div>
      )}
    </main>
  );
}