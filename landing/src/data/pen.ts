// The app's pen and springs, worked out at build time so the site moves the way
// the app does: the tick is frontend/lib/moments/pen.dart (`_tick`), the hand
// frontend/lib/moments/ink.dart, the spring MitlistSprings.settle.

/** How one person's marks are drawn. */
export interface Hand {
  angle: number;
  overshoot: number;
  taper: number;
  lean: number;
  weight: number;
}

/** Four people in a household, each with their own hand. */
export const hands: Hand[] = [
  { angle: 0, overshoot: 0.06, taper: 0.35, lean: 0.36, weight: 1.05 },
  { angle: 0.08, overshoot: 0.11, taper: 0.42, lean: 0.31, weight: 0.92 },
  { angle: -0.09, overshoot: 0.03, taper: 0.28, lean: 0.41, weight: 1.14 },
  { angle: 0.03, overshoot: 0.09, taper: 0.3, lean: 0.33, weight: 1 },
];

type Point = [number, number];

const smoothstep = (a: number, b: number, x: number) => {
  const t = Math.min(1, Math.max(0, (x - a) / (b - a)));
  return t * t * (3 - 2 * t);
};
const lerp = (a: Point, b: Point, t: number): Point => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t];
const distance = (a: Point, b: Point) => Math.hypot(b[0] - a[0], b[1] - a[1]);
const n = (value: number) => String(Math.round(value * 100) / 100);
const at = (point: Point) => `${n(point[0])} ${n(point[1])}`;

/** Quadratic curves through the midpoints, so the outline has no corners. */
function smooth(points: Point[]) {
  let path = `L${at(points[0])}`;
  for (let i = 1; i < points.length - 1; i++) path += `Q${at(points[i])} ${at(lerp(points[i], points[i + 1], 0.5))}`;
  return `${path}L${at(points[points.length - 1])}`;
}

/** What the pen leaves behind: the ink's outline, the line the pen follows (for a
 * mask that lays the ink down along it) and the pen's timing as a CSS easing. */
export interface Stroke { ink: string; line: string; easing: string; }

function stroke(points: Point[], measure: (arc: number[]) => { widths: number[]; speeds: number[] }): Stroke {
  const arc = [0];
  for (let i = 1; i < points.length; i++) arc.push(arc[i - 1] + distance(points[i - 1], points[i]));
  const length = arc[arc.length - 1];
  for (let i = 0; i < arc.length; i++) arc[i] /= length;
  const { widths, speeds } = measure(arc);
  const time = [0];
  for (let i = 1; i < arc.length; i++) time.push(time[i - 1] + (arc[i] - arc[i - 1]) / ((speeds[i] + speeds[i - 1]) / 2));
  const total = time[time.length - 1];

  const left: Point[] = [];
  const right: Point[] = [];
  points.forEach((point, i) => {
    const prev = points[Math.max(0, i - 1)];
    const next = points[Math.min(points.length - 1, i + 1)];
    const d = distance(prev, next) || 1;
    const normal: Point = [-(next[1] - prev[1]) / d, (next[0] - prev[0]) / d];
    left.push([point[0] + (normal[0] * widths[i]) / 2, point[1] + (normal[1] * widths[i]) / 2]);
    right.push([point[0] - (normal[0] * widths[i]) / 2, point[1] - (normal[1] * widths[i]) / 2]);
  });
  const nib = (width: number, to: Point) => `A${n(width / 2)} ${n(width / 2)} 0 0 0 ${at(to)}`;
  const last = points.length - 1;
  const ink = `M${at(left[0])}${smooth(left)}${nib(widths[last], right[last])}${smooth([...right].reverse())}${nib(widths[0], left[0])}Z`;

  const stops = arc.map((s, i) => [s, time[i] / total]).filter((_, i) => i % 4 === 0 || i === last);
  return {
    ink,
    line: `M${points.map(at).join("L")}`,
    easing: `linear(${stops.map(([s, t]) => `${Math.round(s * 1000) / 1000} ${n(t * 100)}%`).join(",")})`,
  };
}

