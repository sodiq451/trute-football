# Trute Online - Backend Specification

Version: 1.0 (2026-12-20)
Status: Reverse-engineered from the current Supabase/PostgreSQL implementation.

This document describes the complete backend contract needed to rebuild or
replace the current backend for the Trute Online frontend. The app is a 1v1
football-auction game: two managers join a room, take turns bidding on players,
build a 4-3-3 squad, and receive a deterministic match result.

The current implementation is Supabase (PostgreSQL + Auth + Realtime + RPC).
A custom backend only needs to preserve the API behavior, authorization rules,
and data invariants below.

---

## 1. Architecture summary

- Client: React/Vite single-page app.
- Auth: Supabase Auth (email/password and Google OAuth). All API calls carry a
  bearer JWT. PostgreSQL RLS uses `auth.uid()`.
- Database: PostgreSQL schema `public`.
- Server logic: PostgreSQL `SECURITY DEFINER` RPC functions. The client never
  writes auction, budget, squad, result, or stats data directly.
- Realtime: Supabase Realtime postgres_changes on `rooms`, `room_players`,
  `room_auctions`, and `squad_players`. The client also polls as a fallback.
- Hidden data: `player_ratings` is never exposed to clients. It is only read by
  server-side functions that calculate match results.

Current client integration points:

| Client file | Backend usage |
| --- | --- |
| `src/lib/supabase.js` | Supabase client + auth session |
| `src/lib/auth.js` | sign up, sign in, Google OAuth, sign out, session |
| `src/lib/rooms.js` | room list/search/create/join/leave, lobby realtime |
| `src/lib/auction.js` | room state, auction actions, squad reads, game realtime |
| `src/lib/profile.js` | profile, my stats, leaderboard |

For a custom backend, either provide these exact RPC names through an adapter,
or replace these modules with REST/WebSocket calls that implement this contract.

---

## 2. Authentication contract

### 2.1 Current provider behavior

- Email/password sign-up with optional `username` in user metadata.
- Email/password sign-in.
- Google OAuth.
- Persistent session; auto refresh token.
- Session is exposed to the app; unauthenticated users are redirected to `/`.
- All game RPCs require an authenticated user. Unauthenticated calls fail with
  `Not authenticated`.

### 2.2 User profile creation

A profile row is created automatically after a new auth user is inserted.

Username fallback order:
1. `raw_user_meta_data.username`
2. `raw_user_meta_data.full_name`
3. `raw_user_meta_data.name`
4. Email local-part (before `@`)

The same behavior should exist in a custom backend (trigger or signup handler).

### 2.3 Custom backend auth requirements

- Accept a bearer token (JWT) on every protected endpoint.
- Resolve a stable `user_id` (UUID recommended) from the token.
- Store users in a table equivalent to `auth.users` or map auth provider IDs.
- Support Google OAuth redirect back to the frontend (`/start`).
- Support email/password sign-up and sign-in.
- Optional: password reset. The current frontend does not implement a password
  reset screen, so no reset API is required yet.

Recommended frontend redirect after auth: `/start`.

---

## 3. Data model

All IDs are UUIDs unless noted. All timestamps are UTC.

### 3.1 `profiles`

One row per user.

| Column | Type | Notes |
| --- | --- | --- |
| `id` | uuid PK | Same as auth user id. FK to auth users, cascade delete. |
| `username` | text | Display name. |
| `avatar_url` | text | Optional. |
| `games_played` | integer | Default 0. Legacy column; not authoritative. |
| `wins` | integer | Default 0. Legacy column; not authoritative. |
| `rank` | integer | Default 0. Legacy column; not authoritative. |
| `created_at` | timestamptz | Default now(). |
| `updated_at` | timestamptz | Auto-updated by trigger. |

Authoritative stats come from `get_my_stats()` / `get_leaderboard()`, which
derive values from match results.

### 3.2 `rooms`

| Column | Type | Notes |
| --- | --- | --- |
| `id` | uuid PK | Default `gen_random_uuid()`. |
| `code` | text unique not null | 5 chars from `ABCDEFGHJKLMNPQRSTUVWXYZ23456789`. |
| `name` | text not null | Room name. |
| `host_id` | uuid not null | FK auth users, cascade delete. |
| `max_players` | integer not null default 6 | Check 2..10. `create_room` always forces 2. |
| `is_private` | boolean not null default false | Private rooms excluded from public lobby list. |
| `status` | text not null default `waiting` | `waiting` / `playing` / `finished`. |
| `created_at` | timestamptz | Default now(). |
| `updated_at` | timestamptz | Auto-updated by trigger. |

