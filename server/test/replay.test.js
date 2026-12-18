// The server's replay check must give exactly the scores the app (DivotCore) gives.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { replayHole, holeFor } from '../src/replay.js';

const rounds = JSON.parse(readFileSync(new URL('../../Tests/DivotCoreTests/Fixtures/rounds.json', import.meta.url)));

test('replays match DivotCore on 12 daily courses, two of them on the weekly plan', () => {
  let t0 = performance.now(), shots = 0;
  for (const r of rounds) for (let i = 0; i < 9; i++) {
    assert.deepEqual(replayHole(holeFor(r.date, i), r.shots[i]), { strokes: r.scores[i] }, `${r.date} hole ${i + 1}`);
    shots += r.shots[i].length;
  }
  console.log(`  ${shots} shots replayed in ${(performance.now() - t0).toFixed(0)} ms`);
});

test('tampered rounds are rejected', () => {
  const r = rounds[1];
  const i = r.shots.findIndex(s => s.length > 1);
  assert.ok(replayHole(holeFor(r.date, i), r.shots[i].slice(0, -1)).error);
  assert.ok(replayHole(holeFor(r.date, i), [...r.shots[i], [3, 0.5, 0]]).error);
});
