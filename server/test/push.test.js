// Push notifications end to end: the Worker talks to a stand-in for Apple's push service.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { rmSync, readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { spawn, execFileSync } from 'node:child_process';
import { generateKeyPairSync, verify } from 'node:crypto';
import { isNight } from '../src/push.js';

const PORT = 8797, APNS = 8796, BASE = `http://127.0.0.1:${PORT}`;
const persist = '.wrangler/test-push';
const date = JSON.parse(readFileSync(new URL('../../Tests/DivotCoreTests/Fixtures/rounds.json', import.meta.url)))[0].date;
const { privateKey, publicKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' });
const dawdle = Array(10).fill([3, 0.02, 0]); // 10 tiny putts: always a 10
const sent = [];
const refuse = {}; // token -> [status, reason]
let dev, apns;

before(async () => {
  apns = createServer((req, res) => {
    let body = '';
    req.on('data', d => { body += d; }).on('end', () => {
      const token = req.url.split('/').pop();
      sent.push({ token, url: req.url, headers: req.headers, ...JSON.parse(body) });
      const [status, reason] = refuse[token] || [200];
      res.writeHead(status, { 'content-type': 'application/json' }).end(reason ? JSON.stringify({ reason }) : '');
    });
  }).listen(APNS, '127.0.0.1');
  rmSync(persist, { recursive: true, force: true });
  execFileSync('npx', ['wrangler', 'd1', 'execute', 'daily-divot', '--local', '--persist-to', persist, '--file=schema.sql'], { stdio: 'ignore' });
  const pem = privateKey.export({ type: 'pkcs8', format: 'pem' }).replace(/\n/g, '\\n');
  const vars = { OPEN_ALL_DAYS: 1, CHALLENGE_TTL_MS: 12000, APNS_URL: `http://127.0.0.1:${APNS}`, APNS_KEY_ID: 'TESTKEY123', APNS_KEY: pem };
  dev = spawn('npx', ['wrangler', 'dev', '--local', '--test-scheduled', '--port', String(PORT), '--persist-to', persist,
    ...Object.entries(vars).flatMap(([k, v]) => ['--var', `${k}:${v}`])], { stdio: 'ignore', detached: true });
  for (let i = 0; i < 100; i++) {
    try { if ((await fetch(BASE)).ok) return; } catch {}
    await new Promise(r => setTimeout(r, 300));
  }
  throw new Error('wrangler dev did not start');
});
after(() => { try { process.kill(-dev.pid); } catch {} apns.close(); apns.closeAllConnections(); });

async function call(method, path, body, token) {
  const res = await fetch(BASE + path, {
    method, body: body && JSON.stringify(body),
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) },
  });
  return { status: res.status, body: await res.json() };
}
const sleep = ms => new Promise(r => setTimeout(r, ms));
const cron = async () => { assert.ok((await fetch(BASE + '/__scheduled?cron=*/30+*+*+*+*')).ok); await sleep(400); };
/** The pushes that arrived since the last look. */
async function arrived() { await sleep(400); return sent.splice(0); }

test('night is 10 PM to 8 AM on the phone', () => {
  const at = h => Date.UTC(2026, 11, 16, h);
  assert.equal(isNight(0, at(21)), false);
  assert.equal(isNight(0, at(22)), true);
  assert.equal(isNight(0, at(7)), true);
  assert.equal(isNight(0, at(8)), false);
  assert.equal(isNight(-420, at(5)), true);  // 10 PM in Denver
  assert.equal(isNight(-420, at(20)), false); // 1 PM in Denver
});

