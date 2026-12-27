// Paths: a flat list of verbs and points, and what Flutter asks of them (bounds,
// is a point inside, their length and pieces of them).
//
// Arcs are kept as cubic curves of a quarter turn at most, which lie within
// 0.03 % of the radius from the true circle.

import { FillType } from './enums.js';
import { fromRows, identity } from './matrix.js';
import { Native } from './native.js';
import { scratch } from './surface.js';

const MOVE = 0, LINE = 1, QUAD = 2, CUBIC = 4, CLOSE = 5;
/// How many numbers a verb is followed by.
const SIZE = [2, 2, 4, 5, 6, 0];

const RADIANS = Math.PI / 180;

/// Corner radii as Skia takes them: when two do not fit their side, all shrink.
export const fitRadii = (r) => {
  const w = r[2] - r[0], h = r[3] - r[1];
  const k = Math.min(1, w / (r[4] + r[6]), h / (r[7] + r[9]), w / (r[8] + r[10]), h / (r[11] + r[5]));
  return k < 1 ? r.map((v, i) => i < 4 ? v : v * k) : r;
};

export class Path extends Native {
  constructor(from) {
    super();
    this.data = from ? from.data.slice() : [];
    this.fill = from ? from.fill : FillType.Winding;
    this.x = this.y = 0; // where the pen is
    this.startX = this.startY = 0; // where its contour began
    this.closed = false; // the last thing done was closing it
    if (from) ({ x: this.x, y: this.y, startX: this.startX, startY: this.startY, closed: this.closed } = from);
  }

  static MakeFromCmds(list) {
    const path = new Path();
    const flat = Array.from(list).flat();
    for (let i = 0; i < flat.length; i += SIZE[flat[i]] + 1) {
      const p = flat.slice(i + 1, i + 1 + SIZE[flat[i]]);
      if (flat[i] === 3) path.conicTo(...p);
      else [path.moveTo, path.lineTo, path.quadTo, 0, path.cubicTo, path.close][flat[i]].apply(path, p);
    }
    return path;
  }

  setFillType(type) { this.fill = type; }
  getFillType() { return this.fill; }
  copy() { return new Path(this); }
  snapshot() { return new Path(this); }
  reset() { this.data = []; this.closed = false; this.x = this.y = this.startX = this.startY = 0; this.box = null; }
  isEmpty() { return !this.data.length; }

  // Drawing.

  moveTo(x, y) {
    this.data.push(MOVE, x, y);
    this.x = this.startX = x; this.y = this.startY = y; this.box = null; this.closed = false;
  }
  /// A line or curve without a move before it starts where the last contour did.
  add(...numbers) {
    const last = this.data.length;
    if (!last || this.closed) this.moveTo(this.startX, this.startY);
    this.data.push(...numbers);
    this.x = numbers[numbers.length - 2]; this.y = numbers[numbers.length - 1]; this.box = null;
  }
  lineTo(x, y) { this.add(LINE, x, y); }
  quadTo(a, b, x, y) { this.add(QUAD, a, b, x, y); }
  cubicTo(a, b, c, d, x, y) { this.add(CUBIC, a, b, c, d, x, y); }
  conicTo(a, b, x, y, w) {
    if (!this.data.length || this.closed) this.moveTo(this.startX, this.startY);
    const from = [this.x, this.y];
    if (w < 0.6 || w > 1.01) {
      // Far from a quarter turn: halved until it is near a parabola.
      const n = 1 + w, half = Math.sqrt(n / 2);
      const p = [(from[0] + a * w) / n, (from[1] + b * w) / n];
      const q = [(x + a * w) / n, (y + b * w) / n];
      this.conicTo(p[0], p[1], (p[0] + q[0]) / 2, (p[1] + q[1]) / 2, half);
      this.conicTo(q[0], q[1], x, y, half);
      return;
    }
    const k = 4 / 3 * w / (1 + w);
    this.cubicTo(from[0] + (a - from[0]) * k, from[1] + (b - from[1]) * k,
      x + (a - x) * k, y + (b - y) * k, x, y);
  }
  rMoveTo(x, y) { this.moveTo(this.x + x, this.y + y); }
  rLineTo(x, y) { this.lineTo(this.x + x, this.y + y); }
  rQuadTo(a, b, x, y) { this.quadTo(this.x + a, this.y + b, this.x + x, this.y + y); }
  rConicTo(a, b, x, y, w) { this.conicTo(this.x + a, this.y + b, this.x + x, this.y + y, w); }
  rCubicTo(a, b, c, d, x, y) {
    const { x: u, y: v } = this;
    this.cubicTo(u + a, v + b, u + c, v + d, u + x, v + y);
  }
  close() {
    if (!this.data.length || this.closed) return;
    this.data.push(CLOSE); this.closed = true; this.x = this.startX; this.y = this.startY;
  }

