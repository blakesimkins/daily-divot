// The private /admin page: every player, signups, daily players, rounds, challenges, builds and Apple's
// TestFlight / App Store numbers, all on one page. Only for Blake: it asks for the password in the
// secret ADMIN_PASSWORD (any user name), and without that secret the page doesn't exist (404).
import { appleStats, appleReady } from './appstore.js';

const DAY = 864e5;
const tzOf = env => env.ADMIN_TZ || 'America/Denver';

/** YYYY-MM-DD for a moment, in Blake's time zone. */
export function dayIn(tz, ms) {
  return new Intl.DateTimeFormat('en-CA', { timeZone: tz, year: 'numeric', month: '2-digit', day: '2-digit' }).format(ms);
}
const addDays = (d, n) => new Date(Date.parse(d + 'T12:00:00Z') + n * DAY).toISOString().slice(0, 10);
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

/**
 * Remembers that a player used the app today, and with which build. Called on every signed-in request,
 * after the response is sent. Never throws: an older database without the visits table just skips it.
 */
export async function recordVisit(db, env, player, build) {
  const now = Date.now();
  const b = Number(build) > 0 && Number(build) < 1e13 ? Math.floor(Number(build)) : 0;
  await db.prepare(`INSERT INTO visits (player, date, build, first, last, calls) VALUES (?, ?, ?, ?, ?, 1)
    ON CONFLICT (player, date) DO UPDATE SET last = excluded.last, calls = calls + 1,
      build = CASE WHEN excluded.build > 0 THEN excluded.build ELSE build END`)
    .bind(player, dayIn(tzOf(env), now), b, now, now).run().catch(() => {});
}

