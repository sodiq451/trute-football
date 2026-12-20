# Trute Football

Trute Football is a competitive 1v1 turn-based football auction game. It allows two players to draft a squad of virtual players using a shared budget, then simulates a match based on the assembled teams. The project solves the problem of engaging remote multiplayer gaming by combining strategic resource management with real-time interaction and automated match simulation.

## System Architecture

The application follows a client-side rendered architecture powered by React, communicating directly with Supabase for authentication, real-time database subscriptions, and server-side logic execution.

```mermaid
flowchart LR
    Client["Web Client (React)"]
    Supabase["Supabase Backend"]
    DB[("PostgreSQL Database")]

    Client -- "Auth & Realtime" --> Supabase
    Supabase -- "Store & Query" --> DB

    style Client fill:#1e1b4b,stroke:#6366f1,stroke-width:2px,color:#fff
    style Supabase fill:#022c22,stroke:#10b981,stroke-width:2px,color:#fff
    style DB fill:#0f172a,stroke:#3b82f6,stroke-width:2px,color:#fff
```

## Features

### Real-Time Auction Drafting
Players take turns bidding on available footballers within a strict time limit. The system synchronizes bids, budget updates, and squad assignments instantly between both clients using Supabase Realtime subscriptions.

```mermaid
sequenceDiagram
    actor Player A
    participant Client as Web Client
    participant Supabase as Supabase API
    participant DB as Database

    Player A->>Client: Place Bid
    Client->>Supabase: Update Auction State
    Supabase->>DB: Write Bid Record
    DB->>Supabase: Confirm Write
    Supabase->>Client: Broadcast State Change
    Client->>Player A: Update UI & Timer
```

### Automated Match Simulation
Once the drafting phase concludes, the game engine calculates the match outcome. It uses hidden player ratings and positional data to generate a scoreline, identify scorers, and produce match commentary without requiring manual input from the users.

```mermaid
sequenceDiagram
    actor Host
    participant Client as Web Client
    participant Engine as Match Engine
    participant DB as Database

    Host->>Client: End Draft
    Client->>Engine: Request Result
    Engine->>DB: Fetch Squad Ratings
    DB->>Engine: Return Player Data
    Engine->>Engine: Simulate Match
    Engine->>DB: Save Match Result
    Engine->>Client: Return Scoreline
    Client->>Host: Display Final Score
```

### Global Leaderboard
The platform tracks user performance across all completed matches. It aggregates wins and games played to rank users globally, providing a competitive layer that persists beyond individual rooms.

## Installation

Follow these steps to set up the project locally:

*   Clone the repository:
    ```bash
    git clone https://github.com/sodiq451/trute-football.git
    ```

*   Navigate to the project directory:
    ```bash
    cd trute-football
    ```

*   Install the dependencies:
    ```bash
    npm install
    ```

*   Set up environment variables by copying the example file:
    ```bash
    cp .env.example .env
    ```

*   Fill in your Supabase credentials in the `.env` file:
    ```text
    VITE_SUPABASE_URL=https://your-project-ref.supabase.co
    VITE_SUPABASE_ANON_KEY=your-anon-public-key
    VITE_PUBLIC_FRONTEND_URL=http://localhost:5173
    ```

*   Run the SQL migrations found in `supabase/migrations/` in your Supabase SQL Editor.

*   Start the development server:
    ```bash
    npm run dev
    ```

## Usage

1.  **Account Creation**: Launch the app and sign up using an email address or Google authentication.
2.  **Hosting a Room**: Click "Host Room" on the dashboard. You can choose to make the room private, which requires opponents to enter a specific 5-character code.
3.  **Joining a Room**: Use the "Search Room" feature to browse public lobbies or enter a specific code to join a private match.
4.  **Drafting Phase**: Once two players are present, the host starts the auction. Take turns bidding on players. Each player has a specific position (GK, DEF, MID, FWD) and a starting price. You must fill all 11 slots in your squad.
5.  **Match Day**: After the draft, the game automatically simulates the match. View the final score, goal scorers, and match commentary.
6.  **Rematch**: Use the "Back to Game" button to reset the room and start a new draft with the same opponent.

## Technologies Used

| Technology | Description |
| :--- | :--- |
| [React](https://react.dev/) | Frontend library for building user interfaces |
| [Vite](https://vitejs.dev/) | Next-generation frontend tooling |
| [Supabase](https://supabase.com/) | Backend-as-a-Service for auth and database |
| [React Router](https://reactrouter.com/) | Declarative routing for React |
| [Oxlint](https://oxc.rs/) | High-performance JavaScript linter |

## Contributing

Contributions are welcome. Please read the [Contribution Guide](./CONTRIBUTING.md) for details on our code of conduct and the process for submitting pull requests.

## Author Info

*   **GitHub**: [sodiq451](https://github.com/sodiq451)