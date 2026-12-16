// End-to-end check of the Worker + local D1 database, using wrangler's local dev server.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, rmSync } from 'node:fs';
import { spawn, execFileSync } from 'node:child_process';

const PORT = 8799, BASE = `http://127.0.0.1:${PORT}`;
const rounds = JSON.parse(readFileSync(new URL('../../Tests/DivotCoreTests/Fixtures/rounds.json', import.meta.url)));
const persist = '.wrangler/test-state';
let dev;

before(async () => {
  rmSync(persist, { recursive: true, force: true });
  execFileSync('npx', ['wrangler', 'd1', 'execute', 'daily-divot', '--local', '--persist-to', persist, '--file=schema.sql'], { stdio: 'ignore' });
  dev = spawn('npx', ['wrangler', 'dev', '--local', '--port', String(PORT), '--persist-to', persist, '--var', 'OPEN_ALL_DAYS:1'], { stdio: 'ignore', detached: true });
  for (let i = 0; i < 100; i++) {
    try { if ((await fetch(BASE)).ok) return; } catch {}
    await new Promise(r => setTimeout(r, 300));
  }
  throw new Error('wrangler dev did not start');
});
after(() => { try { process.kill(-dev.pid); } catch {} });

async function call(method, path, body, token) {
  const res = await fetch(BASE + path, {
    method, body: body && JSON.stringify(body),
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) },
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
  assert.ok(fr.standing);
  const all = (await call('GET', `/v1/leaderboard/${date}?scope=all`, null, stranger.token)).body;
  assert.equal(all.total, 3);
  assert.equal(all.rows.find(x => x.me).name, 'Stranger');
  assert.equal(all.rows.find(x => x.name === 'Blake').done, true);
  console.log('  friends board:', JSON.stringify(fr.rows), 'standing:', JSON.stringify(fr.standing));

  const page = await (await fetch(`${BASE}/f/${blake.code}`)).text();
  assert.match(page, /Blake wants you/);
});
