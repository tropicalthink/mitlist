// What the web app feels like in a browser: the first visit, the second, each
// tab's first open with a household that has some weight, the long list, and
// what the tab holds after a while of use.
//
//   node tool/web_feel.mjs --base http://127.0.0.1:8141 [--slow 1] [--cpu 4] \
//     [--minutes 10] [--json out.json] [--shots dir] [--line 1] [--trace 1] \
//     [--engine webkit|firefox] [--hold 1]
//
// --engine runs it in Safari's engine or in Firefox as Playwright builds them
// (see the top of first_visit_journey.mjs); --cpu, --trace and the memory are
// Chromium's only, and only Chromium says what its long tasks were.
// --base serves a finished build and /api on one origin (tool/serve_web_build.mjs
// with a server whose settings let guests start). It makes a guest household
// and fills it through the API, so never point it at production; it refuses
// mitlist.me. --slow 1 is a slow 4G line (150 ms, 1.6 Mbit down), --cpu 4 a
// processor four times slower, --minutes how long to keep using the app before
// the memory is read (0: not at all), --line 1 prints what each visit had on
// the line until it was usable.
//
// --hold 1 ends with an error when the first visit is over LIMITS: a limit is
// lowered when the app got better, never raised to let a change through.
//
// "a list to write on" is the first list the page draws itself, "usable" the
// app in its place, "until it goes quiet" everything this visit itself was for
// (the database too), without the other tabs and the copy kept for a visit
// without a connection.
//
// "wait" is what the person waits after the tap until the step is on the
// screen, "stall" the longest gap between two frames meanwhile, "long" the
// main thread's tasks over 50 ms (how many, their sum). Headless software
// drawing: compare builds, not phones. Needs node 22+ and chromium
// (CHROMIUM=path to override).
import { spawn } from 'node:child_process';
import { createHash, randomUUID } from 'node:crypto';
import fs from 'node:fs';
import http from 'node:http';
import https from 'node:https';
import { createRequire } from 'node:module';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import tls from 'node:tls';

const args = {};
for (let i = 2; i < process.argv.length; i += 2) {
  args[process.argv[i].replace(/^--/, '')] = process.argv[i + 1];
}
const base = (args.base ?? 'http://127.0.0.1:8141').replace(/\/$/, '');
if (/(^|\.)mitlist\.me$/.test(new URL(base).hostname)) {
  console.error('Not against production: this makes a guest and a household.');
  process.exit(2);
}
// A server of this machine's own, with a certificate it signed itself.
const ownHttps = /^https:\/\/(127\.0\.0\.1|localhost)(:|$)/.test(base);
if (ownHttps) process.env.NODE_TLS_REJECT_UNAUTHORIZED = '0';
const width = Number(args.width ?? 390);
const height = Number(args.height ?? 844);
const cpu = Number(args.cpu ?? 1);
const engine = args.engine ?? 'chromium';
if (!['chromium', 'webkit', 'firefox'].includes(engine)) {
  console.error('--engine is chromium, webkit or firefox');
  process.exit(2);
}
if (engine !== 'chromium' && (cpu !== 1 || args.trace)) {
  console.error('--cpu and --trace are for chromium only');
  process.exit(2);
}
const minutes = Number(args.minutes ?? 0);
// The first visit, in milliseconds also with --slow 1 --cpu 4. The bytes are
// the same in every browser, but only Chromium tells of what a worker fetches.
// On 2026-12-26 they were 3,220 until usable and 3,742 until quiet.
const LIMITS = { writeFromMs: 2000, kbUntilUsable: 750, ...(engine === 'chromium' ? { kbUntilQuiet: 2120 } : {}) };
/// A part of the app that only another tab needs, by the name
/// tool/finish_web_build.dart gave its file.
const otherTabs = /\/js\/(?!lists|\S*-lists)(account|ahead|calendar|chores|home|kitchen|money|player|scan|scanner|view|you)[-.]/;

/// What [url] weighs on the line.
const weightOf = (url) => new Promise((resolve) => (url.startsWith('https') ? https : http)
  .get(url, { headers: { 'accept-encoding': 'br, gzip' } }, (answer) => {
    let bytes = 0;
    answer.on('data', (d) => (bytes += d.length)).on('end', () => resolve(bytes)).on('error', () => resolve(bytes));
  }).on('error', () => resolve(0)));
