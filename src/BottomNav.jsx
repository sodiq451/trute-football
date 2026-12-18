import { Link } from 'react-router-dom';

// Shared bottom bar. `active` is one of: 'home' | 'rooms' | 'host' | 'profile'
export default function BottomNav({ active }) {
  const cls = (key) => (active === key ? 'active' : '');

  return (
    <nav className="bottom-bar">
      <Link to="/start" className={cls('home')}>
        <svg viewBox="0 0 24 24"><path d="M3 11l9-8 9 8" /><path d="M5 10v10h5v-6h4v6h5V10" /></svg>
        Home
      </Link>
      <Link to="/rooms" className={cls('rooms')}>
        <svg viewBox="0 0 24 24"><rect x="3" y="4" width="18" height="6" rx="2" /><rect x="3" y="14" width="18" height="6" rx="2" /></svg>
        Rooms
      </Link>
      <Link to="/start?host=1" className={cls('host')}>
        <svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="9" /><path d="M12 8v8M8 12h8" /></svg>
        Host
      </Link>
      <Link to="/" className={cls('profile')}>
        <svg viewBox="0 0 24 24"><circle cx="12" cy="8" r="4" /><path d="M4 21c0-4.4 3.6-7 8-7s8 2.6 8 7" /></svg>
        Profile
      </Link>
    </nav>
  );
}