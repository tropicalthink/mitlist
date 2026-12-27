// Photographs the same screens drawn by Flutter's own engine and by ours
// (web_engine/README.md), in the households of live.mjs, and says where the two
// differ: every word at its place to a pixel, and the pictures side by side.
//
//   node tool/lived_in/engines.mjs --out /tmp/lived --web build/web \
//     --api /tmp/lived/api/api --psql "docker exec -i lived-in-pg psql -U pg" \
//     --db postgres://pg:pg@127.0.0.1:55690 \
//     [--only home,money] [--in de,en-dark,de-200,desktop] [--compare 1]
//
// Each engine starts from the same copy of the database, at the same time of
// day. The pictures are <out>/engines/<engine>/*.png, and one for each screen
// that differs, <out>/engines/apart/*.png: Flutter's, ours, what is far apart in
// red. --compare 1 only compares what is there already.
import { execFileSync, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const args = {};
for (let i = 2; i < process.argv.length; i += 2) args[process.argv[i].replace(/^--/, '')] = process.argv[i + 1];
const out = path.resolve(args.out), dir = (name) => path.join(out, 'engines', name);
// In thousandths of a screen. CanvasKit hints letters and a browser does not
// (the README), which is most of it.
const MOST = 12;

if (!args.compare) {
  const [command, ...first] = args.psql.split(' ');
  const sql = (q) => execFileSync(command, [...first, '-d', 'postgres', '-v', 'ON_ERROR_STOP=1', '-qAt'], { input: q, encoding: 'utf8' }).trim();
  const now = fs.statSync(path.join(out, 'world.json')).mtime.toISOString();
  sql('DROP DATABASE IF EXISTS lived_in_kept WITH (FORCE);');
  sql('CREATE DATABASE lived_in_kept TEMPLATE lived_in;');
  for (const engine of ['canvaskit', 'own']) {
    fs.mkdirSync(dir(engine), { recursive: true });
    for (const name of fs.readdirSync(dir(engine))) fs.unlinkSync(path.join(dir(engine), name));
    sql('DROP DATABASE IF EXISTS lived_in WITH (FORCE);');
    sql('CREATE DATABASE lived_in TEMPLATE lived_in_kept;');
    sql('ALTER DATABASE lived_in SET search_path = public, pg_catalog;');
    const given = { ...args, engine, now, shots: dir(engine), say: 1 };
    delete given.psql;
    spawnSync(process.execPath, [path.join(here, 'screens.mjs'), ...Object.entries(given).flatMap(([k, v]) => ['--' + k, String(v)])], { stdio: 'inherit' });
  }
  sql('DROP DATABASE IF EXISTS lived_in WITH (FORCE);');
  sql('ALTER DATABASE lived_in_kept RENAME TO lived_in;');
  sql('ALTER DATABASE lived_in SET search_path = public, pg_catalog;');
}

const { chromium } = createRequire(import.meta.url)(process.env.PLAYWRIGHT ?? 'playwright-core');
const browser = await chromium.launch({ executablePath: process.env.CHROMIUM ?? '/usr/bin/chromium', args: ['--no-sandbox'] });
const page = await browser.newPage();
await page.route('http://compare/**', (route) => {
  const name = new URL(route.request().url()).pathname;
  return name === '/' ? route.fulfill({ contentType: 'text/html', body: '<!doctype html>' })
    : route.fulfill(name === '/compare.js' ? { contentType: 'text/javascript', path: path.join(here, '../../web_engine/test/compare.js') }
      : { contentType: 'image/png', path: path.join(out, 'engines', name) });
});
await page.goto('http://compare/');

/// What is written on a screen and where, as screens.mjs --say leaves it.
const said = (engine, name) => fs.readFileSync(path.join(dir(engine), name.replace(/png$/, 'txt')), 'utf8').split('\n').map((line) => {
  const [x, y, w, h, , text] = line.split('\t');
  return { box: [x, y, w, h].map(Number), text };
});
fs.mkdirSync(dir('apart'), { recursive: true });
for (const name of fs.readdirSync(dir('apart'))) fs.unlinkSync(path.join(dir('apart'), name));
let same = 0, all = 0;
for (const name of fs.readdirSync(dir('own')).filter((name) => name.endsWith('.png')).sort()) {
  if (!fs.existsSync(path.join(dir('canvaskit'), name))) continue;
  all++;
  const [theirs, ours] = [said('canvaskit', name), said('own', name)];
  const wrong = !ours.some((one) => one.text) ? ['nothing is on it'] : theirs.length !== ours.length ? [`${theirs.length} / ${ours.length} things on it`]
    : theirs.flatMap((a, i) => a.text !== ours[i].text ? [`"${a.text}" / "${ours[i].text}"`]
      : a.box.some((v, k) => Math.abs(v - ours[i].box[k]) > 1) ? [`"${a.text}" at ${a.box} / ${ours[i].box}`] : []);
  const { far, sheet } = await page.evaluate(async (name) => {
    const { compare } = await import('/compare.js');
    const [a, b] = await Promise.all(['canvaskit', 'own'].map(async (engine) => {
      const image = await createImageBitmap(await (await fetch(`/${engine}/${name}`)).blob());
      const canvas = new OffscreenCanvas(image.width, image.height), c = canvas.getContext('2d');
      c.drawImage(image, 0, 0);
      return { canvas, data: c.getImageData(0, 0, image.width, image.height) };
    }));
    const { width: W, height: H } = a.canvas, { far, shown } = compare(a.data, b.data);
    const sheet = document.createElement('canvas');
    sheet.width = 3 * W + 20; sheet.height = H;
    const s = sheet.getContext('2d');
    s.drawImage(a.canvas, 0, 0); s.drawImage(b.canvas, W + 10, 0); s.putImageData(shown, 2 * W + 20, 0);
    return { far, sheet: sheet.toDataURL().split(',')[1] };
  }, name);
  if (far > MOST) wrong.push('the pictures differ');
  if (wrong.length) fs.writeFileSync(path.join(dir('apart'), name), Buffer.from(sheet, 'base64')); else same++;
  console.log(`${wrong.length ? 'APART' : 'ok   '} ${name.replace(/\.png$/, '')}: ${far.toFixed(1)} in a thousand${wrong.slice(0, 4).map((w) => '\n        ' + w).join('')}`);
}
console.log(`${same} of ${all} screens the same`);
await browser.close();
process.exitCode = same === all && all ? 0 : 1;