  /// An arc round (cx, cy) on two axes: [u] is the vector to its angle 0 and [v]
  /// the one to its angle 90.
  arc(cx, cy, ux, uy, vx, vy, start, sweep) {
    const pieces = Math.max(1, Math.ceil(Math.abs(sweep) / (Math.PI / 2) - 1e-6));
    const step = sweep / pieces, k = 4 / 3 * Math.tan(step / 4);
    for (let i = 0; i < pieces; i++) {
      const s = start + i * step, e = s + step;
      const c0 = Math.cos(s), s0 = Math.sin(s), c1 = Math.cos(e), s1 = Math.sin(e);
      const at = (c, n) => [cx + ux * c + vx * n, cy + uy * c + vy * n];
      this.cubicTo(...at(c0 - k * s0, s0 + k * c0), ...at(c1 + k * s1, s1 - k * c1), ...at(c1, s1));
    }
  }
  arcToOval(oval, startDegrees, sweepDegrees, move) {
    const [l, t, r, b] = oval, rx = (r - l) / 2, ry = (b - t) / 2;
    const cx = l + rx, cy = t + ry, start = startDegrees * RADIANS;
    const x = cx + rx * Math.cos(start), y = cy + ry * Math.sin(start);
    if (move || !this.data.length) this.moveTo(x, y);
    else if (this.closed || Math.hypot(x - this.x, y - this.y) > 1e-4) this.lineTo(x, y);
    if (sweepDegrees) this.arc(cx, cy, rx, 0, 0, ry, start, sweepDegrees * RADIANS);
  }
  addArc(oval, start, sweep) {
    if (!sweep) return;
    if (Math.abs(sweep) >= 360) {
      this.oval(oval, sweep < 0, start * RADIANS);
    } else {
      this.arcToOval(oval, start, sweep, true);
    }
  }
  oval([l, t, r, b], backwards, start) {
    const rx = (r - l) / 2, ry = (b - t) / 2, cx = l + rx, cy = t + ry;
    this.moveTo(cx + rx * Math.cos(start), cy + ry * Math.sin(start));
    this.arc(cx, cy, rx, 0, 0, ry, start, backwards ? -2 * Math.PI : 2 * Math.PI);
    this.close();
  }
  addOval(oval, backwards, index = 1) { this.oval(oval, backwards, (index - 1) * Math.PI / 2); }
  /// The arc to a point as SVG paths write it.
  arcToRotated(rx, ry, degrees, small, backwards, x, y) {
    const { x: x0, y: y0 } = this;
    if (x0 === x && y0 === y) return;
    rx = Math.abs(rx); ry = Math.abs(ry);
    if (!rx || !ry) { this.lineTo(x, y); return; }
    const phi = degrees * RADIANS, cos = Math.cos(phi), sin = Math.sin(phi);
    const dx = (x0 - x) / 2, dy = (y0 - y) / 2;
    const px = (cos * dx + sin * dy) / rx, py = (cos * dy - sin * dx) / ry;
    let d = px * px + py * py;
    if (d > 1) { const k = Math.sqrt(d); rx *= k; ry *= k; }
    const s = d > 1 ? 1 : 1 / Math.sqrt(d); // on the unit circle, half the chord is 1 / s
    const h = Math.sqrt(Math.max(0, s * s - 1)) * (small === backwards ? 1 : -1);
    const ux = px * (d > 1 ? 1 / Math.sqrt(d) : 1), uy = py * (d > 1 ? 1 / Math.sqrt(d) : 1);
    const mx = -uy * h, my = ux * h; // the centre, seen from the middle of the chord
    const cx = (x0 + x) / 2 + cos * mx * rx - sin * my * ry;
    const cy = (y0 + y) / 2 + sin * mx * rx + cos * my * ry;
    const from = Math.atan2(uy - my, ux - mx), to = Math.atan2(-uy - my, -ux - mx);
    let sweep = to - from;
    if (backwards && sweep > 0) sweep -= 2 * Math.PI;
    if (!backwards && sweep < 0) sweep += 2 * Math.PI;
    this.arc(cx, cy, cos * rx, sin * rx, -sin * ry, cos * ry, from, sweep);
  }
  rArcTo(rx, ry, degrees, small, backwards, dx, dy) {
    this.arcToRotated(rx, ry, degrees, small, backwards, this.x + dx, this.y + dy);
  }
  addRect([l, t, r, b]) {
    this.moveTo(l, t); this.lineTo(r, t); this.lineTo(r, b); this.lineTo(l, b); this.close();
  }
  addRRect(rrect, backwards) {
    const [l, t, r, b, ax, ay, bx, by, cx, cy, dx, dy] = fitRadii(Array.from(rrect));
    const half = Math.PI / 2;
    const corners = [
      [l, b - dy, l, t + ay, l + ax, t + ay, ax, ay, 2 * half],
      [0, 0, r - bx, t, r - bx, t + by, bx, by, 3 * half],
      [0, 0, r, b - cy, r - cx, b - cy, cx, cy, 0],
      [0, 0, l + dx, b, l + dx, b - dy, dx, dy, half],
    ];
    if (!backwards) {
      this.moveTo(l, b - dy);
      for (const [, , x, y, mx, my, rx, ry, start] of corners) {
        this.lineTo(x, y);
        if (rx && ry) this.arc(mx, my, rx, 0, 0, ry, start, half);
      }
    } else {
      this.moveTo(l, t + ay);
      for (const [i, x, y] of [[3, l, b - dy], [2, r - cx, b], [1, r, t + by], [0, l + ax, t]]) {
        const [, , , , mx, my, rx, ry, start] = corners[i];
        this.lineTo(i === 3 ? l : x, y);
        if (rx && ry) this.arc(mx, my, rx, 0, 0, ry, start + half, -half);
      }
    }
    this.close();
  }
  addPolygon(points, close) {
    for (let i = 0; i < points.length; i += 2) {
      if (i) this.lineTo(points[i], points[i + 1]); else this.moveTo(points[0], points[1]);
    }
    if (close) this.close();
  }
  addPath(other, ...rest) {
    const extend = rest[9], moved = new Path(other);
    moved.transform(...rest);
    const { data } = moved;
    let first = 0;
    if (extend && this.data.length && !this.closed && data.length) {
      this.lineTo(data[1], data[2]);
      first = 3;
    }
    for (let i = first; i < data.length; i++) this.data.push(data[i]);
    ({ x: this.x, y: this.y, startX: this.startX, startY: this.startY, closed: this.closed } = moved);
    this.box = null;
  }
  transform(...m) {
    const [a, b, c, d, e, f] = fromRows(m.flat());
    const { data } = this;
    for (let i = 0; i < data.length;) {
      const end = i + 1 + SIZE[data[i]];
      for (i++; i < end; i += 2) {
        const x = data[i], y = data[i + 1];
        data[i] = a * x + c * y + e; data[i + 1] = b * x + d * y + f;
      }
    }
    const at = (x, y) => [a * x + c * y + e, b * x + d * y + f];
    [this.x, this.y] = at(this.x, this.y);
    [this.startX, this.startY] = at(this.startX, this.startY);
    this.box = null;
  }

