// The private /admin page end to end: password, visits, players and the Apple section (stand-in Apple API).
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, rmSync } from 'node:fs';
import { createServer } from 'node:http';
import { spawn, execFileSync } from 'node:child_process';
import { generateKeyPairSync } from 'node:crypto';
import { gzipSync } from 'node:zlib';

const PORT = 8795, ASC = 8794, BASE = `http://127.0.0.1:${PORT}`;
const persist = '.wrangler/test-admin';
const r = JSON.parse(readFileSync(new URL('../../Tests/DivotCoreTests/Fixtures/rounds.json', import.meta.url)))[0];
const { privateKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' });
const pem = privateKey.export({ type: 'pkcs8', format: 'pem' });
const asked = [];
let dev, asc;

const metric = values => ({ data: [{ dataPoints: [{ values }] }] });
function apple(req, res) {
  asked.push({ url: req.url, auth: req.headers.authorization });
  const u = new URL(req.url, 'http://x'), path = u.pathname;
  const send = (body, status = 200) => res.writeHead(status, { 'content-type': 'application/json' }).end(JSON.stringify(body));
  if (path === '/v1/betaTesters') return send({ data: [
    { attributes: { state: 'INSTALLED', inviteType: 'PUBLIC_LINK' } }, { attributes: { state: 'INSTALLED', inviteType: 'EMAIL' } },
    { attributes: { state: 'ACCEPTED', inviteType: 'PUBLIC_LINK' } }], links: {} });
  if (path === '/v1/apps/123/metrics/betaTesterUsages') return send(metric({ sessionCount: 41, crashCount: 2 }));
  if (path === '/v1/builds') return send({ data: [{ id: 'b1', attributes: { version: '202612172235', uploadedDate: new Date().toISOString() } }] });
  if (path === '/v1/builds/b1/metrics/betaBuildUsages') return send(metric({ installCount: 17, sessionCount: 30, crashCount: 1, feedbackCount: 3 }));
  if (path === '/v1/betaGroups') return send({ data: [{ id: 'g1', attributes: { name: 'Beta List', publicLinkEnabled: true, publicLink: 'https://testflight.apple.com/join/TEST' } }] });
  if (path === '/v1/betaGroups/g1/metrics/publicLinkUsages') return send(metric({ viewCount: 90, acceptedCount: 25 }));
  if (path === '/v1/salesReports') {
    const tsv = 'Provider\tUnits\tProduct Type Identifier\tApple Identifier\nAPPLE\t5\t1F\t123\nAPPLE\t2\t7F\t123\nAPPLE\t9\t1F\t999\n';
    return res.writeHead(200, { 'content-type': 'application/a-gzip' }).end(gzipSync(tsv));
  }
  send({ errors: [{ status: '404' }] }, 404);
}

before(async () => {
  asc = createServer(apple).listen(ASC, '127.0.0.1');
  rmSync(persist, { recursive: true, force: true });
  execFileSync('npx', ['wrangler', 'd1', 'execute', 'daily-divot', '--local', '--persist-to', persist, '--file=schema.sql'], { stdio: 'ignore' });
  dev = spawn('npx', ['wrangler', 'dev', '--local', '--port', String(PORT), '--persist-to', persist,
    '--var', 'OPEN_ALL_DAYS:1', '--var', 'ADMIN_PASSWORD:fore!', '--var', `ASC_URL:http://127.0.0.1:${ASC}`,
    '--var', `ASC_KEY:${pem.replace(/\n/g, '\\n')}`, '--var', 'ASC_KEY_ID:K1', '--var', 'ASC_ISSUER_ID:I1', '--var', 'ASC_APP_ID:123', '--var', 'ASC_VENDOR:V1',
  ], { stdio: 'ignore', detached: true });
  for (let i = 0; i < 100; i++) {
    try { if ((await fetch(BASE)).ok) return; } catch {}
    await new Promise(res => setTimeout(res, 300));
  }
  throw new Error('wrangler dev did not start');
});
after(() => { try { process.kill(-dev.pid); } catch {} asc.close(); });

const call = async (method, path, body, token, build = '202612172235') => (await fetch(BASE + path, {
  method, body: body && JSON.stringify(body),
  headers: { 'Content-Type': 'application/json', 'X-Dimple-Build': build, ...(token ? { Authorization: 'Bearer ' + token } : {}) },
})).json();
const admin = (pass, q = '') => fetch(BASE + '/admin' + q, { headers: pass ? { Authorization: 'Basic ' + btoa('blake:' + pass) } : {} });

test('admin page: password, every player, usage and Apple numbers', async () => {
  assert.equal((await admin()).status, 401);
  assert.equal((await admin('wrong')).status, 401);
  assert.match((await admin()).headers.get('www-authenticate'), /Basic/);

  const milo = await call('POST', '/v1/players', { name: 'Milo' });
  const quiet = await call('POST', '/v1/players', { name: 'Quiet <b>One</b>' }, null, '1');
  for (let h = 0; h < 9; h++) await call('PUT', `/v1/rounds/${r.date}/${h + 1}`, { shots: r.shots[h] }, milo.token);
  await call('GET', '/v1/me', null, quiet.token, '202612162218');
  await new Promise(res => setTimeout(res, 300)); // visits are written after each answer

  const res = await admin('fore!');
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('cache-control'), 'no-store');
  const html = await res.text();
  assert.match(html, /All players \(2\)/);
  assert.match(html, />Milo</);
  assert.match(html, /Quiet &lt;b&gt;One&lt;\/b&gt;/, 'names are escaped');
  assert.match(html, /202612162218/, 'build from the latest visit');
  assert.match(html, />Players<\/div>/);
  // Apple: testers by state, link views, build installs, App Store downloads for this app only.
  assert.match(html, /<div class="v">3<\/div><div class="l">TestFlight testers/);
  assert.match(html, /<div class="v">2<\/div><div class="l">Installed/);
  assert.match(html, /<td class="r">90<\/td><td class="r">25<\/td>/);
  assert.match(html, /<td class="r">17<\/td><td class="r">30<\/td>/);
  assert.match(html, /<td class="r"><b>35<\/b><\/td>/, '7 days x 5 downloads of app 123');
  assert.doesNotMatch(html, /Apple didn't answer/);
  // Apple got a signed ES256 token for App Store Connect.
  const [h, p] = asked[0].auth.slice(7).split('.').slice(0, 2).map(s => JSON.parse(Buffer.from(s, 'base64url')));
  assert.deepEqual([h.alg, h.kid, p.iss, p.aud], ['ES256', 'K1', 'I1', 'appstoreconnect-v1']);
  // Reloading within 10 minutes doesn't ask Apple again.
  const n = asked.length;
  assert.equal((await admin('fore!', '?days=90')).status, 200);
  assert.equal(asked.length, n);
});