async function sha(s) {
  return new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s)));
}
async function allowed(req, env) {
  const h = req.headers.get('Authorization') || '';
  if (!h.startsWith('Basic ')) return false;
  let pass = '';
  try { pass = atob(h.slice(6)).split(':').slice(1).join(':'); } catch { return false; }
  const [a, b] = await Promise.all([sha(pass), sha(env.ADMIN_PASSWORD)]);
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

const all = async (db, sql, ...args) => (await db.prepare(sql).bind(...args).all().catch(() => ({ results: [] }))).results;

export async function adminPage(req, env) {
  if (!env.ADMIN_PASSWORD) return new Response('not found', { status: 404 });
  if (!(await allowed(req, env))) {
    return new Response('Dimple admin: sign in', { status: 401, headers: { 'WWW-Authenticate': 'Basic realm="Dimple admin", charset="UTF-8"', 'Cache-Control': 'no-store' } });
  }
  const url = new URL(req.url);
  const db = env.DB, tz = tzOf(env), now = Date.now(), today = dayIn(tz, now);
  const span = Math.min(Math.max(Number(url.searchParams.get('days')) || 30, 7), 180);
  const days = Array.from({ length: span }, (_, i) => addDays(today, -i)); // newest first
  const since = days[days.length - 1];

  const [players, visits, rounds, chHoles, friends, chPlayers, challenges, devices, refusals, pushes] = await Promise.all([
    all(db, 'SELECT p.id, p.name, p.code, p.created, l.golfer FROM players p LEFT JOIN looks l ON l.player = p.id'),
    all(db, 'SELECT player, date, build, last FROM visits'),
    all(db, 'SELECT player, date, thru, to_par, updated FROM rounds'),
    all(db, 'SELECT player, MAX(created) AS last, COUNT(*) AS n FROM challenge_holes GROUP BY player, challenge'),
    all(db, 'SELECT a, COUNT(*) AS n FROM friends GROUP BY a'),
    all(db, `SELECT player, COUNT(*) AS n FROM (SELECT challenge AS c, player FROM challenge_players
      UNION SELECT id, from_player FROM challenges UNION SELECT id, to_player FROM challenges) GROUP BY player`),
    all(db, 'SELECT created FROM challenges WHERE created >= ?', Date.parse(since + 'T00:00:00Z') - DAY),
    all(db, 'SELECT DISTINCT player FROM devices'),
    all(db, 'SELECT COUNT(*) AS n FROM refusals WHERE created >= ?', now - 7 * DAY),
    all(db, 'SELECT status, COUNT(*) AS n FROM push_log WHERE created >= ? GROUP BY status', now - 7 * DAY),
  ]);
  // Apple's sales days are Pacific dates and appear a day later: ask for the last 7 finished days.
  const apple = await appleStats(env, days.slice(1, 8)).catch(e => ({ ready: true, errors: [e.message] }));

  // ---- per player ----
  const P = new Map(players.map(p => [p.id, { ...p, joined: dayIn(tz, p.created), days: new Set(), last: p.created, build: 0, buildAt: 0,
    dailies: 0, finished: 0, best: null, friends: 0, challenges: 0, alerts: false }]));
  const touch = (id, date, at) => { const p = P.get(id); if (!p) return; if (date) p.days.add(date); if (at > p.last) p.last = at; };
  for (const v of visits) {
    touch(v.player, v.date, v.last);
    const p = P.get(v.player);
    if (p && v.last >= p.buildAt && v.build) { p.build = v.build; p.buildAt = v.last; }
  }
  for (const r of rounds) {
    touch(r.player, r.date, r.updated);
    const p = P.get(r.player); if (!p) continue;
    p.dailies++;
    if (r.thru >= 9) { p.finished++; if (p.best === null || r.to_par < p.best) p.best = r.to_par; }
  }
  for (const h of chHoles) touch(h.player, dayIn(tz, h.last), h.last);
  for (const f of friends) if (P.has(f.a)) P.get(f.a).friends = f.n;
  for (const c of chPlayers) if (P.has(c.player)) P.get(c.player).challenges = c.n;
  for (const d of devices) if (P.has(d.player)) P.get(d.player).alerts = true;
  const list = [...P.values()].sort((a, b) => b.last - a.last);

  // ---- per day ----
  const D = new Map(days.map(d => [d, { date: d, signups: 0, active: new Set(), started: 0, finished: 0, challenges: 0 }]));
  for (const p of list) {
    D.get(p.joined) && D.get(p.joined).signups++;
    for (const d of p.days) D.get(d)?.active.add(p.id);
  }
  for (const r of rounds) { const d = D.get(r.date); if (d) { d.started++; if (r.thru >= 9) d.finished++; } }
  for (const c of challenges) D.get(dayIn(tz, c.created)) && D.get(dayIn(tz, c.created)).challenges++;
  const dayRows = [...D.values()];

  // ---- coming back ----
  const back = (minAge, test) => {
    const pool = list.filter(p => p.joined <= addDays(today, -minAge));
    const n = pool.filter(p => [...p.days].some(d => test(d, p.joined))).length;
    return { n, of: pool.length };
  };
  const day1 = back(1, (d, j) => d === addDays(j, 1));
  const week = back(7, (d, j) => d >= addDays(j, 7));
  const active7 = new Set(dayRows.slice(0, 7).flatMap(d => [...d.active]));
  const active30 = new Set(dayRows.slice(0, 30).flatMap(d => [...d.active]));
  const builds = {};
  for (const p of list) if (active7.has(p.id)) builds[p.build || 'unknown'] = (builds[p.build || 'unknown'] || 0) + 1;
  const pushOk = pushes.filter(x => x.status === 200).reduce((a, x) => a + x.n, 0);
  const pushAll = pushes.reduce((a, x) => a + x.n, 0);

  const html = render({ today, tz, list, dayRows, day1, week, active7, active30, builds, refused: refusals[0]?.n || 0, pushOk, pushAll, apple, span, now });
  return new Response(html, { headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'X-Robots-Tag': 'noindex', 'Referrer-Policy': 'no-referrer' } });
}

// ---------- the page ----------

const pct = ({ n, of }) => (of ? Math.round((100 * n) / of) + '%' : '–');
const par = n => (n === null || n === undefined ? '' : n === 0 ? 'E' : n > 0 ? '+' + n : String(n));
const nice = s => esc(String(s).toLowerCase().replace(/_/g, ' '));

function ago(ms, now) {
  const m = Math.round((now - ms) / 60e3);
  if (m < 2) return 'just now';
  if (m < 60) return m + ' min ago';
  const h = Math.round(m / 60);
  if (h < 24) return h + ' h ago';
  const d = Math.round(h / 24);
  return d + (d === 1 ? ' day ago' : ' days ago');
}
const short = d => new Date(d + 'T12:00:00Z').toLocaleDateString('en-US', { month: 'short', day: 'numeric', weekday: 'short', timeZone: 'UTC' });

function tile(label, value, note = '') {
  return `<div class="tile"><div class="v">${esc(value)}</div><div class="l">${esc(label)}</div>${note ? `<div class="n">${esc(note)}</div>` : ''}</div>`;
}

