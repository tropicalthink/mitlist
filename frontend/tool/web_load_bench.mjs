// Measures how long the web app takes to load, in a real Chromium.
//
//   node tool/web_load_bench.mjs --base http://localhost:8141 --invite CODE \
//     [--runs 3] [--net fast4g,slow4g] [--pages root,invite,join] [--cpu 4] \
//     [--profiles /tmp/dir] [--json out.json]
//
// --base is a server that serves the build and /api on one origin, such as
// the web image (Dockerfile.prod, nginx). Each run starts from an empty
// browser profile (cold) and then opens the same page again (warm). Reported
// per page and network, medians of the runs:
//   paint   first contentful paint
//   frame   Flutter's first frame
//   ready   a field or a button on the page takes a tap or typing
//   in      (join only) the invited person typed a name, pressed Join and
//           sees the household's list ("--expect" text, default Milk)
//   KB, n   bytes on the wire and requests until "ready" and in all
// Needs node 22+ (WebSocket) and chromium (CHROMIUM=path to override).
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const args = {};
for (let i = 2; i < process.argv.length; i += 2) {
  args[process.argv[i].replace(/^--/, '')] = process.argv[i + 1];
}
const base = args.base ?? 'http://localhost:8080';
const runs = Number(args.runs ?? 3);
const cpu = Number(args.cpu ?? 4);
const profiles = args.profiles ?? os.tmpdir();
const expect = args.expect ?? 'Milk';
const lang = args.lang ?? 'en-US';
const port = Number(args.port ?? 9361);
// Chrome's own "Fast 4G" and "Slow 4G" figures.
const NETS = {
  fast4g: { latency: 60, downloadThroughput: 9e6 / 8, uploadThroughput: 1.5e6 / 8 },
  slow4g: { latency: 150, downloadThroughput: 1.6e6 / 8, uploadThroughput: 750e3 / 8 },
  none: { latency: 0, downloadThroughput: -1, uploadThroughput: -1 },
};
const nets = (args.net ?? 'fast4g,slow4g').split(',');
const pages = (args.pages ?? (args.invite ? 'root,invite,join' : 'root')).split(',');
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// Runs in the page before anything else.
const probe = () => {
  const b = (window.__bench = {});
  const now = () => Math.round(performance.now());
  new PerformanceObserver((l) => {
    for (const e of l.getEntries()) {
      if (e.name === 'first-contentful-paint') b.paint ??= Math.round(e.startTime);
    }
  }).observe({ type: 'paint', buffered: true });
  new PerformanceObserver((l) => {
    for (const e of l.getEntries()) if (!e.hadRecentInput) b.shift = (b.shift ?? 0) + e.value;
  }).observe({ type: 'layout-shift', buffered: true });
  addEventListener('flutter-first-frame', () => (b.frame ??= now()));
  const all = (root, out = []) => {
    for (const e of root.querySelectorAll('*')) {
      out.push(e);
      if (e.shadowRoot) all(e.shadowRoot, out);
    }
    return out;
  };
  const shown = (e) => {
    const r = e.getBoundingClientRect();
    if (r.width < 8 || r.height < 8) return false;
    return e.checkVisibility ? e.checkVisibility({ opacityProperty: true, visibilityProperty: true }) : true;
  };
  window.__find = () => {
    const o = [];
    // While the HTML invite page is up, the app behind it cannot be reached.
    for (const e of all(document.getElementById('invite') ?? document)) {
      const tag = e.tagName.toLowerCase();
      const field = tag === 'input' || tag === 'textarea';
      const button = tag === 'button' || e.getAttribute('role') === 'button';
      const text = (e.getAttribute('aria-label') || (tag === 'button' ? e.textContent :
        [...e.childNodes].filter((n) => n.nodeType === 3 || n.tagName === 'SPAN').map((n) => n.textContent).join('')) || '').trim();
      if (!(field || button || (text && tag.startsWith('flt-semantics'))) || !shown(e)) continue;
      const r = e.getBoundingClientRect();
      o.push({ kind: field ? 'field' : button ? 'button' : 'text', text, disabled: e.disabled === true || e.getAttribute('aria-disabled') === 'true',
        x: Math.round(r.x + r.width / 2), y: Math.round(r.y + r.height / 2) });
    }
    return o;
  };
  const tick = () => {
    if (b.frame) {
      // Flutter lists what is on screen for a reader; nothing else says what
      // the canvas shows.
      const p = all(document).find((e) => e.tagName === 'FLT-SEMANTICS-PLACEHOLDER');
      p?.click();
    }
    if (!b.ready && window.__find().some((e) => e.kind !== 'text' && !e.disabled)) b.ready = now();
    if (!b.ready) setTimeout(tick, 100);
    else if (!b.frame) setTimeout(tick, 100);
  };
  addEventListener('DOMContentLoaded', tick);
};

