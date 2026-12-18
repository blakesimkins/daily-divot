// TestFlight and App Store numbers for the private /admin page, read from Apple's App Store Connect API.
// Needs an App Store Connect API key (Users and Access > Integrations > App Store Connect API, role
// "Developer" or higher is enough to read; Sales needs "Sales and Reports"). Secrets:
//   ASC_KEY        the .p8 file's text            ASC_KEY_ID     the key's ID
//   ASC_ISSUER_ID  the Issuer ID on that page     ASC_APP_ID     Dimple's Apple ID (App Information page)
//   ASC_VENDOR     optional: vendor number from Payments and Financial Reports, for App Store downloads
// Without them the page says how to add them, and everything else works as usual.

const API = 'https://api.appstoreconnect.apple.com';
const b64u = bytes => btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const text = s => new TextEncoder().encode(s);

export const appleReady = env => !!(env.ASC_KEY && env.ASC_KEY_ID && env.ASC_ISSUER_ID && env.ASC_APP_ID);

let token = null; // { jwt, at }: Apple allows up to 20 minutes; reuse for 15
let cache = null; // { at, data }: the page may be reloaded often; Apple's numbers move slowly

async function ascToken(env) {
  if (token && Date.now() - token.at < 15 * 60e3) return token.jwt;
  const der = Uint8Array.from(atob(env.ASC_KEY.replace(/-----[^-]+-----/g, '').replace(/\\n|\s/g, '')), c => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const at = Date.now(), now = Math.floor(at / 1000);
  const body = b64u(text(JSON.stringify({ alg: 'ES256', kid: env.ASC_KEY_ID, typ: 'JWT' }))) + '.'
    + b64u(text(JSON.stringify({ iss: env.ASC_ISSUER_ID, iat: now, exp: now + 19 * 60, aud: 'appstoreconnect-v1' })));
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, text(body));
  token = { jwt: body + '.' + b64u(sig), at };
  return token.jwt;
}

async function get(env, path, raw = false) {
  const res = await fetch((env.ASC_URL || API) + path, { headers: { authorization: 'Bearer ' + await ascToken(env) } });
  if (res.status === 404 && raw) return null; // no sales report for that day (yet)
  if (!res.ok) throw new Error(`${path.split('?')[0]}: Apple said ${res.status}`);
  return raw ? res : res.json();
}

/** Adds up every number in a metrics response's dataPoints, by name (installCount, sessionCount...). */
function sumValues(metrics) {
  const out = {};
  for (const d of metrics?.data || []) for (const p of d.dataPoints || []) for (const [k, v] of Object.entries(p.values || {})) {
    if (typeof v === 'number') out[k] = (out[k] || 0) + v;
  }
  return out;
}

/** App Store downloads for one day from the daily Sales summary (gzipped, tab-separated). */
async function salesDay(env, date) {
  const q = new URLSearchParams({
    'filter[frequency]': 'DAILY', 'filter[reportType]': 'SALES', 'filter[reportSubType]': 'SUMMARY',
    'filter[vendorNumber]': env.ASC_VENDOR, 'filter[reportDate]': date, 'filter[version]': '1_1',
  });
  const res = await get(env, '/v1/salesReports?' + q, true);
  if (!res) return null;
  const tsv = await new Response(res.body.pipeThrough(new DecompressionStream('gzip'))).text();
  const [head, ...rows] = tsv.trim().split('\n').map(l => l.split('\t'));
  const col = name => head.indexOf(name);
  const units = col('Units'), type = col('Product Type Identifier'), apple = col('Apple Identifier');
  let downloads = 0, updates = 0;
  for (const r of rows) {
    if (apple >= 0 && r[apple] !== String(env.ASC_APP_ID)) continue;
    const n = Number(r[units]) || 0, t = r[type] || '';
    if (/^7/.test(t)) updates += n;       // 7, 7F, 7T: updates
    else if (/^(1|3|F1)/.test(t)) downloads += n; // 1, 1F, 1T...: first downloads; 3, 3F: re-downloads
  }
  return { date, downloads, updates };
}

/**
 * Everything Apple knows that the server doesn't: TestFlight testers, installs and sessions per build,
 * public-link views, and (once Dimple is in the App Store) daily downloads. Each part fails on its own,
 * so one refused call still shows the rest. Never throws.
 */
export async function appleStats(env, days = []) {
  if (!appleReady(env)) return { ready: false };
  if (cache && Date.now() - cache.at < 10 * 60e3) return cache.data;
  const app = encodeURIComponent(env.ASC_APP_ID);
  const out = { ready: true, errors: [] };
  const part = async (name, fn) => { try { out[name] = await fn(); } catch (e) { out.errors.push(e.message); } };
  await Promise.all([
    part('testers', async () => {
      const counts = { total: 0, byState: {}, byInvite: {} };
      let path = `/v1/betaTesters?filter[apps]=${app}&fields[betaTesters]=state,inviteType&limit=200`;
      for (let i = 0; path && i < 20; i++) {
        const page = await get(env, path);
        for (const t of page.data || []) {
          counts.total++;
          const s = t.attributes?.state || 'UNKNOWN', inv = t.attributes?.inviteType || 'UNKNOWN';
          counts.byState[s] = (counts.byState[s] || 0) + 1;
          counts.byInvite[inv] = (counts.byInvite[inv] || 0) + 1;
        }
        path = page.links?.next ? page.links.next.replace(/^https:\/\/[^/]+/, '') : null;
      }
      return counts;
    }),
    part('usage', async () => sumValues(await get(env, `/v1/apps/${app}/metrics/betaTesterUsages?period=P30D`))),
    part('builds', async () => {
      const list = await get(env, `/v1/builds?filter[app]=${app}&sort=-uploadedDate&limit=6&fields[builds]=version,uploadedDate,expired`);
      return Promise.all((list.data || []).map(async b => ({
        version: b.attributes?.version, uploaded: b.attributes?.uploadedDate, expired: !!b.attributes?.expired,
        ...sumValues(await get(env, `/v1/builds/${b.id}/metrics/betaBuildUsages`).catch(() => null)),
      })));
    }),
    part('groups', async () => {
      const list = await get(env, `/v1/betaGroups?filter[app]=${app}&fields[betaGroups]=name,isInternalGroup,publicLinkEnabled,publicLink&limit=50`);
      return Promise.all((list.data || []).map(async g => ({
        name: g.attributes?.name, internal: !!g.attributes?.isInternalGroup, publicLink: g.attributes?.publicLinkEnabled ? g.attributes.publicLink : null,
        link: g.attributes?.publicLinkEnabled ? sumValues(await get(env, `/v1/betaGroups/${g.id}/metrics/publicLinkUsages?period=P30D`).catch(() => null)) : null,
      })));
    }),
    env.ASC_VENDOR && part('sales', async () => (await Promise.all(days.map(d => salesDay(env, d).catch(() => null)))).filter(Boolean)),
  ]);
  cache = { at: Date.now(), data: out };
  return out;
}
