// Phones for the film: the real web app in headless Chromium, over the DevTools
// protocol, with a clock that can be held. While it is held the app's own
// animations advance only when asked, one sixtieth of a second at a time, so
// every frame of a tick, a sheet or a page is photographed at three times its
// size, however long the photograph takes.
// Node 22+ and Chromium (CHROMIUM=path); nothing to install.
import { spawn } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

export const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
export const stage = JSON.parse(fs.readFileSync(process.env.STAGE ?? 'stage.json', 'utf8'))
export const out = process.env.OUT ?? '.'
const host = 'home.example:' + new URL(stage.base).port
export const url = 'http://' + host

// Runs in every page before anything else.
const inside = (semantics) => {
  if (semantics) try { sessionStorage.setItem('mitlist_screen_reader', '1') } catch {}
  navigator.share = async () => {}; navigator.canShare = () => true
  const P = Performance.prototype, realNow = P.now
  const now0 = () => realNow.call(performance)
  const raf = window.requestAnimationFrame.bind(window), st = window.setTimeout.bind(window), ct = window.clearTimeout.bind(window)
  const RealDate = Date, origin = RealDate.now() - now0()
  let held = false, v = 0, lag = 0, id = 1
  const now = () => (held ? v : now0() - lag)
  P.now = function () { return now() }
  class FilmDate extends RealDate { constructor(...a) { a.length ? super(...a) : super(origin + now()) } static now() { return Math.floor(origin + now()) } }
  window.Date = FilmDate
  const frames = new Map(); let asked = false
  const runFrames = () => { const all = [...frames.values()]; frames.clear(); const t = now(); for (const f of all) f(t) }
  const ask = () => { if (!asked && !held) { asked = true; raf(() => { asked = false; if (!held) runFrames() }) } }
  window.requestAnimationFrame = (f) => { frames.set(++id, f); ask(); return id }
  window.cancelAnimationFrame = (i) => frames.delete(i)
  const timers = new Map()
  const run = (t) => { if (t.every == null) timers.delete(t.id); else t.due = now() + t.every; t.f(...t.a); if (t.every != null && timers.has(t.id)) arm(t) }
  const arm = (t) => { ct(t.real); t.real = st(() => { if (!timers.has(t.id)) return; if (held && t.due > v + 1) return; run(t) }, Math.max(0, t.due - now())) }
  const make = (f, ms, every, a) => { const t = { id: ++id, f: typeof f === 'function' ? f : () => (0, eval)(f), due: now() + (+ms || 0), every, a }; timers.set(t.id, t); arm(t); return t.id }
  window.setTimeout = (f, ms, ...a) => make(f, ms, null, a)
  window.setInterval = (f, ms, ...a) => make(f, ms, Math.max(4, +ms || 0), a)
  window.clearTimeout = window.clearInterval = (i) => { const t = timers.get(i); if (t) { ct(t.real); timers.delete(i) } }
  const shown = () => new Promise((r) => raf(() => raf(() => st(r, 0))))
  window.__film = {
    hold() { v = now(); held = true },
    async step(ms) {
      v += ms
      for (const t of [...timers.values()].filter((t) => t.due <= v).sort((a, b) => a.due - b.due)) if (timers.has(t.id)) run(t)
      await new Promise((r) => st(r, 0)); runFrames(); await shown()
    },
    release() { lag = now0() - v; held = false; for (const t of timers.values()) arm(t); if (frames.size) ask() },
  }
  // A photo is read in a worker, at the speed of this machine. While the clock is held its news
  // comes in one piece at a time, so each line lights up for as long as it does on a phone.
  const RealWorker = window.Worker
  window.Worker = class extends RealWorker {
    set onmessage(f) {
      let free = 0
      super.onmessage = (e) => {
        if (!held || !window.__film.pace) return f(e)
        free = Math.max(now(), free) + window.__film.pace; window.setTimeout(() => f(e), free - now())
      }
    }
    get onmessage() { return super.onmessage }
  }
  const all = (root, o = []) => { for (const e of root.querySelectorAll('*')) { o.push(e); if (e.shadowRoot) all(e.shadowRoot, o) } return o }
  window.__find = () => {
    const o = []
    for (const e of all(document)) {
      const tag = e.tagName.toLowerCase(), field = tag === 'input' || tag === 'textarea'
      const role = field ? 'field' : tag === 'button' ? 'button' : e.getAttribute('role') ?? 'text'
      const text = (e.getAttribute('aria-label') || (tag === 'button' ? e.textContent : [...e.childNodes].filter((n) => n.nodeType === 3 || n.tagName === 'SPAN').map((n) => n.textContent).join('')) || '').trim()
      const app = tag.startsWith('flt-semantics') || (/^h[1-6]$/.test(tag) && e.closest('flt-semantics'))
      if (!field && !(text && app)) continue
      const r = e.getBoundingClientRect(); if (r.width < 4 || r.height < 4) continue
      o.push({ kind: role, text, value: field ? e.value : undefined, x: r.x + r.width / 2, y: r.y + r.height / 2, l: r.x, t: r.y, w: r.width, h: r.height })
    }
    return o
  }
}