function appleSection(a, now) {
  if (!a.ready) {
    return `<p class="muted">Not connected yet. Add an App Store Connect API key as Cloudflare secrets
      <code>ASC_KEY</code>, <code>ASC_KEY_ID</code>, <code>ASC_ISSUER_ID</code> and <code>ASC_APP_ID</code>
      (and <code>ASC_VENDOR</code> for App Store downloads after launch) to see testers, installs and downloads here.</p>`;
  }
  const out = [];
  if (a.testers) {
    const s = a.testers.byState;
    out.push(`<div class="tiles">${tile('TestFlight testers', a.testers.total)}${tile('Installed', s.INSTALLED || 0)}${tile('Accepted, not installed', s.ACCEPTED || 0)}${tile('Invited', (s.INVITED || 0) + (s.NOT_INVITED || 0))}${tile('Joined by public link', a.testers.byInvite.PUBLIC_LINK || 0)}${tile('Sessions, 30 days', a.usage?.sessionCount ?? '–')}${tile('Crashes, 30 days', a.usage?.crashCount ?? '–')}</div>`);
  }
  if (a.groups?.length) {
    out.push(`<div class="scroll"><table><tr><th>Tester group</th><th>Public link</th><th class="r">Link views (30 d)</th><th class="r">Joined by link (30 d)</th></tr>
      ${a.groups.map(g => `<tr><td>${esc(g.name)}${g.internal ? ' <span class="muted">(internal)</span>' : ''}</td><td>${g.publicLink ? `<a href="${esc(g.publicLink)}">${esc(g.publicLink.replace('https://', ''))}</a>` : '<span class="muted">off</span>'}</td>
      <td class="r">${g.link ? (g.link.viewCount ?? '–') : ''}</td><td class="r">${g.link ? (g.link.acceptedCount ?? '–') : ''}</td></tr>`).join('')}</table></div>`);
  }
  if (a.builds?.length) {
    out.push(`<div class="scroll"><table><tr><th>Build</th><th>Uploaded</th><th class="r">Installs</th><th class="r">Sessions</th><th class="r">Crashes</th><th class="r">Feedback</th></tr>
      ${a.builds.map(b => `<tr><td>${esc(b.version)}${b.expired ? ' <span class="muted">(expired)</span>' : ''}</td><td>${b.uploaded ? ago(Date.parse(b.uploaded), now) : ''}</td>
      <td class="r">${b.installCount ?? '–'}</td><td class="r">${b.sessionCount ?? '–'}</td><td class="r">${b.crashCount ?? '–'}</td><td class="r">${b.feedbackCount ?? '–'}</td></tr>`).join('')}</table></div>`);
  }
  if (a.sales) {
    const total = a.sales.reduce((n, d) => n + d.downloads, 0);
    out.push(a.sales.length
      ? `<table><tr><th>App Store day</th><th class="r">Downloads</th><th class="r">Updates</th></tr>${a.sales.map(d => `<tr><td>${short(d.date)}</td><td class="r">${d.downloads}</td><td class="r">${d.updates}</td></tr>`).join('')}
        <tr><td><b>Last 7 days</b></td><td class="r"><b>${total}</b></td><td></td></tr></table>`
      : '<p class="muted">No App Store sales reports yet (they start the day after Dimple is in the App Store).</p>');
  } else {
    out.push('<p class="muted">App Store downloads: add the secret <code>ASC_VENDOR</code> (vendor number) once Dimple is in the App Store.</p>');
  }
  if (a.errors?.length) out.push(`<p class="warn">Apple didn't answer everything: ${a.errors.map(esc).join('; ')}</p>`);
  return out.join('');
}

