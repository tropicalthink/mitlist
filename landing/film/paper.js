// The shopping list on paper, and the table it lies on: everything here is drawn,
// nothing is a photograph. The film writes it (film.html) and the app is given the
// finished sheet as its photo (photo.html).
const rand = (seed) => () => { seed |= 0; seed = seed + 0x6d2b79f5 | 0; let t = Math.imul(seed ^ seed >>> 15, 1 | seed); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296 }
export const PX = 2.5 // canvas pixels a paper unit (a tenth of a millimetre)

/** A square of woven cloth, clementine, that repeats. */
export function cloth(size = 768) {
  const c = document.createElement('canvas'); c.width = c.height = size
  const x = c.getContext('2d'), im = x.createImageData(size, size), r = rand(7), pitch = 6
  const n = size / pitch, warp = Array.from({ length: n }, () => r()), weft = Array.from({ length: n }, () => r())
  const slub = Array.from({ length: 2 }, () => Array.from({ length: n * 16 }, () => r()))
  const soft = (a, i, k) => { const f = (k / size) * 16, j = Math.floor(f), u = f - j, s = u * u * (3 - 2 * u); return a[i * 16 + j] * (1 - s) + a[i * 16 + (j + 1) % 16] * s }
  for (let v = 0; v < size; v++) for (let u = 0; u < size; u++) {
    const i = Math.floor(u / pitch), j = Math.floor(v / pitch), over = (i + j) % 2
    const a = ((over ? u : v) % pitch + .5) / pitch, along = ((over ? v : u) % pitch + .5) / pitch
    const round = Math.sin(Math.PI * a) * (.72 + .28 * Math.sin(Math.PI * along))
    const tone = over ? warp[i] * .5 + soft(slub[0], i, v) * .5 : weft[j] * .5 + soft(slub[1], j, u) * .5
    const l = .735 + .2 * round + .15 * (tone - .5) + .05 * (r() - .5), k = (v * size + u) * 4
    im.data[k] = Math.min(255, 288 * l); im.data[k + 1] = 152 * l * (.97 + .06 * tone); im.data[k + 2] = 62 * l * (.9 + .3 * tone); im.data[k + 3] = 255
  }
  x.putImageData(im, 0, 0); return c
}

/** The empty sheet: squared paper off a pad, its top edge torn along the holes. */
export function sheet(w = 1050, h = 1480) {
  const c = document.createElement('canvas'); c.width = w * PX; c.height = h * PX
  const x = c.getContext('2d'), r = rand(3); x.scale(PX, PX)
  x.beginPath(); x.moveTo(0, 9)
  for (let u = 0; u < w;) { const d = 7 + r() * 5; x.lineTo(u + d * .35, 3 + r() * 5); x.lineTo(u + d, 8 + r() * 4); u += d }
  x.lineTo(w, h - 5); x.quadraticCurveTo(w, h, w - 5, h); x.lineTo(5, h); x.quadraticCurveTo(0, h, 0, h - 5); x.closePath(); x.clip()
  const g = x.createLinearGradient(0, 0, w, h); g.addColorStop(0, '#fffefa'); g.addColorStop(.55, '#fdfaf3'); g.addColorStop(1, '#f7f2e8'); x.fillStyle = g; x.fillRect(0, 0, w, h)
  x.lineWidth = .9; x.strokeStyle = '#8fb0c43d'
  for (let u = 25; u < w; u += 50) { x.beginPath(); x.moveTo(u, 0); x.lineTo(u, h); x.stroke() }
  for (let v = 45; v < h; v += 50) { x.beginPath(); x.moveTo(0, v); x.lineTo(w, v); x.stroke() }
  // Folded once, long ago.
  const f = x.createLinearGradient(0, h * .5 - 26, 0, h * .5 + 26); f.addColorStop(0, '#5b48300a'); f.addColorStop(.48, '#5b48301c'); f.addColorStop(.5, '#ffffffb0'); f.addColorStop(.54, '#5b483014'); f.addColorStop(1, '#5b483000'); x.fillStyle = f; x.fillRect(0, h * .5 - 26, w, 52)
  const im = x.getImageData(0, 0, c.width, c.height), d = im.data
  for (let k = 0; k < d.length; k += 4) if (d[k + 3]) { const s = (r() - .5) * 7; d[k] += s; d[k + 1] += s; d[k + 2] += s }
  x.putImageData(im, 0, 0); return c
}

