// Daily Divot leaderboard server: a Cloudflare Worker with a D1 database.
// Players have a nickname and a secret token (no sign-up). Each hole is posted as the list of
// shots, replayed here with the game's own physics, and only the replayed score is stored.
import { replayHole, holeFor, dailyCourse, validShots, challengeCourse, worldExists, worldName, holeOf } from './replay.js';
import { pushReady, pushTo } from './push.js';
import { privacyPage } from './privacy.js';
import { image, SHOTS } from './assets.js';
import { adminPage, recordVisit } from './admin.js';

const CODE_CHARS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

export default {
  async fetch(req, env, ctx) {
    if (req.method === 'OPTIONS') return new Response(null, { headers: cors() });
    try {
      return await route(req, env, ctx);
    } catch (e) {
      if (e instanceof HttpError) return json({ error: e.message }, e.status);
      console.error(e);
      return json({ error: 'server error' }, 500);
    }
  },
  // Every half hour (see wrangler.jsonc): challenges about to run out, and ones that just did.
  async scheduled(event, env, ctx) { ctx.waitUntil(challengeTimers(env.DB, env)); },
};

class HttpError extends Error {
  constructor(status, message) { super(message); this.status = status; }
}
const fail = (status, message) => { throw new HttpError(status, message); };

/** Oldest app build that may post scores (wrangler var MIN_BUILD, e.g. 202612200900; 0 = any). */
const minBuild = env => Number(env.MIN_BUILD) || 0;
/**
 * Refuses a score from an app older than MIN_BUILD. Apps send their build number in X-Dimple-Build:
 * every archived build, TestFlight or App Store, is stamped with the UTC time it was built
 * (yyyyMMddHHmm), so newer is bigger. Builds from before this check send none, so they count as too old
 * once MIN_BUILD is set. Debug builds run from Xcode send X-Dimple-Dev: 1 and are never too old; a small
 * build number alone no longer exempts an app, so a release build that missed its stamp is still checked.
 * Raise MIN_BUILD whenever a course or physics change means an older app would play a different course
 * than the server replays.
 */
function tooOld(req, env) {
  const min = minBuild(env);
  if (!min) return;
  if (req.headers.get('X-Dimple-Dev') === '1') return;
  const b = Number(req.headers.get('X-Dimple-Build')) || 0;
  if (b < min) fail(426, 'Update Dimple to post scores');
}

