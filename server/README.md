# Daily Divot leaderboard server

A Cloudflare Worker with a D1 (SQLite) database. It keeps everyone's score on the daily course,
friend lists, and the leaderboard.

**Scores are checked.** The app posts each hole as its list of shots (`[club, power, yaw]`).
The server replays them with the game's own physics (`src/core.gen.js`, generated from
`tools/core.js`) and stores the score the replay gives, so a made-up score can't get on the board.
`test/replay.test.js` proves the replay matches DivotCore on 72 holes
(`Tests/DivotCoreTests/Fixtures/rounds.json`, written by the Swift tests).

**No sign-up.** A phone creates a player with a nickname and keeps the secret token it gets back
(in the Keychain). Friends are added with a 6-letter code or an invite link (`/f/CODE`).

## API

All `/v1` calls except creating a player need `Authorization: Bearer <token>`.

| Call | What it does |
| --- | --- |
| `POST /v1/players {name}` | New player. Returns `{id, token, name, code}`. |
| `GET /v1/me` / `PATCH /v1/me {name}` | Your profile and friends; rename. |
| `POST /v1/friends {code}` | Add a friend (both ways). `DELETE /v1/friends/:id` removes. |
| `PUT /v1/rounds/:date/:hole {shots, strokes?}` | Post hole 1-9 of a day's course, in order. Replayed before it counts. Returns the running total. |
| `GET /v1/leaderboard/:date?scope=friends\|all` | Ranked rows (`name, thru, strokes, toPar, done, me, friend, rank`) and `standing: {rank, of, ahead: {name, by}}` for the "3rd of 12, 1 behind Sam" line. |
| `GET /f/:code` | Invite web page with an "Open in Daily Divot" button (`dailydivot://friend/CODE`). |

`:date` is the player's local `YYYY-MM-DD`. Posting is open from yesterday to tomorrow in UTC, so
every time zone can play its own today.

## Run and test

Needs Node 22.19 or newer (Wrangler requires it; Node 23.3 fails with an undici zstd error).

```sh
cd server
npm install
npm test            # replay check + a full API run against a local database
npm run dev         # local server on http://localhost:8787
```

After changing the game's rules or physics: `npm run core`, then regenerate the round fixtures
with `DIVOT_WRITE_ROUNDS=1 swift test --filter ServerFixtureTests` and run `npm test`.

## Deploy (once)

```sh
npx wrangler login
npx wrangler d1 create daily-divot        # paste the database_id into wrangler.jsonc
npm run db:init
npm run deploy
```

Replaying a hole takes about 5 ms of CPU on average and occasionally up to ~30 ms. The Workers free
plan allows 10 ms per request but tolerates occasional overruns, and the app retries a post that gets
cut off (error 1102). If cut-offs become common, Workers Paid ($5 a month) with `limits.cpu_ms` fixes it.
