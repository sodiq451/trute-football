import { Routes, Route } from 'react-router-dom';
import Login from './Login';
import StartGame from './StartGame';
import Rooms from './Rooms';
import Settings from './Settings';
import Leaderboard from './Leaderboard';
import Game from './Game';
import AnimeGame from './AnimeGame';
import BackgroundMusic from './BackgroundMusic';

export default function App() {
  return (
    <>
      <BackgroundMusic />
      <Routes>
        <Route path="/" element={<Login />} />
        <Route path="/start" element={<StartGame />} />
        <Route path="/rooms" element={<Rooms />} />
        <Route path="/settings" element={<Settings />} />
        <Route path="/leaderboard" element={<Leaderboard />} />
        <Route path="/game" element={<Game />} />
        <Route path="/anime-game" element={<AnimeGame />} />
      </Routes>
    </>
  );
}