Public lobby query: `status = 'waiting'`, `is_private = false`, order by
`created_at desc`, limit 50, and exclude rooms whose member count >= max.

### 3.3 `room_players`

| Column | Type | Notes |
| --- | --- | --- |
| `room_id` | uuid | FK rooms, cascade delete. |
| `user_id` | uuid | FK auth users, cascade delete. |
| `joined_at` | timestamptz | Default now(). Used for ordering/home/away. |
| `budget` | integer not null default 50 | Check `>= 0`. Currency in millions. |

Primary key: `(room_id, user_id)`.

### 3.4 `players`

Public player catalogue.

| Column | Type | Notes |
| --- | --- | --- |
| `id` | uuid PK | Default `gen_random_uuid()`. |
| `slug` | text unique not null | Stable identifier. |
| `full_name` | text not null | Full player name. |
| `display_name` | text not null | Short name shown in UI. |
| `club` | text not null | Club name. |
| `positions` | text[] not null | Values include GK, LB, CB, RB, CDM, CM, CAM, LM, RM, LW, RW, CF. |
| `starting_price` | integer not null | Check `> 0`. Current game sets all to 1. |
| `created_at` | timestamptz | Default now(). |

Index: GIN on `positions`.

Seed data: 112 unique players, 10 players per position code (some players have multiple positions). Ratings are stored separately.

### 3.5 `player_ratings` (hidden)

| Column | Type | Notes |
| --- | --- | --- |
| `player_id` | uuid PK | FK players, cascade delete. |
| `rating` | numeric(3,1) not null | Check 0..10. |

No client role can select this table. Only `SECURITY DEFINER` server functions
may read it. A custom backend must enforce the same secrecy.

### 3.6 `room_auctions`

One auction lot per player per room.

| Column | Type | Notes |
| --- | --- | --- |
| `id` | uuid PK | Default `gen_random_uuid()`. |
| `room_id` | uuid not null | FK rooms, cascade delete. |
| `player_id` | uuid not null | FK players, cascade delete. |
| `status` | text not null default `active` | `active` / `sold` / `unsold`. |
| `current_bid` | integer not null default 0 | Check `>= 0`. |
| `current_bidder` | uuid | FK auth users, set null on delete. |
| `turn_user_id` | uuid | FK auth users, set null on delete. Whose turn it is. |
| `started_at` | timestamptz | Default now(). |
| `ends_at` | timestamptz not null | Turn deadline (15 seconds). |
| `ended_at` | timestamptz | Set when sold/unsold. |

Constraints:
- Unique `(room_id, player_id)` - a player can only be auctioned once per room.
- Partial unique index: at most one `active` auction per room.
- Index `(room_id, started_at desc)`.

### 3.7 `room_bids` (server-only audit trail)

| Column | Type | Notes |
| --- | --- | --- |
| `id` | uuid PK | Default `gen_random_uuid()`. |
| `auction_id` | uuid not null | FK room_auctions, cascade delete. |
| `room_id` | uuid not null | FK rooms, cascade delete. |
| `user_id` | uuid not null | FK auth users, cascade delete. |
| `amount` | integer not null | Check `> 0`. |
| `created_at` | timestamptz | Default now(). |

Not exposed to clients. Useful for auditing and reconnect/debugging.

### 3.8 `squad_players`

Players signed by a manager in a room.

| Column | Type | Notes |
| --- | --- | --- |
| `id` | uuid PK | Default `gen_random_uuid()`. |
| `room_id` | uuid not null | FK rooms, cascade delete. |
| `player_id` | uuid not null | FK players, cascade delete. |
| `user_id` | uuid not null | FK auth users, cascade delete. |
| `price_paid` | integer not null | Check `> 0`. |
| `assigned_slot` | text | Null or one of the 11 slot codes. |
| `won_at` | timestamptz | Default now(). |

Slot codes: `gk`, `lb`, `cb1`, `cb2`, `rb`, `cm1`, `cm2`, `cm3`, `lw`, `cf`,
`rw`.

Constraints:
- Unique `(room_id, player_id)` - player cannot be signed twice in a room.
- Unique `(room_id, user_id, assigned_slot)` - one player per slot.
- Index `(room_id, user_id)`.

### 3.9 `room_results`

One result per finished room. Same result served to both managers.

| Column | Type | Notes |
| --- | --- | --- |
| `room_id` | uuid PK | FK rooms, cascade delete. One result per room. |
| `home_user_id` | uuid not null | Earliest joined member. No FK (kept for history). |
| `away_user_id` | uuid not null | Other member. |
| `home_score` | integer not null | |
| `away_score` | integer not null | |
| `home_scorers` | jsonb not null default `[]` | Array of `{name, minute}`. |
| `away_scorers` | jsonb not null default `[]` | Array of `{name, minute}`. |
| `home_rating` | numeric(3,1) | Overall average squad rating. Nullable. |
| `away_rating` | numeric(3,1) | Overall average squad rating. Nullable. |
| `commentary` | text not null default `''` | Match summary. |
| `created_at` | timestamptz | Default now(). |

