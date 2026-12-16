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
