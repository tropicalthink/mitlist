// Makes the squirrel's animations (Lottie) from the drawing's own contours (drawing.mjs).
// Run: node brand/tools/motion.mjs [folder of the preview player]
// Writes ../motion/<name>.json. The motion is the acting squirrel's own (stage.js), played to a script instead of
// a pointer and sampled 60 times a second; only the keyframes a straight line cannot replace are kept.
import { writeFileSync, mkdirSync, readFileSync, existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as D from './drawing.mjs';

const here = dirname(fileURLToPath(import.meta.url)), root = join(here, '..');
const { C, place, sample, numbers } = D, HEAD = D.head;
const FPS = 60, SIZE = 512, SCALE = 1.7, SEAT = [256, 262], MID = [128.5, 124];
const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x));
const ease = x => clamp(x) ** 2 * (3 - 2 * clamp(x));
const mix = (a, b, k) => a + (b - a) * k;
const r2 = x => Math.round(x * 100) / 100;
const TURN = 2 * Math.PI;
const between = (x, a, b) => x >= a && x < b;

// ---- the acting: where it looks at the sky (yaw, nod, eyes) and at its acorn
const SKIES = [[18, 9, .55, -.85], [2, 13, .1, -1], [25, 5, .95, -.4], [10, 12, -.45, -.9]];
const NUT = [12, -7, .2, .72], YOU = [3, 1, 0, .1], BITE = [15, -13, .12, .9];
// The bite: how far the nut travels to the mouth, in drawing units. The elbows stay where they are and each forearm swings up from its own.
const RISE = [-6, -18];
const nearUp = (x, y) => ease((x - 118) / 40), farUp = (x, y) => ease((200 - x) / 20) * ease((y - 166) / 14);