Not directly readable by clients; accessed via `get_match_result`.

### 3.10 `match_history`

Archive of results from previous games in the same room (created by rematch).

| Column | Type | Notes |
| --- | --- | --- |
| `id` | uuid PK | Default `gen_random_uuid()`. |
| `room_id` | uuid not null | No FK; history survives room deletion. |
| `home_user_id` | uuid not null | |
| `away_user_id` | uuid not null | |
| `home_score` | integer not null | |
| `away_score` | integer not null | |
| `home_scorers` | jsonb not null default `[]` | |
| `away_scorers` | jsonb not null default `[]` | |
| `commentary` | text not null default `''` | |
| `created_at` | timestamptz | Copied from the archived `room_results` row. |

No rating columns are archived. Stats and leaderboard only need scores.

---

## 4. Authorization and visibility

### 4.1 Client-visible tables

| Table | Read | Write |
| --- | --- | --- |
| `profiles` | Everyone | User may insert/update own row only. |
| `rooms` | Everyone | Host may insert own room; host may update own room. |
| `room_players` | Everyone | Authenticated user may insert self only while room is `waiting`; delete self only while room is `waiting`. |
| `players` | Everyone | No client writes. |
| `player_ratings` | Nobody (client roles) | No client writes. |
| `room_auctions` | Members of the room only | No client writes. |
| `squad_players` | Members of the room only | No client writes. |
| `room_bids` | Nobody | No client writes. |
| `room_results` | Nobody directly | No client writes. |
| `match_history` | Nobody | No client writes. |

All writes to auctions, budgets, squads, results, and history must happen inside
trusted server functions.

### 4.2 Function access

- Client-facing RPCs granted to `authenticated`:
  `create_room`, `join_room_by_code`, `get_room_state`, `start_next_auction`,
  `place_bid`, `pass_auction`, `finalize_auction`, `assign_squad_player`,
  `get_match_result`, `reset_room`, `get_my_stats`, `get_leaderboard`.
- `generate_room_code` is also executable by `authenticated` in the current
  database, but the client does not call it directly.
- Server-only by convention / revoked from client roles:
  `auction_award`, `trute_player_fits`, `trute_scorers`, `trute_rand01`,
  `trute_starting_price`. `auction_slot_order`, `auction_slot_eligible`,
  `handle_new_user`, and `touch_updated_at` are helper functions that the client
  never calls.

`SECURITY DEFINER` functions run with elevated privileges. They must always
validate `auth.uid()` and membership themselves.

---

## 5. Game rules (must be preserved)

- Game mode: exactly 2 managers per room.
- Budget: 50 per manager per room.
- Opening price: 1 (all players have `starting_price = 1`).
- Minimum bid increment: 1; a bid must be `>= max(1, current_bid + 1)`.
- Turn length: 15 seconds. Every accepted bid resets the deadline to
  `now() + 15 seconds` and passes the turn to the opponent.
- Turn order: alternates. The first bidder of a lot is selected by
  `lot_index % member_count`, ordered by `joined_at, user_id`.
- Bid restrictions:
  - Bidder must be a room member.
  - Bidder must be the current `turn_user_id`.
  - Bidder cannot already be the highest bidder.
  - Bid cannot exceed the bidder's remaining budget.
  - Bidder's squad must have fewer than 11 players.
  - Bidder must still be able to field the player in an empty eligible slot.
- Let go (pass): the current bidder wins at the current bid, or if there is no
  bid, the opponent signs the player for 1.
- Timeout: treated as let go. Any member can call `finalize_auction` after the
  deadline.
- Signing:
  - Winner's budget is reduced by the final price.
  - Player is inserted into `squad_players` and auto-assigned to the first
    eligible empty slot. If no eligible slot exists, any empty slot is used.
  - If the intended winner cannot sign (budget, squad size, or position), the
    server tries the other manager. If the other manager can sign, the player
    goes to them at `min(price, their budget)`. If nobody can sign, the lot is
    `unsold`.
- Auction completion:
  - A lot is never re-auctioned.
  - The game ends when both squads have 11 players, or when no remaining player
    can be fielded by at least one manager.
  - `rooms.status` becomes `finished`.

### 5.1 Slot eligibility

