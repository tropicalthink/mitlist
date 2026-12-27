// Photographs the app with the households of live.mjs in it and puts the
// pictures on contact sheets: one screen in all its states, or many screens in
// one state, side by side.
//
//   node tool/lived_in/screens.mjs --out /tmp/lived --web build/web \
//     --api /tmp/lived/api/api --db postgres://pg:pg@127.0.0.1:55690 \
//     [--only home,money] [--in de,de-dark,en,de-200,desktop] [--sheet screen|state] [--photos dir]
//     [--engine canvaskit] [--shots dir] [--now time]
//
// --web is a finished web build (tool/finish_web_build.dart). --in names the
// looks below, --only the screens. Without them it is everything, which takes
// about an hour. --clock 1 goes with an API made by clock_api.mjs, which does
// not start without it. The pictures are <out>/shots/<screen>.<look>.png and the
// sheets <out>/sheets/*.jpg. --engine canvaskit draws with Flutter's own engine,
// --shots puts the pictures elsewhere and makes no sheets, --now tells the app
// what time it is (engines.mjs, which compares the two, uses all three). Needs chromium (CHROMIUM=path to override) and
// playwright-core (PLAYWRIGHT=path of its package).
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { screens } from './rooms.mjs';
import { sleep, startApi } from './server.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const args = {};
for (let i = 2; i < process.argv.length; i += 2) args[process.argv[i].replace(/^--/, '')] = process.argv[i + 1];
const out = path.resolve(args.out);
const world = JSON.parse(fs.readFileSync(path.join(out, 'world.json'), 'utf8'));
const { chromium } = createRequire(import.meta.url)(process.env.PLAYWRIGHT ?? 'playwright-core');

const phone = { width: 360, height: 760, scale: 2, phone: true };
export const looks = {
  de: { lang: 'de', ...phone },
  'de-dark': { lang: 'de', dark: true, ...phone },
  en: { lang: 'en', ...phone },
  'en-dark': { lang: 'en', dark: true, ...phone },
  fr: { lang: 'fr', ...phone },
  es: { lang: 'es', ...phone },
  nl: { lang: 'nl', ...phone },
  'de-412': { lang: 'de', ...phone, width: 412, height: 915 },
  'de-130': { lang: 'de', text: 1.3, ...phone },
  'de-200': { lang: 'de', text: 2, ...phone },
  'de-tall': { lang: 'de', ...phone, height: 2400, scale: 1.5 },
  'de-offline': { lang: 'de', offline: true, ...phone },
  // On a device that has nothing yet: every answer is still on its way, or a failure.
  'de-waiting': { lang: 'de', answers: 'never', ...phone },
  'de-failing': { lang: 'de', answers: 'failure', ...phone },
  tablet: { lang: 'de', width: 834, height: 1112, scale: 1 },
  desktop: { lang: 'de', width: 1440, height: 900, scale: 1 },
  'desktop-dark': { lang: 'de', width: 1440, height: 900, scale: 1, dark: true },
};
const wanted = (args.in ?? Object.keys(looks).join()).split(',');
const names = args.only?.split(',');
const picked = screens.filter((s) => !names || names.some((n) => n === s.name || (n.endsWith('*') && s.name.startsWith(n.slice(0, -1)))));

// ---------------------------------------------------------------------------

const port = Number(args.port ?? 8395);
const web = 'http://127.0.0.1:' + port;
const server = await startApi({ api: args.api, port: port + 1, control: args.clock ? port + 2 : undefined, db: args.db + '/lived_in', out, web, clock: false });
const front = spawn('node', [path.join(here, '../serve_web_build.mjs'), '--dir', args.web, '--api', server.base, '--port', String(port), '--engine', args.engine ?? 'own'], { stdio: 'ignore' });
const photoPort = Number(new URL(world.photos).port);
const photos = args.photos && http.createServer((q, s) => {
  const file = path.join(args.photos, path.basename(q.url));
  s.setHeader('Access-Control-Allow-Origin', '*');
  if (!fs.existsSync(file)) return s.writeHead(404).end();
  s.writeHead(200, { 'Content-Type': 'image/jpeg' }).end(fs.readFileSync(file));
}).listen(photoPort, '127.0.0.1');
const browser = await chromium.launch({
  executablePath: process.env.CHROMIUM ?? '/usr/bin/chromium',
  args: ['--no-sandbox', '--disable-dev-shm-usage', '--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'],
});
const stop = async (code) => { await browser.close().catch(() => {}); front.kill(); server.stop(); photos?.close?.(); process.exit(code); };
process.on('uncaughtException', (e) => { console.error(e); stop(1); });
process.on('unhandledRejection', (e) => { console.error(e); stop(1); });
await sleep(700);

const words = Object.fromEntries(['de', 'en', 'fr', 'es', 'nl'].map((l) => [l, JSON.parse(fs.readFileSync(path.join(here, '../../lib/l10n/app_' + l + '.arb'), 'utf8'))]));
const tags = { de: 'de-DE', en: 'en-GB', fr: 'fr-FR', es: 'es-ES', nl: 'nl-NL' };