// spec: dur (seconds), watch(s) 'none' or 'front', and what else happens at second s of the loop.
// Every spec is played twice and the second pass is kept, so the last frame meets the first.
function simulate(spec) {
  const N = Math.round(spec.dur * FPS), dt = 1 / FPS, keysN = D.near.map(numbers), keysF = D.far.map(numbers);
  let watch = spec.watch(0), changed = -99, u = +(watch === 'front'), start = u, goal = u, duration = .42, delay = 0;
  const first = watch === 'front' ? SKIES[spec.spot ? spec.spot(0) : 0] : NUT;
  const turn = { yaw: [first[0], 0], pitch: [first[1], 0], roll: [watch === 'front' ? 4 : 0, 0] };
  let gx = first[2], gy = first[3], lidv = 0, lips = +(watch === 'front');
  const bounce = a => a < 0 || a > .9 ? 0 : Math.sin(17 * a) * Math.exp(-6 * a);
  const close = (a, len) => ease(a / (len * .38)) * (1 - ease((a - len * .38) / (len * .62)));
  const Tb = spec.breath || spec.dur / 2, Ts = spec.sway || spec.dur, swayBy = spec.swayBy == null ? 1 : spec.swayBy;
  const frames = [];
  for (let f = -N; f <= N; f++) {
    const t = f * dt, s = (((f % N) + N) % N) * dt;
    const w = spec.watch(s);
    if (w !== watch) {
      watch = w; changed = t; start = u; goal = +(w === 'front');
      delay = goal ? .135 : .32; duration = (goal ? .43 : .62) * (.55 + .45 * Math.abs(goal - start));
    }
    const age = t - changed, caught = watch === 'front';
    u = mix(start, goal, ease((age - delay) / duration));
    const surprise = !caught ? 0 : Math.sin(Math.PI * clamp(age / .3)) * (age < .3 ? 1 : 0);
    const peek = caught && age > .9 && !!(spec.peek && spec.peek(s));
    const spot = SKIES[spec.spot ? spec.spot(s) : 0], you = YOU;
    let to, roll, lidTo, speed = 1;
    if (caught) {
      const innocent = age > .41 && !peek;
      to = innocent ? spot : peek ? [mix(spot[0], you[0], .45), 3, you[2], you[3] * .5] : you;
      roll = innocent ? 4 : peek ? 1 : 0; lidTo = peek ? .46 : 0; speed = peek ? .6 : 1;
    } else {
      const own = spec.look && spec.look(s);
      to = age < .29 ? you : own || NUT; roll = spec.roll ? spec.roll(s) : 0; lidTo = 0;
    }
    const spring = (q, target) => { for (let i = 0; i < 4; i++) { const h = dt / 4; q[1] += ((target - q[0]) * 210 * speed - q[1] * 23) * h; q[0] += q[1] * h; } return q[0]; };
    const yaw = spring(turn.yaw, to[0]), pitch = spring(turn.pitch, to[1]), tilt = spring(turn.roll, roll);
    const k = 1 - Math.exp(-dt * 28);
    gx = mix(gx, to[2], k); gy = mix(gy, to[3], k);
    const shut = Math.max(0, ...(spec.blinks || []).map(b => close(s - b, .16)), caught ? close(age - .41, .145) : 0);
    lidv = mix(lidv, lidTo, 1 - Math.exp(-dt * (lidTo < lidv ? 30 : 13)));
    const lid = Math.max(lidv, shut);
    const whistling = +(u > .5 && caught && age > .5 && !peek);
    lips = mix(lips, whistling, 1 - Math.exp(-dt * 24));
    const toot = 1 + .13 * Math.sin(TURN * s * (spec.toots || 8) / spec.dur) * ease((Math.sin(TURN * s * 2 / spec.dur) + .45) / .2);
    const chew = spec.chew ? spec.chew(s) : 0, nib = spec.nib ? spec.nib(s) : 0;
    const uf = clamp((u - .2) / .8), pN = sample(keysN, u), pF = sample(keysF, uf);
    const [ax, ay, angle] = sample(D.nuts, u);
    const bite = (spec.bite ? spec.bite(s) : 0) * (1 - ease(u / .15)), bx = RISE[0] * bite, by = RISE[1] * bite;
    const raise = (pts, w) => pts.map((v, i) => i % 2 ? v + by * w(pts[i - 1], v) : v + bx * w(v, pts[i + 1]));
    const tapAge = Math.min(99, ...(spec.taps || []).map(x => s - x >= 0 ? s - x : 99));
    const hop = -12 * bounce(tapAge) - 5 * surprise;
    const flick = 5 * bounce(tapAge) + 3 * bounce(age - .09);
    const land = age - delay - duration;
    const fan = !caught ? 0 : 1.6 * (1 - Math.exp(-age * 40)) * Math.exp(-age * 3.2);
    const wob = (goal ? 7 : -6) * bounce(land);
    const breath = Math.sin(TURN * s / Tb);
    const tall = .035 * surprise - .03 * bounce(land) * (goal ? 1 : .5) + .006 * breath;
    const rec = {}, set = (n, X, Y, R = 0, sx = 1, sy = 1) => { rec[n] = [X, Y, R, sx, sy]; };
    const sway = swayBy * (Math.sin(TURN * s / Ts) + .25 * Math.sin(2 * TURN * s / Ts + 1));
    set('hollow', 0, hop * .3, (sway * .5 + flick) * .55 - fan);
    set('rim', 0, hop * .3, (sway * .75 + flick) * .8 + fan * .6);
    set('light', 0, hop * .3, (sway * .8 + flick) * .84 + fan * .9);
    const wide = 1 - tall * .7, high = 1 + tall;
    set('body', 0, hop, 0, wide, high); set('belly', 0, hop, 0, wide, high); set('thigh', 0, hop, 0, wide, high); set('feet', 0, hop * .4);
    const lift = hop - 90 * tall + breath * .5 + nib * .5 + 2.5 * bite, rad = tilt * Math.PI / 180;
    const face = (n, az, el, out, rot = 0, squeeze = 0, sc = 1, more = [0, 0]) => {
      let [X, Y, Z] = place(HEAD, yaw, pitch, az, el, out);
      const ww = squeeze ? 1 - squeeze + squeeze * clamp(Z, .2, 1) : 1;
      X += more[0] * ww; Y += more[1];
      const ox = X - 150, oy = Y - 160;
      X = 150 + ox * Math.cos(rad) - oy * Math.sin(rad); Y = 160 + ox * Math.sin(rad) + oy * Math.cos(rad);
      set(n, X - HEAD.x, Y - HEAD.y + lift, tilt + rot, sc * ww, sc);
    };
    const prick = spec.prick ? spec.prick(s) : 0;
    face('earF', 76, 46, 1.02, 9 + .15 * yaw + 3 * surprise + 4 * prick, .1, .8); face('earN', -76, 46, 1.02, -9 + .15 * yaw - 3 * surprise - 4 * prick, .1, .86);
    { const oy = HEAD.y - 160; set('skull', yaw * .2 - oy * Math.sin(rad), oy * Math.cos(rad) - oy - pitch * .12 + lift, tilt, 1 + .012 * lips, 1); }
    for (const [n, az] of [['eyeF', 35], ['eyeN', -35]]) {
      const big = 1 + .1 * surprise;
      face(n, az, 4, 1, 0, .62, big); face(n + 'P', az, 4, 1, 0, .62, big, [gx * 3.6, gy * 3.6]); face(n + 'L', az, 4, 1, 0, .62, big);
    }
    face('muzzle', 0, -21, 1.08, 0, .4); face('mouth', 0, -25, 1.14, 0, .4); face('nose', 0, -8, 1.2, 0, .4);
    rec.muzzle[4] *= 1 + .04 * chew; rec.nose[1] += .5 * chew;
    set('armF', 0, hop + nib); set('armN', 0, hop + nib);
    const small = 1 - .75 * lips;
    rec.$ = {
      u, behind: u > .74, nut: [ax + bx, ay + hop + nib + by, angle + wob + 11 * bite], lid, lash: ease((lid - .7) / .2),
      whistle: lips * toot, lips, smile: [small * (1 + .06 * chew), small * (1 - .3 * chew)], smileO: 1 - clamp(lips * 1.6),
      near: raise(pN, nearUp), far: raise(pF, farUp), elbowAt: raise(numbers(D.elbow), nearUp),
      foldN: [pN[18] - keysN[0][18] + bx, pN[19] - keysN[0][19] + by, 1 - ease(u / .1)], foldF: [pF[30] - keysF[0][30] + bx, pF[31] - keysF[0][31] + by, 1 - ease(uf / .1)],
      elbow: 1 - ease(u / .1), shade: ease((u - .9) / .1),
    };
    if (f >= 0) frames.push(rec);
  }
  return frames;
}