async function route(req, env, ctx) {
  const url = new URL(req.url);
  const p = url.pathname.split('/').filter(Boolean);
  const m = req.method;
  const db = env.DB;

  // www.dailydimple.com -> dailydimple.com, so links always show one address.
  if (url.hostname === 'www.dailydimple.com') {
    url.hostname = 'dailydimple.com';
    return Response.redirect(url.toString(), 301);
  }
  // The home page: browsers get the Dimple page (same as /get), anything else the old health check.
  if (m === 'GET' && p.length === 0) {
    if ((req.headers.get('accept') || '').includes('text/html')) return invitePage(db, '', url.origin);
    return json({ ok: true, game: 'Dimple' });
  }
  if (m === 'GET' && p[0] === 'f' && p.length === 2) return invitePage(db, p[1], url.origin);
  if (m === 'GET' && p[0] === 'privacy' && p.length === 1) return privacyPage();
  if (m === 'GET' && p[0] === 'img' && p.length === 2) return image(p[1]);
  if (m === 'GET' && p[0] === 'get' && p.length === 1) return invitePage(db, '', url.origin);
  // Blake's private page: every player, usage and downloads (password in the secret ADMIN_PASSWORD).
  if (m === 'GET' && p[0] === 'admin' && p.length === 1) return adminPage(req, env);
  if (p[0] !== 'v1') fail(404, 'not found');

  if (m === 'POST' && p[1] === 'players' && p.length === 2) {
    const body = await readJson(req);
    const player = await createPlayer(db, cleanName(body.name));
    ctx.waitUntil(recordVisit(db, env, player.id, req.headers.get('X-Dimple-Build')));
    return json(player, 201);
  }

  // Which builds may still post scores: GET /v1/app {minBuild}. Older apps show "Update Dimple".
  if (m === 'GET' && p[1] === 'app' && p.length === 2) return json({ minBuild: minBuild(env) });

  const me = await auth(req, db);
  // For the /admin page: who used the app today, and which build. Runs after the answer is sent.
  ctx.waitUntil(recordVisit(db, env, me.id, req.headers.get('X-Dimple-Build')));
  if (p[1] === 'me' && p.length === 2) {
    if (m === 'PATCH') {
      // Either or both: {name} renames, {golfer} picks the face shown next to my name (looks only).
      const body = await readJson(req);
      if (body.name !== undefined || body.golfer === undefined) {
        me.name = cleanName(body.name);
        await db.prepare('UPDATE players SET name = ? WHERE id = ?').bind(me.name, me.id).run();
      }
      if (body.golfer !== undefined) {
        me.golfer = cleanGolfer(body.golfer);
        await db.prepare('INSERT INTO looks (player, golfer) VALUES (?, ?) ON CONFLICT (player) DO UPDATE SET golfer = excluded.golfer')
          .bind(me.id, me.golfer).run();
      }
    } else if (m !== 'GET') fail(405, 'method not allowed');
    const friends = await friendList(db, me.id);
    return json({ id: me.id, name: me.name, code: me.code, golfer: me.golfer ?? null, friends });
  }

  // The phone's push token: POST /v1/devices {token, sandbox, tz}; DELETE /v1/devices/:token turns alerts off.
  if (p[1] === 'devices') {
    const token = s => (/^[0-9a-f]{64,200}$/i.test(String(s || '')) ? String(s).toLowerCase() : fail(400, 'bad device token'));
    if (m === 'POST' && p.length === 2) {
      const body = await readJson(req);
      const tz = Number.isInteger(body.tz) && Math.abs(body.tz) <= 14 * 60 ? body.tz : 0;
      await db.prepare(`INSERT INTO devices (token, player, sandbox, tz, updated) VALUES (?, ?, ?, ?, ?) ON CONFLICT (token) DO UPDATE
        SET player = excluded.player, sandbox = excluded.sandbox, tz = excluded.tz, updated = excluded.updated`)
        .bind(token(body.token), me.id, body.sandbox ? 1 : 0, tz, Date.now()).run();
      return json({ ok: true });
    }
    if (m === 'DELETE' && p.length === 3) {
      await db.prepare('DELETE FROM devices WHERE token = ? AND player = ?').bind(token(p[2]), me.id).run();
      return json({ ok: true });
    }
  }

  if (p[1] === 'friends') {
    if (m === 'POST' && p.length === 2) {
      const body = await readJson(req);
      // Add by friend code (typed or from an invite link) or by player id (from search or the board).
      let f;
      if (body.id) {
        f = await db.prepare('SELECT id, name FROM players WHERE id = ?').bind(String(body.id)).first();
        if (!f) fail(404, 'no such player');
      } else {
        const code = String(body.code || '').toUpperCase().replace(/[^A-Z0-9]/g, '');
        f = await db.prepare('SELECT id, name FROM players WHERE code = ?').bind(code).first();
        if (!f) fail(404, 'no player with that code');
      }
      if (f.id === me.id) fail(400, "that's your own code");
      const now = Date.now();
      await db.batch([
        db.prepare('INSERT OR IGNORE INTO friends (a, b, created) VALUES (?, ?, ?)').bind(me.id, f.id, now),
        db.prepare('INSERT OR IGNORE INTO friends (a, b, created) VALUES (?, ?, ?)').bind(f.id, me.id, now),
      ]);
      return json({ friend: { id: f.id, name: f.name } }, 201);
    }
    if (m === 'DELETE' && p.length === 3) {
      await db.prepare('DELETE FROM friends WHERE (a = ? AND b = ?) OR (a = ? AND b = ?)').bind(me.id, p[2], p[2], me.id).run();
      return json({ ok: true });
    }
  }

  // Find players by nickname: GET /v1/players?q=sam  (names first, then codes).
  if (m === 'GET' && p[1] === 'players' && p.length === 2) {
    const q = String(url.searchParams.get('q') || '').trim().slice(0, 16);
    if ([...q].length < 2) return json({ players: [] });
    const like = '%' + q.replace(/[\\%_]/g, c => '\\' + c) + '%';
    const { results } = await db.prepare(
      `SELECT p.id, p.name, EXISTS (SELECT 1 FROM friends f WHERE f.a = ? AND f.b = p.id) AS friend
       FROM players p WHERE p.id != ? AND (p.name LIKE ? ESCAPE '\\' OR p.code = ?)
       ORDER BY (lower(p.name) = lower(?)) DESC, (lower(p.name) LIKE lower(?) ESCAPE '\\') DESC, p.name LIMIT 20`)
      .bind(me.id, me.id, like, q.toUpperCase(), q, q.replace(/[\\%_]/g, c => '\\' + c) + '%').all();
    return json({ players: results.map(r => ({ id: r.id, name: r.name, friend: !!r.friend })) });
  }

  if (m === 'PUT' && p[1] === 'rounds' && p.length === 4) {
    const date = checkDate(p[2], false, env.OPEN_ALL_DAYS === '1');
    const hole = Number(p[3]);
    if (!Number.isInteger(hole) || hole < 1 || hole > 9) fail(400, 'hole must be 1-9');
    const body = await readJson(req);
    try {
      tooOld(req, env);
      return json(await postHole(db, me, date, hole, body));
    } catch (e) {
      // Keep a note of every refused hole, so a missing score can be explained later.
      if (e instanceof HttpError) {
        await db.prepare('INSERT INTO refusals (player, date, hole, status, error, shots, created) VALUES (?, ?, ?, ?, ?, ?, ?)')
          .bind(me.id, date, hole, e.status, e.message, JSON.stringify(body.shots ?? null).slice(0, 4000), Date.now()).run().catch(() => {});
      }
      throw e;
    }
  }

  // Friend challenges: POST /v1/challenges {to, world, date} (to: one friend's id, or a list of up
  // to 6 for a group); GET /v1/challenges; PUT /v1/challenges/:id/holes/:n {shots, strokes};
  // POST /v1/challenges/:id/decline; GET /v1/challenges/:id/holes/:n (everyone else's shots on a hole,
  // so the app can fly their balls beside yours)
  if (p[1] === 'challenges') {
    const ttl = Number(env.CHALLENGE_TTL_MS) || 24 * 3600e3;
    if (m === 'POST' && p.length === 2) {
      const body = await readJson(req);
      const c = await createChallenge(db, me, body, ttl, env.OPEN_ALL_DAYS === '1');
      ctx.waitUntil(tellNew(db, env, me, c));
      return json({ challenge: c }, 201);
    }
    if (m === 'GET' && p.length === 2) return json({ challenges: await myChallenges(db, me) });
    if (m === 'POST' && p.length === 4 && p[3] === 'decline') {
      const c = await challengeFor(db, me, p[2]);
      if (c.from_player === me.id) fail(403, 'only a friend who was challenged can decline');
      const played = await db.prepare('SELECT COUNT(*) AS n FROM challenge_holes WHERE challenge = ? AND player = ?').bind(c.id, me.id).first();
      if (played.n > 0) fail(409, "you've already started this challenge");
      await declineChallenge(db, me, c);
      const fresh = await challengeFor(db, me, c.id);
      // Everyone left may have finished already: then my leaving settles it.
      ctx.waitUntil(tellResults(db, env, fresh));
      return json({ challenge: await challengeView(db, me, fresh) });
    }
    if (m === 'GET' && p.length === 5 && p[3] === 'holes') {
      const c = await challengeFor(db, me, p[2]);
      const hole = Number(p[4]);
      if (!Number.isInteger(hole) || hole < 1 || hole > 9) fail(400, 'hole must be 1-9');
      return json({ hole, players: await holeShots(db, me, c, hole, url.searchParams.get('all') === '1') });
    }
    if (m === 'PUT' && p.length === 5 && p[3] === 'holes') {
      const c = await challengeFor(db, me, p[2]);
      const hole = Number(p[4]);
      if (!Number.isInteger(hole) || hole < 1 || hole > 9) fail(400, 'hole must be 1-9');
      tooOld(req, env);
      const { view, fresh } = await postChallengeHole(db, me, c, hole, await readJson(req));
      // I just finished: the others hear my score, or, if I was the last one, how it ended.
      if (fresh && view.me.thru === 9) {
        if (view.status === 'open') ctx.waitUntil(tellFinished(db, env, c, me));
        else ctx.waitUntil(tellResults(db, env, c, me.id));
      }
      return json({ challenge: view });
    }
  }
  if (m === 'GET' && p[1] === 'leaderboard' && p.length === 3) {
    const date = checkDate(p[2], true, env.OPEN_ALL_DAYS === '1');
    const scope = url.searchParams.get('scope') === 'all' ? 'all' : 'friends';
    return json(await leaderboard(db, me, date, scope));
  }

  fail(404, 'not found');
}