const shots = args.shots;
if (shots) fs.mkdirSync(shots, { recursive: true });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// Runs in every page before anything else.
const probe = () => {
  // Flutter then lists what is on screen; nothing else says what a canvas shows.
  try { sessionStorage.setItem('mitlist_screen_reader', '1'); } catch {}
  window.__gap = 0;
  let last = performance.now();
  const frame = (t) => {
    window.__gap = Math.max(window.__gap, t - last); last = t; requestAnimationFrame(frame);
    // The first list drawn before the app (web/first_list.js): from when a
    // person can write on it.
    if (!window.__writeFrom && document.activeElement?.closest?.('#first-list')) window.__writeFrom = t;
  };
  requestAnimationFrame(frame);
  // Heard in the page: a browser that reports exceptions to its tools works
  // out where every error came from, and reads all of the app's code again
  // for it (2.7 s of a first visit at --cpu 4 that nobody else waits for).
  window.__wrong = [];
  addEventListener('error', (e) => e.message && window.__wrong.push(String(e.message).slice(0, 300)));
  addEventListener('unhandledrejection', (e) => window.__wrong.push(String(e.reason?.message ?? e.reason).slice(0, 300)));
  window.__long = [];
  try {
    new PerformanceObserver((l) => {
      for (const e of l.getEntries()) window.__long.push([Math.round(e.startTime), Math.round(e.duration)]);
    }).observe({ type: 'longtask', buffered: true });
  } catch {}
  // What each long frame was made of: the scripts it ran, and how long each
  // took to compile before it ran.
  window.__frames = [];
  try {
    new PerformanceObserver((l) => {
      for (const e of l.getEntries()) {
        window.__frames.push([Math.round(e.startTime), Math.round(e.duration), (e.scripts ?? []).map((s) =>
          [s.invokerType, String(s.invoker ?? '').split('/').pop().slice(0, 40), s.sourceFunctionName, Math.round(s.duration),
            Math.round(s.executionStart - s.startTime), Math.round(s.forcedStyleAndLayoutDuration)].join(' ')).join(' | ')]);
      }
    }).observe({ type: 'long-animation-frame', buffered: true });
  } catch {}
  window.addEventListener('flutter-first-frame', () => { window.__firstFrame = performance.now(); });
  const all = (root, out = []) => {
    for (const e of root.querySelectorAll('*')) {
      out.push(e);
      if (e.shadowRoot) all(e.shadowRoot, out);
    }
    return out;
  };
  window.__find = () => {
    const o = [];
    // Still the page before the app: nothing of the app's is to be had yet.
    if (document.getElementById('first-list')) return o;
    for (const e of all(document)) {
      const tag = e.tagName.toLowerCase();
      const field = tag === 'input' || tag === 'textarea';
      const role = field ? 'field' : tag === 'button' ? 'button' : e.getAttribute('role') ?? 'text';
      const text = (e.getAttribute('aria-label') || (tag === 'button' ? e.textContent :
        [...e.childNodes].filter((n) => n.nodeType === 3 || n.tagName === 'SPAN').map((n) => n.textContent).join('')) || '').trim();
      const app = tag.startsWith('flt-semantics') || (/^h[1-6]$/.test(tag) && e.closest('flt-semantics'));
      if (!field && !(text && app)) continue;
      const r = e.getBoundingClientRect();
      if (r.width < 4 || r.height < 4) continue;
      o.push({ kind: role, text, x: r.x + r.width / 2, y: r.y + r.height / 2, area: r.width * r.height });
    }
    return o;
  };
};

/// Chromium keeps nothing in its cache from a server whose certificate it was
/// only told to overlook, so a file asked for twice would come twice: it is
/// told to trust this one instead.
const trusted = () => new Promise((resolve, reject) => {
  const { hostname, port } = new URL(base);
  const s = tls.connect({ host: hostname, port: Number(port || 443), rejectUnauthorized: false }, () => {
    const key = s.getPeerX509Certificate().publicKey.export({ type: 'spki', format: 'der' });
    s.destroy();
    resolve('--ignore-certificate-errors-spki-list=' + createHash('sha256').update(key).digest('base64'));
  });
  s.on('error', reject);
});

let send, stop, chromePid;
const pages = new Map();

async function startChromium() {
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'web-feel-'));
  const chrome = spawn(process.env.CHROMIUM ?? 'chromium', ['--headless=new', '--no-first-run',
    '--disable-extensions', '--disable-background-networking', '--disable-component-update',
    '--disable-background-timer-throttling', '--disable-renderer-backgrounding',
    '--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader',
    ...(ownHttps ? [await trusted()] : []),
    '--user-data-dir=' + profile, '--remote-debugging-port=0', 'about:blank'],
  { stdio: ['ignore', 'ignore', 'pipe'] });
  chromePid = chrome.pid;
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
    if (m.method === 'Tracing.dataCollected') return void trace.events.push(...m.params.value);
    if (m.method === 'Tracing.tracingComplete') return void trace.done?.();
    if (m.method === 'Target.attachedToTarget' && m.params.targetInfo.type.endsWith('worker')) return void worker(m.params);
    pages.get(m.sessionId)?.said(m);
  };
  // The database is fetched by its worker: counted with the page it works for.
  const worker = async ({ sessionId, targetInfo }) => {
    const page = [...pages.values()].find((p) => p.context === targetInfo.browserContextId);
    if (page && targetInfo.type !== 'service_worker') {
      pages.set(sessionId, { said: (m) => page.said(m, sessionId) });
      await send('Network.enable', {}, sessionId).catch(() => {});
      await send('Target.setAutoAttach', { autoAttach: true, waitForDebuggerOnStart: true, flatten: true }, sessionId).catch(() => {});
    }
    await send('Runtime.runIfWaitingForDebugger', {}, sessionId).catch(() => {});
  };
  await send('Target.setAutoAttach', { autoAttach: true, waitForDebuggerOnStart: true, flatten: true,
    filter: [{ type: 'shared_worker' }, { exclude: true }] });
  stop = async () => {
    send('Browser.close').catch(() => {});
    await Promise.race([new Promise((r) => chrome.once('exit', r)), sleep(5000)]);
    chrome.kill('SIGKILL');
    fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
  };
}

