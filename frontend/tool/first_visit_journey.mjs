// Walks the first visit and the shared list through the real web app, as two
// people on two phones, and fails when a step does.
//
//   node tool/first_visit_journey.mjs --base http://localhost:8080 \
//     [--shots /tmp/dir] [--json out.json] [--dark 1] [--width 360] [--slow 1] \
//     [--engine webkit|firefox] [--offline 1 [--next URL]] \
//     [--takeover 1 [--lang de-DE] [--text 20]]
//
// --engine runs it in Safari's engine or in Firefox, both as Playwright builds
// them (its WebKit is not an iPhone: no keyboard, no notch, no share sheet).
// They need Playwright, which Chromium does not:
//   npm install --prefix ~/pw playwright && npx --prefix ~/pw playwright install webkit firefox
//   PLAYWRIGHT=~/pw/node_modules/playwright node tool/first_visit_journey.mjs --engine webkit …
// Firefox waits for the disk at every commit of the database: on a slow or
// busy one put its profile in memory (TMPDIR=/dev/shm), or steps time out.
//
// --base serves the finished build and /api on one origin, such as the web
// image (docs/build-configuration.md) with a server whose settings let guests
// start (GUEST_AUTH_ENABLED, SIGNUP_MODE=open). It makes a guest household of
// two there, so never point it at production; it refuses mitlist.me.
//
// Alex opens the app, types three things and shares the list. Sam opens the
// link on another phone, joins and adds something. Both shop at once, one
// line has a price, the trip becomes an expense and both see the same half.
// Then Sam goes on as Sam on another phone with the code from the first one,
// and is still Sam in a browser that has deleted all that pages keep, as
// Safari does after a week without a visit.
//
// --offline 1 is another walk, for each release: the app after one visit, on a
// second one, without a connection, on a line that hangs, and back. It puts a
// proxy of its own before --base, which is the line that goes. With --next, the
// web server of another version (the one before, say, or this one again with
// MITLIST_WEB_OFFLINE=off), it goes on to that one and back to --base, as a
// roll back and a new release do.
//
// --takeover 1 is the third walk: the list that the page draws before the app
// is there (web/first_list.js). It holds the app back, writes on that list,
// lets the app come and fails when anything on the screen moved by more than a
// pixel, or when the half-typed line or the keyboard was lost. Run it after a
// change to that page or to the look of a list, also with --lang, --dark 1 and
// --text (the browser's text size, 16 by default).
//
// --patience 10 waits ten times as long for each thing before it calls it
// missing: for a machine whose disk is so busy that the browser's own storage
// takes seconds to open. What was only late passes then, what was lost fails.
//
// Prints each step with its wait and the taps so far. "wait" is what the
// person waits after their last tap or key until the step is on the screen;
// "stall" the longest gap between two frames meanwhile (headless software
// drawing: compare builds, not phones). Exits 1 on a step that did not
// happen, an error on a page, or a request the server refused.
// Needs node 22+ (WebSocket) and chromium (CHROMIUM=path to override).
import { createRequire } from 'node:module';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import https from 'node:https';
import os from 'node:os';
import path from 'node:path';
import { inkIn, readPng } from './picture_ink.mjs';

