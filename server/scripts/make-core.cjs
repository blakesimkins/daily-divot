// Builds src/core.gen.js, an ES module copy of tools/core.js (the web game's generator and physics),
// so the Worker replays shots with exactly the same code. Run after tools/core.js changes:
//   node scripts/make-core.cjs
const fs = require('fs'), path = require('path');
const src = fs.readFileSync(path.join(__dirname, '..', '..', 'tools', 'core.js'), 'utf8');
const out = '// GENERATED from tools/core.js by server/scripts/make-core.cjs. Do not edit.\n' + src +
  '\nexport { hash, THEMES, makeCourse, holeOf, hAt, topAt, closestPath, pointAt, phys, ball, R, CLUBS, G0, ROUGHISH, clubSpin, swipe, psin, pcos, patan2 };\n';
fs.writeFileSync(path.join(__dirname, '..', 'src', 'core.gen.js'), out);