  // Asking.

  bounds() {
    if (this.box) return this.box;
    const { data } = this;
    let l = Infinity, t = Infinity, r = -Infinity, b = -Infinity;
    for (let i = 0; i < data.length;) {
      const end = i + 1 + SIZE[data[i]];
      for (i++; i < end; i += 2) {
        const x = data[i], y = data[i + 1];
        if (x < l) l = x; if (x > r) r = x; if (y < t) t = y; if (y > b) b = y;
      }
    }
    return this.box = l <= r ? [l, t, r, b] : [0, 0, 0, 0];
  }
  getBounds() { return new Float32Array(this.bounds()); }
  /// Draws the path into the open path of [ctx].
  trace(ctx) {
    const { data } = this;
    for (let i = 0; i < data.length;) {
      switch (data[i]) {
        case MOVE: ctx.moveTo(data[i + 1], data[i + 2]); i += 3; break;
        case LINE: ctx.lineTo(data[i + 1], data[i + 2]); i += 3; break;
        case QUAD: ctx.quadraticCurveTo(data[i + 1], data[i + 2], data[i + 3], data[i + 4]); i += 5; break;
        case CUBIC:
          ctx.bezierCurveTo(data[i + 1], data[i + 2], data[i + 3], data[i + 4], data[i + 5], data[i + 6]);
          i += 7; break;
        default: ctx.closePath(); i++;
      }
    }
  }
  get rule() { return this.fill === FillType.EvenOdd ? 'evenodd' : 'nonzero'; }
  contains(x, y) {
    const [l, t, r, b] = this.bounds();
    if (!(x >= l && x <= r && y >= t && y <= b)) return false;
    const ctx = scratch();
    ctx.setTransform(...identity());
    ctx.beginPath();
    this.trace(ctx);
    return ctx.isPointInPath(x, y, this.rule);
  }
  toCmds() {
    const { data } = this, out = [];
    for (let i = 0; i < data.length; i += 1 + SIZE[data[i]]) {
      out.push(data.slice(i, i + 1 + SIZE[data[i]]));
    }
    return out;
  }
  toSVGString() {
    return this.toCmds().map(([verb, ...p]) => 'MLQ?CZ'[verb] + p.join(' ')).join('');
  }
}