// ---- contours to Lottie
function parse(d) {
  const out = []; let cur = null, x = 0, y = 0;
  const line = (px, py) => { cur.v.push([px, py]); cur.i.push([0, 0]); cur.o.push([0, 0]); x = px; y = py; };
  const curve = (x1, y1, x2, y2, px, py) => { cur.o[cur.o.length - 1] = [x1 - x, y1 - y]; cur.v.push([px, py]); cur.i.push([x2 - px, y2 - py]); cur.o.push([0, 0]); x = px; y = py; };
  if (/[^MLHVCQZ0-9\s.-]/.test(d)) throw new Error('a path command this does not know: ' + d.slice(0, 40));
  for (const m of d.matchAll(/([MLHVCQZ])([^MLHVCQZ]*)/g)) {
    const k = m[1], a = (m[2].match(/-?\d*\.?\d+/g) || []).map(Number);
    if (k === 'M') { cur = { v: [[a[0], a[1]]], i: [[0, 0]], o: [[0, 0]], c: false }; out.push(cur); x = a[0]; y = a[1]; for (let j = 2; j < a.length; j += 2) line(a[j], a[j + 1]); }
    else if (k === 'L') for (let j = 0; j < a.length; j += 2) line(a[j], a[j + 1]);
    else if (k === 'H') for (const q of a) line(q, y);
    else if (k === 'V') for (const q of a) line(x, q);
    else if (k === 'C') for (let j = 0; j < a.length; j += 6) curve(a[j], a[j + 1], a[j + 2], a[j + 3], a[j + 4], a[j + 5]);
    else if (k === 'Q') for (let j = 0; j < a.length; j += 4) { const qx = a[j], qy = a[j + 1], px = a[j + 2], py = a[j + 3]; curve(x + 2 / 3 * (qx - x), y + 2 / 3 * (qy - y), px + 2 / 3 * (qx - px), py + 2 / 3 * (qy - py), px, py); }
    else if (k === 'Z') { const n = cur.v.length - 1; if (n > 0 && Math.abs(cur.v[n][0] - cur.v[0][0]) < 1e-6 && Math.abs(cur.v[n][1] - cur.v[0][1]) < 1e-6) { cur.i[0] = cur.i[n]; cur.v.pop(); cur.i.pop(); cur.o.pop(); } cur.c = true; x = cur.v[0][0]; y = cur.v[0][1]; }
  }
  return out;
}
const rgb = h => [1, 3, 5].map(i => +(parseInt(h.slice(i, i + 2), 16) / 255).toFixed(4)).concat(1);
const st = v => ({ a: 0, k: v });
const bez = q => ({ i: q.i.map(p => p.map(r2)), o: q.o.map(p => p.map(r2)), v: q.v.map(p => p.map(r2)), c: q.c });
const sh = d => parse(d).map(q => ({ ty: 'sh', nm: 'contour', ks: st(bez(q)) }));
const fill = hex => ({ ty: 'fl', nm: 'fill', c: st(rgb(hex)), o: st(100), r: 1 });
const tr = (o = {}) => ({ ty: 'tr', p: o.p || st([0, 0]), a: st([0, 0]), s: o.s || st([100, 100]), r: st(0), o: o.o || st(100) });
const group = (nm, items, hex, t) => ({ ty: 'gr', nm, it: [...items, fill(hex), tr(t)] });
const ell = (cx, cy, r) => ({ ty: 'el', nm: 'dot', p: st([cx, cy]), s: st([2 * r, 2 * r]) });
const LINE = { i: { x: [1], y: [1] }, o: { x: [0], y: [0] } };
let kept = 0;
// The frames a straight line between its neighbours cannot stand in for, within eps.
function thin(rows, eps) {
  const keep = [0]; let a = 0;
  while (a < rows.length - 1) {
    let b = a + 1;
    for (let c = a + 2; c < rows.length; c++) {
      let ok = true;
      for (let m = a + 1; m < c && ok; m++) { const f = (m - a) / (c - a); for (let j = 0; j < rows[a].length; j++) if (Math.abs(rows[a][j] + (rows[c][j] - rows[a][j]) * f - rows[m][j]) > eps) { ok = false; break; } }
      if (!ok) break; b = c;
    }
    keep.push(b); a = b;
  }
  return keep;
}
function track(rows, eps, pad = 0, padWith = 0) {
  const full = v => { const o = v.map(r2); while (o.length < pad) o.push(padWith); return o; };
  if (rows.every(v => v.every((x, j) => Math.abs(x - rows[0][j]) <= eps / 2))) { const o = full(rows[0]); return st(o.length === 1 ? o[0] : o); }
  const keep = thin(rows, eps); kept += keep.length;
  return { a: 1, k: keep.map((f, n) => n === keep.length - 1 ? { t: f, s: full(rows[f]) } : { t: f, s: full(rows[f]), ...LINE }) };
}
function hold(vals) {
  if (vals.every(v => v === vals[0])) return st(vals[0]);
  const k = []; vals.forEach((v, f) => { if (f === 0 || v !== vals[f - 1]) k.push({ t: f, s: [v], h: 1 }); });
  kept += k.length; return { a: 1, k };
}
function contourTrack(template, rows) {
  const at = f => { let i = 0; return bez(parse(template.replace(/-?[\d.]+/g, () => rows[f][i++].toFixed(2)))[0]); };
  if (rows.every(v => v.every((x, j) => Math.abs(x - rows[0][j]) <= .02))) return { ty: 'sh', nm: 'contour', ks: st(at(0)) };
  const keep = thin(rows, .05); kept += keep.length;
  return { ty: 'sh', nm: 'contour', ks: { a: 1, k: keep.map((f, n) => n === keep.length - 1 ? { t: f, s: [at(f)] } : { t: f, s: [at(f)], ...LINE }) } };
}
const circle = r => { const k = r * .5523; return { c: true, v: [[0, -r], [r, 0], [0, r], [-r, 0]], i: [[-k, 0], [0, -k], [k, 0], [0, k]], o: [[k, 0], [0, k], [-k, 0], [0, -k]] }; };