/** When each stroke is written: [[stroke, starts, ends], ...] in seconds from the first, by line. */
export function timing(lines, pace = 900) {
  return lines.map((l) => {
    let t = 0, last
    const marks = l.strokes.map((s) => {
      const a = s.p[0]; if (last) t += Math.min(.09, .02 + Math.hypot(a[0] - last[0], a[1] - last[1]) / 2600)
      const from = t; t += Math.max(.03, s.n / (pace * (.55 + .6 * s.v))); last = s.p.at(-1)
      return [s, from, t]
    })
    return { marks, seconds: t }
  })
}

/** The ink of one stroke up to [part] of it. */
export function ink(x, s, part) {
  if (part <= 0) return
  const n = s.p.length - 1, f = n * Math.min(1, part), last = Math.floor(f)
  x.strokeStyle = x.fillStyle = '#22315f'; x.lineCap = 'round'
  for (let i = 0; i <= last && i < n; i++) {
    const [ax, ay, aw] = s.p[i], [bx, by, bw] = s.p[i + 1], u = i === last ? f - last : 1
    x.lineWidth = (aw + bw) / 2; x.beginPath(); x.moveTo(ax, ay); x.lineTo(ax + (bx - ax) * u, ay + (by - ay) * u); x.stroke()
  }
  if (s.n < 14) { x.beginPath(); x.arc(s.p[0][0], s.p[0][1], 4.2, 0, 7); x.fill() }
}
/** Where the pen is in a stroke. */
export const tip = (s, part) => { const f = (s.p.length - 1) * Math.min(1, Math.max(0, part)), i = Math.min(s.p.length - 2, Math.floor(f)), a = s.p[i], b = s.p[i + 1] ?? a; return [a[0] + (b[0] - a[0]) * (f - i), a[1] + (b[1] - a[1]) * (f - i)] }

/** A branch before the window, in sheet units: leaves and twigs carry a phase so they can sway. */
export function twigs() {
  const r = rand(23)
  // [starts at x, y, points to, length, leaves]
  return [[1330, -340, 47, 1500, 13], [1560, 120, 68, 1250, 11], [820, -420, 30, 760, 7], [1700, 900, 78, 700, 6]].map(([x, y, turn, long, count]) => {
    const leaves = []
    for (let i = 1; i <= count; i++) {
      const u = i / count, side = i % 2 ? 1 : -1, l = (235 + r() * 80) * (1 - .35 * u)
      leaves.push({ x: 52 * u * (1 - u), y: long * u, turn: side * (i === count ? 6 : 42 + r() * 22), l, k: +(r() * 6.3).toFixed(2) })
    }
    return { x, y, turn, long, leaves, k: +(r() * 6.3).toFixed(2) }
  })
}
/** Its shadow at second [t] of a light wind. */
export function shade(x, t, twigs) {
  const rad = Math.PI / 180
  x.fillStyle = x.strokeStyle = '#3a1500'; x.lineWidth = 11
  for (const g of twigs) {
    x.save(); x.translate(g.x, g.y); x.rotate((g.turn + 1.5 * Math.sin(t * .9 + g.k) + .7 * Math.sin(t * 1.7 + 2 * g.k)) * rad)
    x.beginPath(); x.moveTo(0, 0); x.quadraticCurveTo(26, g.long / 2, 0, g.long); x.stroke()
    for (const { x: a, y: b, turn, l, k } of g.leaves) {
      const w = l * .27
      x.save(); x.translate(a, b); x.rotate(turn * rad); x.rotate(6 * Math.sin(t * 1.5 + k) * rad)
      x.beginPath(); x.moveTo(0, 0); x.bezierCurveTo(w, l * .22, w * .9, l * .7, 0, l); x.bezierCurveTo(-w * .9, l * .7, -w, l * .22, 0, 0); x.fill(); x.restore()
    }
    x.restore()
  }
}