async function browser(n) {
  const dir = fs.mkdtempSync(path.join(profiles, 'bench-'));
  const pr = spawn(process.env.CHROMIUM ?? 'chromium', ['--headless=new', '--no-first-run',
    '--disable-extensions', '--disable-background-networking', '--disable-component-update',
    '--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader',
    '--user-data-dir=' + dir, '--remote-debugging-port=' + port, '--lang=' + lang,
    '--window-size=390,844', 'about:blank'], { stdio: 'ignore' });
  let ws;
  for (let i = 0; i < 160 && !ws; i++) {
    await sleep(250);
    try {
      const l = await (await fetch('http://127.0.0.1:' + port + '/json')).json();
      const pg = l.find((x) => x.type === 'page');
      if (pg) ws = new WebSocket(pg.webSocketDebuggerUrl);
    } catch {}
  }
  if (!ws) throw new Error('chromium did not start');
  await new Promise((r) => (ws.onopen = r));
  let id = 0;
  const wait = new Map();
  const send = (method, params = {}, sessionId) => new Promise((r) => {
    const i = ++id;
    wait.set(i, r);
    ws.send(JSON.stringify({ id: i, method, params, sessionId }));
  });
  const reqs = new Map();
  const net = NETS[n];
  const emulate = (s) => send('Network.emulateNetworkConditions', { offline: false, ...net }, s);
  ws.onmessage = async (e) => {
    const m = JSON.parse(e.data);
    if (m.id) {
      wait.get(m.id)?.(m.result ?? m);
      wait.delete(m.id);
      return;
    }
    const p = m.params;
    const key = (m.sessionId ?? '') + (p?.requestId ?? '');
    if (m.method === 'Target.attachedToTarget') {
      const s = p.sessionId;
      await send('Network.enable', {}, s);
      await emulate(s);
      await send('Runtime.runIfWaitingForDebugger', {}, s);
    } else if (m.method === 'Network.requestWillBeSent') {
      reqs.set(key, { url: p.request.url, t: p.timestamp, bytes: 0 });
    } else if (m.method === 'Network.requestServedFromCache') {
      const r = reqs.get(key);
      if (r) r.cached = true;
    } else if (m.method === 'Network.responseReceived') {
      const r = reqs.get(key);
      if (r) { r.status = p.response.status; r.cached ||= p.response.fromDiskCache; }
    } else if (m.method === 'Network.loadingFinished') {
      const r = reqs.get(key);
      if (r) { r.end = p.timestamp; r.bytes = p.encodedDataLength; }
    } else if (m.method === 'Runtime.exceptionThrown') {
      console.error('page error:', (p.exceptionDetails.exception?.description ?? p.exceptionDetails.text).slice(0, 300));
    }
  };
  await send('Page.enable');
  await send('Runtime.enable');
  await send('Network.enable');
  await send('Target.setAutoAttach', { autoAttach: true, waitForDebuggerOnStart: true, flatten: true });
  await send('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 2, mobile: true });
  await send('Emulation.setTouchEmulationEnabled', { enabled: true });
  await send('Page.addScriptToEvaluateOnNewDocument', { source: '(' + probe + ')()' });
  await emulate();
  await send('Emulation.setCPUThrottlingRate', { rate: cpu });
  const ev = async (x) => (await send('Runtime.evaluate', { expression: x, returnByValue: true, awaitPromise: true })).result?.value;
  return { send, ev, reqs, async close() {
    send('Browser.close');
    await Promise.race([new Promise((r) => pr.once('exit', r)), sleep(5000)]);
    pr.kill('SIGKILL');
    fs.rmSync(dir, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
  } };
}

async function until(f, ms = 180000) {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    const v = await f();
    if (v) return v;
    await sleep(100);
  }
}

async function open(b, page, joining) {
  b.reqs.clear();
  await b.send('Page.navigate', { url: base + (page === 'root' ? '/' : '/join/' + args.invite) });
  await until(() => b.ev('window.__bench?.ready'));
  let joined;
  if (joining) {
    const find = (f) => until(async () => (await b.ev('window.__find()'))?.find(f));
    const tap = async (e) => {
      for (const type of ['mousePressed', 'mouseReleased']) {
        await b.send('Input.dispatchMouseEvent', { type, x: e.x, y: e.y, button: 'left', clickCount: 1 });
      }
    };
    await tap(await find((e) => e.kind === 'field'));
    await sleep(300);
    await b.send('Input.insertText', { text: 'Alex' });
    await tap(await find((e) => e.kind === 'button' && /^join/i.test(e.text) && !e.disabled));
    await find((e) => e.text.includes(expect));
    joined = await b.ev('Math.round(performance.now())');
  }
  await until(() => b.ev('window.__bench?.frame'));
  // Whatever still loads quietly after the first screen.
  let quiet = Date.now();
  let seen = -1;
  await until(() => {
    const open = [...b.reqs.values()].filter((r) => !r.end && !/\/events/.test(r.url)).length + b.reqs.size * 1000;
    if (open !== seen) { seen = open; quiet = Date.now(); }
    return Date.now() - quiet > 4000;
  }, 90000);
  const t = await b.ev('window.__bench');
  const list = [...b.reqs.values()].filter((r) => /^http/.test(r.url));
  const t0 = Math.min(...list.map((r) => r.t));
  const before = list.filter((r) => (r.t - t0) * 1000 < t.ready);
  return { ...t, in: joined,
    kbReady: Math.round(before.filter((r) => r.end && (r.end - t0) * 1000 <= t.ready).reduce((a, r) => a + r.bytes, 0) / 1024),
    kb: Math.round(list.reduce((a, r) => a + r.bytes, 0) / 1024), n: list.filter((r) => r.bytes > 0).length,
    files: list.map((r) => ({ url: r.url.replace(base, ''), kb: Math.round(r.bytes / 102.4) / 10, start: Math.round((r.t - t0) * 1000), end: r.end && Math.round((r.end - t0) * 1000), status: r.status })) };
}

const median = (a) => a.filter((x) => x != null).sort((x, y) => x - y)[Math.floor(a.filter((x) => x != null).length / 2)];
const results = {};
for (const net of nets) {
  for (const page of pages) {
    for (let i = 0; i < runs; i++) {
      const b = await browser(net);
      try {
        const visits = page === 'join' ? ['cold'] : ['cold', 'warm'];
        for (const visit of visits) {
          const r = await open(b, page, page === 'join');
          (results[net + ' ' + page + ' ' + visit] ??= []).push(r);
          console.error(net, page, visit, i + 1, JSON.stringify({ ...r, files: undefined }));
        }
      } finally {
        await b.close();
      }
    }
  }
}
const keys = ['paint', 'frame', 'ready', 'in', 'kbReady', 'kb', 'n', 'shift'];
console.log('| | ' + keys.join(' | ') + ' |\n|---|' + keys.map(() => '---').join('|') + '|');
for (const [k, v] of Object.entries(results)) {
  console.log('| ' + k + ' | ' + keys.map((x) => { const m = median(v.map((r) => r[x])); return m == null ? '' : x === 'shift' ? m.toFixed(3) : m; }).join(' | ') + ' |');
}
if (args.json) fs.writeFileSync(args.json, JSON.stringify(results));
