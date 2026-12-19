// End-to-end check of the Worker + local D1 database, using wrangler's local dev server.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, rmSync } from 'node:fs';
import { spawn, execFileSync } from 'node:child_process';
import { replayHole, challengeCourse, holeOf } from '../src/replay.js';
import { ball } from '../src/core.gen.js';

const PORT = 8799, BASE = `http://127.0.0.1:${PORT}`;
const rounds = JSON.parse(readFileSync(new URL('../../Tests/DivotCoreTests/Fixtures/rounds.json', import.meta.url)));
const persist = '.wrangler/test-state';
let dev;

before(async () => {
  rmSync(persist, { recursive: true, force: true });
  execFileSync('npx', ['wrangler', 'd1', 'execute', 'daily-divot', '--local', '--persist-to', persist, '--file=schema.sql'], { stdio: 'ignore' });
  dev = spawn('npx', ['wrangler', 'dev', '--local', '--port', String(PORT), '--persist-to', persist, '--var', 'OPEN_ALL_DAYS:1', '--var', 'CHALLENGE_TTL_MS:15000', '--var', 'MIN_BUILD:202612200000'], { stdio: 'ignore', detached: true });
  for (let i = 0; i < 100; i++) {
    try { if ((await fetch(BASE)).ok) return; } catch {}
    await new Promise(r => setTimeout(r, 300));
  }
  throw new Error('wrangler dev did not start');
});
after(() => { try { process.kill(-dev.pid); } catch {} });

// Calls come from a Debug build run from Xcode (build "1", X-Dimple-Dev) unless a test names another build.
async function call(method, path, body, token, build = 'dev') {
  const dev = build === 'dev', b = dev ? '1' : build;
  const res = await fetch(BASE + path, {
    method, body: body && JSON.stringify(body),
    headers: { 'Content-Type': 'application/json', ...(b ? { 'X-Dimple-Build': b } : {}), ...(dev ? { 'X-Dimple-Dev': '1' } : {}), ...(token ? { Authorization: 'Bearer ' + token } : {}) },
  });
  return { status: res.status, body: await res.json() };
}