| Slot | Eligible positions |
| --- | --- |
| `gk` | GK |
| `lb` | LB |
| `cb1` | CB |
| `cb2` | CB |
| `rb` | RB |
| `cm1` | CDM, CM |
| `cm2` | CM, CAM |
| `cm3` | CDM, CM, CAM |
| `lw` | LW, LM |
| `cf` | CF |
| `rw` | RW, RM |

`trute_player_fits(room, user, player)` is true when at least one empty slot
exists whose eligible positions intersect the player's positions.

---

## 6. API / RPC contract

All functions require authentication unless noted. Errors are raised as
PostgreSQL exceptions and surfaced to the client as error messages.

### 6.1 `create_room`

Signature:

```
create_room(p_name text, p_max_players integer = 2, p_is_private boolean = false)
  -> rooms row
```

Behavior:
- Requires auth.
- Trims `p_name`; empty name becomes `Room`.
- Forces `max_players = 2` (the parameter is accepted but ignored).
- Generates a unique 5-character code.
- Inserts the room with `status = 'waiting'`.
- Adds the caller to `room_players`.
- Returns the full room row.

Errors: `Not authenticated`.

### 6.2 `join_room_by_code`

Signature:

```
join_room_by_code(p_code text) -> rooms row
```

Behavior:
- Requires auth.
- Normalizes code with `upper(trim(p_code))`.
- If caller is already a member, returns the room unchanged.
- Rejects rooms whose status is not `waiting`.
- Rejects if member count >= `max_players`.
- Inserts membership and returns the room row.

Errors: `Not authenticated`, `Room not found`, `Room is not accepting players`,
`Room is full`.

### 6.3 `get_room_state`

Signature:

```
get_room_state(p_code text) -> jsonb
```

Requires auth and room membership. This is the main game-state read.

Response shape:

```json
{
  "server_now": "2026-12-20T12:00:00Z",
  "room": {
    "id": "uuid",
    "code": "ABCDE",
    "name": "Room name",
    "host_id": "uuid",
    "status": "waiting | playing | finished",
    "max_players": 2
  },
  "me": { "user_id": "uuid", "budget": 50 },
  "members": [
    {
      "user_id": "uuid",
      "username": "Player",
      "budget": 50,
      "squad_count": 0,
      "is_host": true,
      "is_me": true
    }
  ],
  "active_auction": {
    "id": "uuid",
    "player": {
      "id": "uuid",
      "display_name": "Player",
      "club": "Club",
      "positions": ["CF"],
      "starting_price": 1
    },
    "current_bid": 0,
    "current_bidder": null,
    "current_bidder_name": null,
    "turn_user_id": "uuid",
    "turn_user_name": "Player",
    "started_at": "timestamp",
    "ends_at": "timestamp"
  },
  "last_auction": {
    "id": "uuid",
    "status": "sold | unsold",
    "player": {
      "id": "uuid",
      "display_name": "Player",
      "club": "Club",
      "positions": ["CF"],
      "starting_price": 1
    },
    "current_bid": 5,
    "current_bidder": "uuid",
    "current_bidder_name": "Player",
    "ended_at": "timestamp"
  },
  "squad": [
    {
      "id": "uuid",
      "player_id": "uuid",
      "display_name": "Player",
      "club": "Club",
      "positions": ["CF"],
      "price_paid": 5,
      "assigned_slot": "cf",
      "won_at": "timestamp"
    }
  ],
  "auctioned_count": 12,
  "total_players": 112
}
```

`active_auction` and `last_auction` are `null` when absent. `last_auction` is
the most recently ended lot. `members` is ordered by `joined_at`. `squad` is
ordered by `won_at`.

Errors: `Not authenticated`, `Room not found`, `You are not in this room`.

### 6.4 `start_next_auction`

Signature:

```
start_next_auction(p_room_id uuid) -> jsonb
```

Requires auth and room membership. Serializes on the room row (`FOR UPDATE`).

Behavior:
- If room is `finished`: return `{"status":"finished"}`.
- If an active lot exists:
  - Before `ends_at`: return `{"status":"active","auction_id":...}`.
  - At/after `ends_at`: finalize it and return
    `{"status":"finalized","auction_id":...}`.
- Otherwise:
  - Requires exactly 2 members. Fewer: `Waiting for an opponent to join`.
    More: `This game is for 2 players`.
  - If both squads already have 11: mark room finished, return
    `{"status":"finished"}`.
  - Pick a random un-auctioned player that at least one member can field.
  - If none exists: mark room finished, return `{"status":"finished"}`.
  - Choose the first bidder by alternating lot index.
  - Insert active lot with `current_bid = 0`, `current_bidder = null`,
    `turn_user_id = starter`, `ends_at = now() + 15 seconds`.
  - If room was `waiting`, set it to `playing`.
  - Return:
    ```json
    { "status": "active", "auction_id": "uuid", "turn_user_id": "uuid" }
    ```

