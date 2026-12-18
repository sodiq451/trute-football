import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import Logo from './Logo';
import { isSupabaseConfigured } from './lib/supabase';
import { signInWithEmail, signUpWithEmail, signInWithGoogle, resendSignupEmail, useSession } from './lib/auth';
import { useGrassBackground } from './utils';

export default function Login() {
  const navigate = useNavigate();
  useGrassBackground(0.45);
  const { session } = useSession();
  const [mode, setMode] = useState('login'); // login | signup
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [username, setUsername] = useState('');
  const [loading, setLoading] = useState(false);
  const [resending, setResending] = useState(false);
  const [showResend, setShowResend] = useState(false);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');

  // OAuth / email links can land on "/" (Site URL fallback) with a session in
  // the URL; supabase-js exchanges it, then send the player into the app.
  useEffect(() => {
    if (session) navigate('/start', { replace: true });
  }, [session, navigate]);

  const isSignup = mode === 'signup';

  // Demo mode is only for local preview; a deployed build must have Supabase env vars.
  const localDemo = () => ['localhost', '127.0.0.1'].includes(window.location.hostname);
  const configError =
    'Supabase is not configured on this deployment. Add VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY in Vercel, then redeploy.';

  const handleSubmit = async (e) => {
    e.preventDefault();
    setError('');
    setNotice('');

    // Before a Supabase project is connected, keep the app usable in demo mode.
    if (!isSupabaseConfigured) {
      if (localDemo()) {
        navigate('/start');
      } else {
        setError(configError);
      }
      return;
    }

    setLoading(true);
    try {
      if (isSignup) {
        const { session } = await signUpWithEmail(email, password, username.trim() || undefined);
        if (session) {
          navigate('/start');
        } else {
          setNotice('Account created. Check your inbox and spam folder for the confirmation link, then log in.');
          setShowResend(true);
          setMode('login');
        }
      } else {
        await signInWithEmail(email, password);
        navigate('/start');
      }
    } catch (err) {
      const msg = err.message || 'Something went wrong. Please try again.';
      if (/email not confirmed/i.test(msg)) {
        setError('Please confirm your email first. Open the link we emailed you, then log in.');
        setShowResend(true);
      } else if (/invalid login credentials/i.test(msg)) {
        setError('Invalid email or password. If you just signed up, confirm your email first — then try again.');
        setShowResend(true);
      } else {
        setError(msg);
      }
    } finally {
      setLoading(false);
    }
  };

  const handleResend = async () => {
    const target = email.trim();
    if (!target) {
      setError('Enter your email above first.');
      return;
    }
    setError('');
    setNotice('');
    setResending(true);
    try {
      await resendSignupEmail(target);
      setNotice(`Confirmation email sent to ${target}. Check your spam folder too.`);
    } catch (err) {
      setError(err.message || 'Could not resend the confirmation email.');
    } finally {
      setResending(false);
    }
  };

  const handleGoogle = async () => {
    setError('');
    if (!isSupabaseConfigured) {
      if (localDemo()) {
        navigate('/start');
      } else {
        setError(configError);
      }
      return;
    }
    try {
      await signInWithGoogle();
    } catch (err) {
      setError(err.message || 'Google sign-in failed.');
    }
  };

  const switchMode = (e) => {
    e.preventDefault();
    setMode(isSignup ? 'login' : 'signup');
    setError('');
    setNotice('');
    setShowResend(false);
  };

  return (
    <main className="app login" style={{ background: 'transparent' }}>
      <div className="login-brand">
        <h1>{isSignup ? 'Create Account' : 'Welcome Back'}</h1>
        <Logo className="logo-big" />
      </div>

      <div className="login-panel">
        <form onSubmit={handleSubmit}>
          {isSignup && (
            <label className="field">
              <svg viewBox="0 0 24 24"><circle cx="12" cy="8" r="4" /><path d="M4 21c0-4 3.6-7 8-7s8 3 8 7" /></svg>
              <input
                type="text"
                placeholder="Game Name"
                maxLength={16}
                value={username}
                onChange={(e) => setUsername(e.target.value)}
              />
            </label>
          )}

          <label className="field">
            <svg viewBox="0 0 24 24"><rect x="3" y="5" width="18" height="14" rx="2" /><path d="M3 7l9 6 9-6" /></svg>
            <input type="email" placeholder="Email ID" value={email} onChange={(e) => setEmail(e.target.value)} required />
          </label>

          <label className="field">
            <svg viewBox="0 0 24 24"><rect x="5" y="11" width="14" height="10" rx="2" /><path d="M8 11V8a4 4 0 018 0v3" /></svg>
            <input type="password" placeholder="Password" value={password} onChange={(e) => setPassword(e.target.value)} required minLength={6} />
          </label>

          {!isSignup && (
            <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
              <a href="#" className="forgot">Forget Password</a>
            </div>
          )}

          {error && <p className="form-error">{error}</p>}
          {notice && <p className="form-notice">{notice}</p>}
          {showResend && (
            <button
              type="button"
              className="resend-link"
              onClick={handleResend}
              disabled={resending || loading}
            >
              {resending ? 'Sending…' : 'Resend confirmation email'}
            </button>
          )}

          <button type="submit" className="btn btn-green" disabled={loading}>
            {loading ? 'Please wait…' : isSignup ? 'Sign Up' : 'Login'}
          </button>
        </form>

        <div className="or">OR</div>

        <button className="btn btn-dark" type="button" onClick={handleGoogle} disabled={loading}>
          <svg width="22" height="22" viewBox="0 0 48 48">
            <path fill="#EA4335" d="M24 9.5c3.5 0 6.6 1.2 9.1 3.6l6.8-6.8C35.8 2.4 30.3 0 24 0 14.6 0 6.5 5.4 2.6 13.2l7.9 6.1C12.4 13.6 17.7 9.5 24 9.5z" />
            <path fill="#4285F4" d="M46.5 24.5c0-1.6-.1-3.1-.4-4.5H24v9h12.7c-.6 3-2.3 5.5-4.8 7.2l7.5 5.8c4.4-4.1 7.1-10.1 7.1-17.5z" />
            <path fill="#FBBC05" d="M10.5 28.7a14.5 14.5 0 010-9.4l-7.9-6.1a24 24 0 000 21.6l7.9-6.1z" />
            <path fill="#34A853" d="M24 48c6.5 0 11.9-2.1 15.9-5.8l-7.5-5.8c-2.1 1.4-4.8 2.3-8.4 2.3-6.3 0-11.6-4.1-13.5-9.8l-7.9 6.1C6.5 42.6 14.6 48 24 48z" />
          </svg>
          Sign in with Google
        </button>

        <p className="signup">
          <a href="#" onClick={switchMode}>
            {isSignup ? 'Already have an account? Login' : "Don't have an account? Sign up"}
          </a>
        </p>
      </div>
    </main>
  );
}