/// --trace 1: what the page's main thread did during the first visit, every
/// piece of work over 40 ms with the script or function it was in.
const trace = {
  events: [],
  done: null,
  async start() {
    await send('Tracing.start', { transferMode: 'ReportEvents', traceConfig: { includedCategories: ['devtools.timeline', 'v8', 'blink.user_timing', 'disabled-by-default-v8.compile'] } });
  },
  async end() {
    const over = new Promise((r) => (this.done = r));
    await send('Tracing.end');
    await over;
    const main = this.events.find((e) => e.name === 'thread_name' && e.args?.name === 'CrRendererMain' &&
      this.events.some((x) => x.pid === e.pid && x.name === 'navigationStart' && /127\.0\.0\.1|localhost/.test(x.args?.data?.documentLoaderURL ?? '')));
    const start = this.events.filter((e) => e.name === 'navigationStart' && e.pid === main?.pid).at(-1)?.ts;
    if (!main || !start) return console.log('    trace: no main thread found');
    const work = this.events
      .filter((e) => e.ph === 'X' && e.pid === main.pid && e.tid === main.tid && e.dur >= 40000 && e.ts >= start)
      .sort((a, b) => a.ts - b.ts);
    console.log('    the main thread, work over 40 ms (start, ms, what):');
    for (const e of work) {
      const d = e.args?.data ?? e.args?.beginData ?? {};
      const about = [d.url, d.fileName, d.functionName, d.type, d.scriptName].filter(Boolean).map((s) => String(s).replace(base, '').slice(0, 70)).join(' ');
      console.log('    ' + String(Math.round((e.ts - start) / 1000)).padStart(6) + ' ' + String(Math.round(e.dur / 1000)).padStart(5) + '  ' + e.name + ' ' + about);
    }
    this.events = [];
  },
};