// ---------- players ----------

function cleanName(raw) {
  const name = String(raw ?? '').replace(/[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u2028-\u202e]/g, '').replace(/\s+/g, ' ').trim();
  if (name.length < 1 || [...name].length > 16) fail(400, 'nickname must be 1-16 characters');
  return name;
}

/** A golfer id from the app's cast, e.g. "moe". Not checked against the cast so new faces need no server change. */
function cleanGolfer(raw) {
  if (raw === null || raw === '') return null;
  const g = String(raw);
  if (!/^[a-z0-9-]{1,24}$/.test(g)) fail(400, 'bad golfer');
  return g;
}

function randomString(n, chars) {
  const bytes = crypto.getRandomValues(new Uint8Array(n));
  return Array.from(bytes, b => chars[b % chars.length]).join('');
}

async function sha256(s) {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s));
  return Array.from(new Uint8Array(d), b => b.toString(16).padStart(2, '0')).join('');
}

async function createPlayer(db, name) {
  const token = randomString(40, 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789');
  const hash = await sha256(token);
  for (let attempt = 0; attempt < 5; attempt++) {
    const id = randomString(12, 'abcdefghijkmnopqrstuvwxyz23456789');
    const code = randomString(6, CODE_CHARS);
    try {
      await db.prepare('INSERT INTO players (id, token_hash, name, code, created) VALUES (?, ?, ?, ?, ?)').bind(id, hash, name, code, Date.now()).run();
      return { id, token, name, code };
    } catch (e) {
      if (!String(e.message).includes('UNIQUE')) throw e;
    }
  }
  fail(500, 'could not create player');
}

async function auth(req, db) {
  const h = req.headers.get('Authorization') || '';
  const token = h.startsWith('Bearer ') ? h.slice(7).trim() : '';
  if (!token) fail(401, 'missing token');
  const me = await db.prepare('SELECT p.id, p.name, p.code, l.golfer FROM players p LEFT JOIN looks l ON l.player = p.id WHERE p.token_hash = ?').bind(await sha256(token)).first();
  if (!me) fail(401, 'unknown token');
  return me;
}

async function friendList(db, id) {
  const { results } = await db.prepare('SELECT p.id, p.name, l.golfer FROM friends f JOIN players p ON p.id = f.b LEFT JOIN looks l ON l.player = p.id WHERE f.a = ? ORDER BY p.name').bind(id).all();
  return results;
}

// ---------- rounds ----------

/** Course days are the player's local date, so accept yesterday..tomorrow in UTC (every time zone). */
function checkDate(s, anyPast = false, anyDay = false) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(s || '')) fail(400, 'date must be YYYY-MM-DD');
  const day = Date.parse(s + 'T00:00:00Z');
  if (Number.isNaN(day)) fail(400, 'bad date');
  if (anyDay) return s; // local tests only
  const now = Date.now(), DAY = 864e5;
  const todayUTC = Math.floor(now / DAY) * DAY;
  if (day > todayUTC + DAY || (!anyPast && day < todayUTC - DAY)) fail(400, "that course isn't open");
  return s;
}