Errors: `Not authenticated`, `Room not found`, `You are not in this room`,
`Waiting for an opponent to join`, `This game is for 2 players`.

### 6.5 `place_bid`

Signature:

```
place_bid(p_auction_id uuid, p_amount integer) -> jsonb
```

Requires auth. Locks the auction row and the bidder's `room_players` row.

Validation order:
1. Amount is not null and > 0.
2. Auction exists.
3. Auction is active.
4. Caller is `turn_user_id` (`It is not your turn`).
5. Deadline has not passed (`Turn has expired`).
6. Caller is a room member.
7. Amount >= `max(1, current_bid + 1)`.
8. Amount <= caller budget.
9. Caller is not already the highest bidder.
10. Caller's squad has fewer than 11 players.
11. Caller can field the player (`trute_player_fits`).
12. Opponent exists.

Side effects:
- Updates bid, bidder, turn to the opponent, and deadline to `now() + 15s`.
- Inserts a `room_bids` audit row.

Response:

```json
{
  "auction_id": "uuid",
  "current_bid": 7,
  "current_bidder": "uuid",
  "current_bidder_name": "Player",
  "turn_user_id": "uuid",
  "ends_at": "timestamp"
}
```

Errors include: `Not authenticated`, `Invalid bid`, `Auction not found`,
`Auction is not active`, `It is not your turn`, `Turn has expired`,
`You are not in this room`, `Bid must be at least N`, `Not enough budget`,
`You already hold the highest bid`, `Your squad is full`,
`You already have this position filled`, `Opponent not found`.

### 6.6 `pass_auction`

Signature:

```
pass_auction(p_auction_id uuid) -> jsonb
```

Requires auth. Caller must be the current turn holder.

Behavior:
- If auction is not active: return
  `{"status":"<existing>","auction_id":"...","already":true}`.
- Winner:
  - If `current_bidder` exists and is not the caller: current bidder.
  - Otherwise: the other member (ordered by `joined_at, user_id`).
- Award at `max(1, current_bid)` via `auction_award`.
- Response is the `auction_award` response.

Errors: `Not authenticated`, `Auction not found`, `It is not your turn`.

### 6.7 `finalize_auction`

Signature:

```
finalize_auction(p_auction_id uuid) -> jsonb
```

Requires auth and membership. Only succeeds at/after `ends_at`.

Behavior:
- If not active: return `{"status":"<existing>","auction_id":"...","already":true}`.
- Winner: current bidder if present; otherwise the other member, excluding the
  timed-out turn holder.
- Award at `max(1, current_bid)`.
- Response is the `auction_award` response.

Errors: `Not authenticated`, `Auction not found`, `You are not in this room`,
`Auction has not ended yet`.

### 6.8 `auction_award` (internal)

Signature:

```
auction_award(p_auction_id uuid, p_winner uuid, p_price integer) -> jsonb
```

Not callable by clients. Used by pass/finalize.

Signing fallback order:
1. Intended winner, if member, budget >= price, squad < 11, and can field the
   player.
2. Other manager, if budget >= 1, squad < 11, and can field the player. Price
   becomes `min(price, other budget)`.
3. Intended winner out of position, if budget >= 1 and squad < 11. Price
   becomes `min(price, intended budget)`.
4. Otherwise unsold.

On sale:
- Deduct price from winner budget.
- Insert `squad_players` with `price_paid`.
- Auto-assign the first eligible empty slot; fall back to any empty slot.
- Mark lot `sold` with final bidder/price and clear `turn_user_id`.

Response (sold):

```json
{
  "status": "sold",
  "auction_id": "uuid",
  "player_id": "uuid",
  "winner": "uuid",
  "price": 5,
  "assigned_slot": "cf"
}
```

Response (unsold): `{"status":"unsold","auction_id":"uuid"}`.
If already ended: `{"status":"<existing>","auction_id":"uuid","already":true}`.

### 6.9 `assign_squad_player`

Signature:

```
assign_squad_player(p_squad_id uuid, p_slot text) -> jsonb
```

Requires auth. Caller must own the squad row.

Behavior:
- `p_slot = null` clears the slot.
- Otherwise slot must be a valid slot code, eligible for the player's positions,
  and not occupied by another player in the same room/manager squad.
- No room-status restriction.

Response: `{"id":"uuid","assigned_slot":"cf"}` or null slot.

Errors: `Not authenticated`, `Squad player not found`, `Not your player`,
`Invalid slot`, `Player cannot play in that slot`, `Slot is occupied`.

### 6.10 `get_match_result`