const phones = new Map()
let send, chrome, profile
export async function open() {
  profile = fs.mkdtempSync(path.join(process.env.PROFILES ?? os.tmpdir(), 'mitfilm-'))
  const gl = process.env.GL === 'soft' ? ['--use-angle=swiftshader', '--enable-unsafe-swiftshader'] : ['--use-angle=vulkan', '--enable-features=Vulkan', '--ignore-gpu-blocklist']
  chrome = spawn(process.env.CHROMIUM ?? 'chromium', ['--headless=new', '--no-first-run', '--disable-extensions', '--disable-background-networking', '--disable-component-update',
    '--disable-background-timer-throttling', '--disable-renderer-backgrounding', '--disable-backgrounding-occluded-windows', '--use-gl=angle', ...gl,
    '--host-resolver-rules=MAP home.example 127.0.0.1', '--unsafely-treat-insecure-origin-as-secure=' + url, '--force-color-profile=srgb',
    '--user-data-dir=' + profile, '--remote-debugging-port=0', 'about:blank'], { stdio: ['ignore', 'ignore', 'pipe'] })
  const ws = new WebSocket(await new Promise((resolve, reject) => {
    let said = ''
    chrome.stderr.on('data', (d) => { said += d; const at = said.match(/DevTools listening on (ws:\S+)/); if (at) resolve(at[1]) })
    chrome.once('exit', () => reject(new Error('chromium did not start\n' + said)))
  }))
  await new Promise((r) => (ws.onopen = r))
  let ids = 0; const waiting = new Map()
  send = (method, params = {}, sessionId) => new Promise((resolve, reject) => { const id = ++ids; waiting.set(id, { resolve, reject }); ws.send(JSON.stringify({ id, method, params, sessionId })) })
  ws.onmessage = ({ data }) => {
    const m = JSON.parse(data)
    if (m.id) { const w = waiting.get(m.id); waiting.delete(m.id); m.error ? w?.reject(new Error(m.error.message)) : w?.resolve(m.result) } else phones.get(m.sessionId)?.said(m)
  }
}
export async function close() {
  send('Browser.close').catch(() => {})
  await Promise.race([new Promise((r) => chrome.once('exit', r)), sleep(5000)]); chrome.kill('SIGKILL')
  fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 })
}

