import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { useGrassBackground } from './utils';
import { useSession } from './lib/auth';
import { fetchLeaderboard } from './lib/profile';

const MEDALS = { 1: '🥇', 2: '🥈', 3: '🥉' };

const STYLES = `
.lb { min-height: 100vh; position: relative; background: transparent; padding: 24px 18px 40px; }
.lb-head { display: flex; align-items: center; gap: 12px; margin-bottom: 22px; }
.lb-back { background: none; border: none; padding: 0; width: 46px; height: 46px; cursor: pointer; flex-shrink: 0; }
.lb-back svg { width: 46px; height: 46px; fill: none; stroke: #fff; stroke-width: 3.2; stroke-linecap: round; stroke-linejoin: round; }
.lb-head h1 { font-size: 33px; font-weight: 700; letter-spacing: 1.6px; text-transform: uppercase; margin: 0; }

.lb-cols { display: grid; grid-template-columns: 52px 1fr 64px; column-gap: 14px; align-items: center; padding: 0 2px 8px; border-bottom: 3px solid #1fbf4a; }
.lb-cols span { font-size: 13px; font-weight: 700; letter-spacing: .6px; text-transform: uppercase; }
.lb-cols span:first-child { text-align: left; }
.lb-cols span:nth-child(2) { text-align: center; }
.lb-cols span:last-child { text-align: center; }

.lb-body { display: flex; flex-direction: column; }
.lb-row { display: grid; grid-template-columns: 52px 1fr 64px; column-gap: 14px; align-items: center; padding: 5px 2px; }
.lb-rank { height: 38px; border-radius: 8px; background: #1fbf4a; color: #06210f; display: grid; place-items: center; font-size: 16px; font-weight: 700; }
.lb-rank.medal { font-size: 19px; }
.lb-name-cell { height: 48px; display: flex; align-items: center; border-left: 3px solid #1fbf4a; border-right: 3px solid #1fbf4a; padding: 0 10px; }
.lb-name { width: 100%; height: 38px; border-radius: 8px; background: #cfcfd3; color: #111; display: flex; align-items: center; justify-content: center; padding: 0 14px;
  font-size: 15px; font-weight: 600; letter-spacing: .3px; text-transform: uppercase; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.lb-row.me .lb-name { box-shadow: 0 0 0 2px #fff; }
.lb-wins { height: 38px; border-radius: 8px; background: #1fbf4a; color: #06210f; display: grid; place-items: center; font-size: 16px; font-weight: 700; }
.lb-note { margin: 26px 4px; font-size: 14px; color: rgba(255,255,255,.85); text-align: center; }

@media (min-width: 960px) {
  .lb { display: flex; flex-direction: column; width: 100%; max-width: 1080px; margin: 0 auto; height: 100vh; padding: 32px 36px 26px; overflow: hidden; }
  .lb-head { margin-bottom: 20px; gap: 16px; }
  .lb-back { width: 52px; height: 52px; }
  .lb-back svg { width: 52px; height: 52px; }
  .lb-head h1 { font-size: 42px; }
  .lb-cols, .lb-row { grid-template-columns: 84px 1fr 110px; column-gap: 20px; }
  .lb-cols { padding: 0 4px 10px; }
  .lb-cols span { font-size: 15px; }
  .lb-body { flex: 1; min-height: 0; overflow-y: auto; padding-right: 4px; }
  .lb-row { padding: 6px 4px; }
  .lb-rank { height: 50px; border-radius: 10px; font-size: 20px; }
  .lb-rank.medal { font-size: 25px; }
  .lb-name-cell { height: 64px; padding: 0 14px; }
  .lb-name { height: 50px; border-radius: 10px; font-size: 20px; padding: 0 18px; }
  .lb-wins { height: 50px; border-radius: 10px; font-size: 20px; }
  .lb-note { font-size: 18px; }
}
`;

export default function Leaderboard() {
  const navigate = useNavigate();
  useGrassBackground(0.62);

  const { session } = useSession();
  const [rows, setRows] = useState([]);
  const [state, setState] = useState('loading');

  useEffect(() => {
    if (!session?.user) {
      setRows([]);
      setState('empty');
      return undefined;
    }
    let active = true;
    setState('loading');
    fetchLeaderboard()
      .then((data) => {
        if (!active) return;
        setRows(data);
        setState('ready');
      })
      .catch(() => {
        if (active) setState('error');
      });
    return () => {
      active = false;
    };
  }, [session?.user?.id]);

  const meId = session?.user?.id;

  return (
    <main className="app lb" style={{ background: 'transparent' }}>
      <style>{STYLES}</style>

      <header className="lb-head">
        <button className="lb-back" onClick={() => navigate('/start')} aria-label="Back">
          <svg viewBox="0 0 48 48"><circle cx="24" cy="24" r="21" /><path d="M34 24H15M23 15l-9 9 9 9" /></svg>
        </button>
        <h1>Leaderboard</h1>
      </header>

      <div className="lb-cols">
        <span>Rank</span>
        <span>Name</span>
        <span>Wins</span>
      </div>

      {state === 'loading' && <p className="lb-note">Loading…</p>}
      {state === 'error' && <p className="lb-note">Could not load the leaderboard.</p>}
      {state === 'empty' && <p className="lb-note">No finished matches yet.</p>}
      {state === 'ready' && rows.length === 0 && <p className="lb-note">No finished matches yet.</p>}

      <div className="lb-body">
        {rows.map((r) => (
          <div className={`lb-row${r.user_id === meId ? ' me' : ''}`} key={r.user_id}>
            <span className={`lb-rank${MEDALS[r.rank] ? ' medal' : ''}`}>{MEDALS[r.rank] || r.rank}</span>
            <div className="lb-name-cell">
              <span className="lb-name">{r.username || 'Player'}</span>
            </div>
            <span className="lb-wins">{r.wins}</span>
          </div>
        ))}
      </div>
    </main>
  );
}