/// A person at a phone: goes places, taps what is written there.
class Hand {
  constructor(page, look, home) { Object.assign(this, { page, look, home }); }
  /// The app's own words for a key of the arb files, in this look's language.
  word(key, values = {}) {
    let w = words[this.look.lang][key] ?? words.en[key];
    if (w === undefined) throw new Error('no words for ' + key);
    for (const [k, v] of Object.entries(values)) w = w.replaceAll('{' + k + '}', v);
    return w;
  }
  seen() {
    return this.page.evaluate(() => [...document.querySelectorAll('flt-semantics, flt-semantics input, flt-semantics textarea, flt-semantics-host h1, flt-semantics-host h2, flt-semantics-host h3')].map((e) => {
      const r = e.getBoundingClientRect();
      const own = [...e.childNodes].filter((n) => n.nodeType === 3 || n.tagName === 'SPAN').map((n) => n.textContent).join('');
      return { text: (e.getAttribute('aria-label') || own || '').trim(), role: e.getAttribute('role') ?? e.tagName.toLowerCase(), x: r.x + r.width / 2, y: r.y + r.height / 2, w: r.width, h: r.height };
    }).filter((e) => e.text && e.w > 1 && e.h > 1));
  }
  async settle(max = 9000, least = 700) {
    const began = Date.now();
    let last = '';
    let same = 0;
    while (Date.now() - began < max) {
      const now = (await this.seen()).map((e) => e.text + Math.round(e.y)).join('|');
      same = now && now === last ? same + 1 : 0;
      last = now;
      if (same >= 2 && Date.now() - began > least) return;
      await sleep(170);
    }
  }
  async find(what, { nth = 0, role } = {}) {
    const hit = (t) => (what instanceof RegExp ? what.test(t) : t === what || t.split('\n')[0] === what);
    for (let i = 0; i < 25; i++) {
      const all = (await this.seen()).filter((e) => hit(e.text) && (!role || e.role === role));
      const e = nth < 0 ? all.at(nth) : all[nth];
      if (e) return e;
      await sleep(200);
    }
    return null;
  }
  async tap(what, how = {}) {
    const e = await this.find(what, how);
    if (!e) throw new Error('nothing says ' + what + '; there is: ' + (await this.seen()).map((x) => x.text.replace(/\n/g, ' / ')).slice(0, 60).join(' | '));
    if (how.hold) await this.hold(e); else await this.page.mouse.click(e.x, e.y);
    await this.settle();
  }
  // A finger, as a browser follows a held mouse button with a click.
  async hold({ x, y }) {
    const touch = await this.page.context().newCDPSession(this.page);
    await touch.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x, y }] });
    // With a screen reader on, the app hears of a finger 200 ms later.
    await sleep(1200);
    await touch.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  }
  async at(x, y) { await this.page.mouse.click(x, y); await this.settle(); }
  async type(text) { await this.page.keyboard.type(text, { delay: 25 }); await this.settle(4000, 500); }
  async wheel(y) { await this.page.mouse.move(this.look.width / 2, this.look.height / 2); await this.page.mouse.wheel(0, y); await this.settle(4000, 500); }
  async go(where) {
    await this.page.evaluate((to) => { history.pushState(null, '', to); dispatchEvent(new PopStateEvent('popstate', { state: null })); }, where);
    await this.settle();
  }
}

