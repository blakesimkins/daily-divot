// The privacy policy, served at /privacy (linked from TestFlight and, later, the App Store listing).
// Keep it in step with what the app and this server really store (see schema.sql).
export const CONTACT_EMAIL = 'blakesimkins@gmail.com';
const UPDATED = 'December 18, 2026';

export function privacyPage() {
  const mail = `<a href="mailto:${CONTACT_EMAIL}">${CONTACT_EMAIL}</a>`;
  const html = `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Dimple privacy policy</title>
<style>body{font-family:-apple-system,system-ui,sans-serif;background:#bfe8ff;color:#22163a;margin:0;line-height:1.55}
main{background:#fff;border-radius:24px;padding:28px 24px;margin:16px auto;max-width:640px;box-shadow:0 6px 0 #22163a}
h1{font-size:28px;margin:0 0 4px}h2{font-size:19px;margin:28px 0 6px}.muted{color:#6b5f80;font-size:14px;margin:0}
ul{padding-left:20px}li{margin:6px 0}a{color:#d6334f}</style></head>
<body><main>
<h1>Dimple privacy policy</h1>
<p class="muted">Last updated ${UPDATED}</p>

<p>Dimple is a small daily golf game made by one person, Blake Simkins. It has no ads, no tracking and no
third-party analytics (the game's own server only counts which days you play, see below), and there are no accounts, emails or passwords. This page lists everything the game keeps about you.</p>

<h2>What stays on your phone</h2>
<p>Your ball and club looks, settings, badges, stats, past rounds and the round you're playing are saved on your
phone only. Deleting the app deletes them, except for one item: your secret player key (below) is kept in your
phone's Keychain so your leaderboard name comes back if you reinstall.</p>

<h2>What goes to the Dimple server</h2>
<p>To run the leaderboard, friends and challenges, the app talks to the game's own server (run on Cloudflare).
It stores:</p>
<ul>
<li><b>Your nickname</b>, which you choose. Other players can see it on the leaderboard and find it in friend search.
Please don't use your real full name if you'd rather not.</li>
<li><b>A player ID, a friend code and a secret player key.</b> These are random and made up by the game. The
server keeps only a scrambled (hashed) copy of the secret key.</li>
<li><b>Your scores and shots</b> for the daily course and friend challenges. Each shot is just the club, power and
direction, so the server can replay it and check the score.</li>
<li><b>Your friends list and challenges</b>: who you've added and who you've challenged.</li>
<li><b>Which days you open the game, and its build number</b>, so we can count daily players and know when
it's safe to stop supporting old builds.</li>
<li><b>If you turn on challenge alerts:</b> the push token Apple gives the app, and your time-zone offset so late
alerts arrive quietly. Turn alerts off in the app's settings and the token is removed.</li>
</ul>
<p>Like most web servers, Cloudflare may briefly log basic request details such as your IP address to keep the
service running and secure. Dimple doesn't store or use them.</p>

<h2>What isn't collected</h2>
<p>No name, email, phone number, contacts, location, photos, advertising ID or payment details. Nothing is sold or
shared with advertisers or data brokers. Dimple doesn't track you across other apps or websites.</p>

<h2>Who else handles data</h2>
<ul>
<li><b>Cloudflare</b> hosts the server and database.</li>
<li><b>Apple</b> delivers challenge alerts and, while Dimple is in beta, runs TestFlight. If you send feedback or
crash reports through TestFlight, Apple shares them with the developer under Apple's own privacy policy.</li>
</ul>

<h2>How long it's kept, and deleting it</h2>
<p>Leaderboard data is kept while the game is running so past days' boards keep working. To have your player,
scores and friends deleted from the server, email ${mail} with your nickname or friend code (shown on your
leaderboard screen) and it will be removed.</p>

<h2>Children</h2>
<p>Dimple isn't aimed at children under 13 and doesn't knowingly collect information from them. If you think a child
has used it, email ${mail} and their data will be deleted.</p>

<h2>Changes and questions</h2>
<p>If this policy changes, this page will be updated and the date above will change. Questions: ${mail}.</p>
</main></body></html>`;
  return new Response(html, { headers: { 'Content-Type': 'text/html; charset=utf-8' } });
}