function build(title, spec, marks = []) {
  kept = 0;
  const fr = simulate(spec), N = fr.length - 1;
  let apart = 0; for (const n in fr[0]) if (n !== '$') fr[0][n].forEach((v, j) => { apart = Math.max(apart, Math.abs(v - fr[N][n][j])); });
  const pinTail = [120, 236], pinBody = [150, 239], pinHead = [HEAD.x, HEAD.y];
  const ks = (n, pin, local) => ({
    o: st(100), r: track(fr.map(r => [r[n][2]]), .04),
    p: track(fr.map(r => [pin[0] + r[n][0], pin[1] + r[n][1]]), .04, 3),
    a: st(local ? [0, 0, 0] : [pin[0], pin[1], 0]),
    s: track(fr.map(r => [r[n][3] * 100, r[n][4] * 100]), .06, 3, 100),
  });
  const $ = (pick, eps, pad, padWith) => track(fr.map(r => pick(r.$)), eps, pad, padWith);
  const P = (d, hex, nm = 'shape', t) => group(nm, sh(d), hex, t);
  const L = [], add = (nm, shapes, k, more = {}) => L.push({ ddd: 0, ty: 4, nm, sr: 1, ks: k, ao: 0, shapes, ip: 0, op: N, st: 0, bm: 0, ...more });
  const nutKs = behind => ({ o: hold(fr.map(r => r.$.behind === behind ? 100 : 0)), r: $(q => [q.nut[2]], .04), p: $(q => [q.nut[0], q.nut[1]], .04, 3), a: st([214, 167, 0]), s: st([D.nutSize * 100, D.nutSize * 100, 100]) });
  const nutShapes = () => [P(D.acorn.cap, C.cap, 'cap'), P(D.acorn.nut, C.nut, 'nut')];
  add('tail inside', [P(D.tail.hollow, C.back)], ks('hollow', pinTail));
  add('tail', [P(D.tail.rim, C.fur)], ks('rim', pinTail));
  add('tail light', [P(D.tail.light, C.light)], ks('light', pinTail));
  add('acorn behind', nutShapes(), nutKs(true));
  add('body', [P(D.body, C.fur)], ks('body', pinBody));
  add('belly', [P(D.belly, C.belly)], ks('belly', pinBody));
  add('haunch', [P(D.thigh, C.fur), P(D.thighShade, C.back, 'shade')], ks('thigh', pinBody));
  add('feet', [P(D.toes, C.back, 'toes'), P(D.footNear + D.footFar, C.fur)], ks('feet', pinBody));
  add('ear far', [P(D.ear.tuft + D.ear.inner, C.back, 'inside'), P(D.ear.leaf, C.fur)], ks('earF', pinHead, true));
  add('ear near', [P(D.ear.tuft + D.ear.inner, C.back, 'inside'), P(D.ear.leaf, C.fur)], ks('earN', pinHead, true));
  add('head', [P(D.skull, C.fur)], ks('skull', pinHead));
  for (const [n, nm] of [['eyeF', 'eye far'], ['eyeN', 'eye near']]) {
    add(nm, [group('white', [ell(0, 0, 12.6)], C.belly)], ks(n, pinHead, true));
    add(nm + ' pupil', [group('glint', [ell(2.6, -3, 2.7)], C.paper), group('pupil', [ell(0, 0, 8.8)], C.ink)], ks(n + 'P', pinHead, true));
    add(nm + ' lid', [group('lid', sh(D.lidShape), C.fur, { p: $(q => [0, -14.5 + 28 * q.lid], .03) })], ks(n + 'L', pinHead, true),
      { hasMask: true, masksProperties: [{ inv: false, mode: 'a', nm: 'eye', pt: st(circle(13.5)), o: st(100), x: st(0) }] });
    add(nm + ' lash', [P(D.lash, C.back)], { ...ks(n + 'L', pinHead, true), o: $(q => [100 * q.lash], .5) });
  }
  add('muzzle', [P(D.muzzle, C.belly)], ks('muzzle', pinHead, true));
  add('mouth', [group('whistle', sh(D.whistle), C.cap, { s: $(q => [100 * q.whistle, 100 * q.whistle], .15), o: $(q => [100 * clamp(q.lips * 3)], .5) }), group('smile', sh(D.smile), C.back, { s: $(q => [100 * q.smile[0], 100 * q.smile[1]], .15), o: $(q => [100 * q.smileO], .5) })], ks('mouth', pinHead, true));
  add('nose', [P(D.nose, C.ink)], ks('nose', pinHead, true));
  add('acorn', nutShapes(), nutKs(false));
  add('arm far', [group('fingers', sh(D.foldF), C.back, { p: $(q => [q.foldF[0], q.foldF[1]], .03), o: $(q => [100 * q.foldF[2]], .5) }), group('arm', [contourTrack(D.far[0], fr.map(r => r.$.far))], C.fur)], ks('armF', [200, 168]));
  add('elbow', [group('shade', [contourTrack(D.elbow, fr.map(r => r.$.elbowAt))], C.back)], { ...ks('armN', [116, 170]), o: $(q => [100 * q.elbow], .5) });
  add('arm shade', [P(D.nearShade, C.back)], { ...ks('armN', [116, 170]), o: $(q => [100 * q.shade], .5) });
  add('arm near', [group('fingers', sh(D.foldN), C.back, { p: $(q => [q.foldN[0], q.foldN[1]], .03), o: $(q => [100 * q.foldN[2]], .5) }), group('arm', [contourTrack(D.near[0], fr.map(r => r.$.near))], C.fur)], ks('armN', [116, 170]));
  const seat = { ddd: 0, ind: 1, ty: 3, nm: 'seat', sr: 1, ks: { o: st(0), r: st(0), p: st([SEAT[0], SEAT[1], 0]), a: st([MID[0], MID[1], 0]), s: st([SCALE * 100, SCALE * 100, 100]) }, ao: 0, ip: 0, op: N, st: 0, bm: 0 };
  const layers = [seat, ...L.reverse().map((l, i) => ({ ...l, ind: i + 2, parent: 1 }))];
  return { doc: { v: '5.9.0', fr: FPS, ip: 0, op: N, w: SIZE, h: SIZE, nm: title, ddd: 0, assets: [], layers, markers: marks.map(([cm, sec, len = 0]) => ({ cm, tm: Math.round(sec * FPS), dr: Math.round(len * FPS) })) }, apart, kept, N };
}