async function postHole(db, me, date, hole, body) {
  const shots = body.shots;
  if (!validShots(shots)) fail(400, 'shots must be 1-10 [club, power, yaw] entries');
  const shotsText = JSON.stringify(shots);
  const existing = await db.prepare('SELECT strokes, shots FROM holes WHERE player = ? AND date = ? AND hole = ?').bind(me.id, date, hole).first();
  if (existing) {
    if (existing.shots !== shotsText) fail(409, 'that hole is already on the leaderboard');
    return { hole, strokes: existing.strokes, round: await roundRow(db, me.id, date) };
  }
  // Holes may arrive in any order, and one refused hole no longer blocks the rest: each hole is
  // checked on its own by replaying its shots, and the round is the sum of the holes that counted.
  const res = replayHole(holeFor(date, hole - 1), shots);
  if (res.error) fail(422, res.error);
  if (body.strokes != null && body.strokes !== res.strokes) fail(422, `replay scored ${res.strokes}, not ${body.strokes}`);

  const pars = dailyCourse(date).pars;
  const prior = (await db.prepare('SELECT hole, strokes FROM holes WHERE player = ? AND date = ?').bind(me.id, date).all()).results;
  const all = [...prior, { hole, strokes: res.strokes }];
  const thru = all.length, strokes = all.reduce((a, h) => a + h.strokes, 0);
  const toPar = strokes - all.reduce((a, h) => a + pars[h.hole - 1], 0);
  const now = Date.now();
  await db.batch([
    db.prepare('INSERT INTO holes (player, date, hole, strokes, shots, created) VALUES (?, ?, ?, ?, ?, ?)').bind(me.id, date, hole, res.strokes, shotsText, now),
    db.prepare('INSERT INTO rounds (player, date, thru, strokes, to_par, updated) VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT (player, date) DO UPDATE SET thru = excluded.thru, strokes = excluded.strokes, to_par = excluded.to_par, updated = excluded.updated')
      .bind(me.id, date, thru, strokes, toPar, now),
  ]);
  return { hole, strokes: res.strokes, round: { thru, strokes, toPar } };
}

async function roundRow(db, id, date) {
  const r = await db.prepare('SELECT thru, strokes, to_par FROM rounds WHERE player = ? AND date = ?').bind(id, date).first();
  return r ? { thru: r.thru, strokes: r.strokes, toPar: r.to_par } : { thru: 0, strokes: 0, toPar: 0 };
}

// ---------- leaderboard ----------

const byScore = (a, b) => a.toPar - b.toPar || b.thru - a.thru || a.updated - b.updated;

function rank(rows) {
  let prev = null, place = 0;
  return rows.map((r, i) => {
    if (!prev || r.toPar !== prev.toPar || r.thru !== prev.thru) place = i + 1;
    prev = r;
    return { ...r, rank: place };
  });
}

async function leaderboard(db, me, date, scope) {
  const pars = dailyCourse(date).pars;
  const friendIds = new Set((await db.prepare('SELECT b FROM friends WHERE a = ?').bind(me.id).all()).results.map(r => r.b));
  const shape = r => ({ id: r.player, name: r.name, golfer: r.golfer ?? null, thru: r.thru, strokes: r.strokes, toPar: r.to_par, done: r.thru === 9, me: r.player === me.id, friend: friendIds.has(r.player), updated: r.updated });

  let rows, total;
  if (scope === 'friends') {
    const ids = [me.id, ...friendIds];
    const q = `SELECT r.*, p.name, l.golfer FROM rounds r JOIN players p ON p.id = r.player LEFT JOIN looks l ON l.player = r.player WHERE r.date = ? AND r.player IN (${ids.map(() => '?').join(',')})`;
    rows = rank((await db.prepare(q).bind(date, ...ids).all()).results.map(shape).sort(byScore));
    total = rows.length;
  } else {
    const top = (await db.prepare('SELECT r.*, p.name, l.golfer FROM rounds r JOIN players p ON p.id = r.player LEFT JOIN looks l ON l.player = r.player WHERE r.date = ? ORDER BY r.to_par, r.thru DESC, r.updated LIMIT 100').bind(date).all()).results.map(shape);
    rows = rank(top);
    total = (await db.prepare('SELECT COUNT(*) AS n FROM rounds WHERE date = ?').bind(date).first()).n;
    if (!rows.some(r => r.me)) {
      const mine = await db.prepare('SELECT r.*, p.name, l.golfer FROM rounds r JOIN players p ON p.id = r.player LEFT JOIN looks l ON l.player = r.player WHERE r.date = ? AND r.player = ?').bind(date, me.id).first();
      if (mine) {
        const better = (await db.prepare('SELECT COUNT(*) AS n FROM rounds WHERE date = ? AND (to_par < ? OR (to_par = ? AND thru > ?))')
          .bind(date, mine.to_par, mine.to_par, mine.thru).first()).n;
        rows.push({ ...shape(mine), rank: better + 1 });
      }
    }
  }

  // "You're 3rd of 12 friends, 1 behind Sam": the next player above me.
  const i = rows.findIndex(r => r.me);
  let standing = null;
  if (i >= 0) {
    const mine = rows[i];
    const ahead = rows.slice(0, i).reverse().find(r => r.rank < mine.rank);
    standing = { rank: mine.rank, of: total, ahead: ahead ? { name: ahead.name, by: mine.toPar - ahead.toPar } : null };
  }
  return { date, scope, par: pars.reduce((a, b) => a + b, 0), pars, total, standing, rows: rows.map(({ updated, ...r }) => r) };
}