/// Two paths made one. Only a union that may overlap is asked of a list or a
/// card, and laying one path over the other fills the same; what would need the
/// outlines cut against each other is not used by any screen.
export const combine = (a, b) => {
  const path = new Path(a);
  path.addPath(b, 1, 0, 0, 0, 1, 0, 0, 0, 1, false);
  return path;
};

// Lengths.

const curveAt = (p, t) => {
  const s = 1 - t;
  if (p.length === 4) return [p[0] * s + p[2] * t, p[1] * s + p[3] * t];
  if (p.length === 6) {
    const a = s * s, b = 2 * s * t, c = t * t;
    return [a * p[0] + b * p[2] + c * p[4], a * p[1] + b * p[3] + c * p[5]];
  }
  const a = s * s * s, b = 3 * s * s * t, c = 3 * s * t * t, d = t * t * t;
  return [a * p[0] + b * p[2] + c * p[4] + d * p[6], a * p[1] + b * p[3] + c * p[5] + d * p[7]];
};

/// The part of a line or curve between [t] and [u].
const cut = (p, t, u) => {
  if (t <= 0 && u >= 1) return p;
  const n = p.length / 2;
  // De Casteljau in blossom form: each new control point mixes t and u.
  const blossom = (...ts) => {
    let q = [];
    for (let i = 0; i < n; i++) q.push([p[2 * i], p[2 * i + 1]]);
    for (const v of ts) {
      q = q.slice(1).map((b, i) => [q[i][0] + (b[0] - q[i][0]) * v, q[i][1] + (b[1] - q[i][1]) * v]);
    }
    return q[0];
  };
  const out = [];
  for (let i = 0; i < n; i++) {
    out.push(...blossom(...Array(n - 1 - i).fill(t), ...Array(i).fill(u)));
  }
  return out;
};

