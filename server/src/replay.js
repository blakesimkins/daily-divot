// Server-side score check. Mirrors DivotCore's HolePlay / Shots / Replay (Sources/DivotCore)
// on top of the web game's own physics (core.gen.js), so a posted hole only counts if its
// shots really produce that score.
import { hash, THEMES, makeCourse, holeOf, hAt, topAt, closestPath, pointAt, phys, ball, R, CLUBS, G0, ROUGHISH, clubSpin, swipe } from './core.gen.js';

const MAX_STROKES = 10, TAP_IN = 2.6, STEP = 1 / 240, MAX_STEPS = 240 * 40;
const cl = (v, a, b) => (v < a ? a : v > b ? b : v);

const cache = new Map();
/** Today's official course for a "YYYY-MM-DD" date (same as Swift `Course(date:)`). */
export function dailyCourse(date) {
  let co = cache.get(date);
  if (!co) {
    co = makeCourse(date, hash('divot3:' + date));
    if (cache.size > 8) cache.clear();
    cache.set(date, co);
  }
  return co;
}

function resetBall(x, y, z) {
  Object.assign(ball, { x, y, z, vx: 0, vy: 0, vz: 0, spin: 0, sw: 0, land: false, air: false, pinHits: 0, lie: 'fair', nx: 0, ny: 1, nz: 0, restT: 0, flyT: 0, moving: false });
}

function settle(H) {
  for (let i = 0; i < 240; i++) {
    ball.vx = ball.vz = 0;
    const r = phys(H, STEP);
    if (r && r !== 'rest') break;
  }
  ball.vx = ball.vy = ball.vz = 0;
}

function launch(H, club, p, yaw) {
  const c = CLUBS[club];
  let v = c.v * p * Math.sqrt(H.g / G0);
  if (club < 3) {
    const sandy = ball.lie === 'sand' || ball.lie === 'dust';
    v *= sandy ? (club === 2 ? 0.85 : 0.55) : ROUGHISH[ball.lie] || 1;
  }
  const dx = Math.sin(yaw), dz = Math.cos(yaw);
  if (club === 3) {
    const dn = dx * ball.nx + dz * ball.nz;
    const tx = dx - dn * ball.nx, ty = -dn * ball.ny, tz = dz - dn * ball.nz;
    const l = Math.hypot(tx, ty, tz) || 1;
    return [tx / l * v, ty / l * v, tz / l * v];
  }
  const a = c.loft * Math.PI / 180;
  return [dx * v * Math.cos(a), v * Math.sin(a), dz * v * Math.cos(a)];
}

function isSafe(H, x, z) {
  if (H.th.kind === 'platform') return topAt(H, x, z, true) != null && !H.boxes.some(o => !o.ground && Math.hypot(x - o.x, z - o.z) < o.hx + o.hz + 1);
  const h = hAt(H, x, z);
  if (h < -20 || (H.th.sea != null && h < H.th.sea + 0.3)) return false;
  if (H.ponds.some(p => Math.hypot(x - p.x, z - p.z) < p.r + 4) || H.bands.some(b => Math.abs((x - b.x) * b.tx + (z - b.z) * b.tz) < b.w + 4)) return false;
  return !H.boxes.some(o => Math.hypot(x - o.x, z - o.z) < o.hx + o.hz + 1) && !H.cyls.some(o => Math.hypot(x - o.x, z - o.z) < o.r + 1.5);
}

function drop(H, last) {
  const c = closestPath(H.path, ball.x, ball.z), lastT = closestPath(H.path, last.x, last.z).t;
  let t = cl(c.t, 0, H.len - H.gr - 3);
  const p0 = pointAt(H.path, t);
  const lat = cl((ball.x - p0.x) * -p0.tz + (ball.z - p0.z) * p0.tx, -(H.fw - 3), H.fw - 3);
  for (let k = 0; k < 120 && t >= Math.min(lastT, 0) - 1; k++, t -= 2.5) {
    const p = pointAt(H.path, Math.max(0, t));
    for (const off of [lat, lat * 0.5, 0]) {
      const x = p.x - p.tz * off, z = p.z + p.tx * off;
      if (isSafe(H, x, z)) {
        ball.x = x; ball.z = z;
        ball.y = (H.th.kind === 'platform' ? topAt(H, x, z, true) : hAt(H, x, z)) + R + 0.05;
        return;
      }
    }
  }
  ball.x = last.x; ball.y = last.y; ball.z = last.z;
}

/**
 * Replays one hole. `shots` is a list of [club 0-3, power 0-1, yaw radians], plus, when the player swiped
 * spin mid-air, [..., dir (1 backspin, -1 topspin), step (physics steps after the strike when the swipe came)].
 * Returns { strokes } when the shots finish the hole exactly, or { error }.
 */
export function replayHole(H, shots) {
  resetBall(H.tee.x, H.tee.y + R, H.tee.z);
  settle(H);
  let strokes = 0, finished = false;
  for (const [club, power, yaw, spinDir, spinStep] of shots) {
    if (finished) return { error: 'shots after the hole was finished' };
    const last = { x: ball.x, y: ball.y, z: ball.z };
    const v = launch(H, club, cl(power, 0, 1), yaw);
    Object.assign(ball, { vx: v[0], vy: v[1], vz: v[2], restT: 0, flyT: 0, air: club !== 3, spin: clubSpin(H, club), sw: 0, land: false });
    ball.y += 0.02;
    strokes++;
    let res = null;
    for (let n = 0; !res; n++) {
      if (spinDir && n === spinStep) swipe(H, club, spinDir);
      res = phys(H, STEP);
      if (!res && n + 1 > MAX_STEPS) res = 'rest';
    }
    ball.vx = ball.vy = ball.vz = 0;
    if (res === 'holed') { finished = true; continue; }
    if (res === 'water' || res === 'lava' || res === 'out') { strokes++; drop(H, last); }
    settle(H);
    if (Math.hypot(ball.x - H.cup.x, ball.z - H.cup.z) < TAP_IN && ball.lie === H.th.green) { strokes++; finished = true; continue; }
    if (strokes >= MAX_STROKES) { strokes = MAX_STROKES; finished = true; continue; }
  }
  return finished ? { strokes } : { error: 'shots do not finish the hole' };
}

/** Checks the shape of posted shots before replaying them. */
export function validShots(shots) {
  return Array.isArray(shots) && shots.length >= 1 && shots.length <= MAX_STROKES &&
    shots.every(s => Array.isArray(s) && (s.length === 3 || (s.length === 5 && (s[3] === 1 || s[3] === -1) && Number.isInteger(s[4]) && s[4] >= 0)) && Number.isInteger(s[0]) && s[0] >= 0 && s[0] <= 3 &&
      Number.isFinite(s[1]) && Number.isFinite(s[2]) && Math.abs(s[2]) < 100);
}

export function holeFor(date, i) { return holeOf(dailyCourse(date), i); }

/** A friend challenge's course: the chosen world, a layout of its own (same as Swift `Challenge.course`). */
export function challengeCourse(id, world, date) {
  const key = 'ch:' + id;
  let co = cache.get(key);
  if (!co) {
    const th = THEMES.find(t => t.id === world);
    if (!th) return null;
    co = makeCourse(date, hash('challenge:' + id), th);
    if (cache.size > 8) cache.clear();
    cache.set(key, co);
  }
  return co;
}

export function worldExists(world) { return THEMES.some(t => t.id === world); }
export function worldName(world) { return THEMES.find(t => t.id === world)?.name ?? world; }
export { holeOf };