const args = {};
for (let i = 2; i < process.argv.length; i += 2) {
  args[process.argv[i].replace(/^--/, '')] = process.argv[i + 1];
}
let base = (args.base ?? 'http://localhost:8080').replace(/\/$/, '');
if (/(^|\.)mitlist\.me$/.test(new URL(base).hostname)) {
  console.error('Not against production: this makes guests and a household.');
  process.exit(2);
}
const lang = args.lang ?? 'en-US';
const width = Number(args.width ?? 360);
const height = Number(args.height ?? 780);
const engine = args.engine ?? 'chromium';
const patience = Number(args.patience ?? 1);
if (!['chromium', 'webkit', 'firefox'].includes(engine)) {
  console.error('--engine is chromium, webkit or firefox');
  process.exit(2);
}
if (args.slow && engine !== 'chromium') {
  console.error('--slow is Chromium\'s own; put a slow proxy in front for the others.');
  process.exit(2);
}
const shots = args.shots;
if (shots) fs.mkdirSync(shots, { recursive: true });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// Runs in every page before anything else.
const probe = () => {
  // Flutter then lists what is on screen; nothing else says what a canvas shows.
  try { if (!READS) sessionStorage.setItem('mitlist_screen_reader', '1'); } catch {}
  // The text size set in the browser.
  if (TEXT) {
    const style = document.createElement('style');
    style.textContent = 'html{font-size:' + TEXT + 'px}';
    const put = () => document.documentElement ? document.documentElement.append(style) : setTimeout(put);
    put();
  }
  // The phone's share sheet.
  navigator.share = async (d) => { window.__shared = d.text ?? d.url; };
  navigator.canShare = () => true;
  window.__gap = 0;
  let last = performance.now();
  const frame = (t) => { window.__gap = Math.max(window.__gap, t - last); last = t; requestAnimationFrame(frame); };
  requestAnimationFrame(frame);
  const all = (root, out = []) => {
    for (const e of root.querySelectorAll('*')) {
      out.push(e);
      if (e.shadowRoot) all(e.shadowRoot, out);
    }
    return out;
  };
  window.__find = () => {
    // While a page of our own HTML is up, the app behind it cannot be reached.
    const before = document.querySelector('#invite, #first-list');
    const page = before?.getBoundingClientRect().width ? before : null;
    const o = [];
    for (const e of all(page ?? document)) {
      const tag = e.tagName.toLowerCase();
      const field = tag === 'input' || tag === 'textarea';
      const role = field ? 'field' : tag === 'button' ? 'button' : e.getAttribute('role') ?? 'text';
      const text = (e.getAttribute('aria-label') || (tag === 'button' ? e.textContent :
        [...e.childNodes].filter((n) => n.nodeType === 3 || n.tagName === 'SPAN').map((n) => n.textContent).join('')) || '').trim();
      // The app's headings are h1 to h6 inside its flt-semantics.
      const app = tag.startsWith('flt-semantics') || (/^h[1-6]$/.test(tag) && e.closest('flt-semantics'));
      if (!field && !(text && (page || app))) continue;
      const r = e.getBoundingClientRect();
      if (r.width < 4 || r.height < 4) continue;
      o.push({ kind: role, text, value: field ? e.value : undefined,
        off: e.disabled === true || e.getAttribute('aria-disabled') === 'true',
        x: r.x + r.width / 2, y: r.y + r.height / 2, area: r.width * r.height });
    }
    return o;
  };
};

// What runs in every page first, with what this run asks for written into it.
// --takeover goes without the screen reader's view of the app: that lays a
// field of its own over the one in the picture.
const probing = '(' + String(probe).replace('READS', !!args.takeover).replaceAll('TEXT', Number(args.text ?? 0)) + ')()';

/// The line of --offline and --takeover: passes everything on to [to], and can
/// go away, fall silent or hold back what [holds] matches.
async function startLine(api) {
  const sockets = new Set();
  const line = { to: api, hangs: false, holds: null, bytes: 0, sent: '' };
  const held = [];
  const pass = (asked, answer) => {
    if (line.hangs || line.holds?.test(asked.url)) return held.push([asked, answer]);
    // People's data stays where it is when the app changes.
    const to = /^\/(api\/|healthz)/.test(asked.url) ? api : line.to;
    const { host, protocol } = new URL(to);
    const headers = { ...asked.headers, host };
    // The server knows itself by its own address.
    if (headers.origin === base) headers.origin = to;
    const on = (protocol === 'https:' ? https : http).request(to + asked.url,
      { method: asked.method, headers, rejectUnauthorized: false }, (got) => {
        answer.writeHead(got.statusCode, got.headers);
        got.on('data', (d) => (line.bytes += d.length));
        got.pipe(answer);
      });
    on.on('error', () => answer.destroy());
    answer.on('close', () => on.destroy());
    if (asked.method !== 'GET') asked.on('data', (d) => (line.sent += d));
    asked.pipe(on);
  };
  const server = http.createServer(pass);
  server.on('connection', (s) => sockets.add(s) && s.on('close', () => sockets.delete(s)));
  const drop = () => { for (const s of sockets) s.destroy(); };
  await new Promise((r) => server.listen(0, 'localhost', r));
  const { port } = server.address();
  base = 'http://localhost:' + port;
  line.gone = () => new Promise((r) => { server.close(r); drop(); });
  line.back = () => new Promise((r) => server.listen(port, 'localhost', r));
  line.hang = () => { line.hangs = true; drop(); };
  // What was asked meanwhile is answered now, but for what [holds] matches.
  line.goOn = (holds = null) => {
    line.hangs = false;
    line.holds = holds;
    for (const [asked, answer] of held.splice(0)) if (!asked.destroyed) pass(asked, answer);
  };
  return line;
}

const phones = new Map();
let send, stop;

