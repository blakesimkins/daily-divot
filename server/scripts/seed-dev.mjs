// Fills a local dev server with a few friends who played a day's course (for trying the app).
// Usage: node scripts/seed-dev.mjs [http://localhost:8787] [YYYY-MM-DD]
// Prints the friends' codes, to pass to the app as -lbfriends CODE1,CODE2,CODE3.
import { readFileSync } from 'node:fs';
const base = process.argv[2] || 'http://localhost:8787';
const date = process.argv[3];
const rounds = JSON.parse(readFileSync(new URL('../../Tests/DivotCoreTests/Fixtures/rounds.json', import.meta.url)));
const r = rounds.find(x => x.date === date);
if (!r) { console.error('No fixture round for', date, '- have', rounds.map(x => x.date).join(', ')); process.exit(1); }
const call = async (method, path, body, token) => {
  const res = await fetch(base + path, { method, body: body && JSON.stringify(body), headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) } });
  return res.json();
};
const codes = [];
for (const [name, holes] of [['Sam', 9], ['Jess', 5], ['Marco', 3]]) {
  const p = await call('POST', '/v1/players', { name });
  for (let h = 0; h < holes; h++) await call('PUT', `/v1/rounds/${date}/${h + 1}`, { shots: r.shots[h] }, p.token);
  codes.push(p.code);
  console.log(name, p.code, 'thru', holes);
}
console.log('-lbfriends', codes.join(','));
