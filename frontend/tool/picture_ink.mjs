// Where the ink is in a part of a PNG screenshot, so that two pictures of the
// same screen, one drawn by the browser and one by the app, can be compared
// although no two renderers shade a letter alike. Used by
// tool/first_visit_journey.mjs --takeover 1.
import { inflateSync } from 'node:zlib';

/// An 8-bit RGB or RGBA PNG, as browsers write their screenshots.
export function readPng(file) {
  let at = 8, w, h, colour;
  const data = [];
  while (at < file.length) {
    const size = file.readUInt32BE(at), type = file.toString('latin1', at + 4, at + 8);
    const body = file.subarray(at + 8, at + 8 + size);
    if (type === 'IHDR') [w, h, colour] = [body.readUInt32BE(0), body.readUInt32BE(4), body[9]];
    if (type === 'IDAT') data.push(body);
    at += 12 + size;
  }
  const c = colour === 6 ? 4 : 3, line = w * c;
  const raw = inflateSync(Buffer.concat(data)), px = Buffer.alloc(line * h);
  for (let y = 0; y < h; y++) {
    const filter = raw[y * (line + 1)];
    for (let x = 0; x < line; x++) {
      const left = x >= c ? px[y * line + x - c] : 0;
      const up = y ? px[(y - 1) * line + x] : 0;
      const corner = y && x >= c ? px[(y - 1) * line + x - c] : 0;
      let guess = 0;
      if (filter === 1) guess = left;
      else if (filter === 2) guess = up;
      else if (filter === 3) guess = (left + up) >> 1;
      else if (filter === 4) {
        const p = left + up - corner;
        const a = Math.abs(p - left), b = Math.abs(p - up), d = Math.abs(p - corner);
        guess = a <= b && a <= d ? left : b <= d ? up : corner;
      }
      px[y * line + x] = raw[y * (line + 1) + 1 + x] + guess;
    }
  }
  return { w, h, c, px };
}

/// The middle of what stands out from the ground in [x0, y0, x1, y1] (CSS
/// pixels, [scale] of the picture's each), in CSS pixels. Null for nothing.
export function inkIn({ w, h, c, px }, [x0, y0, x1, y1], scale) {
  const grey = (x, y) => {
    const o = (y * w + x) * c;
    return (px[o] + px[o + 1] + px[o + 2]) / 3;
  };
  const from = [x0, y0].map((v) => Math.max(0, Math.round(v * scale)));
  const to = [Math.min(w, Math.round(x1 * scale)), Math.min(h, Math.round(y1 * scale))];
  const ground = grey(...from);
  let ink = 0, sx = 0, sy = 0;
  for (let y = from[1]; y < to[1]; y++) {
    for (let x = from[0]; x < to[0]; x++) {
      const d = Math.abs(grey(x, y) - ground);
      if (d < 3) continue;
      ink += d;
      sx += d * x;
      sy += d * y;
    }
  }
  return ink ? { x: sx / ink / scale, y: sy / ink / scale, ink } : null;
}