class Page {
  async start() {
    const { browserContextId } = await send('Target.createBrowserContext');
    const { targetId } = await send('Target.createTarget', { url: 'about:blank', browserContextId, width, height });
    const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
    this.s = sessionId;
    this.context = browserContextId;
    this.bytes = 0;
    this.requests = 0;
    this.asked = new Map();
    this.line = new Map();
    this.token = null;
    this.problems = [];
    pages.set(sessionId, this);
    await this.do('Page.enable');
    await this.do('Network.enable');
    await this.do('Target.setAutoAttach', { autoAttach: true, waitForDebuggerOnStart: true, flatten: true, filter: [{ type: 'worker' }, { exclude: true }] });
    await this.do('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 2, mobile: true });
    await this.do('Emulation.setTouchEmulationEnabled', { enabled: true });
    await this.do('Emulation.setLocaleOverride', { locale: 'en-US' });
    await this.do('Network.setUserAgentOverride', { userAgent: 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Mobile Safari/537.36', acceptLanguage: 'en-US' });
    await this.do('Page.addScriptToEvaluateOnNewDocument', { source: '(' + probe + ')()' });
    await this.throttle(true);
    return this;
  }

  /// The slow line and processor asked for; off while the script itself
  /// fills the household.
  async throttle(on) {
    await this.do('Emulation.setCPUThrottlingRate', { rate: on ? cpu : 1 });
    await this.do('Network.emulateNetworkConditions', on && args.slow
      ? { offline: false, latency: 150, downloadThroughput: 200e3, uploadThroughput: 94e3 }
      : { offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1 });
  }

  do(method, params) { return send(method, params, this.s); }

  /// Of the page, or of the [worker] of that session.
  said(m, worker = '') {
    const p = m.params;
    if (p.requestId) p.requestId = worker + p.requestId;
    if (m.method === 'Network.requestWillBeSent') {
      this.requests++;
      this.asked.set(p.requestId, p.request.method + ' ' + p.request.url.replace(base, ''));
      this.t0 ??= p.timestamp;
      this.line.set(p.requestId, { what: this.asked.get(p.requestId), from: Math.round((p.timestamp - this.t0) * 1000) });
      const auth = p.request.headers.Authorization ?? p.request.headers.authorization;
      if (auth?.startsWith('Bearer ')) this.token = auth.slice(7);
    }
    if (m.method === 'Network.loadingFinished') {
      this.bytes += p.encodedDataLength;
      const l = this.line.get(p.requestId);
      if (l) Object.assign(l, { to: Math.round((p.timestamp - this.t0) * 1000), kb: Math.round(p.encodedDataLength / 102.4) / 10 });
    }
    if (m.method === 'Network.responseReceived' && p.response.status >= 400 &&
        !/\/auth\/token\/refresh$/.test(this.asked.get(p.requestId) ?? '')) {
      this.problems.push(this.asked.get(p.requestId) + ' answered ' + p.response.status);
    }
  }

  async js(expression) {
    return (await this.do('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true }).catch(() => ({}))).result?.value;
  }

  /// What matches [text] on the screen, a control before plain words.
  async see(text, { kind, ms = 60000, every = 50 } = {}) {
    const end = Date.now() + ms;
    for (;;) {
      const hits = ((await this.js('window.__find?.()')) ?? []).filter((e) =>
        (text instanceof RegExp ? text.test(e.text) : e.text === text) && (!kind || e.kind === kind));
      const hit = hits.find((e) => e.kind !== 'text') ?? hits.sort((a, b) => a.area - b.area)[0];
      if (hit) return hit;
      if (Date.now() > end) {
        const there = ((await this.js('window.__find?.()')) ?? []).map((e) => '  [' + e.kind + '] ' + e.text.replace(/\n/g, ' / '));
        throw new Error('does not see ' + text + '. On the screen:\n' + there.slice(0, 60).join('\n'));
      }
      await sleep(every);
    }
  }

  async tap(text, o) {
    let e = await this.see(text, o);
    for (let i = 0; i < 20; i++) {
      await sleep(80);
      const again = await this.see(text, o);
      const still = Math.abs(again.x - e.x) + Math.abs(again.y - e.y) < 1;
      e = again;
      if (still) break;
    }
    await this.touch(e.x, e.y);
    this.since = Date.now();
    return e;
  }

  open(url) { return this.do('Page.navigate', { url }); }
  insert(c) { return this.do('Input.insertText', { text: c }); }

  async enter() {
    for (const type of ['keyDown', 'keyUp']) {
      await this.do('Input.dispatchKeyEvent', { type, key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, text: type === 'keyDown' ? '\r' : undefined });
    }
  }

  async picture() {
    return Buffer.from((await this.do('Page.captureScreenshot', { format: 'png' })).data, 'base64');
  }

  finger(type, x, y) {
    return this.do('Input.dispatchTouchEvent', {
      type: { pointerdown: 'touchStart', pointermove: 'touchMove', pointerup: 'touchEnd' }[type],
      touchPoints: type === 'pointerup' ? [] : [{ x, y }],
    });
  }

  async touch(x, y) {
    await this.do('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x, y }] });
    await this.do('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  }

  async swipe(dy) {
    const x = width / 2;
    let y = height * 0.6;
    await this.finger('pointerdown', x, y);
    for (let i = 0; i < 8; i++) {
      y += dy / 8;
      await this.finger('pointermove', x, y);
      await sleep(12);
    }
    await this.finger('pointerup', x, y);
    this.since = Date.now();
  }

  async type(text, { enter } = {}) {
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

  /// The server, as this page's person.
  async api(method, route, body) {
    const r = await fetch(base + '/api/v1' + route, {
      method,
      headers: { Authorization: 'Bearer ' + this.token, 'Content-Type': 'application/json', 'Idempotency-Key': randomUUID() },
      body: body ? JSON.stringify(body) : undefined,
    });
    const text = await r.text();
    if (!r.ok) throw new Error(method + ' ' + route + ' answered ' + r.status + ' ' + text.slice(0, 200));
    return text ? JSON.parse(text) : null;
  }
}

/// The same page in another engine, driven through Playwright.
class PlaywrightPage extends Page {
  async start() {
    // With a folder of its own, as a browser that is not private: without one
    // WebKit keeps no file for the next visit.
    const context = PlaywrightPage.context = await PlaywrightPage.engine.launchPersistentContext(PlaywrightPage.profile, {
      viewport: { width, height }, deviceScaleFactor: 2, hasTouch: true, locale: 'en-US', ignoreHTTPSErrors: true,
      // Firefox has no phone mode, and answers as itself.
      ...(engine === 'webkit' ? { isMobile: true, userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.4 Mobile/15E148 Safari/604.1' } : {}),
    });
    await context.addInitScript(probe);
    this.line = new Map();
    this.token = null;
    this.problems = [];
    this.bytes = this.requests = 0;
    this.page = context.pages()[0] ?? await context.newPage();
    this.page.on('request', (r) => {
      this.requests++;
      this.t0 ??= Date.now();
      this.line.set(r, { what: r.method() + ' ' + r.url().replace(origin, ''), from: Date.now() - this.t0 });
      const auth = r.headers().authorization;
      if (auth?.startsWith('Bearer ')) this.token = auth.slice(7);
    });
    this.page.on('requestfinished', async (r) => {
      const to = Date.now() - this.t0;
      const sizes = await r.sizes().catch(() => null);
      if (!sizes) return;
      const got = Math.max(0, sizes.responseBodySize) + Math.max(0, sizes.responseHeadersSize);
      this.bytes += got;
      const l = this.line.get(r);
      if (l) Object.assign(l, { to, kb: Math.round(got / 102.4) / 10 });
    });
    this.page.on('response', (r) => {
      const asked = r.request().method() + ' ' + r.url().replace(origin, '');
      if (r.status() >= 400 && !/\/auth\/token\/refresh$/.test(asked)) this.problems.push(asked + ' answered ' + r.status());
    });
    await this.throttle(true);
    return this;
  }

  async throttle(on) { slowLine.on = on && !!args.slow; }
  // A page on its way to another one has nothing on it yet.
  js(expression) { return this.page.evaluate(expression).catch(() => undefined); }
  open(url) { return this.page.goto(url, { waitUntil: 'commit' }); }
  touch(x, y) { return this.page.touchscreen.tap(x, y); }
  insert(c) { return this.page.keyboard.insertText(c); }
  enter() { return this.page.keyboard.press('Enter'); }
  picture() { return this.page.screenshot(); }
  // Playwright has no finger that moves: the page is told of one.
  finger(type, x, y) {
    return this.js(`(() => {
      const on = window.__finger ??= document.elementFromPoint(${x}, ${y});
      on.dispatchEvent(new PointerEvent('${type}', { bubbles: true, composed: true, cancelable: true, pointerId: 7, pointerType: 'touch',
        isPrimary: true, button: '${type}' === 'pointermove' ? -1 : 0, buttons: '${type}' === 'pointerup' ? 0 : 1, clientX: ${x}, clientY: ${y} }));
      if ('${type}' === 'pointerup') window.__finger = null;
    })()`);
  }
}

/// The slow line for an engine that has none of its own: everything goes
/// through this port, 75 ms each way, 200 KB/s down and 94 KB/s up shared by
/// all connections.
const slowLine = { on: false };
async function startSlowLine() {
  const { hostname, port } = new URL(base);
  const pass = (from, to, rate) => {
    from.on('data', (chunk) => {
      if (!slowLine.on) return void to.write(chunk);
      const now = Date.now();
      slowLine[rate] = Math.max(slowLine[rate] ?? 0, now) + chunk.length / rate;
      setTimeout(() => to.destroyed || to.write(chunk), slowLine[rate] + 75 - now);
      // What is on its way is no more than a line holds.
      from.pause();
      setTimeout(() => from.resume(), Math.max(0, slowLine[rate] - now));
    });
    from.on('end', () => setTimeout(() => to.end(), slowLine.on ? Math.max(0, (slowLine[rate] ?? 0) - Date.now()) + 100 : 0));
    from.on('error', () => to.destroy());
    from.on('close', () => setTimeout(() => to.destroy(), 5000).unref());
  };
  const server = net.createServer((phone) => {
    const far = net.connect(Number(port || (ownHttps ? 443 : 80)), hostname);
    pass(phone, far, 94);
    pass(far, phone, 200);
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  slowLine.port = server.address().port;
  slowLine.stop = () => server.close();
}
/// What the browser is sent to: --base, or the slow line before it.
let origin = base;

const steps = [];
const page = { p: null };

/// One step: [body] acts and returns once what should follow is on the
/// screen; the wait is counted from its last tap or key.
async function step(what, body) {
  const p = page.p;
  await p.js('window.__gap = 0; window.__longAt = window.__long.length');
  p.since = Date.now();
  try {
    await body();
  } catch (e) {
    await p.shot('failed-' + String(steps.length + 1).padStart(2, '0'));
    throw e;
  }
  const wait = Date.now() - p.since;
  await sleep(700);
  const seen = (await p.js('({ gap: window.__gap, long: window.__long.slice(window.__longAt ?? 0) })')) ?? { gap: 0, long: [] };
  const long = seen.long.map((l) => l[1]);
  const row = { step: what, wait, stall: Math.round(seen.gap), longTasks: long.length, longMs: long.reduce((a, b) => a + b, 0), longest: Math.max(0, ...long) };
  steps.push(row);
  console.log(String(steps.length).padStart(2), what.padEnd(44), String(wait).padStart(6) + ' ms wait',
    String(row.stall).padStart(6) + ' ms stall', String(row.longTasks).padStart(3) + ' long', String(row.longMs).padStart(6) + ' ms');
  await p.shot(String(steps.length).padStart(2, '0'));
  return row;
}

/// A visit from the address bar: how long until [usable] is on the screen,
/// and what came over the line by then.
async function visit(what, url, usable) {
  const p = page.p;
  p.bytes = 0;
  p.requests = 0;
  p.t0 = undefined;
  p.line = new Map();
  await p.open(url);
  await sleep(50);
  await usable();
  const at = await p.js('({ now: performance.now(), firstFrame: window.__firstFrame, writeFrom: window.__writeFrom, paint: performance.getEntriesByType("paint").map((e) => [e.name, e.startTime]), long: window.__long, frames: window.__frames })');
  const usableBytes = p.bytes;
  const usableRequests = p.requests;
  // What was on the line until then: from when to when (ms after the first
  // request), how much.
  const onTheLine = () => [...p.line.values()].map((l) => [l.from, l.to ?? null, l.kb ?? null, l.what]);
  const line = onTheLine();
  p.problems.push(...((await p.js('window.__wrong.splice(0)')) ?? []));
  // What it goes on to fetch once the first screen is idle.
  await sleep(args.slow ? 25000 : 8000);
  const long = ((await p.js('window.__long')) ?? []).map((l) => l[1]);
  // All that this visit itself was for: not the other tabs, nor the copy for
  // a visit without a connection, which the service worker fetches. What a
  // worker is started from, Chromium names without its weight.
  const lineAfterIdle = onTheLine();
  const started = [...new Set(lineAfterIdle.filter((l) => l[2] === null && l[3].endsWith('worker.dart.js')).map((l) => l[3].split(' ')[1]))];
  let kbUntilQuiet = 0;
  for (const file of started) kbUntilQuiet += (await weightOf(new URL(file, base).href)) / 1024;
  for (const [, , kb, asked] of lineAfterIdle) if (!otherTabs.test(asked)) kbUntilQuiet += kb ?? 0;
  const fcp = at.paint.find((e) => e[0] === 'first-contentful-paint')?.[1];
  const row = {
    visit: what,
    paintMs: Math.round(fcp ?? 0),
    writeFromMs: at.writeFrom ? Math.round(at.writeFrom) : null,
    firstFrameMs: Math.round(at.firstFrame ?? 0),
    usableMs: Math.round(at.now),
    kbUntilUsable: Math.round(usableBytes / 1024),
    requestsUntilUsable: usableRequests,
    kbUntilQuiet: Math.round(kbUntilQuiet),
    kbAfterIdle: Math.round(p.bytes / 1024),
    requestsAfterIdle: p.requests,
    longTasksUntilUsable: at.long.length,
    longMsUntilUsable: at.long.reduce((a, l) => a + l[1], 0),
    longestMs: Math.max(0, ...long),
    longMsAfterIdle: long.reduce((a, b) => a + b, 0),
    longTasks: at.long,
    longFrames: at.frames,
    line,
    lineAfterIdle: lineAfterIdle.slice(line.length),
  };
  console.log(what + ': paint ' + row.paintMs + ' ms' + (row.writeFromMs ? ', a list to write on ' + row.writeFromMs + ' ms' : '') + ', first frame ' + row.firstFrameMs + ' ms, usable ' + row.usableMs +
    ' ms; ' + row.kbUntilUsable + ' KB in ' + row.requestsUntilUsable + ' requests until then, ' + row.kbUntilQuiet +
    ' KB until it goes quiet (with the other tabs ' + row.kbAfterIdle + ' KB in ' + row.requestsAfterIdle + ' requests); main thread: ' + row.longTasksUntilUsable + ' tasks over 50 ms, ' +
    row.longMsUntilUsable + ' ms, the longest ' + row.longestMs + ' ms');
  // The line until then: the API's questions and every file over 20 KB.
  if (args.line) {
    for (const [from, to, kb, asked] of line) {
      if (asked.includes('/api/') || kb > 20) console.log('    ' + String(from).padStart(6) + ' to ' + String(to ?? '?').padStart(6) + ' ms ' + String(kb ?? '?').padStart(7) + ' KB  ' + asked.slice(0, 90));
    }
    console.log('    long tasks (start, ms): ' + at.long.map((l) => l.join('+')).join(' '));
    console.log('    long frames (start, ms: each script as kind, from, function, ms, of which compiling, of which layout):');
    for (const [start, ms, scripts] of at.frames ?? []) console.log('    ' + String(start).padStart(6) + ' ' + String(ms).padStart(5) + ': ' + scripts);
  }
  await p.shot('visit-' + what.replace(/\W+/g, '-'));
  return row;
}

/// The tab's memory: the JavaScript heap after a collection, and what the
/// browser's processes hold altogether.
async function memory() {
  const p = page.p;
  if (engine !== 'chromium') return null;
  await p.do('HeapProfiler.collectGarbage').catch(() => {});
  await sleep(500);
  const heap = (await p.do('Runtime.getHeapUsage')).usedSize ?? 0;
  // Every process of this browser (it runs this one tab).
  let rss = 0;
  const children = (pid) => {
    let kids = [];
    try { kids = fs.readFileSync('/proc/' + pid + '/task/' + pid + '/children', 'utf8').trim().split(/\s+/).filter(Boolean); } catch {}
    return [pid, ...kids.flatMap(children)];
  };
  for (const pid of children(chromePid)) {
    try { rss += Number(fs.readFileSync('/proc/' + pid + '/status', 'utf8').match(/VmRSS:\s+(\d+)/)?.[1] ?? 0); } catch {}
  }
  return { heapMb: Math.round(heap / 1e5) / 10, browserRssMb: Math.round(rss / 1024) };
}

/// A household with some weight, written through the API as the page's guest.
async function fill(p) {
  const groups = await p.api('GET', '/groups');
  const group = (groups.groups ?? groups)[0];
  const me = (await p.api('GET', '/auth/me'));
  const user = me.user ?? me;
  const lists = await p.api('GET', '/lists?group_id=' + group.id);
  const list = (lists.lists ?? lists)[0];
  const many = async (n, each, at = 8) => {
    for (let i = 0; i < n; i += at) {
      await Promise.all(Array.from({ length: Math.min(at, n - i) }, async (_, k) => {
        // The server takes 600 requests a minute from one address.
        for (let tries = 0; ; tries++) {
          try { return await each(i + k); } catch (e) {
            if (tries < 30 && / 429 /.test(String(e.message))) { await sleep(2000); continue; }
            fill.failed = (fill.failed ?? 0) + 1; fill.why = String(e.message); return;
          }
        }
      }));
    }
  };
  const foods = ['Milk', 'Bread', 'Eggs', 'Butter', 'Cheese', 'Apples', 'Rice', 'Pasta', 'Coffee', 'Onions', 'Yoghurt', 'Carrots'];
  await many(300, (i) => p.api('POST', '/lists/' + list.id + '/items', { name: i % 4 === 3 ? 'Errand ' + i : foods[i % foods.length] + ' ' + i, quantity: 1 + (i % 3) }));
  await many(300, (i) => p.api('POST', '/expenses', {
    group_id: group.id, payer_id: user.id, amount: 500 + i * 37, base_amount: 500 + i * 37, fx_rate: 1,
    description: 'Expense ' + i, category: ['groceries', 'dining', 'utilities', 'household'][i % 4], currency: group.currency ?? 'EUR',
    date: new Date(Date.now() - i * 43200e3).toISOString(), split_mode: 'equal', split_user_ids: [user.id],
  }));
  await many(24, (i) => p.api('POST', '/chores', { group_id: group.id, name: 'Chore ' + i, rotation_type: 'round_robin', frequency: 'weekly', period_interval: 1, assignment_type: 'everyone' }));
  await many(40, (i) => p.api('POST', '/recipes', { group_id: group.id, visibility: 'household', title: 'Recipe ' + i, servings: 2 + (i % 4), ingredients: [{ raw_text: '200 g ' + foods[i % foods.length] }], steps: [{ description: 'Cook it.' }] }));
  await many(30, (i) => p.api('POST', '/pinwall/posts', { group_id: group.id, content: 'Note ' + i + ': the bins go out on Thursday.' }));
  // Until the server would take a few hundred requests from here again.
  await sleep(60000);
  return { list: list.name, failed: fill.failed ?? 0, why: fill.why };
}

if (engine === 'chromium') {
  await startChromium();
} else {
  let playwright;
  try {
    playwright = createRequire(import.meta.url)(process.env.PLAYWRIGHT ?? 'playwright');
  } catch {
    console.error('--engine ' + engine + ' needs Playwright: see the top of first_visit_journey.mjs.');
    process.exit(2);
  }
  if (args.slow) {
    await startSlowLine();
    origin = base.replace(/:\d+$/, '') + ':' + slowLine.port;
  }
  PlaywrightPage.engine = playwright[engine];
  PlaywrightPage.profile = fs.mkdtempSync(path.join(os.tmpdir(), 'web-feel-'));
  stop = async () => {
    slowLine.stop?.();
    await PlaywrightPage.context?.close();
    fs.rmSync(PlaywrightPage.profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
  };
}
const out = { base, engine, slow: !!args.slow, cpu, visits: [], steps, memory: [] };
const remember = (m) => 'heapMb' in m && out.memory.push(m);
let failed = null;
try {
  const p = page.p = await new (engine === 'chromium' ? Page : PlaywrightPage)().start();
  if (args.trace) await trace.start();
  out.visits.push(await visit('first visit', origin + '/', () => p.see('What do you need?', { kind: 'field' })));
  if (args.trace) await trace.end();
  if (args.only === 'first') throw new Error('only the first visit was asked for');
  await step('adds three things', async () => {
    await p.tap('What do you need?', { kind: 'field' });
    for (const line of ['Milk', 'Bread', 'Tomatoes']) await p.type(line, { enter: true });
    await p.see(/^Tomatoes/, { kind: 'button' });
  });
  await step('the list takes over', async () => {
    await p.touch(width / 2, height - 60);
    await p.see('Share this list', { kind: 'button' });
  });
  const listPath = await p.js('location.pathname');
  for (let i = 0; !p.token && i < 100; i++) await sleep(100);

  await p.throttle(false);
  const filled = await fill(p);
  out.filled = filled;
  console.log('filled: 300 lines, 300 expenses, 24 chores, 40 recipes, 30 notes' + (filled.failed ? ' (' + filled.failed + ' refused: ' + filled.why + ')' : ''));
  await p.throttle(true);

  out.visits.push(await visit('second visit', origin + '/', () => p.see(/^Lists/, { kind: 'button' })));
  remember({ after: 'the second visit', ...(await memory()) });

  const tabs = [['Money', /^Expense \d/], ['Chores', /^Chore \d/], ['Kitchen', /^Recipe \d/], ['Home', /Pinwall|Needs you/], ['Lists', new RegExp('^' + filled.list)]];
  for (const again of [false, true]) {
    for (const [tab, shows] of tabs) {
      await step('tab ' + tab + (again ? ', again' : ', first open'), async () => {
        await p.tap(new RegExp('^' + tab), { kind: 'button' });
        await p.see(shows);
      });
    }
  }
  await step('opens the 300-line list', async () => {
    await p.tap(new RegExp('^' + filled.list));
    await p.see(/^(Add item|What do you need\?)/, { kind: 'field' });
  });
  for (let i = 0; i < 4; i++) {
    await step('flings the list ' + (i + 1), async () => { await p.swipe(-height * 0.45); await sleep(900); });
  }
  await step('adds a thing to the long list', async () => {
    await p.tap(/^(Add item|What do you need\?)/, { kind: 'field' });
    await p.type('Oat milk', { enter: true });
    await p.see(/^Oat milk/, { kind: 'button' });
  });
  await step('back to Lists', async () => {
    await p.js('history.back()');
    p.since = Date.now();
    await p.see(/^Lists/, { kind: 'button' });
  });

  if (minutes > 0) {
    remember({ after: 'every tab opened', ...(await memory()) });
    const until = Date.now() + minutes * 60e3;
    let rounds = 0;
    while (Date.now() < until) {
      for (const [tab, shows] of tabs) {
        await p.tap(new RegExp('^' + tab), { kind: 'button' });
        await p.see(shows);
        await p.swipe(-height * 0.4);
        await sleep(600);
        await p.swipe(height * 0.4);
        await sleep(600);
      }
      await p.tap(new RegExp('^' + filled.list));
      await p.see(/^(Add item|What do you need\?)/, { kind: 'field' });
      await p.tap(/^(Add item|What do you need\?)/, { kind: 'field' });
      await p.type('Round ' + ++rounds, { enter: true });
      await sleep(800);
      await p.tap('Back', { kind: 'button' });
      await p.see(/^Lists/, { kind: 'button' });
      await sleep(700);
    }
    remember({ after: minutes + ' minutes of use (' + rounds + ' rounds)', ...(await memory()) });
  }
  for (const m of out.memory) console.log('memory after ' + m.after + ': heap ' + m.heapMb + ' MB, browser ' + m.browserRssMb + ' MB');
  p.problems.push(...((await p.js('window.__wrong.splice(0)')) ?? []));
  out.problems = p.problems;
  if (p.problems.length) console.log('problems:\n  ' + [...new Set(p.problems)].slice(0, 12).join('\n  '));
} catch (e) {
  failed = e;
  console.error(String(e.message ?? e));
} finally {
  if (args.json) fs.writeFileSync(args.json, JSON.stringify(out, null, 1));
  await stop();
}
if (args.hold && out.visits[0]) {
  const first = out.visits[0];
  const over = Object.entries(LIMITS).filter(([what, most]) => !(first[what] > 0 && first[what] <= most));
  console.log(over.length ? 'OVER THE LIMIT: ' + over.map(([what, most]) => what + ' ' + first[what] + ', at most ' + most).join('; ') : 'HELD');
  if (over.length) process.exit(1);
  if (args.only === 'first') process.exit(0);
}
process.exit(failed ? 1 : 0);
