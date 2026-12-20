import { useState } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { isSupabaseConfigured } from './lib/supabase';
import { useSession } from './lib/auth';
import { useRooms, joinRoomByCode } from './lib/rooms';
import { useGrassBackground } from './utils';

// Demo rooms shown only until a Supabase project is connected.
const SAMPLE_ROOMS = [
  { code: 'AX101', name: 'Thunder Squad', players: 3, max: 6 },
  { code: 'BK202', name: 'Green Lightning', players: 5, max: 8 },
  { code: 'CM303', name: 'Night Owls', players: 2, max: 4 },
  { code: 'DR404', name: 'Fast & Friends', players: 4, max: 6 },
  { code: 'EL505', name: 'Lagos Legends', players: 1, max: 5 },
  { code: 'FT606', name: 'Quiz Masters', players: 6, max: 10 },
  { code: 'GH707', name: 'Weekend Vibes', players: 2, max: 6 },
  { code: 'HJ808', name: 'Pro League', players: 7, max: 8 },
];

const recordRecent = (room) => {
  try {
    const recent = JSON.parse(localStorage.getItem('recentRooms') || '[]');
    const next = [
      { code: room.code, name: room.name, gameType: room.gameType || 'football' },
      ...recent.filter((r) => r.code !== room.code),
    ].slice(0, 5);
    localStorage.setItem('recentRooms', JSON.stringify(next));
  } catch {
    /* storage unavailable */
  }
};

export default function Rooms() {
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const { session } = useSession();
  const { rooms, loading, error, refresh } = useRooms();
  const [query, setQuery] = useState(params.get('code') || '');
  const [joining, setJoining] = useState('');
  const [message, setMessage] = useState('');
  useGrassBackground(0.4);

  const allRooms = isSupabaseConfigured ? rooms : SAMPLE_ROOMS;

  const q = query.trim().toLowerCase();
  const filtered = allRooms.filter((r) => {
    if (r.isPrivate) return q === r.code.toLowerCase();
    return r.code.toLowerCase().includes(q) || r.name.toLowerCase().includes(q);
  });

  const isHost = (r) => r.host || (session?.user && r.hostId === session.user.id);

  const joinRoom = async (room) => {
    setMessage('');

    if (!isSupabaseConfigured) {
      recordRecent(room);
      setMessage(`Joining ${room.name} (${room.code})`);
      return;
    }

    if (!session?.user) {
      setMessage('Please log in to join a room.');
      return;
    }

    setJoining(room.code);
    try {
      const joined = await joinRoomByCode(room.code);
      recordRecent({ code: joined.code, name: joined.name, gameType: joined.game_type || 'football' });
      setMessage(`Joined ${joined.name} (${joined.code})`);
      refresh();
      navigate(`${joined.game_type === 'anime' ? '/anime-game' : '/game'}?code=${joined.code}`);
    } catch (err) {
      setMessage(err.message || 'Could not join room');
    } finally {
      setJoining('');
    }
  };

  // Submitting the search box joins an exact 5-character code, which also
  // covers private/unlisted rooms that aren't in the public list.
  const handleSearch = async (e) => {
    e.preventDefault();
    const code = query.trim().toUpperCase();
    if (!isSupabaseConfigured || code.length !== 5) return;

    if (!session?.user) {
      setMessage('Please log in to join a room.');
      return;
    }

    setJoining(code);
    setMessage('');
    try {
      const joined = await joinRoomByCode(code);
      recordRecent({ code: joined.code, name: joined.name, gameType: joined.game_type || 'football' });
      setQuery('');
      setMessage(`Joined ${joined.name} (${joined.code})`);
      refresh();
      navigate(`${joined.game_type === 'anime' ? '/anime-game' : '/game'}?code=${joined.code}`);
    } catch (err) {
      setMessage(err.message || 'Could not join room');
    } finally {
      setJoining('');
    }
  };

  return (
    <main className="app join-page" style={{ background: 'transparent' }}>
      <header className="join-head">
        <button className="join-back" onClick={() => navigate('/start')} aria-label="Back">
          <svg viewBox="0 0 24 24"><path d="M15 5l-7 7 7 7" /></svg>
        </button>
        <h2>Join Room</h2>
      </header>

      <form className="join-search" onSubmit={handleSearch}>
        <input
          type="text"
          placeholder="Enter Room Code"
          autoComplete="off"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
        />
        <button className="join-go" type="submit" aria-label="Search">
          <svg viewBox="0 0 24 24">
            <circle cx="12" cy="12" r="9" />
            <path d="M8.5 12h6M12 9l3 3-3 3" />
          </svg>
        </button>
      </form>

      <div className="join-line" />

      <section className="join-list-wrap">
        {message && <p className="join-msg">{message}</p>}
        {loading && allRooms.length === 0 && <p className="join-empty">Loading rooms…</p>}
        {error && <p className="join-empty">{error}</p>}
        {!loading && !error && filtered.length === 0 && (
          <p className="join-empty">No rooms found for that code.</p>
        )}
        <div className="join-list">
          {filtered.map((r) => (
            <div className="join-room" key={r.code} onClick={() => joinRoom(r)}>
              <div className="join-room-info">
                <h3>{r.name}</h3>
                <small>
                  Code: {r.code} • {r.players}/{r.max} Players{isHost(r) ? ' • Yours' : ''}
                </small>
              </div>
              <button className="join-btn" disabled={joining === r.code}>
                {joining === r.code ? '…' : 'Join'}
              </button>
            </div>
          ))}
        </div>
      </section>
    </main>
  );
}
