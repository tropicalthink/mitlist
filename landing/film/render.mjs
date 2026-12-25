// Draws film.html, one frame at a time.
//   node render.mjs stills 0.5,2,4.1 [folder]   node render.mjs seg <from> <to> <file.mp4>   node render.mjs frames
//   node render.mjs photo                        -> stage/list.jpg, what the app is given to read
// CUT=tall is the 1080x1350 cut for phones. WORK is the folder with seq/, plates/ and presses.json. Node 22+, Chromium and ffmpeg.
import { spawn } from 'node:child_process'
import { once } from 'node:events'
import fs from 'node:fs'
import { createServer } from 'node:http'
import path from 'node:path'

const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json', '.png': 'image/png', '.svg': 'image/svg+xml', '.ttf': 'font/ttf' }
const here = path.dirname(new URL(import.meta.url).pathname), repo = path.join(here, '../..'), WORK = process.env.WORK ?? '/mnt/data/mitlist-work/film', TALL = process.env.CUT === 'tall', [WIDE, HIGH] = TALL ? [1080, 1350] : [1920, 1080]
const [mode, a, b, out] = process.argv.slice(2)
fs.writeFileSync(WORK + '/count.json', JSON.stringify(Object.fromEntries((fs.existsSync(WORK + '/seq') ? fs.readdirSync(WORK + '/seq') : []).map((d) => [d, fs.readdirSync(WORK + '/seq/' + d).length]))))
const server = createServer((q, r) => {
  const p = decodeURIComponent(q.url.split('?')[0]), f = p.includes('/work/') ? path.join(WORK, p.split('/work/')[1]) : path.join(repo, p)
  if (!fs.existsSync(f)) { r.writeHead(404); return r.end() }
  r.writeHead(200, { 'content-type': TYPES[path.extname(f)] ?? 'application/octet-stream' }); fs.createReadStream(f).pipe(r)
}).listen(0, '127.0.0.1')
await once(server, 'listening')
const profile = fs.mkdtempSync(path.join(process.env.PROFILES ?? WORK, 'render-'))
const gl = process.env.GL === 'soft' ? ['--use-angle=swiftshader', '--enable-unsafe-swiftshader'] : ['--use-angle=vulkan', '--enable-features=Vulkan', '--ignore-gpu-blocklist']
const chrome = spawn(process.env.CHROMIUM ?? 'chromium', ['--headless=new', '--use-gl=angle', ...gl, '--force-color-profile=srgb', '--hide-scrollbars', '--user-data-dir=' + profile, '--remote-debugging-port=0', 'about:blank'], { stdio: ['ignore', 'ignore', 'pipe'] })
const ws = new WebSocket(await new Promise((r) => { let said = ''; chrome.stderr.on('data', (d) => { said += d; const m = said.match(/listening on (ws:\S+)/); if (m) r(m[1]) }) }))
await new Promise((r) => (ws.onopen = r))
let ids = 0, failed = false; const waiting = new Map()
const send = (method, params = {}, sessionId) => new Promise((resolve, reject) => { waiting.set(++ids, { resolve, reject }); ws.send(JSON.stringify({ id: ids, method, params, sessionId })) })
ws.onmessage = ({ data }) => {
  const m = JSON.parse(data)
  if (m.id) { const w = waiting.get(m.id); waiting.delete(m.id); return m.error ? w.reject(new Error(m.error.message)) : w.resolve(m.result) }
  if (m.method === 'Runtime.exceptionThrown') { failed = true; console.error('ERROR', m.params.exceptionDetails.exception?.description) }
  if (m.method === 'Runtime.consoleAPICalled') console.log(...m.params.args.map((x) => x.value))
}
const page = async (file, width, height, scale) => {
  const { targetId } = await send('Target.createTarget', { url: 'about:blank' }), { sessionId: s } = await send('Target.attachToTarget', { targetId, flatten: true })
  await send('Page.enable', {}, s); await send('Runtime.enable', {}, s)
  await send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: scale, mobile: false }, s)
  await send('Page.navigate', { url: `http://127.0.0.1:${server.address().port}/landing/film/${file}` }, s)
  const js = async (expression) => { const r = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true }, s); if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? r.exceptionDetails.text); return r.result.value }
  for (let i = 0; !(await js('window.READY === true').catch(() => false)); i++) { if (i > 600) throw new Error(file + ' is not ready'); await new Promise((r) => setTimeout(r, 100)) }
  return { js, shot: async () => Buffer.from((await js('grab()')).split(',')[1], 'base64') }
}
try {
  if (mode === 'photo') { const p = await page('photo.html', 1200, 1600, 1); fs.writeFileSync(WORK + '/stage/list.jpg', await p.shot()) }
  else {
    const p = await page('film.html' + (TALL ? '?tall' : ''), WIDE, HIGH, 1), { fps, seconds } = await p.js('window.FILM')
    if (mode === 'frames') console.log(Math.round(fps * seconds))
    if (mode === 'stills') {
      const dir = b ?? WORK + '/still'; fs.rmSync(dir, { recursive: true, force: true }); fs.mkdirSync(dir, { recursive: true })
      let i = 0; for (const t of a.split(',').map(Number)) { await p.js(`seek(${t})`); fs.writeFileSync(`${dir}/${String(i++).padStart(3, '0')}.jpg`, await p.shot()) }
    }
    if (mode === 'seg') {
      const ff = spawn('ffmpeg', ['-y', '-loglevel', 'error', '-f', 'image2pipe', '-c:v', 'mjpeg', '-framerate', fps, '-i', '-', '-threads', '2',
        // The browser's JPEGs are full range, BT.601; players expect limited range, BT.709.
        '-vf', `scale=${WIDE}:${HIGH}:flags=lanczos+accurate_rnd+full_chroma_int:in_range=pc:in_color_matrix=bt601:out_range=tv:out_color_matrix=bt709,format=yuv420p,setparams=range=tv:color_primaries=bt709:color_trc=bt709:colorspace=bt709`,
        '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '9', out], { stdio: ['pipe', 'inherit', 'inherit'] })
      const closed = once(ff, 'close')
      for (let f = +a; f < +b; f++) {
        await p.js(`seek(${f / fps})`)
        if (!ff.stdin.write(await p.shot())) await once(ff.stdin, 'drain')
        if ((f - a) % 100 === 0) console.log(out, f, new Date().toISOString().slice(11, 19))
      }
      ff.stdin.end(); if ((await closed)[0] !== 0) failed = true
    }
  }
} catch (e) { failed = true; console.error(e.message) } finally {
  send('Browser.close').catch(() => {}); await Promise.race([once(chrome, 'exit'), new Promise((r) => setTimeout(r, 4000))]); chrome.kill('SIGKILL'); server.close()
  fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 })
}
process.exit(failed ? 1 : 0)