// ---------- friend challenges ----------

const MAX_FRIENDS = 6;   // a group challenge: the challenger plus up to 6 friends

async function createChallenge(db, me, body, ttl, anyDay) {
  const to = [...new Set((Array.isArray(body.to) ? body.to : [body.to]).map(x => String(x || '')).filter(x => x && x !== me.id))];
  if (!to.length) fail(400, 'pick a friend to challenge');
  if (to.length > MAX_FRIENDS) fail(400, `you can challenge up to ${MAX_FRIENDS} friends at once`);
  const world = String(body.world || '');
  if (!worldExists(world)) fail(400, 'no such world');
  const date = checkDate(String(body.date || ''), false, anyDay);
  const { results: friends } = await db.prepare(`SELECT b FROM friends WHERE a = ? AND b IN (${to.map(() => '?').join(',')})`).bind(me.id, ...to).all();
  if (friends.length !== to.length) fail(403, 'you can only challenge friends');
  const now = Date.now();
  const open = await db.prepare('SELECT COUNT(*) AS n FROM challenges WHERE from_player = ? AND created > ?').bind(me.id, now - 24 * 3600e3).first();
  if (open.n >= 20) fail(429, 'that is a lot of challenges for one day');
  for (let attempt = 0; attempt < 5; attempt++) {
    const id = randomString(10, 'abcdefghijkmnopqrstuvwxyz23456789');
    const c = { id, from_player: me.id, to_player: to[0], world, date, created: now, expires: now + ttl, declined: 0 };
    try {
      await db.batch([
        db.prepare('INSERT INTO challenges (id, from_player, to_player, world, date, created, expires) VALUES (?, ?, ?, ?, ?, ?, ?)')
          .bind(id, me.id, to[0], world, date, now, now + ttl),
        ...[me.id, ...to].map((player, seat) =>
          db.prepare('INSERT INTO challenge_players (challenge, player, seat) VALUES (?, ?, ?)').bind(id, player, seat)),
      ]);
      return challengeView(db, me, c);
    } catch (e) {
      if (!String(e.message).includes('UNIQUE')) throw e;
    }
  }
  fail(500, 'could not create challenge');
}

/** Who's in a challenge, challenger first. Older challenges (made before groups) only have from/to. */
async function seatsOf(db, c) {
  const { results } = await db.prepare('SELECT player, seat, declined FROM challenge_players WHERE challenge = ? ORDER BY seat').bind(c.id).all();
  if (results.length) return results;
  return [{ player: c.from_player, seat: 0, declined: 0 }, { player: c.to_player, seat: 1, declined: c.declined ? 1 : 0 }];
}

async function challengeFor(db, me, id) {
  const c = await db.prepare('SELECT * FROM challenges WHERE id = ?').bind(String(id)).first();
  if (!c || !(await seatsOf(db, c)).some(s => s.player === me.id)) fail(404, 'no such challenge');
  return c;
}

async function declineChallenge(db, me, c) {
  const seats = await seatsOf(db, c);
  const mine = await db.prepare('UPDATE challenge_players SET declined = 1 WHERE challenge = ? AND player = ?').bind(c.id, me.id).run();
  // The whole challenge is off once nobody is left to play the challenger (always so for an older 1-on-1).
  const left = seats.filter(s => s.seat > 0 && !s.declined && s.player !== me.id);
  if (!mine.meta.changes || !left.length) await db.prepare('UPDATE challenges SET declined = 1 WHERE id = ?').bind(c.id).run();
}

/** The last week's challenges, newest first. */
async function myChallenges(db, me) {
  const { results } = await db.prepare(`SELECT * FROM challenges WHERE created > ?
      AND (from_player = ? OR to_player = ? OR id IN (SELECT challenge FROM challenge_players WHERE player = ?))
      ORDER BY created DESC LIMIT 50`)
    .bind(Date.now() - 7 * 24 * 3600e3, me.id, me.id, me.id).all();
  return Promise.all(results.map(c => challengeView(db, me, c)));
}

/** Everyone's card in a challenge, and whether it's over. Places are set once it is. */
async function standings(db, c) {
  const seats = await seatsOf(db, c);
  const ids = seats.map(s => s.player);
  const { results: people } = await db.prepare(`SELECT p.id, p.name, l.golfer FROM players p LEFT JOIN looks l ON l.player = p.id WHERE p.id IN (${ids.map(() => '?').join(',')})`).bind(...ids).all();
  const { results: holes } = await db.prepare('SELECT player, hole, strokes FROM challenge_holes WHERE challenge = ?').bind(c.id).all();
  const pars = challengeCourse(c.id, c.world, c.date).pars;
  const players = seats.map(s => {
    const mine = holes.filter(h => h.player === s.player);
    const cards = Array(9).fill(null);
    for (const h of mine) cards[h.hole - 1] = h.strokes;
    const strokes = mine.reduce((a, h) => a + h.strokes, 0);
    const toPar = strokes - mine.reduce((a, h) => a + pars[h.hole - 1], 0);
    const who = people.find(p => p.id === s.player);
    const name = who?.name ?? 'Someone';
    return { id: s.player, name, golfer: who?.golfer ?? null, host: s.seat === 0, declined: !!s.declined, thru: mine.length, strokes, toPar, cards, place: null };
  });
  const active = players.filter(p => !p.declined);
  const off = !!c.declined || active.length < 2;
  const done = active.filter(p => p.thru === 9);
  // Over when everyone still in has played all 9, or time ran out (then whoever didn't finish drops off).
  const over = !off && (done.length === active.length || Date.now() > c.expires);
  const best = done.length ? Math.min(...done.map(p => p.strokes)) : null;
  if (over) for (const p of done) p.place = 1 + done.filter(q => q.strokes < p.strokes).length;
  return { players, active, done, pars, off, over, best, winners: over ? done.filter(p => p.place === 1) : [] };
}

