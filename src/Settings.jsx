import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { write, getUsername, useGrassBackground } from './utils';
import { useSession, signOut } from './lib/auth';
import { useProfile, updateProfile } from './lib/profile';
import { useMusicMuted } from './lib/music';

const STYLES = `
.st { height: 100vh; position: relative; background: transparent; padding: 22px 20px 20px; overflow-y: auto; }
.st-back { background: none; border: none; padding: 0; width: 42px; height: 42px; cursor: pointer; display: block; }
.st-back svg { width: 42px; height: 42px; fill: none; stroke: #fff; stroke-width: 3.2; stroke-linecap: round; stroke-linejoin: round; }
.st h1 { font-size: 34px; font-weight: 700; letter-spacing: 1.5px; text-transform: uppercase; margin: 10px 0 22px; }
.st-label { font-size: 12px; font-weight: 600; letter-spacing: .5px; color: var(--green, #33c95b); text-transform: uppercase; margin: 18px 0 8px; }
.st-row { display: flex; align-items: center; justify-content: space-between; gap: 12px; width: 100%; min-height: 50px; padding: 0 12px;
  background: rgba(170,169,174,.93); color: #fff; border: none; border-radius: 8px; margin-bottom: 10px;
  font: 600 16px 'Jua', sans-serif; letter-spacing: .4px; text-transform: uppercase; text-align: left; text-shadow: 0 1px 2px rgba(0,0,0,.3); }
button.st-row { cursor: pointer; transition: filter .2s, transform .1s; }
button.st-row:hover { filter: brightness(1.08); }
button.st-row:active { transform: scale(.99); }
.st-row svg { width: 18px; height: 18px; fill: none; stroke: #fff; stroke-width: 2.6; stroke-linecap: round; stroke-linejoin: round; flex-shrink: 0; }
.st-toggle { font-size: 12px; font-weight: 700; letter-spacing: .5px; padding: 5px 12px; border-radius: 999px; background: var(--green, #33c95b); color: #06210f; text-transform: uppercase; }
.st-toggle.off { background: #5e5e63; color: #fff; }
.st-name { flex: 1; min-width: 0; max-width: 60%; background: none; border: none; outline: none; border-bottom: 2px solid #fff; color: #fff; text-align: right;
  font: 600 22px 'Jua', sans-serif; text-transform: none; padding: 0 2px; text-shadow: inherit; }

.st-overlay { position: absolute; inset: 0; background: rgba(0,0,0,.65); display: flex; align-items: flex-end; z-index: 10; }
.st-modal { width: 100%; background: #0d1017; border-top: 3px solid var(--green, #33c95b); border-radius: 22px 22px 0 0; padding: 24px 22px 28px; max-height: 90%; overflow-y: auto; animation: stUp .25s ease; }
@keyframes stUp { from { transform: translateY(40px); opacity: 0; } to { transform: none; opacity: 1; } }
.st-modal h3 { font-size: 20px; margin: 0 0 14px; }
.st-modal ol { padding-left: 20px; display: flex; flex-direction: column; gap: 10px; font-size: 14px; line-height: 1.5; color: #d6dae1; }
.st-close { display: flex; align-items: center; justify-content: center; width: 100%; height: 52px; margin-top: 22px; border: none; border-radius: 12px; background: var(--green, #33c95b); color: #06210f; font: 600 14px 'Jua', sans-serif; text-transform: uppercase; cursor: pointer; }

@media (min-width: 960px) {
  .st { max-width: 760px; width: 100%; margin: 0 auto; height: 100vh; padding: 36px 28px 32px; }
  .st-back { width: 50px; height: 50px; }
  .st-back svg { width: 50px; height: 50px; }
  .st h1 { font-size: 40px; margin: 14px 0 28px; }
  .st-label { font-size: 13px; margin: 24px 0 10px; }
  .st-row { min-height: 60px; padding: 0 18px; border-radius: 12px; margin-bottom: 12px; font-size: 18px; }
  .st-row svg { width: 22px; height: 22px; }
  .st-name { font-size: 26px; }
  .st-toggle { font-size: 14px; padding: 6px 14px; }
  .st-overlay { position: fixed; align-items: center; justify-content: center; padding: 24px; }
  .st-modal { width: 100%; max-width: 560px; border-radius: 18px; border-top-width: 4px; padding: 30px 34px 34px; max-height: 86vh; }
  .st-modal h3 { font-size: 24px; }
  .st-modal ol { font-size: 16px; gap: 12px; }
  .st-close { height: 56px; font-size: 16px; margin-top: 26px; }
}
`;