class Contour extends Native {
  constructor(curves, closed) {
    super();
    this.curves = curves; // {p, from, length, steps}
    this.closed = closed;
    const last = curves[curves.length - 1];
    this.total = last ? last.from + last.length : 0;
  }
  isClosed() { return this.closed; }
  length() { return this.total; }
  /// The curve [distance] lies on and how far along it (0 to 1).
  find(distance) {
    const { curves } = this;
    let lo = 0, hi = curves.length - 1;
    while (lo < hi) {
      const mid = (lo + hi + 1) >> 1;
      if (curves[mid].from <= distance) lo = mid; else hi = mid - 1;
    }
    const { steps, from, length } = curves[lo], d = distance - from;
    if (!steps) return [lo, length ? d / length : 0];
    let i = 1;
    while (i < steps.length - 1 && steps[i] < d) i++;
    const span = steps[i] - steps[i - 1];
    return [lo, (i - 1 + (span ? Math.min(1, (d - steps[i - 1]) / span) : 0)) / (steps.length - 1)];
  }
  getPosTan(distance) {
    const [i, t] = this.find(Math.min(Math.max(distance, 0), this.total));
    const { p } = this.curves[i], [x, y] = curveAt(p, t);
    const a = curveAt(p, Math.max(0, t - 1e-3)), b = curveAt(p, Math.min(1, t + 1e-3));
    const length = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1;
    return new Float32Array([x, y, (b[0] - a[0]) / length, (b[1] - a[1]) / length]);
  }
  getSegment(from, to, move) {
    const path = new Path();
    from = Math.max(from, 0); to = Math.min(to, this.total);
    if (!(from <= to) || !this.curves.length) return path;
    const [i, t] = this.find(from), [j, u] = this.find(to);
    for (let k = i; k <= j; k++) {
      const p = cut(this.curves[k].p, k === i ? t : 0, k === j ? u : 1);
      if (k === i) { if (move) path.moveTo(p[0], p[1]); else { path.startX = p[0]; path.startY = p[1]; } }
      (p.length === 4 ? path.lineTo : p.length === 6 ? path.quadTo : path.cubicTo).apply(path, p.slice(2));
    }
    return path;
  }
}

/// Walks a path contour by contour.
export class ContourMeasureIter extends Native {
  constructor(path, forceClosed, scale) {
    super();
    this.contours = [];
    let curves = [], x = 0, y = 0, startX = 0, startY = 0, length = 0;
    const add = (...p) => {
      const q = [x, y, ...p];
      let steps = null, long;
      if (q.length === 4) long = Math.hypot(q[2] - q[0], q[3] - q[1]);
      else {
        // As many steps as keep a chord within a quarter pixel of the curve.
        let reach = 0;
        for (let i = 2; i < q.length; i += 2) reach += Math.hypot(q[i] - q[i - 2], q[i + 1] - q[i - 1]);
        const n = Math.min(64, Math.max(8, Math.ceil(Math.sqrt(reach * (scale || 1)) * 2)));
        steps = [0];
        let last = [x, y];
        long = 0;
        for (let i = 1; i <= n; i++) {
          const at = curveAt(q, i / n);
          steps.push(long += Math.hypot(at[0] - last[0], at[1] - last[1]));
          last = at;
        }
      }
      if (long > 0) { curves.push({ p: q, from: length, length: long, steps }); length += long; }
      x = p[p.length - 2]; y = p[p.length - 1];
    };
    const done = (closed) => {
      if (curves.length) this.contours.push(new Contour(curves, closed));
      curves = []; length = 0;
    };
    const close = () => { if (x !== startX || y !== startY) add(startX, startY); done(true); };
    for (const [verb, ...p] of path.toCmds()) {
      if (verb === MOVE) {
        if (forceClosed) close(); else done(false);
        [x, y] = [startX, startY] = p;
      } else if (verb === CLOSE) {
        close(); x = startX; y = startY;
      } else add(...p);
    }
    if (forceClosed) close(); else done(false);
    this.next_ = 0;
  }
  next() { return this.contours[this.next_++] ?? null; }
}
