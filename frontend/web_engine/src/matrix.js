// Transforms as a canvas takes them, [a, b, c, d, e, f]: x' = a x + c y + e and
// y' = b x + d y + f. Flutter sends rows of three or of four; what is not flat
// (perspective) is left out, nothing here turns a page in depth.

export const identity = () => [1, 0, 0, 1, 0, 0];

export const fromRows = (m) => m.length === 16
  ? [m[0], m[4], m[1], m[5], m[3], m[7]]
  : [m[0], m[3], m[1], m[4], m[2], m[5]];

/// First [n], then [m].
export const times = (m, n) => [
  m[0] * n[0] + m[2] * n[1], m[1] * n[0] + m[3] * n[1],
  m[0] * n[2] + m[2] * n[3], m[1] * n[2] + m[3] * n[3],
  m[0] * n[4] + m[2] * n[5] + m[4], m[1] * n[4] + m[3] * n[5] + m[5],
];

export const inverse = (m) => {
  const d = m[0] * m[3] - m[1] * m[2];
  if (!d) return null;
  return [
    m[3] / d, -m[1] / d, -m[2] / d, m[0] / d,
    (m[2] * m[5] - m[3] * m[4]) / d, (m[1] * m[4] - m[0] * m[5]) / d,
  ];
};

/// How much longer a line gets, taken over all directions.
export const scaleOf = (m) => Math.sqrt(Math.abs(m[0] * m[3] - m[1] * m[2]));

/// The box [left, top, right, bottom] that holds [box] once transformed.
export const mapBox = (m, box) => {
  const [l, t, r, b] = box;
  if (!m[1] && !m[2]) {
    const x = m[0] * l + m[4], y = m[3] * t + m[5];
    const u = m[0] * r + m[4], v = m[3] * b + m[5];
    return [Math.min(x, u), Math.min(y, v), Math.max(x, u), Math.max(y, v)];
  }
  const xs = [m[0] * l + m[2] * t, m[0] * r + m[2] * t, m[0] * l + m[2] * b, m[0] * r + m[2] * b];
  const ys = [m[1] * l + m[3] * t, m[1] * r + m[3] * t, m[1] * l + m[3] * b, m[1] * r + m[3] * b];
  return [Math.min(...xs) + m[4], Math.min(...ys) + m[5],
    Math.max(...xs) + m[4], Math.max(...ys) + m[5]];
};

export const meet = (a, b) => [
  Math.max(a[0], b[0]), Math.max(a[1], b[1]), Math.min(a[2], b[2]), Math.min(a[3], b[3])];
export const isEmpty = (box) => !(box[0] < box[2] && box[1] < box[3]);
export const join = (a, b) => isEmpty(a) ? b : isEmpty(b) ? a : [
  Math.min(a[0], b[0]), Math.min(a[1], b[1]), Math.max(a[2], b[2]), Math.max(a[3], b[3])];
export const roundOut = (box) => [
  Math.floor(box[0]), Math.floor(box[1]), Math.ceil(box[2]), Math.ceil(box[3])];
export const grow = (box, by) => [box[0] - by, box[1] - by, box[2] + by, box[3] + by];