// ---- the four files
const burst = (s, a, b) => ease((s - a) / .1) * (1 - ease((s - b + .1) / .1));
// Up from a over r seconds, down from b over r.
const hill = (s, a, b, r) => ease((s - a) / r) * (1 - ease((s - b) / r));
const files = {
  'squirrel-idle': ['mitlist squirrel: sits and waits', {
    dur: 6, watch: () => 'none', blinks: [1.72, 4.95],
    look: s => between(s, 1.3, 2.55) ? [1, 2, 0, .12] : between(s, 3.2, 4.35) ? BITE : null,
    bite: s => hill(s, 3.15, 4.3, .32),
    roll: s => between(s, 1.3, 2.55) ? 3 : 0, prick: s => burst(s, 1.3, 1.75),
    nib: s => 1.3 * burst(s, 3.5, 4.25) * Math.sin(TURN * 5 * s), chew: s => burst(s, 3.5, 4.25) * Math.sin(TURN * 5 * s) + .7 * burst(s, 4.45, 5.25) * Math.sin(TURN * 3.75 * s),
  }, [['looks up', 1.3, 1.25], ['nibbles', 3.15, 1.5]], ['Sits and waits', 'Loops', 'Breathes, blinks, looks up at you, lifts the acorn for a bite and chews. For the launch screen, About, or anywhere it keeps someone company.']],
  'squirrel-trick': ['mitlist squirrel: the trick', {
    dur: 7, watch: s => between(s, .9, 4.9) ? 'front' : 'none', blinks: [.35, 6.35],
    spot: s => s < 2.55 ? 0 : s < 3.3 ? 1 : 3, peek: s => between(s, 3.3, 4.0), toots: 9,
  }, [['caught', .9, .7], ['whistles', 1.6, 1.7], ['checks on you', 3.3, .7], ['brings it back', 4.9, 1.3]], ['The trick', 'Once, or looped', 'You turn up. The acorn goes behind its back, an empty paw comes out, it whistles at the sky, checks whether you are still looking, and brings the acorn back. It ends where it starts, and each beat has a marker, so the app can play one alone.']],
  'squirrel-empty-paw': ['mitlist squirrel: nothing in this paw', {
    dur: 6, watch: () => 'front', blinks: [5.5],
    spot: s => s < 1.7 ? 0 : s < 3.1 ? 1 : s < 5.0 ? 2 : 0, peek: s => between(s, 3.1, 3.8), toots: 8,
  }, [['checks on you', 3.1, .7]], ['Nothing in this paw', 'Loops', 'Holds the pose: empty paw, whistling, one sideways look at you. For a place with nothing in it.']],
  'squirrel-nibble': ['mitlist squirrel: nibbles while you wait', {
    dur: 2.4, watch: () => 'none', blinks: [2.2], breath: 2.4, sway: 2.4, swayBy: .55,
    look: s => between(s, .14, 2.12) ? BITE : [2, 1, 0, .1],
    bite: s => .5 + .5 * hill(s, .08, 2.05, .22) - .16 * hill(s, .98, 1.22, .14),
    nib: s => 1.3 * (burst(s, .32, .98) + burst(s, 1.4, 2.06)) * Math.sin(TURN * 5 * s),
    chew: s => (burst(s, .32, .98) + burst(s, 1.4, 2.06)) * Math.sin(TURN * 5 * s) + .6 * (burst(s, 2.12, 2.4) + burst(s, 0, .28)) * Math.sin(TURN * 5 * s),
  }, [], ['Nibbles while you wait', 'Loops', 'Holds the acorn up to its mouth: two bursts of quick bites, then a look up at you, still chewing. For a wait that lasts more than a moment.']],
};
mkdirSync(join(root, 'motion'), { recursive: true });
const player = process.argv[2];
let n = 0;
const cards = [], data = {};
for (const [name, [title, spec, marks, [label, plays, about]]] of Object.entries(files)) {
  const { doc, apart, kept: keys, N } = build(title, spec, marks), text = JSON.stringify(doc);
  writeFileSync(join(root, 'motion', name + '.json'), text);
  data[name] = doc;
  cards.push(`<figure class="card"><button class="tile" data-name="${name}" aria-label="${label}. Pause or play."><span class="anim"></span></button><figcaption><h2>${label}</h2><p class="meta">${name}.json · ${+(N / FPS).toFixed(1)} s · ${plays.toLowerCase()} · ${Math.round(text.length / 1024)} KB</p><p>${about}</p></figcaption></figure>`);
  console.log(name, N + ' frames', keys + ' keyframes', Math.round(text.length / 1024) + ' KB', 'last frame off the first by ' + apart.toFixed(3));
  if (player) {
    // The preview player wants a background it can recolour. The app's files have none.
    const dir = join(player, 'public/projects/squirrel/scene-' + ++n); mkdirSync(dir, { recursive: true });
    const ground = { ddd: 0, ind: 99, ty: 4, nm: 'ground', sr: 1, ks: { o: st(100), r: st(0), p: st([SIZE / 2, SIZE / 2, 0]), a: st([0, 0, 0]), s: st([100, 100, 100]) }, ao: 0, ip: 0, op: N, st: 0, bm: 0,
      shapes: [{ ty: 'gr', nm: 'ground', it: [{ ty: 'rc', nm: 'sheet', p: st([0, 0]), s: st([SIZE, SIZE]), r: st(0) }, { ty: 'fl', nm: 'fill', c: { sid: 'bgColor' }, o: st(100), r: 1 }, tr()] }] };
    writeFileSync(join(dir, 'lottie.json'), JSON.stringify({ ...doc, slots: { bgColor: { p: st(rgb(C.sheet)) } }, layers: [...doc.layers, ground] }));
    writeFileSync(join(dir, 'controls.json'), JSON.stringify({ controls: [{ sid: 'bgColor', label: 'Background color' }] }));
  }
}

// ---- the page that plays them
const page = join(here, 'page.html'), web = join(here, 'vendor/lottie_light.min.js');
if (existsSync(page) && existsSync(web)) {
  const inside = t => t.replace(/<\/(script)/gi, '<\\/$1');
  const html = readFileSync(page, 'utf8')
    .replace('/*FONTS*/', () => readFileSync(join(here, 'fonts.css'), 'utf8'))
    .replace('<!--CARDS-->', () => cards.join('\n'))
    .replace('/*PLAYER*/', () => inside(readFileSync(web, 'utf8')))
    .replace('/*DATA*/', () => inside(JSON.stringify(data)));
  writeFileSync(join(root, 'index.html'), html);
  console.log('index.html', Math.round(html.length / 1024) + ' KB');
}