/** How it stands for one player: open, won, lost, tie, declined or expired. */
function statusFor(s, id) {
  const p = s.players.find(x => x.id === id);
  if (s.off || !p || p.declined) return 'declined';
  if (!s.over) return 'open';
  if (!s.done.length) return 'expired';
  if (p.place !== 1) return 'lost';
  return s.winners.length > 1 ? 'tie' : 'won';
}

/** One challenge from my side. `players` has everyone's card; `them` / `other` (the closest rival)
 *  keep older apps, which only know 1-on-1 challenges, working. */
async function challengeView(db, me, c, s = null) {
  s ??= await standings(db, c);
  const side = p => ({ thru: p.thru, strokes: p.strokes, toPar: p.toPar, cards: p.cards });
  const mine = s.players.find(p => p.id === me.id);
  const rivals = s.players.filter(p => p.id !== me.id);
  const live = rivals.filter(p => !p.declined);
  const pool = live.length ? live : rivals;
  // Best score so far, counting only those who've played: fewest strokes over par, then most holes.
  const rival = pool.filter(p => p.thru > 0).sort((a, b) => a.toPar - b.toPar || b.thru - a.thru)[0] ?? pool[0];
  return {
    id: c.id, world: c.world, date: c.date, created: c.created, expires: c.expires,
    mine: c.from_player === me.id,
    them: { id: rival.id, name: rival.name },
    me: side(mine), other: side(rival),
    players: s.players.map(p => ({ ...p, me: p.id === me.id })),
    par: s.pars.reduce((a, b) => a + b, 0), pars: s.pars, status: statusFor(s, me.id),
  };
}

/** The others' shots on one challenge hole (only those who have finished it), oldest first. `all`: mine too (to watch it again). */
async function holeShots(db, me, c, hole, all = false) {
  const { results } = await db.prepare(`SELECT h.player AS id, p.name, h.strokes, h.shots, h.created FROM challenge_holes h
      JOIN players p ON p.id = h.player WHERE h.challenge = ? AND h.hole = ? AND h.player != ? ORDER BY h.created`).bind(c.id, hole, all ? '' : me.id).all();
  return results.map(r => ({ id: r.id, name: r.name, strokes: r.strokes, shots: JSON.parse(r.shots), played: r.created }));
}

async function postChallengeHole(db, me, c, hole, body) {
  const shots = body.shots;
  if (!validShots(shots)) fail(400, 'shots must be 1-10 [club, power, yaw] entries');
  if (c.declined) fail(410, 'that challenge was declined');
  if ((await seatsOf(db, c)).find(s => s.player === me.id)?.declined) fail(410, 'you declined that challenge');
  const shotsText = JSON.stringify(shots);
  const existing = await db.prepare('SELECT shots FROM challenge_holes WHERE challenge = ? AND player = ? AND hole = ?').bind(c.id, me.id, hole).first();
  if (existing) {
    if (existing.shots !== shotsText) fail(409, 'that hole is already played');
    return { view: await challengeView(db, me, c), fresh: false };
  }
  if (Date.now() > c.expires) fail(410, 'that challenge is over');
  const res = replayHole(holeOf(challengeCourse(c.id, c.world, c.date), hole - 1), shots);
  if (res.error) fail(422, res.error);
  if (body.strokes != null && body.strokes !== res.strokes) fail(422, `replay scored ${res.strokes}, not ${body.strokes}`);
  await db.prepare('INSERT INTO challenge_holes (challenge, player, hole, strokes, shots, created) VALUES (?, ?, ?, ?, ?, ?)')
    .bind(c.id, me.id, hole, res.strokes, shotsText, Date.now()).run();
  return { view: await challengeView(db, me, c), fresh: true };
}

// ---------- challenge notifications ----------

/** Sends a challenge notification once per player and kind. */
async function notify(db, env, player, c, kind, title, body, gentle = false) {
  if (!pushReady(env)) return;
  const first = await db.prepare('INSERT OR IGNORE INTO pushes (challenge, player, kind, created) VALUES (?, ?, ?, ?)').bind(c.id, player, kind, Date.now()).run();
  if (!first.meta.changes) return;
  await pushTo(db, env, player, { title, body, challenge: c.id, kind, gentle, until: kind === 'result' ? 0 : c.expires });
}

/** "Ben", "Ben and Cal", "Ben, Cal and Dee". */
const names = list => list.length < 2 ? list.join('') : `${list.slice(0, -1).join(', ')} and ${list[list.length - 1]}`;
const fmtPar = n => n === 0 ? 'E' : n > 0 ? `+${n}` : String(n);