test('players, friends, verified holes and the leaderboard', async () => {
  const blake = (await call('POST', '/v1/players', { name: '  Blake  ' })).body;
  const sam = (await call('POST', '/v1/players', { name: 'Sam' })).body;
  const stranger = (await call('POST', '/v1/players', { name: 'Stranger' })).body;
  assert.equal(blake.name, 'Blake');
  assert.match(blake.code, /^[A-Z2-9]{6}$/);
  assert.equal((await call('POST', '/v1/players', { name: '' })).status, 400);
  assert.equal((await call('GET', '/v1/me')).status, 401);

  assert.equal((await call('POST', '/v1/friends', { code: sam.code.toLowerCase() }, blake.token)).status, 201);
  assert.deepEqual((await call('GET', '/v1/me', null, sam.token)).body.friends.map(f => f.name), ['Blake']);
  // Find by nickname, add by id, remove.
  const found = (await call('GET', '/v1/players?q=stran', null, blake.token)).body.players;
  assert.deepEqual(found.map(f => [f.name, f.friend]), [['Stranger', false]]);
  assert.deepEqual((await call('GET', '/v1/players?q=sa', null, blake.token)).body.players.map(f => [f.name, f.friend]), [['Sam', true]]);
  assert.equal((await call('POST', '/v1/friends', { id: found[0].id }, blake.token)).status, 201);
  assert.equal((await call('DELETE', '/v1/friends/' + found[0].id, null, blake.token)).status, 200);
  assert.deepEqual((await call('GET', '/v1/me', null, blake.token)).body.friends.map(f => f.name), ['Sam']);
  // Golfer faces: looks only, shown to friends and on the board. Renaming keeps the face.
  assert.equal((await call('GET', '/v1/me', null, sam.token)).body.golfer, null);
  assert.equal((await call('PATCH', '/v1/me', { golfer: 'Bad Id!' }, sam.token)).status, 400);
  assert.equal((await call('PATCH', '/v1/me', { golfer: 'slick' }, sam.token)).body.golfer, 'slick');
  const renamed = (await call('PATCH', '/v1/me', { name: 'Sam' }, sam.token)).body;
  assert.deepEqual([renamed.name, renamed.golfer], ['Sam', 'slick']);
  assert.deepEqual((await call('GET', '/v1/me', null, blake.token)).body.friends.map(f => [f.name, f.golfer]), [['Sam', 'slick']]);

  const date = rounds[0].date, r = rounds[0], r2 = rounds[1];
  // Holes must replay to the claimed score. A refused hole doesn't block the ones after it.
  assert.equal((await call('PUT', `/v1/rounds/${date}/1`, { shots: r.shots[0].slice(0, -1) }, blake.token)).status, 422);
  assert.equal((await call('PUT', `/v1/rounds/${date}/1`, { shots: r.shots[0], strokes: r.scores[0] + 1 }, blake.token)).status, 422);
  let total = 0;
  for (let h = 0; h < 9; h++) {
    const res = await call('PUT', `/v1/rounds/${date}/${h + 1}`, { shots: r.shots[h], strokes: r.scores[h] }, blake.token);
    assert.equal(res.status, 200, JSON.stringify(res.body));
    total += r.scores[h];
    assert.equal(res.body.round.strokes, total);
  }
  // Posting the same hole again is harmless; a different version is refused.
  assert.equal((await call('PUT', `/v1/rounds/${date}/1`, { shots: r.shots[0] }, blake.token)).status, 200);
  assert.equal((await call('PUT', `/v1/rounds/${date}/1`, { shots: r.shots[1] }, blake.token)).status, 409);

  // Sam and a stranger play a few holes (their shots come from another day, so they replay on this course).
  for (const [p, n] of [[sam, 3], [stranger, 2]]) {
    for (let h = 0; h < n; h++) {
      const res = await call('PUT', `/v1/rounds/${date}/${h + 1}`, { shots: r.shots[h] }, p.token);
      assert.equal(res.status, 200);
    }
  }
  // Holes 3 and 4 never arrived (lost), yet hole 5 still counts: a gap doesn't block later holes.
  const late = await call('PUT', `/v1/rounds/${date}/5`, { shots: r.shots[4] }, stranger.token);
  assert.equal(late.status, 200, JSON.stringify(late.body));
  assert.equal(late.body.round.thru, 3);
  assert.equal(late.body.round.strokes, r.scores[0] + r.scores[1] + r.scores[4]);

  const fr = (await call('GET', `/v1/leaderboard/${date}`, null, blake.token)).body;
  assert.equal(fr.total, 2);
  assert.deepEqual(fr.rows.map(x => x.name).sort(), ['Blake', 'Sam']);
  assert.deepEqual(fr.rows.map(x => [x.name, x.golfer]).sort(), [['Blake', null], ['Sam', 'slick']]);
  assert.ok(fr.standing);
  const all = (await call('GET', `/v1/leaderboard/${date}?scope=all`, null, stranger.token)).body;
  assert.equal(all.total, 3);
  assert.equal(all.rows.find(x => x.me).name, 'Stranger');
  assert.equal(all.rows.find(x => x.name === 'Blake').done, true);
  console.log('  friends board:', JSON.stringify(fr.rows), 'standing:', JSON.stringify(fr.standing));

  const page = await (await fetch(`${BASE}/f/${blake.code}`)).text();
  assert.match(page, /testflight\.apple\.com\/join\/jFPg9Bgt/);
  assert.match(page, /Blake wants you/);
  assert.match(await (await fetch(`${BASE}/get`)).text(), /Get Dimple/);
  const icon = await fetch(`${BASE}/img/icon.png`);
  assert.equal(icon.headers.get('content-type'), 'image/png');
  assert.ok((await icon.arrayBuffer()).byteLength > 20000);
});

// A simple bot for a challenge course: each shot, try every club at a few powers straight at the
// cup and keep the one that finishes or ends closest. (replayHole leaves the ball where it stopped.)
function botHole(H) {
  const shots = [];
  for (let n = 0; n < 10; n++) {
    replayHole(H, shots.length ? shots : [[3, 0, 0]]);
    if (!shots.length) { ball.x = H.tee.x; ball.z = H.tee.z; }
    const yaw = Math.atan2(H.cup.x - ball.x, H.cup.z - ball.z);
    let best = null;
    for (let club = 0; club <= 3; club++) for (let k = 1; k <= 20; k++) {
      const s = [club, k / 20, yaw];
      const r = replayHole(H, [...shots, s]);
      const d = r.error ? Math.hypot(ball.x - H.cup.x, ball.z - H.cup.z) : -1;
      if (!best || d < best.d) best = { s, d };
    }
    shots.push(best.s);
    if (best.d < 0) return shots;
  }
  return shots;
}
const dawdle = Array(10).fill([3, 0.01, 0]);   // ten tiny putts: picks up with a 10

