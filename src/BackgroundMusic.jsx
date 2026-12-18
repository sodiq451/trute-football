import { useEffect, useState } from 'react';
import { useLocation } from 'react-router-dom';
import { startMusic, stopMusic } from './lib/music';

export default function BackgroundMusic() {
  const { pathname } = useLocation();
  const [enteredHome, setEnteredHome] = useState(pathname === '/start');

  useEffect(() => {
    if (pathname === '/start') setEnteredHome(true);
  }, [pathname]);

  const shouldPlay = enteredHome && pathname !== '/';

  useEffect(() => {
    if (shouldPlay) startMusic();
    else stopMusic();
  }, [shouldPlay]);

  return null;
}