async function startChromium() {
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'journey-'));
  const chrome = spawn(process.env.CHROMIUM ?? 'chromium', ['--headless=new', '--no-first-run',
    '--disable-extensions', '--disable-background-networking', '--disable-component-update',
    '--disable-background-timer-throttling', '--disable-renderer-backgrounding',
    '--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader',
    // Emulated, it puts letters on whole CSS pixels, which no phone does.
    '--force-device-scale-factor=' + (args.dpr ?? 2),
    '--user-data-dir=' + profile, '--remote-debugging-port=0', 'about:blank'],
  { stdio: ['ignore', 'ignore', 'pipe'] });
  const ws = new WebSocket(await new Promise((resolve, reject) => {
    let said = '';
    chrome.stderr.on('data', (d) => {
      said += d;
      const at = said.match(/DevTools listening on (ws:\S+)/);
      if (at) resolve(at[1]);
    });
    chrome.once('exit', () => reject(new Error('chromium did not start\n' + said)));
  }));
  await new Promise((r) => (ws.onopen = r));
  let ids = 0;
  const waiting = new Map();
  send = (method, params = {}, sessionId) => new Promise((resolve, reject) => {
    const id = ++ids;
    waiting.set(id, { resolve, reject });
    ws.send(JSON.stringify({ id, method, params, sessionId }));
  });
  ws.onmessage = ({ data }) => {
    const m = JSON.parse(data);
    if (m.id) {
      const w = waiting.get(m.id);
      waiting.delete(m.id);
      if (m.error) w?.reject(new Error(m.error.message));
      else w?.resolve(m.result);
      return;
    }
    phones.get(m.sessionId)?.said(m);
  };
  stop = async () => {
    send('Browser.close').catch(() => {});
    await Promise.race([new Promise((r) => chrome.once('exit', r)), sleep(5000)]);
    chrome.kill('SIGKILL');
    fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
  };
}

const steps = [];
const problems = [];
let older = false; // on a version from before the walk: its problems are not this one's
let taps = 0;

class Phone {
  constructor(name) { this.name = name; }

