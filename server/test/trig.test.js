// The server's portable sin, cos and atan2 (from tools/core.js) must give exactly the bits pinned in
// Tests/DivotCoreTests/Fixtures/trig.json, which DivotCore's Trig.swift is held to as well.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { psin, pcos, patan2 } from '../src/core.gen.js';

const fx = JSON.parse(readFileSync(new URL('../../Tests/DivotCoreTests/Fixtures/trig.json', import.meta.url)));
const F = new Float64Array(1), B = new BigUint64Array(F.buffer);
const d = h => { B[0] = BigInt('0x' + h); return F[0]; };
const hex = v => { F[0] = v; return B[0].toString(16).padStart(16, '0'); };
const same = (v, h) => hex(v) === h || (v !== v && d(h) !== d(h));

test('portable trig matches the pinned bits', () => {
  const bad = [];
  for (const [x, s, c] of fx.trig) {
    if (!same(psin(d(x)), s)) bad.push(['sin', d(x)]);
    if (!same(pcos(d(x)), c)) bad.push(['cos', d(x)]);
  }
  for (const [y, x, a] of fx.atan2) if (!same(patan2(d(y), d(x)), a)) bad.push(['atan2', d(y), d(x)]);
  assert.deepEqual(bad.slice(0, 10), []);
  assert.ok(fx.trig.length + fx.atan2.length > 2500);
});