export default function Settings() {
  const navigate = useNavigate();
  useGrassBackground(0.55);

  const { session } = useSession();
  const { profile } = useProfile(session);
  const [musicMuted, setMusicMuted] = useMusicMuted();

  const [name, setName] = useState(getUsername);
  const [showHow, setShowHow] = useState(false);

  // Adopt the profile name once it loads from Supabase.
  useEffect(() => {
    if (profile?.username) setName(profile.username);
  }, [profile?.username]);

  const onNameChange = (e) => {
    const value = e.target.value;
    setName(value);
    if (value.trim()) write('username', value.trim());
  };

  // if the box is left empty, go back to the saved name
  const onNameBlur = () => {
    const value = name.trim();
    if (!value) {
      setName(getUsername());
      return;
    }
    write('username', value);
    if (session?.user) {
      updateProfile(session.user.id, { username: value }).catch(() => {});
    }
  };

  const logOut = async () => {
    try {
      await signOut();
    } catch {
      /* ignore */
    }
    navigate('/');
  };

  const topUp = () => {
    // TODO: connect your payment / top-up flow here
    alert('Top up is coming soon');
  };

  const chevron = (
    <svg viewBox="0 0 24 24"><path d="M9 5l7 7-7 7" /></svg>
  );

  return (
    <main className="app st" style={{ background: 'transparent' }}>
      <style>{STYLES}</style>

      <button className="st-back" onClick={() => navigate('/start')} aria-label="Back">
        <svg viewBox="0 0 48 48"><circle cx="24" cy="24" r="21" /><path d="M34 24H15M23 15l-9 9 9 9" /></svg>
      </button>

      <h1>Settings</h1>

      <div className="st-label">Account</div>
      <label className="st-row">
        <span>Game name</span>
        <input
          className="st-name"
          type="text"
          maxLength={16}
          value={name}
          onChange={onNameChange}
          onBlur={onNameBlur}
          aria-label="Game name"
        />
      </label>
      <button className="st-row" onClick={topUp}>
        <span>Top up</span>
        {chevron}
      </button>

      <div className="st-label">Audio</div>
      <button className="st-row" onClick={() => setMusicMuted(!musicMuted)} aria-pressed={!musicMuted}>
        <span>Background music</span>
        <span className={`st-toggle${musicMuted ? ' off' : ''}`}>{musicMuted ? 'Off' : 'On'}</span>
      </button>

      <div className="st-label">More</div>
      <button className="st-row" onClick={() => setShowHow(true)}>
        <span>How to play</span>
        {chevron}
      </button>
      {/* TODO: put your real support email in place of the example below */}
      <button className="st-row" onClick={() => { window.location.href = 'mailto:support@example.com'; }}>
        <span>Contact</span>
        {chevron}
      </button>

      {session?.user && (
        <>
          <div className="st-label">Session</div>
          <button className="st-row" onClick={logOut}>
            <span>Log out</span>
            {chevron}
          </button>
        </>
      )}

      {showHow && (
        <div className="st-overlay" onClick={() => setShowHow(false)}>
          <div className="st-modal" onClick={(e) => e.stopPropagation()}>
            <h3>How to play</h3>
            <ol>
              <li>You and your opponent each start with $50 to spend on players.</li>
              <li>Players come up one at a time. Use the arrows to set your bid, then press Bid, or Let go to pass. You have 10 seconds each turn.</li>
              <li>Every player fits certain positions. Win players to fill all 11 spots on the pitch.</li>
              <li>When the auction ends, your squad plays your opponent's and the result is shown with the scorers.</li>
            </ol>
            <button className="st-close" onClick={() => setShowHow(false)}>Got it</button>
          </div>
        </div>
      )}
    </main>
  );
}