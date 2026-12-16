// Push notifications through Apple's push service (APNs): a short-lived ES256 token signed with the
// team's .p8 key, then one POST per phone. Needs the secrets APNS_KEY (the .p8 file's text) and
// APNS_KEY_ID; without them nothing is sent and the rest of the server works as usual.

let cached = null; // { id, jwt, at }: Apple wants the same token reused for 20-60 minutes

const b64u = bytes => btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const text = s => new TextEncoder().encode(s);

export const pushReady = env => !!(env.APNS_KEY && env.APNS_KEY_ID && env.APNS_TEAM_ID && env.APNS_TOPIC);

async function providerToken(env) {
  if (cached && cached.id === env.APNS_KEY_ID && Date.now() - cached.at < 50 * 60e3) return cached.jwt;
  const der = Uint8Array.from(atob(env.APNS_KEY.replace(/-----[^-]+-----/g, '').replace(/\\n|\s/g, '')), c => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const at = Date.now();
  const body = b64u(text(JSON.stringify({ alg: 'ES256', kid: env.APNS_KEY_ID }))) + '.'
    + b64u(text(JSON.stringify({ iss: env.APNS_TEAM_ID, iat: Math.floor(at / 1000) })));
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, text(body));
  cached = { id: env.APNS_KEY_ID, jwt: body + '.' + b64u(sig), at };
  return cached.jwt;
}

/** Is it night (10 PM to 8 AM) where this phone is? */
export function isNight(tz, now = Date.now()) {
  const hour = new Date(now + (tz || 0) * 60e3).getUTCHours();
  return hour >= 22 || hour < 8;
}

/**
 * Sends one notification to every phone a player uses. Never throws: a failed push must not break a score.
 * msg: { title, body, challenge, kind, until, gentle }. `gentle` ones arrive silently at night.
 */
export async function pushTo(db, env, player, msg) {
  if (!pushReady(env)) return;
  try {
    const { results } = await db.prepare('SELECT token, sandbox, tz FROM devices WHERE player = ? ORDER BY updated DESC LIMIT 10').bind(player).all();
    await Promise.all(results.map(d => sendOne(db, env, d, msg).catch(e => console.error('push failed', e.message))));
  } catch (e) {
    console.error('push failed', e.message);
  }
}

async function sendOne(db, env, device, msg) {
  const quiet = msg.gentle && isNight(device.tz);
  const aps = { alert: { title: msg.title, body: msg.body }, 'thread-id': 'challenges', 'interruption-level': quiet ? 'passive' : 'active' };
  if (!quiet) aps.sound = 'default';
  const host = env.APNS_URL || (device.sandbox ? 'https://api.sandbox.push.apple.com' : 'https://api.push.apple.com');
  const res = await fetch(`${host}/3/device/${device.token}`, {
    method: 'POST',
    headers: {
      authorization: 'bearer ' + await providerToken(env),
      'apns-topic': env.APNS_TOPIC,
      'apns-push-type': 'alert',
      'apns-priority': quiet ? '5' : '10',
      'apns-expiration': String(Math.floor((msg.until || Date.now() + 24 * 3600e3) / 1000)),
      'apns-collapse-id': `${msg.challenge}-${msg.kind}`,
    },
    body: JSON.stringify({ aps, challenge: msg.challenge }),
  });
  if (res.ok) return;
  const reason = (await res.json().catch(() => ({}))).reason || '';
  // The app was deleted, or the token was never valid here: stop sending to it.
  if (res.status === 410 || reason === 'BadDeviceToken' || reason === 'DeviceTokenNotForTopic') {
    await db.prepare('DELETE FROM devices WHERE token = ?').bind(device.token).run();
  } else if (reason === 'ExpiredProviderToken') {
    cached = null;
  }
  console.error('push refused', res.status, reason);
}
