# Trute Football

A 1v1 turn-based football auction game built with React, Vite and Supabase.

## Features

- Host or join a room with a 5-character code.
- Alternate bids on players with a $50 budget; Let Go passes the player to your opponent.
- Position-aware squads and pitch (GK, DEF, MID, FWD), with a 10-second turn timer.
- Server-side full-time result generated from hidden player ratings: scoreline, scorers, team ratings and match commentary.
- Player stats (played, wins, leaderboard rank) and a global leaderboard.

## Setup

1. Install dependencies:

   ```bash
   npm install
   ```

2. Copy `.env.example` to `.env` and fill in your Supabase project values:

   ```bash
   VITE_SUPABASE_URL=https://your-project-ref.supabase.co
   VITE_SUPABASE_ANON_KEY=your-anon-public-key
   VITE_PUBLIC_FRONTEND_URL=https://your-app.vercel.app
   ```

   Only the Supabase URL and publishable/anon key belong in `.env`. Never put a `service_role` or secret key in a `VITE_` variable. Set `VITE_PUBLIC_FRONTEND_URL` to your deployed frontend URL so Google/email auth redirects land there (it falls back to the current origin when omitted), and add that URL to Supabase Auth redirect URLs.

3. Run the SQL migrations in `supabase/migrations/` (in order) inside the Supabase SQL Editor.

4. Start the dev server:

   ```bash
   npm run dev
   ```

## Scripts

- `npm run dev` - start the Vite dev server
- `npm run build` - production build
- `npm run lint` - run Oxlint
- `npm run preview` - preview the production build