async function tellNew(db, env, me, view) {
  const world = worldName(view.world);
  for (const p of view.players) {
    if (p.host) continue;
    const others = view.players.filter(q => !q.host && q.id !== p.id).map(q => q.name);
    const body = others.length
      ? `You, ${names(others)} get the same 9 holes on ${world}. 24 hours, lowest score wins.`
      : `9 holes on ${world}. You have 24 hours to beat them.`;
    await notify(db, env, p.id, view, 'new', `${me.name} challenged you`, body);
  }
}

/** I finished but others haven't: everyone else still in hears my score. */
async function tellFinished(db, env, c, me) {
  const s = await standings(db, c);
  const p = s.players.find(x => x.id === me.id);
  for (const q of s.active) {
    if (q.id === me.id) continue;
    const ask = q.thru === 9 ? `${s.done.length} of ${s.active.length} done.` : 'Can you beat it?';
    await notify(db, env, q.id, c, `done:${me.id}`, `${p.name} finished the challenge`,
      `${p.strokes} strokes (${fmtPar(p.toPar)}) on ${worldName(c.world)}. ${ask}`);
  }
}

/** The challenge is over: everyone still in (but `skip`, who just saw it on screen) hears who won. */
async function tellResults(db, env, c, skip = null, gentle = false) {
  const s = await standings(db, c);
  if (!s.over) return;
  // The one who just finished saw the result on screen: don't tell them again when time runs out.
  if (skip) await db.prepare('INSERT OR IGNORE INTO pushes (challenge, player, kind, created) VALUES (?, ?, ?, ?)').bind(c.id, skip, 'result', Date.now()).run();
  for (const p of s.active) if (p.id !== skip) await tellResult(db, env, c, s, p, gentle);
}

async function tellResult(db, env, c, s, p, gentle) {
  const status = statusFor(s, p.id), world = worldName(c.world);
  if (!['won', 'lost', 'tie'].includes(status)) return;
  let title, body;
  if (s.players.length === 2) {
    const o = s.players.find(x => x.id !== p.id), name = o.name;
    const late = p.thru < 9 || o.thru < 9, score = `${p.strokes} to ${o.strokes} on ${world}.`;
    [title, body] = {
      won: [`You beat ${name}!`, late ? `${name} ran out of time on ${world}.` : score],
      lost: [`${name} won the challenge`, late ? `Time ran out on ${world}.` : score],
      tie: [`You tied with ${name}`, `${p.strokes} strokes each on ${world}.`],
    }[status];
  } else {
    const champs = s.winners.filter(w => w.id !== p.id).map(w => w.name);
    const beaten = s.active.length - s.winners.length;
    if (status === 'won') [title, body] = ['You won the challenge!', `Your ${p.strokes} beat ${beaten === 1 ? '1 friend' : `${beaten} friends`} on ${world}.`];
    else if (status === 'tie') [title, body] = ['You tied for the win', `${champs.length === 1 ? `You and ${champs[0]}` : `You, ${names(champs)}`} shot ${s.best} on ${world}.`];
    else {
      title = champs.length > 1 ? `${names(champs)} tied for the win` : `${champs[0]} won the challenge`;
      body = p.thru === 9 ? `${s.best} strokes beat your ${p.strokes} on ${world}.` : `Time ran out on ${world}. The winning score was ${s.best}.`;
    }
  }
  await notify(db, env, p.id, c, 'result', title, body, gentle);
}

/** Reminds whoever hasn't finished when 3 hours are left, and gives the result when time runs out. */
async function challengeTimers(db, env) {
  if (!pushReady(env)) return;
  const now = Date.now(), HOUR = 3600e3;
  const { results } = await db.prepare('SELECT * FROM challenges WHERE declined = 0 AND expires > ? AND expires <= ? ORDER BY expires LIMIT 200').bind(now - 6 * HOUR, now + 3 * HOUR).all();
  for (const c of results) {
    if (c.expires <= now) { await tellResults(db, env, c, null, true); continue; }
    const s = await standings(db, c);
    if (s.off || s.over) continue;
    for (const p of s.active) {
      if (p.thru === 9) continue;
      const v = await challengeView(db, { id: p.id }, c, s);
      const title = s.players.length === 2 ? `Your challenge with ${v.them.name} ends soon` : `Your challenge on ${worldName(c.world)} ends soon`;
      const left = s.players.length === 2 && v.other.thru === 9 ? `${v.them.name} finished with ${v.other.strokes}.`
        : s.players.length > 2 && s.done.length ? `${s.done.length} of ${s.active.length} have finished.`
        : `${9 - p.thru} ${p.thru === 8 ? 'hole' : 'holes'} to go.`;
      await notify(db, env, p.id, c, 'soon', title, `Less than 3 hours left. ${left}`, true);
    }
  }
}
// ---------- invite page ----------

// Public TestFlight link (beta testers join here until Dimple is on the App Store).
const TESTFLIGHT = 'https://testflight.apple.com/join/jFPg9Bgt';