  async start() {
    const { browserContextId } = await send('Target.createBrowserContext');
    const { targetId } = await send('Target.createTarget', { url: 'about:blank', browserContextId, width, height });
    const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
    this.s = sessionId;
    this.asked = new Map();
    phones.set(sessionId, this);
    await this.do('Page.enable');
    await this.do('Runtime.enable');
    await this.do('Network.enable');
    await this.do('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 0, mobile: true });
    await this.do('Emulation.setTouchEmulationEnabled', { enabled: true });
    await this.do('Emulation.setLocaleOverride', { locale: lang });
    await this.do('Network.setUserAgentOverride', { userAgent: 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Mobile Safari/537.36', acceptLanguage: lang });
    await this.do('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: args.dark ? 'dark' : 'light' }] });
    await this.do('Page.addScriptToEvaluateOnNewDocument', { source: probing });
    if (args.slow) await this.do('Network.emulateNetworkConditions', { offline: false, latency: 150, downloadThroughput: 200e3, uploadThroughput: 94e3 });
    return this;
  }

  do(method, params) { return send(method, params, this.s); }

  said(m) {
    const p = m.params;
    if (m.method === 'Network.requestWillBeSent') this.asked.set(p.requestId, p.request.method + ' ' + p.request.url.replace(base, ''));
    if (m.method === 'Network.responseReceived') this.answered(this.asked.get(p.requestId), p.response.status);
    if (m.method === 'Runtime.exceptionThrown') {
      if (!older) problems.push(this.name + ': ' + (p.exceptionDetails.exception?.description ?? p.exceptionDetails.text).slice(0, 300));
    }
  }

  answered(what, status) {
    // The first question of a visit: is somebody signed in here? An app that
    // opened without a connection asks it with its first request.
    if (status >= 400 && !(args.offline && status === 401) && !/\/auth\/token\/refresh$/.test(what)) {
      problems.push(this.name + ': ' + what + ' answered ' + status);
    }
  }

  async js(expression) {
    return (await this.do('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true })).result?.value;
  }

  /// What matches [text] on the screen, a control before plain words.
  async see(text, { kind, on, ms = 15000 } = {}) {
    const end = Date.now() + ms * patience;
    for (;;) {
      const hits = ((await this.js('window.__find?.()')) ?? []).filter((e) =>
        (text instanceof RegExp ? text.test(e.text) : e.text === text) &&
        (!kind || e.kind === kind) && (!on || !e.off));
      const hit = hits.find((e) => e.kind !== 'text') ?? hits.sort((a, b) => a.area - b.area)[0];
      if (hit) return hit;
      if (Date.now() > end) {
        const there = ((await this.js('window.__find?.()')) ?? []).map((e) => '  [' + e.kind + '] ' + e.text.replace(/\n/g, ' / ') + (e.value ? ' = ' + e.value : ''));
        throw new Error(this.name + ' does not see ' + text + '. On the screen:\n' + there.join('\n'));
      }
      await sleep(40);
    }
  }

  async tap(text, o) {
    // Where it is once it stands still.
    let e = await this.see(text, { on: true, ...o });
    for (let i = 0; i < 20; i++) {
      await sleep(80);
      const again = await this.see(text, { on: true, ...o });
      const still = Math.abs(again.x - e.x) + Math.abs(again.y - e.y) < 1;
      e = again;
      if (still) break;
    }
    taps++;
    await this.touch(e.x, e.y);
    this.since = Date.now();
    return e;
  }

  async touch(x, y) {
    await this.do('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x, y }] });
    await this.do('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  }

  open(url) { return this.do('Page.navigate', { url }); }

  /// The browser deletes what the page stored, and keeps the server's cookie.
  async forget() {
    await this.open('about:blank');
    await this.do('Storage.clearDataForOrigin', { origin: new URL(base).origin,
      storageTypes: 'local_storage,indexeddb,cache_storage,service_workers,file_systems' });
  }

  insert(c) { return this.do('Input.insertText', { text: c }); }

  async enter() {
    for (const type of ['keyDown', 'keyUp']) {
      await this.do('Input.dispatchKeyEvent', { type, key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, text: type === 'keyDown' ? '\r' : undefined });
    }
  }

  async type(text, { enter } = {}) {
    // A field takes the keyboard a moment after its tap.
    await sleep(700);
    for (const c of text) {
      await this.insert(c);
      await sleep(45);
    }
    if (enter) {
      await sleep(80);
      await this.enter();
    }
    this.since = Date.now();
  }

  async shot(name) {
    if (!shots) return;
    fs.writeFileSync(path.join(shots, name + '.png'), await this.picture());
  }

  async picture() {
    const { data } = await this.do('Page.captureScreenshot', { format: 'png' });
    return Buffer.from(data, 'base64');
  }
}

/// The same phone in another engine, driven through Playwright.
class PlaywrightPhone extends Phone {
  async start() {
    const context = await this.constructor.browser.newContext({
      viewport: { width, height }, deviceScaleFactor: Number(args.dpr ?? 2), hasTouch: true, locale: lang,
      colorScheme: args.dark ? 'dark' : 'light', ignoreHTTPSErrors: true,
      // Firefox has no phone mode, and answers as itself.
      ...(engine === 'webkit' ? { isMobile: true, userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.4 Mobile/15E148 Safari/604.1' } : {}),
    });
    await context.addInitScript(probing);
    this.page = await context.newPage();
    this.page.on('response', (r) => this.answered(r.request().method() + ' ' + r.url().replace(base, ''), r.status()));
    this.page.on('pageerror', (e) => older || problems.push(this.name + ': ' + (e.message + '\n' + (e.stack ?? '')).slice(0, 300)));
    return this;
  }

  // A page on its way to another one has nothing on it yet.
  js(expression) { return this.page.evaluate(expression).catch(() => undefined); }
  open(url) { return this.page.goto(url, { waitUntil: 'commit' }); }
  async forget() {
    // A page of the same address without the app, whose worker holds the database.
    await this.page.goto(base + '/favicon.png');
    await this.page.evaluate(async () => {
      localStorage.clear();
      for (const w of await navigator.serviceWorker?.getRegistrations() ?? []) await w.unregister();
      for (const c of await caches?.keys() ?? []) await caches.delete(c);
      for (const { name } of await indexedDB.databases()) {
        await new Promise((r) => { const d = indexedDB.deleteDatabase(name); d.onsuccess = d.onerror = d.onblocked = r; });
      }
      const files = await navigator.storage?.getDirectory?.().catch(() => null);
      if (files) for await (const name of files.keys()) await files.removeEntry(name, { recursive: true }).catch(() => {});
    });
  }
  touch(x, y) { return this.page.touchscreen.tap(x, y); }
  insert(c) { return this.page.keyboard.type(c); }
  enter() { return this.page.keyboard.press('Enter'); }
  picture() { return this.page.screenshot(); }
}

if (engine === 'chromium') {
  await startChromium();
} else {
  let playwright;
  try {
    playwright = createRequire(import.meta.url)(process.env.PLAYWRIGHT ?? 'playwright');
  } catch {
    console.error('--engine ' + engine + ' needs Playwright: see the top of this file.');
    process.exit(2);
  }
  const browser = PlaywrightPhone.browser = await playwright[engine].launch();
  stop = () => browser.close();
}
const newPhone = (name) => new (engine === 'chromium' ? Phone : PlaywrightPhone)(name).start();

/// One step: [body] acts and returns once what should follow is on the
/// screen of [phone]; the wait is counted from its last tap or key, or from
/// [from]'s.
async function step(what, phone, body, { from = phone } = {}) {
  await phone.js('window.__gap = 0');
  const before = Date.now();
  from.since = before;
  try {
    await body();
  } catch (e) {
    await phone.shot('failed-' + String(steps.length + 1).padStart(2, '0'));
    throw e;
  }
  const wait = Date.now() - from.since;
  const stall = Math.round((await phone.js('window.__gap')) ?? 0);
  steps.push({ step: what, who: phone.name, wait, stall, taps });
  console.log(String(steps.length).padStart(2), phone.name.padEnd(5), what.padEnd(46),
    String(wait).padStart(6) + ' ms', String(stall).padStart(5) + ' ms', String(taps).padStart(4) + ' taps');
  await sleep(500);
  await phone.shot(String(steps.length).padStart(2, '0') + '-' + phone.name.toLowerCase());
}

/// What --offline walks through.
async function withoutConnection(line) {
  const alex = await newPhone('Alex');
  const milk = () => alex.see(/^Milk/, { kind: 'button', ms: 30000 });
  const mb = () => (line.bytes / 1e6).toFixed(1) + ' MB so far';
  await step('opens the app for the first time', alex, async () => {
    await alex.open(base + '/');
    await alex.see('What do you need?', { kind: 'field' });
  });
  await step('puts two things on the list', alex, async () => {
    await alex.tap('What do you need?', { kind: 'field' });
    for (const line of ['Milk', 'Eggs']) await alex.type(line, { enter: true });
    await milk();
    // Out of the add line: the real list, made meanwhile, takes over.
    await alex.touch(width / 2, height - 60);
    await alex.see('Share this list', { kind: 'button' });
  });
  await step('the app is saved', alex, async () => {
    if (!(await alex.js('!!navigator.serviceWorker'))) throw new Error('This browser has no service workers here: nothing to walk through');
    for (let i = 0; ; i++) {
      if (await alex.js("caches.match('/index.html').then((page) => !!page)")) break;
      if (i > 300) throw new Error('The app was not saved within a minute');
      await sleep(200);
    }
  });
  const list = await alex.js('location.pathname');
  const kept = await alex.js('navigator.storage.estimate().then((e) => e.usage)');
  console.log('         ' + mb() + ', ' + (kept / 1e6).toFixed(1) + ' MB on the device');
  await step('opens the list again', alex, async () => {
    await alex.open(base + list);
    await milk();
  });
  console.log('         ' + mb());

  await line.gone();
  await step('opens the list without a connection', alex, async () => {
    await alex.open(base + list);
    await milk();
  });
  for (const [page, button] of [['/money', 'Money'], ['/chores', 'Chores'], ['/recipes', 'Kitchen']]) {
    await step('opens ' + button + ' without a connection', alex, async () => {
      await alex.open(base + page);
      await alex.see(new RegExp('^' + button), { kind: 'button' });
    });
  }
  await step('adds bread, and it is there after a reload', alex, async () => {
    await alex.open(base + list);
    await milk();
    await alex.tap(/^(Add item|What do you need\?)/, { kind: 'field' });
    await alex.type('Bread', { enter: true });
    await alex.see(/^Bread/, { kind: 'button' });
    await sleep(1000);
    await alex.open(base + list);
    alex.since = Date.now();
    await alex.see(/^Bread/, { kind: 'button' });
  });
  line.sent = '';
  await line.back();
  await step('the line is back: the server gets the bread', alex, async () => {
    for (let i = 0; !line.sent.includes('Bread'); i++) {
      if (i > 300) throw new Error('The bread never went out');
      await sleep(200);
    }
  });
  line.hang();
  await step('opens the list on a line that hangs', alex, async () => {
    await alex.open(base + list);
    await milk();
  });
  line.goOn();

  if (!args.next) return;
  const now = line.to;
  for (const [server, what] of [[args.next, 'the other version'], [now, 'the first version again']]) {
    const html = await (await fetch(server + '/')).text();
    const build = buildOf(html);
    line.to = server.replace(/\/$/, '');
    await step('gets ' + what + ' on the next load', alex, async () => {
      await alex.open(base + list);
      // A version from before this walk does not speak to it.
      older = !build;
      if (older) {
        while (!(await alex.js("!!document.querySelector('flutter-view')"))) await sleep(100);
        // Until it has written what it loaded: the database worker of 1.1.2 and
        // before stays blocked by a page that leaves in the middle of that.
        await sleep(10000);
      } else {
        await milk();
      }
      const shown = buildOf(await alex.js('document.documentElement.outerHTML'));
      if (shown !== build) throw new Error('Shows ' + shown + ', the server has ' + build);
    });
    const worker = await (await fetch(server + '/service_worker.js')).text();
    await step(worker.includes('mitlistSave') ? 'and keeps that one' : 'and keeps nothing of the first', alex, async () => {
      for (let i = 0; ; i++) {
        const page = await alex.js("caches.match('/index.html').then((page) => page ? page.text() : '')");
        if (worker.includes('mitlistSave') ? page && buildOf(page) === build : page === '') break;
        if (i > 300) throw new Error('Not within a minute; kept is ' + buildOf(page ?? ''));
        await sleep(200);
      }
    });
  }
}

/// What --takeover walks through, with [begun] in the add line as the app
/// comes: nothing, so the list's lines are compared, or the start of a word
/// and what is offered for it.
async function theAppTakesOver(line, begun) {
  const alex = await newPhone('Alex');
  // Nor is a guest made yet: the real list would open while we look.
  line.holds = /\/js\/main\./;
  const field = '#first-list textarea';
  await step('the list is there before the app', alex, async () => {
    await alex.open(base + '/');
    for (let i = 0; !(await alex.js("document.activeElement?.matches('" + field + "')")); i++) {
      if (i > 200) throw new Error('The page drew no list, or its field has no keyboard');
      await sleep(50);
    }
    // A finger on the words in the field, as people do, takes nothing away.
    const { x, y } = await alex.see(/./, { kind: 'field' });
    await alex.touch(x, y);
    await sleep(100);
    if (!(await alex.js("document.activeElement?.matches('" + field + "')"))) throw new Error('A tap on the field took the keyboard away');
  });
  await step('writes on it, ticks a line' + (begun && ', starts another'), alex, async () => {
    for (const thing of ['Milk', '2 avocados', 'Bread']) await alex.type(thing, { enter: true });
    // Once the words of lines are read here too.
    for (let i = 0; !(await alex.js('!!window.mitlistWords')); i++) {
      if (i > 200) throw new Error('What reads the lines never came');
      await sleep(50);
    }
    const box = await alex.js("(() => { const r = document.querySelectorAll('#first-list .box')[1].getBoundingClientRect(); return { x: r.x + r.width / 2, y: r.y + r.height / 2 }; })()");
    await alex.touch(box.x, box.y);
    await sleep(600);
    await alex.js("document.querySelector('" + field + "').focus()");
    if (begun) await alex.type(begun);
    await sleep(600);
  });
  // Every word, picture and icon, by where it is.
  const places = await alex.js('(' + (() => {
    const out = {};
    const put = (name, e, pad = 2) => {
      if (!e || !e.getClientRects().length) return;
      let r = e.getBoundingClientRect();
      if (e.firstChild && e.tagName !== 'svg') {
        const words = document.createRange();
        words.selectNodeContents(e);
        r = words.getBoundingClientRect();
      }
      if (r.width && r.height) out[name] = [r.left - pad, r.top - pad, r.right + pad, r.bottom + pad];
    };
    const all = (what) => [...document.querySelectorAll('#first-list ' + what)];
    put('the title', all('h1')[0], 0);
    put('the household', all('.title p')[0], 0);
    put('the count', all('.count')[0]);
    put('the arrow', all('.back svg')[0]);
    put('the menu', all('.menu svg')[0]);
    put('the plus', all('.plus svg, .plus b')[0]);
    all('.door').forEach((e) => put(e.textContent, e.firstChild));
    if (all('.hint')[0] && !all('.hint')[0].hidden) put('the hint', all('.hint')[0], -3); // not the caret
    all('.chip').forEach((e) => { put(e.textContent, e.lastChild, 1); put(e.textContent + "'s picture", e.querySelector('b'), 1); });
    const offers = all('.offer');
    if (offers.length && !all('.offers')[0].hidden) {
      offers.forEach((e) => { const name = 'offered ' + e.querySelector('.name').textContent; put(name, e.querySelector('.name')); put(name + "'s picture", e.querySelector('b'), 1); });
    } else {
      all('.rows li').forEach((e) => {
        const name = e.querySelector('.name span').textContent;
        put(name + "'s box", e.querySelector('.square'), 2);
        put(name + "'s picture", e.querySelector('.pic').firstChild, 1);
        put(name, e.querySelector('.name span'), 1);
        put(name + "'s amount", e.querySelector('.facts'), 1);
      });
    }
    return out;
  }) + ')()');
  const scale = await alex.js('devicePixelRatio');
  const page = readPng(await alex.picture());
  await alex.shot('takeover' + (begun && '-' + begun) + '-page');
  await step('the app takes its place', alex, async () => {
    line.goOn(/\/auth\/guest/);
    for (let i = 0; await alex.js("!!document.getElementById('first-list')"); i++) {
      if (i > 1200) throw new Error('The app never took over');
      await sleep(50);
    }
    alex.since = Date.now();
  });
  const app = readPng(await alex.picture());
  await alex.shot('takeover' + (begun && '-' + begun) + '-app');
  let far = 0;
  for (const [name, place] of Object.entries(places)) {
    const was = inkIn(page, place, scale), is = inkIn(app, place, scale);
    const moved = was && is ? Math.max(Math.abs(is.x - was.x), Math.abs(is.y - was.y)) : Infinity;
    far = Math.max(far, moved);
    if (args.places) console.log('         ' + name.padEnd(28) + JSON.stringify(place.map((v) => +v.toFixed(1))) + ' ' + (is && was ? (is.x - was.x).toFixed(2) + ', ' + (is.y - was.y).toFixed(2) : was ? 'gone' : 'was not there'));
    if (moved > 1) problems.push(name + ' moved by ' + moved.toFixed(1) + ' px as the app took over');
  }
  console.log('         ' + Object.keys(places).length + ' things on the screen, the furthest moved ' + far.toFixed(2) + ' px');
  line.goOn();
  const typed = () => alex.js("(() => { let e = document.activeElement; while (e?.shadowRoot?.activeElement) e = e.shadowRoot.activeElement; return e?.value; })()");
  if (await typed() !== begun) problems.push('the half-typed line or the keyboard was lost: ' + await typed());
  if (!begun) return;
  await step('goes on with the line', alex, async () => {
    for (const c of 'atoes') await alex.insert(c);
    await alex.enter();
    alex.since = Date.now();
    await sleep(300);
    if (await typed() !== '') throw new Error('The line did not go on the list: ' + await typed());
  });
  const left = await alex.js("localStorage.getItem('flutter.cold_start_pending_lines') ?? ''");
  const path = await alex.js('location.pathname');
  if (!left.includes('omatoes') && !path.startsWith('/lists/')) problems.push('Tomatoes is not among what the app keeps: ' + left);
}

/// The same swap under someone who goes on writing. The page waits for a pause
/// before it gives way, so there is one after every thing, and the next letters
/// come while the app takes the field: every one has to reach the list.
async function writesThrough(line, pause) {
  const alex = await newPhone('Alex');
  line.holds = /\/js\/main\./;
  line.sent = '';
  const things = ['Milk', 'Bread', 'Eggs', 'Butter', 'Coffee', 'Rice', 'Honey', 'Salt', 'Pasta', 'Onions', 'Cheese', 'Apples', 'Yoghurt', 'Lentils', 'Bananas', 'Carrots', 'Oats', 'Soap', 'Leeks', 'Olives'];
  await step('writes twenty things while the app comes', alex, async () => {
    await alex.open(base + '/');
    for (let i = 0; !(await alex.js("document.activeElement?.matches('#first-list textarea')")); i++) {
      if (i > 200) throw new Error('The page drew no list, or its field has no keyboard');
      await sleep(50);
    }
    let through = 0;
    for (const [i, thing] of things.entries()) {
      // The app may come from the third on: it takes less than that by now.
      if (i === 3) line.goOn();
      for (const c of thing) {
        await alex.insert(c);
        await sleep(30);
      }
      await alex.enter();
      await sleep(pause);
      if (!(await alex.js("!!document.getElementById('first-list')"))) through++;
    }
    if (!through || through === things.length) problems.push('the app came while nobody was typing: ' + through);
    for (let i = 0; !things.every((thing) => line.sent.includes('"' + thing + '"')); i++) {
      if (i > 150 * patience) throw new Error('Never reached the list: ' + things.filter((thing) => !line.sent.includes('"' + thing + '"')) + '. Sent: ' + (line.sent.match(/"name":"[^"]*"/g) ?? []).join(' '));
      await sleep(100);
    }
  });
}

const buildOf = (html) => html.match(/name="mitlist-build" content="(\w+)"/)?.[1];

let failed;
console.log(' # who   step                                                wait     stall   taps so far');
try {
  if (args.offline) {
    await withoutConnection(await startLine(base));
  } else if (args.takeover) {
    const line = await startLine(base);
    await theAppTakesOver(line, '');
    await theAppTakesOver(line, 'tom');
    for (const pause of [400, 430, 460, 500, 600]) await writesThrough(line, pause);
  } else {
    await aSharedList();
  }
} catch (e) {
  failed = e;
}

async function aSharedList() {
  const alex = await newPhone('Alex');
  const sam = await newPhone('Sam');

  await step('opens the app, the add line is there', alex, async () => {
    await alex.open(base + '/');
    await alex.see('What do you need?', { kind: 'field' });
  });
  await step('types three things', alex, async () => {
    await alex.tap('What do you need?', { kind: 'field' });
    for (const line of ['Milk', '2 avocados', 'Bread']) await alex.type(line, { enter: true });
    for (const line of [/^Milk/, /^avocados/, /^Bread/]) await alex.see(line, { kind: 'button' });
  });
  await step('is asked who else lives there', alex, async () => {
    // Out of the add line: the real list, made meanwhile, takes over.
    await alex.touch(width / 2, height - 60);
    await alex.see('Share this list', { kind: 'button' });
  });
  await step('puts a price on the milk', alex, async () => {
    await alex.tap(/^Milk/, { kind: 'button' });
    await alex.tap(/price/i);
    await alex.see(/0\.00|price/i, { kind: 'field' });
    // Nobody types within a frame of their tap; this walk does.
    for (let i = 0; i < 100 && (await alex.js('document.activeElement?.value')) === 'Milk'; i++) await sleep(20);
    await alex.type('2.50', { enter: true });
    await alex.see(/2\.50/);
  });
  await step('says a name and shares the list', alex, async () => {
    await alex.tap('Share this list', { kind: 'button' });
    await alex.see(/^Your name/, { kind: 'field' });
    await alex.type('Alex');
    await alex.tap('Continue', { kind: 'button' });
    for (let i = 0; i < 100 && !(await alex.js('window.__shared')); i++) await sleep(50);
  });
  const said = (await alex.js('window.__shared')) ?? '';
  const invite = said.match(/\/join\/\S+/)?.[0];
  if (!invite) throw new Error('What Alex shared has no link: ' + said);
  if (!said.includes('Milk')) problems.push('Alex: the shared text does not name what is on the list');

  await step('opens the link', sam, async () => {
    await sam.open(base + invite);
    await sam.see(/Alex/);
    await sam.see(/^Join/, { kind: 'button' });
  });
  await step('joins and sees the list', sam, async () => {
    const field = await sam.see(/.*/, { kind: 'field' });
    await sam.tap(field.text, { kind: 'field' });
    await sam.type('Sam');
    await sam.tap(/^Join/, { kind: 'button' });
    await sam.see(/^Milk/, { kind: 'button', ms: 30000 });
  });
  await step('sees Sam arrive', alex, () => alex.see(/^Sam joined/), { from: sam });
  await step('adds coffee', sam, async () => {
    await sam.tap(/^(Add item|What do you need\?)/, { kind: 'field' });
    await sam.type('Coffee', { enter: true });
    await sam.see(/^Coffee/, { kind: 'button' });
  });
  await step('sees the coffee', alex, () => alex.see(/^Coffee/, { kind: 'button' }), { from: sam });

  await step('goes shopping', alex, async () => {
    await alex.tap('Start shopping', { kind: 'button' });
    await alex.see(/^Finish trip/);
  });
  await step('sees that Alex is shopping', sam, () => sam.see(/Alex is shopping/), { from: alex });
  await step('goes along', sam, async () => {
    await sam.touch(width / 2, height - 100);
    await sam.tap('Start shopping', { kind: 'button' });
    await sam.see(/^Finish trip/);
  });
  for (const [who, other, line] of [[alex, sam, 'Milk'], [sam, alex, 'Bread'], [alex, sam, 'Coffee'], [sam, alex, 'avocados']]) {
    await step('ticks ' + line, who, async () => {
      await who.tap('Mark ' + line + ' as checked', { kind: 'checkbox' });
      await who.see('Mark ' + line + ' as unchecked');
    });
    await step('sees the tick', other, () => other.see('Mark ' + line + ' as unchecked'), { from: who });
  }

  await step('finishes the trip', alex, async () => {
    await alex.tap(/^Finish trip/, { kind: 'button' });
    await alex.see('Add expense', { kind: 'button' });
  });
  await step('opens the expense', alex, async () => {
    await alex.tap('Add expense', { kind: 'button' });
    // The amount is checked where it ends up, on Money: an unfocused field
    // does not say its value.
    await alex.see('Amount', { kind: 'field' });
    await alex.see(/split equally/);
  });
  await step('saves it', alex, async () => {
    await alex.tap('Add expense', { kind: 'button' });
    await alex.see(/added/i);
  });
  for (const [who, line] of [[alex, /You lent €1\.25/], [sam, /You owe €1\.25/]]) {
    await step('Money shows their half', who, async () => {
      await who.open(base + '/money');
      await who.see(line, { ms: 30000 });
    });
  }

  const other = await newPhone('Sam 2');
  let code;
  await step('gets a code for another device', sam, async () => {
    await sam.open(base + '/you');
    await sam.tap(/^mitlist on another device/, { ms: 30000 });
    code = (await sam.see(/^([A-Z2-9] ){4}/)).text.match(/[A-Z2-9-]/g).join('');
  });
  await step('goes on as Sam there', other, async () => {
    await other.open(base + '/join/' + code);
    await other.tap('Go on as Sam', { kind: 'button', ms: 30000 });
    await other.see(/Groceries/, { ms: 30000 });
  });
  await step('the first one hears of it', sam, () => sam.see(/on your other device too/), { from: other });
  await sam.forget();
  await step('is still Sam in a browser that forgot', sam, async () => {
    await sam.open(base + '/');
    await sam.see(/Groceries/, { ms: 30000 });
    if ((await sam.js('location.pathname')) === '/welcome') throw new Error('Sam is a stranger');
  });
}
for (const p of problems) console.log('problem  ' + p);
if (failed) console.log('FAILED   ' + failed.message);
else console.log('Done: ' + steps.length + ' steps, ' + taps + ' taps' + (problems.length ? ', ' + problems.length + ' problems' : ''));
if (args.json) fs.writeFileSync(args.json, JSON.stringify({ steps, problems, failed: failed?.message }, null, 1));
await stop?.();
process.exit(failed || problems.length ? 1 : 0);