Signature:

```
get_match_result(p_code text) -> jsonb
```

Requires auth and room membership. Room must be `finished`.

If a result already exists, returns it. Otherwise generates and stores a
deterministic result (see section 7), then returns:

```json
{
  "room_id": "uuid",
  "home_user_id": "uuid",
  "away_user_id": "uuid",
  "home_name": "Player 1",
  "away_name": "Player 2",
  "home_score": 2,
  "away_score": 1,
  "home_scorers": [{ "name": "Player", "minute": 34 }],
  "away_scorers": [{ "name": "Player", "minute": 77 }],
  "home_rating": 8.4,
  "away_rating": 7.9,
  "commentary": "Match summary text",
  "created_at": "timestamp"
}
```

Errors: `Not authenticated`, `Room not found`, `You are not in this room`,
`The match has not ended yet`, `Opponent not found`.

### 6.11 `reset_room` (rematch)

Signature:

```
reset_room(p_code text) -> jsonb
```

Requires auth and membership. Locks the room row.

Behavior:
- If room status is not `finished`: return `{"status":"<current status>"}`
  without changing anything.
- Archive the room's `room_results` row into `match_history`.
- Delete `room_results`, `room_bids`, `room_auctions`, and `squad_players` for
  the room.
- Reset all member budgets to 50.
- Set room status to `waiting`.
- Return `{"status":"waiting"}`.

Errors: `Not authenticated`, `Room not found`, `You are not in this room`.

### 6.12 `get_my_stats`

Signature:

```
get_my_stats() -> jsonb
```

Returns:

```json
{ "played": 3, "wins": 2, "rank": 4 }
```

- `played` counts results in `room_results` plus `match_history`.
- `wins` counts matches where the user's side scored more.
- `rank` is the user's leaderboard position (1-based) among players with at
  least one match, ordered by wins desc, played desc, username asc. `0` if no
  matches.
- No explicit `auth.uid()` check; granted to `authenticated` only. If called
  without a user id, it returns zeros.

### 6.13 `get_leaderboard`

Signature:

```
get_leaderboard()
  -> table(rank int, user_id uuid, username text, wins int, played int)
```

- Includes `room_results` plus `match_history`.
- Only profiles with at least one match.
- Order: wins desc, played desc, username asc.
- Limit: 16.
- No explicit `auth.uid()` check; granted to `authenticated` only.

---

## 7. Match result generation

The result must be deterministic for a given room id, so both clients see the
same score and repeated calls do not change it.

### 7.1 Home and away

- Home: member with the earliest `joined_at` (tie-break `user_id`).
- Away: the other member.

### 7.2 Attack and defence strength

For each side, join `squad_players` to `players` and hidden `player_ratings`.

Per player, use the maximum weight among their positions.

Attack weights:

| Position | Weight |
| --- | --- |
| CF | 1.35 |
| LW / RW | 1.20 |
| CAM | 1.10 |
| LM / RM | 0.95 |
| CM | 0.75 |
| CDM | 0.45 |
| LB / RB | 0.35 |
| CB | 0.10 |
| other | 0.30 |

Defence weights:

| Position | Weight |
| --- | --- |
| GK | 1.60 |
| CB | 1.30 |
| LB / RB / CDM | 1.05 |
| CM | 0.65 |
| CAM | 0.30 |
| LM / RM | 0.45 |
| LW / RW | 0.25 |
| other | 0.10 |

Team attack = `sum(rating * attack_weight) / sum(attack_weight)`.
Team defence = `sum(rating * defence_weight) / sum(defence_weight)`.
Default to 5.0 if no players.

### 7.3 Expected goals

```
home_xg = clamp(1.30 * (home_attack / max(away_defence, 3.0))^2 * 1.06, 0.15, 4.5)
away_xg = clamp(1.30 * (away_attack / max(home_defence, 3.0))^2,      0.15, 4.5)
```

### 7.4 Score

Poisson sample using deterministic pseudo-random values derived from
`md5(room_id || ':hgoal:' || k)` and `md5(room_id || ':agoal:' || k)`, with a
maximum of 7 goals per side. Home has the small 1.06 multiplier above.

### 7.5 Scorers

For each goal, pick a scorer weighted by `position_attack_weight * rating`.
Goalkeepers have weight 0. Use seed `room_id || ':home'` or `:away`, with
`:scorer:N` and `:minute:N` suffixes. Minutes are 1..94. Sort scorers by minute.

Scorer weights:

| Position | Weight |
| --- | --- |
| CF | 1.35 |
| LW / RW | 1.20 |
| CAM | 1.10 |
| LM / RM | 0.95 |
| CM | 0.75 |
| CDM | 0.35 |
| LB / RB | 0.25 |
| CB | 0.12 |
| GK | 0.0 |
| other | 0.05 |