async function invitePage(db, rawCode, origin = '') {
  const code = String(rawCode).toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 6);
  const f = code ? await db.prepare('SELECT name FROM players WHERE code = ?').bind(code).first() : null;
  const esc = s => String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
  const who = f ? esc(f.name) : null;
  const title = who ? `${who} invited you to Dimple` : 'Dimple: a new golf course every day';
  const invite = who
    ? `<section class="card invite"><h2>${who} wants you on their leaderboard</h2>
<div class="code">${esc(code)}</div>
<a class="btn" href="dailydivot://friend/${esc(code)}">I have Dimple: add ${who}</a>
<p class="small">New here? Tap Get Dimple and install it through Apple's TestFlight app. Then come back to this page and tap the button above, or type the code under Add friend in the app.</p></section>`
    : code ? '<section class="card invite"><p>That invite code was not found, but you can still get Dimple.</p></section>' : '';
  // Pictures drift slowly across the full width in a loop: repeated to about 18 pictures so the strip never
  // runs out, even on a 1920 px screen, and the second half is a copy so the loop is seamless (CSS moves it by exactly half).
  // ?v= changes with the picture, so browsers that kept an old shot-0.jpg fetch the new one.
  const one = SHOTS.map((b, i) => `<img src="/img/shot-${i}.jpg?v=${b.length}" alt="">`).join('');
  const times = SHOTS.length ? Math.ceil(18 / SHOTS.length) : 0;
  const set = one.repeat(times);
  const seconds = SHOTS.length * times * 10;   // 10 s per picture, so the speed doesn't depend on how many there are
  const shots = set ? `<div class="track">${set}${set}</div>` : '';
  const html = `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>${title}</title>
<meta property="og:title" content="${title}"><meta property="og:description" content="A new nine-hole golf course every day. Same course for everyone. Beat your friends.">
<meta property="og:image" content="${origin}/img/icon.png"><link rel="icon" href="/img/icon.png"><link rel="apple-touch-icon" href="/img/icon.png">
<style>
*{box-sizing:border-box}body{font-family:ui-rounded,-apple-system,system-ui,sans-serif;background:linear-gradient(#bfe8ff,#e6f7ff 60%,#d8f3c8);color:#22163a;margin:0;min-height:100vh}
main{max-width:420px;margin:0 auto;padding:28px 18px 40px;text-align:center}
.icon{width:112px;height:112px;border-radius:26px;border:4px solid #22163a;box-shadow:0 6px 0 #22163a}
h1{font-size:40px;margin:14px 0 4px;letter-spacing:-0.5px}.tag{font-size:18px;font-weight:700;margin:0 0 18px;color:#4a3d63}
.card{background:#fff;border:4px solid #22163a;border-radius:24px;padding:20px 18px;margin:18px 0;box-shadow:0 6px 0 #22163a}
h2{font-size:21px;margin:0 0 6px}.code{font-size:38px;font-weight:900;letter-spacing:6px;margin:10px 0}
a.btn{display:block;background:#ff4d6d;color:#fff;font-weight:900;font-size:19px;text-decoration:none;padding:16px;border-radius:16px;margin-top:12px;border:3px solid #22163a}
a.btn.get{background:#ffd23f;color:#22163a}.small{font-size:14px;color:#6d5f86;margin:12px 0 0}
ul{list-style:none;padding:0;margin:0;text-align:left;font-weight:700;font-size:16px}li{padding:7px 0;border-bottom:2px dashed #eadff5}li:last-child{border:0}
.shots{width:100vw;margin:6px 0 4px calc(50% - 50vw);overflow:hidden;padding:8px 0 16px}
.track{display:flex;gap:14px;width:max-content;animation:drift ${seconds}s linear infinite}
.track img{width:min(46vw,210px);flex:none;border-radius:22px;border:4px solid #22163a;box-shadow:0 6px 0 #22163a}
@keyframes drift{from{transform:translateX(0)}to{transform:translateX(calc(-50% - 7px))}}
@media (prefers-reduced-motion:reduce){.shots{overflow-x:auto}.track{animation:none}}
footer{font-size:13px;color:#6d5f86;margin-top:22px}footer a{color:#6d5f86}
</style></head>
<body><main>
<img class="icon" src="/img/icon.png" alt="Dimple app icon">
<h1>Dimple</h1>
<p class="tag">A new nine-hole golf course every day.<br>Be the leader in the clubhouse.</p>
${invite}
<a class="btn get" href="${TESTFLIGHT}">Get Dimple</a>
<p class="small">Free on iPhone while in beta, through Apple's TestFlight.</p>
${shots ? `<div class="shots" role="img" aria-label="Pictures from the game">${shots}</div>` : ''}
<section class="card"><ul>
<li>⛳️ One new course a day, the same for everyone</li>
<li>🏆 Daily leaderboard with your friends</li>
<li>🤝 Challenge a friend to the same nine holes</li>
<li>🌍 Practice worlds: rooftops, glaciers, lava, the moon</li>
</ul></section>
<footer><a href="/privacy">Privacy</a></footer>
</main></body></html>`;
  return new Response(html, { headers: { 'Content-Type': 'text/html; charset=utf-8', ...cors() } });
}

// ---------- helpers ----------

async function readJson(req) {
  try { return await req.json(); } catch { fail(400, 'body must be JSON'); }
}

function cors() {
  return { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Methods': 'GET,POST,PUT,PATCH,DELETE,OPTIONS', 'Access-Control-Allow-Headers': 'Authorization,Content-Type,X-Dimple-Build,X-Dimple-Dev' };
}

function json(data, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { 'Content-Type': 'application/json', ...cors() } });
}