const contexts = new Map();
async function hand(look, home, viewer) {
  const key = [JSON.stringify(look), home.key, viewer.id].join();
  if (contexts.has(key)) return contexts.get(key);
  for (const [k, h] of contexts) { await h.page.context().close(); contexts.delete(k); }
  const context = await browser.newContext({
    viewport: { width: look.width, height: look.height }, deviceScaleFactor: look.scale, locale: tags[look.lang], timezoneId: 'Europe/Berlin',
    colorScheme: look.dark ? 'dark' : 'light', hasTouch: !!look.phone, isMobile: !!look.phone, reducedMotion: 'reduce',
  });
  if (args.now) {
    await context.addInitScript((now) => {
      const Real = Date, ahead = now - Real.now();
      window.Date = class extends Real {
        constructor(...given) { if (given.length) super(...given); else super(Real.now() + ahead); }
        static now() { return Real.now() + ahead; }
      };
    }, Date.parse(args.now));
  }
  await context.addInitScript(({ uid, group, text }) => {
    try {
      sessionStorage.setItem('mitlist_screen_reader', '1');
      localStorage.setItem('flutter.calendar_tour_last_shown_at.' + uid, JSON.stringify(new Date().toISOString()));
      if (!localStorage.getItem('flutter.current_group_id')) localStorage.setItem('flutter.current_group_id', JSON.stringify(group));
    } catch {}
    if (text) {
      const style = document.createElement('style');
      style.textContent = 'html{font-size:' + 16 * text + 'px}';
      const put = () => (document.documentElement ? document.documentElement.append(style) : setTimeout(put));
      put();
    }
  }, { uid: viewer.id, group: home.id, text: look.text });
  if (viewer.email) {
    const r = await context.request.post(web + '/api/v1/auth/login', { headers: { 'X-Mitlist-Client': 'web', 'X-Forwarded-For': '10.1.' + Math.floor(Math.random() * 250) + '.' + Math.floor(Math.random() * 250) }, data: { email: viewer.email, password: viewer.password, remember_me: true } });
    if (!r.ok()) throw new Error('sign in: ' + r.status() + ' ' + await r.text());
    await fetch(server.base + '/api/v1/auth/me', { method: 'PATCH', headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + (await r.json()).access_token }, body: JSON.stringify({ language: look.lang }) });
  }
  if (look.answers) {
    await context.route((url) => /\/api\/v1\/(?!auth\/|oauth\/|groups$|events)/.test(url.pathname), (route) =>
      look.answers === 'failure' ? route.fulfill({ status: 500, contentType: 'application/json', body: '{"error":"internal"}' }) : undefined);
  }
  const page = await context.newPage();
  page.on('pageerror', (e) => console.log('  page error', String(e).slice(0, 200)));
  const h = new Hand(page, look, home);
  contexts.set(key, h);
  await page.goto(web + '/home', { waitUntil: 'commit' });
  await page.waitForFunction(() => document.querySelector('flutter-view, flt-glass-pane'), null, { timeout: 120000 });
  await h.settle(25000, 5000);
  // The app reads the household ahead once it is idle; what is offline later is there then.
  await sleep(look.offline ? 9000 : 1500);
  if (look.offline) {
    for (const s of picked) if (s.path) await h.go(typeof s.path === 'function' ? s.path(home) : s.path);
    await context.setOffline(true);
    await sleep(3500);
  }
  return h;
}

const shots = args.shots ? path.resolve(args.shots) : path.join(out, 'shots');
fs.mkdirSync(shots, { recursive: true });
fs.mkdirSync(path.join(out, 'sheets'), { recursive: true });
const made = [];
const fresh = { key: 'nobody', id: '', name: '', viewer: { id: 'nobody' } };
for (const name of wanted) {
  const look = looks[name];
  if (!look) throw new Error('no look ' + name);
  const list = [...picked].sort((a, b) => (a.home ?? 'flat').localeCompare(b.home ?? 'flat'));
  for (const s of list) {
    if (s.looks && !s.looks.includes(name)) continue;
    const home = s.home === 'nobody' ? fresh : world.households.find((h) => h.key === (s.home ?? 'flat'));
    if (!home) continue;
    const file = path.join(shots, s.name + '.' + name + '.png');
    try {
      const h = await hand(look, home, home.viewer);
      const to = typeof s.path === 'function' ? s.path(home) : s.path;
      if (to) {
        // From somewhere else, so that nothing of the last picture stays open.
        await h.page.keyboard.press('Escape');
        await h.go(s.from ?? '/home');
        await h.go(to);
      }
      if (s.do) await s.do(h, home);
      await sleep(s.wait ?? 350);
      await h.page.screenshot({ path: file });
      made.push({ screen: s.name, look: name, file, ratio: look.width / look.height });
      if (args.say) fs.writeFileSync(file.replace(/png$/, 'txt'), (await h.seen()).map((e) => [Math.round(e.x - e.w / 2), Math.round(e.y - e.h / 2), Math.round(e.w), Math.round(e.h), e.role, e.text.replace(/\n/g, ' / ')].join('\t')).join('\n'));
      if (s.after) await s.after(h, home);
    } catch (e) {
      console.log('MISSED', s.name, name, String(e.message ?? e).slice(0, 900));
      await contexts.values().next().value?.page.context().close();
      contexts.clear();
    }
  }
}

// ---------------------------------------------------------------------------

if (args.shots) await stop(0);
const by = args.sheet === 'state' ? 'look' : 'screen';
const per = Number(args.per ?? 6);
const groups = Map.groupBy(made, (m) => m[by]);
for (const [name, all] of groups) {
  for (let i = 0; i < all.length; i += per) {
    const some = all.slice(i, i + per);
    const high = Number(args.high ?? 760);
    const page = await browser.newPage({ viewport: { width: Math.round(some.reduce((w, m) => w + high * m.ratio + 12, 12)), height: high + 40 } });
    await page.setContent('<body style="margin:0;background:#8a8f98;font:14px sans-serif;color:#fff;display:flex;gap:12px;padding:0 12px">' + some.map((m) =>
      '<figure style="margin:0"><figcaption style="height:26px;line-height:26px">' + (by === 'look' ? m.screen : m.look) + '</figcaption><img style="height:' + high + 'px;display:block" src="data:image/png;base64,' + fs.readFileSync(m.file).toString('base64') + '"></figure>').join('') + '</body>');
    const file = path.join(out, 'sheets', (args.name ?? '') + name + (all.length > per ? '-' + (i / per + 1) : '') + '.jpg');
    await page.screenshot({ path: file, type: 'jpeg', quality: 88 });
    await page.close();
    console.log('sheet', file);
  }
}
await stop(0);