function render(v) {
  const { list, dayRows, now } = v;
  const max = Math.max(1, ...dayRows.map(d => d.active.size));
  const new7 = dayRows.slice(0, 7).reduce((n, d) => n + d.signups, 0);
  const t = dayRows[0];
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex"><title>Dimple admin</title><style>
:root{--bg:#f6f8f4;--card:#fff;--ink:#17301f;--muted:#6b7d70;--line:#e2e8e0;--green:#2f8f4e;--bar:#9fd3a9}
@media (prefers-color-scheme:dark){:root{--bg:#0f1a13;--card:#16241b;--ink:#e6efe8;--muted:#8fa596;--line:#26382c;--green:#5cc27c;--bar:#2f6b40}}
*{box-sizing:border-box}body{margin:0;font:15px/1.4 -apple-system,system-ui,sans-serif;background:var(--bg);color:var(--ink)}
main{max-width:1100px;margin:auto;padding:16px}h1{font-size:22px;margin:4px 0}h2{font-size:17px;margin:28px 0 8px}
.muted{color:var(--muted)}.warn{color:#b5651d}code{font-size:13px}a{color:var(--green)}
.tiles{display:grid;grid-template-columns:repeat(auto-fill,minmax(140px,1fr));gap:8px;margin:8px 0}
.tile{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:10px 12px}.tile .v{font-size:24px;font-weight:700}
.tile .l{font-size:13px;color:var(--muted)}.tile .n{font-size:12px;color:var(--muted)}
.scroll{overflow-x:auto;margin:8px 0;background:var(--card);border:1px solid var(--line);border-radius:12px}
table{border-collapse:collapse;width:100%;background:var(--card);margin:8px 0;border-radius:12px}.scroll table{margin:0}
th,td{padding:6px 10px;border-bottom:1px solid var(--line);text-align:left;white-space:nowrap}th{font-size:12px;color:var(--muted);font-weight:600}
td.r,th.r{text-align:right}.bar{height:10px;background:var(--bar);border-radius:5px;min-width:2px}
input{font:inherit;padding:6px 10px;border:1px solid var(--line);border-radius:8px;width:100%;max-width:320px;background:var(--card);color:var(--ink)}
</style></head><body><main>
<h1>Dimple</h1><div class="muted">${esc(short(v.today))} · times in ${esc(v.tz)} · updated ${new Date(now).toLocaleTimeString('en-US', { timeZone: v.tz, hour: 'numeric', minute: '2-digit' })}</div>

<h2>Players</h2><div class="tiles">
${tile('Players', list.length)}${tile('New today', t.signups)}${tile('New, last 7 days', new7)}
${tile('Played today', t.active.size)}${tile('Active, last 7 days', v.active7.size)}${tile('Active, last 30 days', v.active30.size)}
${tile('Came back next day', pct(v.day1), `${v.day1.n} of ${v.day1.of}`)}${tile('Still playing after a week', pct(v.week), `${v.week.n} of ${v.week.of}`)}
${tile('Dailies finished today', t.finished)}${tile('Challenges today', t.challenges)}
</div>

<h2>Downloads and TestFlight</h2>${appleSection(v.apple, now)}

<h2>Day by day</h2><div class="scroll"><table><tr><th>Day</th><th class="r">New</th><th class="r">Active</th><th></th><th class="r">Dailies started</th><th class="r">Finished</th><th class="r">Challenges</th></tr>
${dayRows.map(d => `<tr><td>${short(d.date)}</td><td class="r">${d.signups || ''}</td><td class="r">${d.active.size || ''}</td><td style="min-width:90px;width:30%"><div class="bar" style="width:${(100 * d.active.size) / max}%"></div></td><td class="r">${d.started || ''}</td><td class="r">${d.finished || ''}</td><td class="r">${d.challenges || ''}</td></tr>`).join('')}
</table></div>
<div class="muted" style="margin-top:6px"><a href="?days=30">30 days</a> · <a href="?days=90">90 days</a> · <a href="?days=180">180 days</a></div>

<h2>All players (${list.length})</h2>
<input id="q" placeholder="Search names or codes" oninput="for(const r of document.querySelectorAll('#players tr[data-k]'))r.hidden=!r.dataset.k.includes(this.value.toLowerCase())">
<div class="scroll" style="margin-top:8px"><table id="players"><tr><th>Name</th><th>Code</th><th>Joined</th><th>Last seen</th><th class="r">Days played</th><th class="r">Dailies</th><th class="r">Finished</th><th class="r">Best</th><th class="r">Friends</th><th class="r">Challenges</th><th>Alerts</th><th>Build</th></tr>
${list.map(p => `<tr data-k="${esc((p.name + ' ' + p.code).toLowerCase())}"><td>${esc(p.name)}${p.golfer ? ` <span class="muted">· ${esc(p.golfer)}</span>` : ''}</td><td><code>${esc(p.code)}</code></td><td>${esc(short(p.joined))}</td><td>${ago(p.last, now)}</td>
<td class="r">${p.days.size}</td><td class="r">${p.dailies}</td><td class="r">${p.finished}</td><td class="r">${par(p.best)}</td><td class="r">${p.friends}</td><td class="r">${p.challenges}</td><td>${p.alerts ? 'on' : ''}</td><td class="muted">${p.build || ''}</td></tr>`).join('')}
</table></div>

<h2>Health, last 7 days</h2><div class="tiles">
${tile('Holes refused', v.refused, 'replay mismatches, old builds')}${tile('Alerts sent', v.pushAll)}${tile('Alerts Apple accepted', v.pushOk)}
${Object.entries(v.builds).sort((a, b) => String(b[0]).localeCompare(String(a[0]))).map(([b, n]) => tile(b === 'unknown' ? 'Build not known yet' : 'Build ' + b, n, 'active players')).join('')}
</div>
<p class="muted">Last seen, builds and "Active" include app opens only since this page went live. Before that they come from daily and challenge holes.</p>
</main></body></html>`;
}