### 7.6 Ratings and commentary

- `home_rating` / `away_rating` = average hidden rating of signed players,
  rounded to one decimal.
- Commentary uses the top outfield player, top midfielder, top goalkeeper, and
  the highest scorer (or best outfielder if 0-0). Templates are chosen
  deterministically from the room id. Commentary strings are stored so both
  clients see identical text.

---

## 8. Realtime contract

The current client uses Supabase Realtime plus polling.

Lobby:
- Subscribe to all changes on `rooms` and `room_players`.
- Poll `listRooms()` every 2 seconds as a fallback.

Game:
- Subscribe to changes on `room_auctions`, `squad_players`, `room_players`, and
  `rooms` filtered by room id.
- Poll `get_room_state()` every 1 second as a fallback.

A custom backend should expose equivalent push events (WebSocket/SSE) for:
- Room created/updated/removed.
- Membership joined/left.
- Auction started/updated/ended.
- Squad player added/updated.
- Room status changed.

Clients must tolerate out-of-order or duplicate events by refetching full room
state.

---

## 9. Recommended REST mapping

If replacing RPCs with REST, use these routes (or equivalent). All routes
require a bearer token unless noted.

| Method | Route | Replaces | Notes |
| --- | --- | --- | --- |
| POST | `/auth/signup` | Supabase signUp | Accepts email, password, username. |
| POST | `/auth/login` | Supabase signInWithPassword | Returns access token + user. |
| GET | `/auth/google` | Supabase OAuth | Redirect flow. |
| POST | `/auth/logout` | Supabase signOut | |
| GET | `/me` | profile fetch | Current user + profile. |
| PATCH | `/me` | profile update | Username/avatar only. |
| GET | `/rooms?status=waiting&public=true` | `listRooms` | Exclude full rooms. |
| GET | `/rooms/:code` | `findRoomByCode` | Room summary. |
| POST | `/rooms` | `create_room` | Body: name, isPrivate. Forces 2 players. |
| POST | `/rooms/join` | `join_room_by_code` | Body: code. |
| POST | `/rooms/:code/leave` | direct room_players delete | Only while waiting. |
| GET | `/rooms/:code/state` | `get_room_state` | Full game state. |
| POST | `/rooms/:id/start-auction` | `start_next_auction` | Host or any member. |
| POST | `/auctions/:id/bid` | `place_bid` | Body: amount. |
| POST | `/auctions/:id/pass` | `pass_auction` | |
| POST | `/auctions/:id/finalize` | `finalize_auction` | Safe to call repeatedly after timeout. |
| PATCH | `/squads/:squadId/slot` | `assign_squad_player` | Body: slot or null. |
| GET | `/rooms/:code/result` | `get_match_result` | Only when finished. |
| POST | `/rooms/:code/rematch` | `reset_room` | Archives result, resets room. |
| GET | `/me/stats` | `get_my_stats` | |
| GET | `/leaderboard` | `get_leaderboard` | Top 16. |

Suggested error mapping:
- 401: missing/invalid token.
- 403: not a room member / not the owner / not your turn.
- 404: room/auction/squad not found.
- 409: room not waiting, room full, auction not active, turn expired, slot
  occupied, bid too low, insufficient budget, squad full.
- 422: invalid amount/slot.
- 500: unexpected server error.

The frontend currently displays backend error messages directly, so returning
human-readable messages is preferred.

---

## 10. Transaction and concurrency requirements

A custom backend must enforce these invariants transactionally:

1. Only one active auction per room.
2. A player cannot appear in two auctions in the same room.
3. A player cannot be signed twice in the same room.
4. One player per squad slot.
5. Budget cannot go below 0.
6. Bid must be >= current bid + 1 and <= bidder budget.
7. Only the current turn holder can bid/pass.
8. Bid/pass/finalize must lock the auction row and relevant membership row.
9. `start_next_auction` must lock the room row.
10. `reset_room` must lock the room row and archive exactly once.
11. `get_match_result` must be idempotent per room.
12. Timestamps must come from the server, never the client.

Recommended database constraints/indexes:
- Unique `(room_id, player_id)` on `room_auctions`.
- Partial unique `(room_id)` on `room_auctions` where `status = 'active'`.
- Unique `(room_id, player_id)` and `(room_id, user_id, assigned_slot)` on
  `squad_players`.
- PK `room_id` on `room_results`.
- Indexes on `room_auctions(room_id, started_at desc)` and
  `squad_players(room_id, user_id)`.

---

## 11. Setup and migration baseline