test('friend challenges: same course, replay-checked, won / lost / expired / declined', async () => {
  const a = (await call('POST', '/v1/players', { name: 'Ann' })).body;
  const b = (await call('POST', '/v1/players', { name: 'Ben' })).body;
  const c = (await call('POST', '/v1/players', { name: 'Cat' })).body;
  await call('POST', '/v1/friends', { code: b.code }, a.token);
  const date = rounds[0].date;

  assert.equal((await call('POST', '/v1/challenges', { to: a.id, world: 'links', date }, c.token)).status, 403);
  assert.equal((await call('POST', '/v1/challenges', { to: b.id, world: 'nowhere', date }, a.token)).status, 400);
  const made = await call('POST', '/v1/challenges', { to: b.id, world: 'links', date }, a.token);
  assert.equal(made.status, 201, JSON.stringify(made.body));
  const ch = made.body.challenge;
  assert.equal(ch.status, 'open');
  assert.equal(ch.them.name, 'Ben');
  assert.equal((await call('GET', '/v1/challenges', null, b.token)).body.challenges[0].them.name, 'Ann');
  assert.equal((await call('GET', '/v1/challenges', null, c.token)).body.challenges.length, 0);
  assert.equal((await call('PUT', `/v1/challenges/${ch.id}/holes/1`, { shots: dawdle }, c.token)).status, 404);

  // Ann plays the bot's round, Ben dawdles: every hole is replayed on the challenge's own course.
  const co = challengeCourse(ch.id, 'links', date);
  let annTotal = 0;
  for (let h = 0; h < 9; h++) {
    const shots = botHole(holeOf(co, h));
    const want = replayHole(holeOf(co, h), shots).strokes;
    annTotal += want;
    const res = await call('PUT', `/v1/challenges/${ch.id}/holes/${h + 1}`, { shots, strokes: want }, a.token);
    assert.equal(res.status, 200, JSON.stringify(res.body));
  }
  assert.ok(annTotal < 90, 'bot beat 90');
  assert.equal((await call('PUT', `/v1/challenges/${ch.id}/holes/1`, { shots: dawdle, strokes: 9 }, b.token)).status, 422);
  let last;
  for (let h = 0; h < 9; h++) last = await call('PUT', `/v1/challenges/${ch.id}/holes/${h + 1}`, { shots: dawdle }, b.token);
  assert.equal(last.body.challenge.status, 'lost');
  assert.equal(last.body.challenge.me.strokes, 90);
  const annView = (await call('GET', '/v1/challenges', null, a.token)).body.challenges.find(x => x.id === ch.id);
  assert.equal(annView.status, 'won');
  assert.equal(annView.me.strokes, annTotal);
  assert.equal(annView.other.thru, 9);
  console.log(`  challenge: Ann ${annTotal}, Ben 90`);
  // Each player can fetch the others' shots on a hole, to fly their balls beside their own.
  const seen = (await call('GET', `/v1/challenges/${ch.id}/holes/1`, null, b.token)).body;
  assert.equal(seen.players.length, 1);
  assert.equal(seen.players[0].name, 'Ann');
  assert.equal(seen.players[0].strokes, replayHole(holeOf(co, 0), seen.players[0].shots).strokes);
  assert.equal((await call('GET', `/v1/challenges/${ch.id}/holes/1`, null, a.token)).body.players[0].shots.length, 10);
  assert.equal((await call('GET', `/v1/challenges/${ch.id}/holes/10`, null, a.token)).status, 400);
  // Watching it again: everyone's shots, mine included.
  assert.equal((await call('GET', `/v1/challenges/${ch.id}/holes/1?all=1`, null, b.token)).body.players.length, 2);
  assert.equal((await call('GET', `/v1/challenges/${ch.id}/holes/1`, null, c.token)).status, 404);

  // Declining: only the friend who was challenged, and only before playing.
  const ch2 = (await call('POST', '/v1/challenges', { to: b.id, world: 'moon', date }, a.token)).body.challenge;
  assert.equal((await call('POST', `/v1/challenges/${ch2.id}/decline`, {}, a.token)).status, 403);
  assert.equal((await call('POST', `/v1/challenges/${ch2.id}/decline`, {}, b.token)).body.challenge.status, 'declined');
  assert.equal((await call('PUT', `/v1/challenges/${ch2.id}/holes/1`, { shots: dawdle }, a.token)).status, 410);

  // Time runs out: Ben finished, Ann didn't, so Ben wins; no holes after it's over.
  const ch3 = (await call('POST', '/v1/challenges', { to: a.id, world: 'city', date }, b.token)).body.challenge;
  for (let h = 0; h < 9; h++) await call('PUT', `/v1/challenges/${ch3.id}/holes/${h + 1}`, { shots: dawdle }, b.token);
  assert.equal((await call('GET', '/v1/challenges', null, b.token)).body.challenges.find(x => x.id === ch3.id).status, 'open');
  await new Promise(r => setTimeout(r, Math.max(0, ch3.expires - Date.now()) + 500));
  assert.equal((await call('PUT', `/v1/challenges/${ch3.id}/holes/1`, { shots: dawdle }, a.token)).status, 410);
  assert.equal((await call('GET', '/v1/challenges', null, b.token)).body.challenges.find(x => x.id === ch3.id).status, 'won');
  assert.equal((await call('GET', '/v1/challenges', null, a.token)).body.challenges.find(x => x.id === ch3.id).status, 'lost');
});

