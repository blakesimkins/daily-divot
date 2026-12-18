// Renders every golfer SVG to a 300x300 PNG in the app's asset catalog (golfer-<id>.imageset).
// Usage: python3 tools/avatars/avatars.py /tmp/av && node tools/avatars/render.cjs /tmp/av
// Needs Playwright with Chromium (the cloud dev box has it; on a Mac: npx playwright install chromium).
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
(async () => {
  const src = process.argv[2];
  const out = path.join(__dirname, '../../App/DailyDivot/Assets.xcassets/Golfers');
  fs.mkdirSync(out, { recursive: true });
  fs.writeFileSync(path.join(out, 'Contents.json'), JSON.stringify({ info: { author: 'xcode', version: 1 } }, null, 2) + '\n');
  const cast = JSON.parse(fs.readFileSync(path.join(src, 'cast.json')));
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 300, height: 300 } });
  for (const g of cast) {
    const svg = fs.readFileSync(path.join(src, g.id + '.svg'), 'utf8').replace('<svg ', '<svg width="300" height="300" ');
    await page.setContent(`<html><body style="margin:0;background:transparent">${svg}</body></html>`);
    const dir = path.join(out, `golfer-${g.id}.imageset`);
    fs.mkdirSync(dir, { recursive: true });
    await page.screenshot({ path: path.join(dir, `golfer-${g.id}.png`), omitBackground: true, clip: { x: 0, y: 0, width: 300, height: 300 } });
    fs.writeFileSync(path.join(dir, 'Contents.json'), JSON.stringify({
      images: [{ filename: `golfer-${g.id}.png`, idiom: 'universal' }],
      info: { author: 'xcode', version: 1 },
    }, null, 2) + '\n');
  }
  await browser.close();
  console.log(cast.length, 'golfers rendered to', out);
})();
