-- Daily Divot leaderboard database (Cloudflare D1 / SQLite).
CREATE TABLE IF NOT EXISTS players (
  id TEXT PRIMARY KEY,            -- public id, shown to friends' phones
  token_hash TEXT NOT NULL UNIQUE,-- SHA-256 of the secret the phone keeps
  name TEXT NOT NULL,
  code TEXT NOT NULL UNIQUE,      -- friend invite code, e.g. K7Q2MD
  created INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS friends (
  a TEXT NOT NULL, b TEXT NOT NULL, created INTEGER NOT NULL,
  PRIMARY KEY (a, b)              -- stored both ways
);
-- One row per hole played, with the shots that were replayed to check it.
CREATE TABLE IF NOT EXISTS holes (
  player TEXT NOT NULL, date TEXT NOT NULL, hole INTEGER NOT NULL,
  strokes INTEGER NOT NULL, shots TEXT NOT NULL, created INTEGER NOT NULL,
  PRIMARY KEY (player, date, hole)
);
-- Running total per player per day, for the leaderboard.
CREATE TABLE IF NOT EXISTS rounds (
  player TEXT NOT NULL, date TEXT NOT NULL,
  thru INTEGER NOT NULL, strokes INTEGER NOT NULL, to_par INTEGER NOT NULL, updated INTEGER NOT NULL,
  PRIMARY KEY (player, date)
);
CREATE INDEX IF NOT EXISTS rounds_by_day ON rounds (date, to_par);
-- Holes the server refused (replay mismatch, bad shots...), for troubleshooting missing scores.
CREATE TABLE IF NOT EXISTS refusals (
  player TEXT NOT NULL, date TEXT NOT NULL, hole INTEGER NOT NULL,
  status INTEGER NOT NULL, error TEXT NOT NULL, shots TEXT, created INTEGER NOT NULL
);
-- Friend challenges: two players, one world, the same 9 holes, 24 hours to play.
CREATE TABLE IF NOT EXISTS challenges (
  id TEXT PRIMARY KEY,
  from_player TEXT NOT NULL, to_player TEXT NOT NULL,
  world TEXT NOT NULL,              -- theme id, e.g. "links"
  date TEXT NOT NULL,               -- course day (sets greens), the challenger's local date
  created INTEGER NOT NULL, expires INTEGER NOT NULL,
  declined INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS challenges_from ON challenges (from_player, created);
CREATE INDEX IF NOT EXISTS challenges_to ON challenges (to_player, created);
-- Everyone in a challenge (group challenges have up to 7: the challenger and 6 friends).
-- Seat 0 is the challenger. Challenges made before groups have no rows here: from_player and
-- to_player still say who played them. to_player is the first friend picked, for older apps.
CREATE TABLE IF NOT EXISTS challenge_players (
  challenge TEXT NOT NULL, player TEXT NOT NULL, seat INTEGER NOT NULL,
  declined INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (challenge, player)
);
CREATE INDEX IF NOT EXISTS challenge_players_by_player ON challenge_players (player);
-- One row per challenge hole played, checked by replaying its shots like the daily holes.
CREATE TABLE IF NOT EXISTS challenge_holes (
  challenge TEXT NOT NULL, player TEXT NOT NULL, hole INTEGER NOT NULL,
  strokes INTEGER NOT NULL, shots TEXT NOT NULL, created INTEGER NOT NULL,
  PRIMARY KEY (challenge, player, hole)
);
-- Phones to notify: the push token Apple gives the app, and who uses that phone now.
CREATE TABLE IF NOT EXISTS devices (
  token TEXT PRIMARY KEY, player TEXT NOT NULL,
  sandbox INTEGER NOT NULL DEFAULT 0,   -- 1 for builds run from Xcode, 0 for TestFlight and the App Store
  tz INTEGER NOT NULL DEFAULT 0,        -- minutes ahead of UTC, so late reminders can arrive silently
  updated INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS devices_player ON devices (player, updated);
-- Challenge notifications already sent, so nobody gets the same one twice.
CREATE TABLE IF NOT EXISTS pushes (
  challenge TEXT NOT NULL, player TEXT NOT NULL, kind TEXT NOT NULL, created INTEGER NOT NULL,
  PRIMARY KEY (challenge, player, kind)
);
CREATE INDEX IF NOT EXISTS challenges_expires ON challenges (expires);
-- What Apple answered for each alert sent (200 = accepted for delivery), so we can tell whether alerts work.
CREATE TABLE IF NOT EXISTS push_log (
  created INTEGER NOT NULL, player TEXT NOT NULL, kind TEXT, challenge TEXT, status INTEGER NOT NULL, reason TEXT
);
-- Looks only: which golfer face each player picked (an id from the app's cast, e.g. "moe").
CREATE TABLE IF NOT EXISTS looks (
  player TEXT PRIMARY KEY, golfer TEXT
);
-- One row per player per day they used the app (Denver date, see ADMIN_TZ), for the private /admin page:
-- last opened, app build, and daily players. Written on any signed-in call; nothing else reads it.
CREATE TABLE IF NOT EXISTS visits (
  player TEXT NOT NULL, date TEXT NOT NULL, build INTEGER NOT NULL DEFAULT 0,
  first INTEGER NOT NULL, last INTEGER NOT NULL, calls INTEGER NOT NULL DEFAULT 1,
  PRIMARY KEY (player, date)
);
CREATE INDEX IF NOT EXISTS visits_by_day ON visits (date);