test('group challenges: up to 6 friends, decliners and no-shows drop off, ties', async () => {
  const mk = async name => (await call('POST', '/v1/players', { name })).body;
  const [ann, ben, cat, dee, eve] = [await mk('Ann'), await mk('Ben'), await mk('Cat'), await mk('Dee'), await mk('Eve')];
  for (const f of [ben, cat, dee]) await call('POST', '/v1/friends', { code: f.code }, ann.token);
  const date = rounds[0].date;
  const put = (ch, who, h, shots) => call('PUT', `/v1/challenges/${ch.id}/holes/${h}`, { shots }, who.token);
  const view = async (ch, who) => (await call('GET', '/v1/challenges', null, who.token)).body.challenges.find(x => x.id === ch.id);

  assert.equal((await call('POST', '/v1/challenges', { to: Array(7).fill(0).map((_, i) => 'p' + i), world: 'links', date }, ann.token)).status, 400);
  assert.equal((await call('POST', '/v1/challenges', { to: [ben.id, eve.id], world: 'links', date }, ann.token)).status, 403, 'Eve is not a friend');
  assert.equal((await call('POST', '/v1/challenges', { to: [], world: 'links', date }, ann.token)).status, 400);
  const made = await call('POST', '/v1/challenges', { to: [ben.id, cat.id, dee.id, ben.id], world: 'links', date }, ann.token);
  assert.equal(made.status, 201, JSON.stringify(made.body));
  const ch = made.body.challenge;
  assert.deepEqual(ch.players.map(p => [p.name, p.host, p.me]), [['Ann', true, true], ['Ben', false, false], ['Cat', false, false], ['Dee', false, false]]);
  assert.equal(ch.status, 'open');
  assert.equal((await view(ch, dee)).players.length, 4);
  assert.equal(await view(ch, eve), undefined);

  // Cat says no; Ann can't. Cat is out, everyone else carries on.
  assert.equal((await call('POST', `/v1/challenges/${ch.id}/decline`, {}, ann.token)).status, 403);
  assert.equal((await call('POST', `/v1/challenges/${ch.id}/decline`, {}, cat.token)).body.challenge.status, 'declined');
  assert.equal((await put(ch, cat, 1, dawdle)).status, 410);
  assert.equal((await view(ch, ann)).status, 'open');

  // Ann plays one good hole then dawdles, Ben dawdles all 9 (90), Dee gives up after 3.
  const co = challengeCourse(ch.id, 'links', date);
  const good = botHole(holeOf(co, 0));
  assert.equal((await put(ch, ann, 1, good)).status, 200);
  for (let h = 2; h <= 9; h++) await put(ch, ann, h, dawdle);
  for (let h = 1; h <= 9; h++) await put(ch, ben, h, dawdle);
  for (let h = 1; h <= 3; h++) await put(ch, dee, h, dawdle);
  const annNow = await view(ch, ann);
  assert.equal(annNow.status, 'open', 'Dee still has time');
  assert.equal(annNow.them.name, 'Dee', 'older apps see the rival doing best against par');
  assert.ok(annNow.me.strokes < 90);

  // Time runs out: Dee drops off, Ann wins, Ben and Dee lose, Cat declined.
  await new Promise(r => setTimeout(r, Math.max(0, ch.expires - Date.now()) + 500));
  const end = await view(ch, ann);
  assert.deepEqual(end.players.map(p => [p.name, p.place]), [['Ann', 1], ['Ben', 2], ['Cat', null], ['Dee', null]]);
  assert.deepEqual([await view(ch, ann), await view(ch, ben), await view(ch, cat), await view(ch, dee)].map(v => v.status), ['won', 'lost', 'declined', 'lost']);

  // A three-way tie, settled the moment the last one finishes.
  const tie = (await call('POST', '/v1/challenges', { to: [ben.id, dee.id], world: 'moon', date }, ann.token)).body.challenge;
  for (const who of [ann, ben]) for (let h = 1; h <= 9; h++) await put(tie, who, h, dawdle);
  assert.equal((await view(tie, ann)).status, 'open');
  let last;
  for (let h = 1; h <= 9; h++) last = await put(tie, dee, h, dawdle);
  assert.equal(last.body.challenge.status, 'tie');
  assert.equal((await view(tie, ben)).status, 'tie');

  // Everyone else says no: the whole challenge is off.
  const no = (await call('POST', '/v1/challenges', { to: [ben.id, dee.id], world: 'city', date }, ann.token)).body.challenge;
  await call('POST', `/v1/challenges/${no.id}/decline`, {}, ben.token);
  assert.equal((await view(no, ann)).status, 'open');
  await call('POST', `/v1/challenges/${no.id}/decline`, {}, dee.token);
  assert.equal((await view(no, ann)).status, 'declined');
  assert.equal((await put(no, ann, 1, dawdle)).status, 410);
});