test('challenge notifications: new, result, ending soon, time ran out', async () => {
  const ann = (await call('POST', '/v1/players', { name: 'Ann' })).body;
  const ben = (await call('POST', '/v1/players', { name: 'Ben' })).body;
  await call('POST', '/v1/friends', { code: ben.code }, ann.token);
  const A = 'aa'.repeat(32), B = 'bb'.repeat(32), B2 = 'cc'.repeat(32);
  assert.equal((await call('POST', '/v1/devices', { token: A }, null)).status, 401);
  assert.equal((await call('POST', '/v1/devices', { token: 'nope' }, ann.token)).status, 400);
  assert.equal((await call('POST', '/v1/devices', { token: A, tz: -420 }, ann.token)).status, 200);
  assert.equal((await call('POST', '/v1/devices', { token: B.toUpperCase(), sandbox: true }, ben.token)).status, 200);
  assert.equal((await call('POST', '/v1/devices', { token: B2 }, ben.token)).status, 200);

  // A new challenge reaches both of Ben's phones, and not Ann's. One phone has deleted the app.
  refuse[B2] = [410, 'Unregistered'];
  const c = (await call('POST', '/v1/challenges', { to: ben.id, world: 'moon', date }, ann.token)).body.challenge;
  let got = await arrived();
  assert.deepEqual(got.map(g => g.token).sort(), [B, B2]);
  const p = got.find(g => g.token === B);
  assert.equal(p.url, '/3/device/' + B);
  assert.equal(p.aps.alert.title, 'Ann challenged you');
  assert.match(p.aps.alert.body, /Moon Base/);
  assert.equal(p.aps.sound, 'default');
  assert.equal(p.challenge, c.id);
  assert.equal(p.headers['apns-topic'], 'com.blakesimkins.dailydivot');
  assert.equal(p.headers['apns-push-type'], 'alert');

  // Apple's token: ES256, our key and team, really signed with the .p8 key.
  const [h, b, sig] = p.headers.authorization.replace('bearer ', '').split('.');
  const part = s => JSON.parse(Buffer.from(s, 'base64url'));
  assert.deepEqual(part(h), { alg: 'ES256', kid: 'TESTKEY123' });
  assert.equal(part(b).iss, 'CBD7REQZX5');
  assert.ok(Math.abs(part(b).iat - Date.now() / 1000) < 60);
  assert.ok(verify('sha256', Buffer.from(`${h}.${b}`), { key: publicKey, dsaEncoding: 'ieee-p1363' }, Buffer.from(sig, 'base64url')));

  // Ending soon: each player once, and the deleted app is no longer tried.
  await cron();
  got = await arrived();
  assert.deepEqual(got.map(g => g.token).sort(), [A, B]);
  assert.match(got[0].aps.alert.title, /ends soon/);
  assert.equal(got.find(g => g.token === A).headers.authorization, p.headers.authorization, 'token is reused');
  await cron();
  assert.equal((await arrived()).length, 0, 'never twice');

  // Ann finishes, then Ben: only Ann (who was waiting) is told the result.
  for (let n = 1; n <= 9; n++) assert.equal((await call('PUT', `/v1/challenges/${c.id}/holes/${n}`, { shots: dawdle }, ann.token)).status, 200);
  assert.equal((await arrived()).length, 0);
  for (let n = 1; n <= 9; n++) await call('PUT', `/v1/challenges/${c.id}/holes/${n}`, { shots: dawdle }, ben.token);
  await call('PUT', `/v1/challenges/${c.id}/holes/9`, { shots: dawdle }, ben.token); // a retried post
  got = await arrived();
  assert.deepEqual(got.map(g => [g.token, g.aps.alert.title]), [[A, 'You tied with Ben']]);

  // Time runs out with only Ben finished: both hear how it ended. A declined one stays quiet.
  const d = (await call('POST', '/v1/challenges', { to: ben.id, world: 'links', date }, ann.token)).body.challenge;
  const no = (await call('POST', '/v1/challenges', { to: ben.id, world: 'city', date }, ann.token)).body.challenge;
  await call('POST', `/v1/challenges/${no.id}/decline`, {}, ben.token);
  for (let n = 1; n <= 9; n++) await call('PUT', `/v1/challenges/${d.id}/holes/${n}`, { shots: dawdle }, ben.token);
  await arrived();
  await sleep(Math.max(0, d.expires - Date.now()) + 500);
  await cron();
  got = await arrived();
  assert.deepEqual(got.filter(g => g.challenge === d.id).map(g => [g.token, g.aps.alert.title]).sort(),
    [[A, 'Ben won the challenge'], [B, 'You beat Ann!']]);
  assert.equal(got.filter(g => g.challenge === no.id).length, 0);

  // Turning alerts off stops them; a phone that changes hands follows its new player.
  assert.equal((await call('DELETE', '/v1/devices/' + B, null, ann.token)).status, 200);
  await call('POST', '/v1/challenges', { to: ben.id, world: 'cove', date }, ann.token);
  assert.equal((await arrived()).length, 1, "someone else can't turn Ben's off");
  await call('DELETE', '/v1/devices/' + B, null, ben.token);
  await call('POST', '/v1/challenges', { to: ben.id, world: 'lava', date }, ann.token);
  assert.equal((await arrived()).length, 0);
  await call('POST', '/v1/devices', { token: A }, ben.token);
  await call('POST', '/v1/challenges', { to: ben.id, world: 'glacier', date }, ann.token);
  assert.deepEqual((await arrived()).map(g => g.token), [A]);
});
