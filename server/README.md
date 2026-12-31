# Codebox Match Server

Persistent WebSocket game server for Codebox Engine multiplayer, built on
Cloudflare Workers + Durable Objects. One Durable Object instance owns one
match room and runs the authoritative 60 Hz timeline.

**Deployed Worker:** `https://codebox-match-server.csomeone301.workers.dev`  
**Health check:** `GET /health`  
**New match:** `POST /match/new`  
**WebSocket:** `GET /ws/match/<matchId>`

## R2 storage layout

Bucket: `codebox-engine` (binding `CODEBOX_R2`)

Use separate key prefixes rather than a shared root:

```text
catalog/          engine-index.json and signed catalogs
engines/          downloadable .cbe engine packs
mods/             imported / GameBanana mod files and caches
saves/            encrypted save backups
assets/           optional shared assets
temp/             expiring lobby uploads / staging
```

## Architecture

```text
Client ──WebSocket──> Worker /ws/match/:matchId
                         │  verifies Supabase JWT
                         ▼
                    MatchRoom Durable Object
                      ├─ 60 Hz tick loop
                      ├─ authoritative note windows / misses / health
                      ├─ lag grace window for late hits
                      ├─ disconnect AI + reconnect timeout
                      └─ final winner / results
```

Supabase handles auth, lobby rows, and persisted results. This server handles
the realtime match simulation and validation.

## Local setup

Requirements: Node.js 20+ and Wrangler.

```bash
cd server
npm install
npx wrangler dev
```

By default `ALLOW_DEV_AUTH = "true"` so you can test without Supabase:

```text
POST http://localhost:8787/match/new
GET  ws://localhost:8787/ws/match/<matchId>?token=dev-user-1&name=Player1
```

## Production setup

1. Create/choose a Supabase project and apply
   `supabase/migrations/001_multiplayer.sql`.
2. Set Worker secrets:

```bash
npx wrangler secret put SUPABASE_URL
npx wrangler secret put SUPABASE_ANON_KEY
```

3. Set `ALLOW_DEV_AUTH = "false"` in `wrangler.toml` or the dashboard.
4. Deploy:

```bash
npm run deploy
```

5. Point the Android client at the deployed Worker URL and obtain a Supabase
   access token for the WebSocket `token` query parameter or Authorization
   header.

## WebSocket protocol

Client -> Server:

```json
{"type":"join","role":"p1","displayName":"Player1","reconnectToken":"..."}
{"type":"ready","ready":true}
{"type":"start","config":{"songId":"bopeebo","difficulty":"hard","chartHash":"...","modProfileHash":"...","notes":[{"id":"n1","timeMs":1200,"side":"p1","lane":0}]},"countdownMs":3000}
{"type":"hit","noteId":"n1","lane":0,"seq":1,"hitTimeMs":1700000000000}
{"type":"ping","t":1700000000000}
```

Server -> Client:

```json
{"type":"welcome","matchId":"...","serverTimeMs":1700000000000}
{"type":"you_are","role":"p1","reconnectToken":"..."}
{"type":"room_state","phase":"waiting","players":{"p1":{...},"p2":null}}
{"type":"match_started","startAtMs":1700000003000,"noteCount":420}
{"type":"hit_confirmed","role":"p1","noteId":"n1","judgment":"sick","score":350}
{"type":"hit_rejected","noteId":"n1","reason":"outside_window"}
{"type":"note_missed","role":"p1","noteId":"n1","health":88}
{"type":"player_disconnected","role":"p2","reconnectWindowMs":25000}
{"type":"player_reconnected","role":"p2"}
{"type":"match_finished","winner":"p1","reason":"death","players":{...}}
```

## Authoritative 60 Hz rules

- `HIT_WINDOW_MS = 160` ms.
- A hit reported inside the window is accepted even if the packet arrives
  slightly late, up to `LATE_GRACE_MS = 450` ms after the note's window closes.
- A pending note is only marked missed after the grace deadline, so a lagging
  player's hit is not prematurely converted into a miss.
- `MAX_CLIENT_LAG_MS = 700` rejects absurdly old/future client timestamps.
- Missing a note costs 12 health. Health reaching 0 ends the match and the
  other player wins.
- Disconnect starts AI auto-hit for that side and a 25-second reconnect window.
  If the player does not return, the remaining player wins by forfeit.
- The 60 Hz tick loop lives inside the Durable Object and is the only writer
  of health, misses, deaths, and winners.