export class Phone {
  constructor(name, { w = 390, h = 820, dark = false, mobile = true, semantics = true, scale = 3 } = {}) { Object.assign(this, { name, w, h, dark, mobile, semantics, scale }) }
  do(method, params) { return send(method, params, this.s) }
  said(m) {
    if (m.method === 'Runtime.exceptionThrown') console.log(this.name, 'ERROR', (m.params.exceptionDetails.exception?.description ?? m.params.exceptionDetails.text).slice(0, 300))
    if (m.method === 'Page.fileChooserOpened') this.chooser?.(m.params)
  }
  async start() {
    const { browserContextId } = await send('Target.createBrowserContext')
    const { targetId } = await send('Target.createTarget', { url: 'about:blank', browserContextId, width: this.w, height: this.h })
    this.s = (await send('Target.attachToTarget', { targetId, flatten: true })).sessionId
    phones.set(this.s, this)
    for (const d of ['Page', 'Runtime', 'Network']) await this.do(d + '.enable')
    await this.do('Emulation.setDeviceMetricsOverride', { width: this.w, height: this.h, deviceScaleFactor: this.scale, mobile: this.mobile })
    await this.do('Emulation.setTouchEmulationEnabled', { enabled: this.mobile })
    await this.do('Emulation.setLocaleOverride', { locale: 'en-GB' })
    await this.do('Emulation.setTimezoneOverride', { timezoneId: 'Europe/Berlin' })
    await this.do('Emulation.setFocusEmulationEnabled', { enabled: true })
    await this.do('Network.setUserAgentOverride', { userAgent: this.mobile ? 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Mobile Safari/537.36' : 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36', acceptLanguage: 'en-GB' })
    await this.do('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: this.dark ? 'dark' : 'light' }] })
    this.script = (await this.do('Page.addScriptToEvaluateOnNewDocument', { source: '(' + inside + ')(' + this.semantics + ')' })).identifier
    return this
  }
  async js(expression) { return (await this.do('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true })).result?.value }
  go(where) { return this.do('Page.navigate', { url: url + where }) }
  async all() { return (await this.js('window.__find?.()')) ?? [] }
  async words() { return (await this.all()).map((e) => '[' + e.kind + '] ' + e.text.replace(/\n/g, ' / ').slice(0, 90) + (e.value ? ' = ' + e.value : '') + ' @' + Math.round(e.x) + ',' + Math.round(e.y)).join('\n') }
  async see(text, { kind, ms = 15000, last } = {}) {
    const end = Date.now() + ms
    for (;;) {
      const hits = (await this.all()).filter((e) => (text instanceof RegExp ? text.test(e.text) : e.text === text) && (!kind || e.kind === kind))
      hits.sort((a, b) => (a.kind === 'text') - (b.kind === 'text') || a.w * a.h - b.w * b.h)
      if (hits.length) return last ? hits.at(-1) : hits[0]
      if (Date.now() > end) throw new Error(this.name + ' does not see ' + text + '\n' + await this.words())
      await sleep(50)
    }
  }
  async down(x, y) { this.at = [x, y]; await this.do(this.mobile ? 'Input.dispatchTouchEvent' : 'Input.dispatchMouseEvent', this.mobile ? { type: 'touchStart', touchPoints: [{ x, y }] } : { type: 'mousePressed', x, y, button: 'left', clickCount: 1 }) }
  async move(x, y) { this.at = [x, y]; await this.do('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x, y }] }) }
  async up() { const [x, y] = this.at; await this.do(this.mobile ? 'Input.dispatchTouchEvent' : 'Input.dispatchMouseEvent', this.mobile ? { type: 'touchEnd', touchPoints: [] } : { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 }) }
  async touch(x, y) { await this.down(x, y); await this.up() }
  async tap(text, o) { let e = await this.see(text, o); for (let i = 0; i < 20; i++) { await sleep(90); const f = await this.see(text, o); const still = Math.abs(f.x - e.x) + Math.abs(f.y - e.y) < 1; e = f; if (still) break } await this.touch(e.x, e.y); return e }
  insert(text) { return this.do('Input.insertText', { text }) }
  async type(text) { await sleep(600); for (const c of text) { await this.insert(c); await sleep(35) } }
  async key(key, code = 13) { for (const type of ['keyDown', 'keyUp']) await this.do('Input.dispatchKeyEvent', { type, key, code: key, windowsVirtualKeyCode: code, text: type === 'keyDown' && key === 'Enter' ? '\r' : undefined }) }
  async picture(jpeg) { return Buffer.from((await this.do('Page.captureScreenshot', { format: jpeg ? 'jpeg' : 'png', ...(jpeg && { quality: 80 }), optimizeForSpeed: !jpeg })).data, 'base64') }
  async plate(name, jpeg) { const f = path.join(out, 'plates', name + (jpeg ? '.jpg' : '.png')); fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, await this.picture(jpeg)); return f }
  hold() { return this.js('__film.hold()') }
  release() { return this.js('__film.release()') }
  async signIn(who = this.name) {
    const p = stage.people.find((x) => x.first_name === who)
    await this.go('/login')
    await this.tap(/^Email/, { kind: 'field', ms: 60000 }); await this.type(p.email)
    await this.tap(/^Password/, { kind: 'field' }); await this.type(p.password)
    await this.tap('Sign in', { kind: 'button' }); await this.see(/^Home$|^Home,/, { kind: 'button', ms: 30000 }); await sleep(2500)
    return this
  }
  /** Opens the app anew with or without the list of what is on screen that a screen reader gets; with it toasts stay up. */
  async reads(on, where = '/home') {
    await this.do('Page.removeScriptToEvaluateOnNewDocument', { identifier: this.script })
    this.script = (await this.do('Page.addScriptToEvaluateOnNewDocument', { source: '(' + inside + ')(' + on + ')' })).identifier
    await this.js("sessionStorage.removeItem('mitlist_screen_reader')"); await this.go(where); await sleep(5000)
  }
  /** The next photo the app asks for is [file]. */
  async camera(file) {
    await this.do('Page.setInterceptFileChooserDialog', { enabled: true }); await this.do('DOM.enable')
    this.chooser = (p) => this.do('DOM.setFileInputFiles', { files: [file], backendNodeId: p.backendNodeId })
  }
}

const presses = path.join(out, 'presses.json')
/**
 * Films [reels] = [[phone, name], ...] side by side for [frames] sixtieths of a second into seq/<name>/0001.png ...
 * [at] says what happens before a frame: { 30: (press) => press(phone, 'Butter') }, or 'wait' to try the next one. Presses are kept in presses.json, in the
 * app's own pixels, so the film can show the finger where it was.
 */
export async function roll(reels, frames, at = {}) {
  const kept = fs.existsSync(presses) ? JSON.parse(fs.readFileSync(presses, 'utf8')) : {}, lifts = [], due = []
  for (const [p, name] of reels) { const dir = path.join(out, 'seq', name); fs.rmSync(dir, { recursive: true, force: true }); fs.mkdirSync(dir, { recursive: true }); p.reel = name; kept[name] = []; await p.hold() }
  const press = async (p, what, o) => {
    const [x, y] = Array.isArray(what) ? what : await p.see(what, { ms: 1500, ...o }).then((e) => [e.x, e.y])
    kept[p.reel].push([now, Math.round(x), Math.round(y)]); await p.down(x, y); lifts.push([now + 5, p])
  }
  let now = 1
  for (; now <= frames; now++) {
    for (const l of lifts.filter((l) => l[0] === now)) await l[1].up()
    if (at[now]) due.push(at[now])
    for (const act of due.splice(0)) if (await act(press, now) === 'wait') due.push(act)
    await Promise.all(reels.map(async ([p, name]) => {
      await p.js('__film.step(1000/60)')
      fs.writeFileSync(path.join(out, 'seq', name, String(now).padStart(4, '0') + '.png'), await p.picture())
    }))
  }
  fs.writeFileSync(presses, JSON.stringify(kept))
  console.log(reels.map((r) => r[1]).join(' + '), frames)
}