/** A tick for a box of [size]: slow into the turn, quick up the long stroke. */
export function penTick(hand: Hand, size: number) {
  const place = ([x, y]: Point): Point => {
    const [dx, dy] = [x - 0.5, y - 0.5];
    const [cos, sin] = [Math.cos(hand.angle), Math.sin(hand.angle)];
    return [size / 2 + (dx * cos - dy * sin) * size, size / 2 + (dx * sin + dy * cos) * size];
  };
  const a: Point = [0.17, 0.5];
  const b: Point = [0.14 + hand.lean * 0.78, 0.8];
  const end: Point = [0.9, 0.14];
  const c = lerp(b, end, 1 + hand.overshoot);
  const before = lerp(b, a, 0.05 / distance(a, b));
  const after = lerp(b, c, 0.05 / distance(b, c));
  const raw: Point[] = [];
  for (let i = 0; i <= 14; i++) raw.push(lerp(a, before, i / 14));
  for (let i = 1; i <= 4; i++) raw.push(lerp(lerp(before, b, i / 5), lerp(b, after, i / 5), i / 5));
  for (let i = 0; i <= 30; i++) raw.push(lerp(after, c, i / 30));
  const points = raw.map(place);
  return stroke(points, (arc) => {
    const turn = arc[16];
    const speeds = arc.map((s) => {
      if (s < turn) return 0.62 - 0.3 * smoothstep(0.6, 1, s / turn);
      const out = (s - turn) / (1 - turn);
      return 0.32 + 1.05 * smoothstep(0, 0.45, out) - 0.15 * smoothstep(0.75, 1, out);
    });
    const widths = arc.map((s, i) => {
      const landing = 0.72 + 0.28 * smoothstep(0, 0.1, s);
      const press = 1 - 0.32 * Math.min(1, Math.max(0, (speeds[i] - 0.32) / 1.05));
      const lift = 1 - smoothstep(1 - hand.taper, 1, s) * 0.9;
      return size * 0.115 * hand.weight * landing * press * lift;
    });
    return { widths, speeds };
  });
}

/** The ring the app draws round someone new (`_ring`): once round and a little past, so the ends cross. */
export function penRing(hand: Hand, size: number) {
  const base = size * 0.045 * hand.weight;
  const radius = size / 2 - base;
  const start = -Math.PI / 2 - 0.5 + hand.angle * 4;
  const sweep = Math.PI * 2 * (1.06 + hand.overshoot);
  const squeeze = 0.94 + (hand.lean - 0.3) * 0.5;
  const points = Array.from({ length: 73 }, (_, i): Point => {
    const angle = start + (sweep * i) / 72;
    const r = radius * (0.97 + (0.05 * i) / 72);
    return [size / 2 + Math.cos(angle) * r, size / 2 + Math.sin(angle) * r * squeeze];
  });
  return stroke(points, (arc) => ({
    widths: arc.map((s) => base * (0.6 + 0.4 * smoothstep(0, 0.08, s)) * (1 - 0.8 * smoothstep(1 - hand.taper * 0.5, 1, s))),
    speeds: arc.map((s) => 0.55 + 0.6 * smoothstep(0, 0.3, s)),
  }));
}

/** The line the app draws through something done (`_line`): never ruled, it tilts and bows a little with the hand. */
export function penLine(hand: Hand, width: number, height: number) {
  const tilt = hand.angle * 0.18;
  const bow = (hand.angle < 0 ? -1 : 1) * Math.min(1.6, width * 0.006 + 0.4);
  const count = Math.max(8, Math.min(48, Math.round(width / 6)));
  const points = Array.from({ length: count + 1 }, (_, i): Point => {
    const t = i / count;
    const x = -1.5 + (width + 3) * t;
    return [x, height / 2 + (x - width / 2) * tilt + Math.sin(Math.PI * t) * bow];
  });
  const base = Math.max(1.4, height * 0.11) * hand.weight;
  return stroke(points, (arc) => ({
    widths: arc.map((s) => base * (0.55 + 0.45 * smoothstep(0, 0.06, s)) * (1 - 0.75 * smoothstep(1 - hand.taper * 0.4, 1, s))),
    speeds: arc.map((s) => 0.7 + 0.5 * smoothstep(0, 0.25, s)),
  }));
}

/** A spring from rest to rest as a CSS easing and the time it takes. */
export function spring(stiffness = 210, damping = 24) {
  const omega = Math.sqrt(stiffness);
  const zeta = damping / (2 * omega);
  const omegaD = omega * Math.sqrt(1 - zeta * zeta);
  const value = (t: number) =>
    1 - Math.exp(-zeta * omega * t) * (Math.cos(omegaD * t) + ((zeta * omega) / omegaD) * Math.sin(omegaD * t));
  const settle = Math.log(1000) / (zeta * omega);
  const steps = 24;
  const stops = Array.from({ length: steps + 1 }, (_, i) => (i === steps ? 1 : Math.round(value((settle * i) / steps) * 1000) / 1000));
  return { easing: `linear(${stops.join(",")})`, ms: Math.round(settle * 1000) };
}