Current schema is defined by these migrations, applied in order:

1. `0001_profiles.sql` - profiles, auto-create trigger.
2. `0002_rooms.sql` - rooms, room_players, RLS, create/join RPC, realtime.
3. `0003_players.sql` - players, hidden ratings, seed data.
4. `0004_auction.sql` - auctions, bids, squads, slots, initial game RPCs.
5. `0005_budget_50.sql` - budget default 50.
6. `0006_turn_auction.sql` - 1v1, turn-based bidding, $1 opening bids.
7. `0007_no_unassigned.sql` - auto-place signed players.
8. `0008_let_go_signs.sql` - let-go always signs when possible.
9. `0009_full_time.sql` - room_results, deterministic match result.
10. `0010_position_filter.sql` - only auction fieldable players.
11. `0011_realistic_result.sql` - realistic scorer weights.
12. `0012_commentary_separator.sql` - ASCII commentary separator.
13. `0013_team_rating.sql` - overall ratings on results.
14. `0014_rating_columns.sql` - rating columns cleanup.
15. `0015_player_stats.sql` - played/wins/rank.
16. `0016_leaderboard.sql` - top-16 leaderboard.
17. `0017_rematch.sql` - match history archive + room reset + stats union.

Seed requirements:
- 112 unique players with unique slugs, display names, clubs, positions.
- Starting price 1 for every player.
- Hidden ratings 2.0-9.9 (one decimal).
- 10 players per position code (GK, LB, CB, RB, CDM, CM, CAM, LM, LW, RM, RW,
  CF); some players have multiple positions.

---

## 12. Known implementation notes and gaps

- `profiles.games_played`, `wins`, and `rank` columns exist but are not kept in
  sync. Use `get_my_stats()` / `get_leaderboard()` as the source of truth.
- `starting_price` is currently always 1. `trute_starting_price()` is kept for
  compatibility but returns 1.
- `create_room` accepts `p_max_players` but always stores 2. The room table check
  still permits 2..10.
- There is no RPC for leaving a room. The client deletes its own
  `room_players` row directly, allowed only while the room is `waiting`.
- `match_history` does not store team ratings; only scores/scorers/commentary.
- `room_results` and `match_history` user ids have no foreign keys, so history
  survives account/room deletion.
- The client polls every 1 second during a game and every 2 seconds in the
  lobby, in addition to realtime. A custom backend can keep polling or replace
  it with push.
- No password-reset UI is currently implemented.
- No admin/moderation endpoints exist. Use a service-role/server-side admin path
  if needed.
- Ratings must never be returned by public player endpoints.

---

## 13. Core flows

### 13.1 Create and join

1. User A creates a room -> `waiting`, budget 50, member count 1.
2. User B joins by code -> `waiting`, budget 50, member count 2.
3. Either manager calls `start_next_auction`.
4. Server requires exactly 2 members, picks a player, sets `playing`.

### 13.2 Auction turn

1. Active lot has `turn_user_id`.
2. Current manager either bids (>= current + 1, <= budget, can field player) or
   passes.
3. Bid: budget not deducted yet; deadline resets; turn flips.
4. Pass: winner signs immediately at the current bid or 1.
5. Timeout: any member calls `finalize_auction`; treated as pass.
6. Signed player is inserted, budget deducted, slot auto-assigned.
7. Next `start_next_auction` creates the next lot.

### 13.3 Finish

1. When both squads have 11, or no remaining player is fieldable, room becomes
   `finished`.
2. Either manager opens the result; server generates/stores the deterministic
   result on first call.
3. Both managers see the same score, scorers, ratings, and commentary.

### 13.4 Rematch

1. From the score screen, a manager calls `reset_room`.
2. Result is archived into `match_history`.
3. Auctions, bids, squads, and current result are deleted.
4. Budgets return to 50; room returns to `waiting`.
5. Both managers remain in the room; the host starts the next auction.
6. Stats and leaderboard include archived matches.

---

## 14. Security checklist for a custom backend

- Never expose `player_ratings` or raw ratings in any response.
- Never trust client-supplied prices, winners, budgets, user ids, or timestamps.
- Derive the acting user from the token, not the request body.
- Verify room membership on every room-scoped endpoint.
- Verify turn ownership on bid/pass.
- Enforce all budget, squad-size, position, and uniqueness constraints in a
  transaction.
- Use row locks (`SELECT ... FOR UPDATE`) or equivalent on room, auction, and
  membership rows.
- Make `finalize_auction` and `reset_room` idempotent.
- Keep result generation deterministic per room id.
- Do not allow clients to read `room_bids`, `room_results`, or `match_history`
  directly.
- Serve stats and leaderboard through server-side aggregation only.