test('challenges made before groups still work', async () => {
  const mk = async name => (await call('POST', '/v1/players', { name })).body;
  const [old1, old2] = [await mk('Oldie'), await mk('Goldie')];
  const now = Date.now();
  const id = 'legacy' + String(now).slice(-6);
  // Written the way the server did before challenge_players existed.
  execFileSync('npx', ['wrangler', 'd1', 'execute', 'daily-divot', '--local', '--persist-to', persist, '--command',
    `INSERT INTO challenges (id, from_player, to_player, world, date, created, expires) VALUES ('${id}', '${old1.id}', '${old2.id}', 'links', '${rounds[0].date}', ${now}, ${now + 3600e3})`], { stdio: 'ignore' });
  const v = (await call('GET', '/v1/challenges', null, old2.token)).body.challenges.find(x => x.id === id);
  assert.equal(v.them.name, 'Oldie');
  assert.deepEqual(v.players.map(p => p.name), ['Oldie', 'Goldie']);
  for (let h = 1; h <= 9; h++) assert.equal((await call('PUT', `/v1/challenges/${id}/holes/${h}`, { shots: dawdle }, old1.token)).status, 200);
  const r = await call('POST', `/v1/challenges/${id}/decline`, {}, old2.token);
  assert.equal(r.body.challenge.status, 'declined');
});

test('privacy policy page is served', async () => {
  const res = await fetch(BASE + '/privacy');
  assert.equal(res.status, 200);
  assert.match(res.headers.get('Content-Type'), /text\/html/);
  assert.match(await res.text(), /Dimple privacy policy/);
});

test('apps older than MIN_BUILD are told to update before posting a score', async () => {
  assert.deepEqual((await call('GET', '/v1/app')).body, { minBuild: 202612200000 });
  const me = (await call('POST', '/v1/players', { name: 'Old Phone' })).body;
  const r = rounds[2], body = { shots: r.shots[0], strokes: r.scores[0] };
  // A build from before this check sends no build number; an older TestFlight build sends its own; and a
  // release build with a small number (one that missed its date stamp) isn't let off as a developer build.
  for (const build of [null, '202612172139', '1', '42']) {
    const res = await call('PUT', `/v1/rounds/${r.date}/1`, body, me.token, build);
    assert.equal(res.status, 426);
    assert.match(res.body.error, /Update Dimple/);
  }
  assert.equal((await call('PUT', `/v1/rounds/${r.date}/1`, body, me.token, '202612210800')).status, 200);
  // A Debug build run from Xcode says so and is never too old.
  assert.equal((await call('PUT', `/v1/rounds/${r.date}/2`, { shots: r.shots[1], strokes: r.scores[1] }, me.token, 'dev')).status, 200);
  // Reading boards still works on an old build.
  assert.equal((await call('GET', `/v1/leaderboard/${r.date}`, null, me.token, null)).status, 200);
});
