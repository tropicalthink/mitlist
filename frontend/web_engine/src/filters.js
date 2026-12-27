// Colour filters and image filters.

import { BlendMode } from './enums.js';
import { Native } from './native.js';
import { css, operation, pack, unpack } from './paint.js';
import { fromRows, grow, identity, inverse, mapBox, roundOut } from './matrix.js';
import { newCanvas, scratch } from './surface.js';

/// Something done to each pixel's colour. [run] does it to a whole canvas.
export class ColorFilter extends Native {
  constructor(run, key, one) { super(); this.run = run; this.key = key; this.one = one; }

  /// Lays one colour over what is there, in the manner of [mode].
  static MakeBlend(color, mode) {
    const packed = pack(color);
    if (mode === BlendMode.Dst) return null;
    // On a single colour, worked out rather than drawn: exact also where faint.
    const [r, g, b, a] = unpack(packed), over = [r * a, g * a, b * a, a];
    const mix = {
      Src: (s) => s, SrcIn: (s, d, sa, da) => s * da, SrcOver: (s, d, sa) => s + d * (1 - sa),
      SrcATop: (s, d, sa, da) => s * da + d * (1 - sa), Modulate: (s, d) => s * d,
    }[mode.name];
    return new ColorFilter((ctx, w, h) => {
      ctx.setTransform(1, 0, 0, 1, 0, 0);
      if (mode === BlendMode.Modulate) {
        // Both colours and both opacities multiplied, which no canvas does in
        // one go: the colours first, then the shape and the opacity.
        const shape = newCanvas(w, h);
        shape.getContext('2d').drawImage(ctx.canvas, 0, 0);
        ctx.globalCompositeOperation = 'multiply';
        ctx.fillStyle = css((packed | 0xff000000) >>> 0);
        ctx.fillRect(0, 0, w, h);
        ctx.globalCompositeOperation = 'destination-in';
        ctx.globalAlpha = (packed >>> 24) / 255;
        ctx.drawImage(shape, 0, 0);
        ctx.globalAlpha = 1;
      } else {
        ctx.globalCompositeOperation = operation(mode);
        ctx.fillStyle = css(packed);
        ctx.fillRect(0, 0, w, h);
      }
      ctx.globalCompositeOperation = 'source-over';
    }, mode.name + packed, mix && ((under) => {
      const [r, g, b, a] = unpack(under), below = [r * a, g * a, b * a, a];
      const out = below.map((d, i) => mix(over[i], d, over[3], a));
      return pack(out[3] ? [out[0] / out[3], out[1] / out[3], out[2] / out[3], out[3]] : [0, 0, 0, 0]);
    }));
  }

  /// Twenty numbers, four rows of five: how much of each part goes into each.
  static MakeMatrix(m) {
    m = Array.from(m);
    return new ColorFilter((ctx, w, h) => {
      const data = ctx.getImageData(0, 0, w, h), p = data.data;
      for (let i = 0; i < p.length; i += 4) {
        const r = p[i], g = p[i + 1], b = p[i + 2], a = p[i + 3];
        for (let k = 0; k < 4; k++) {
          const row = k * 5;
          p[i + k] = m[row] * r + m[row + 1] * g + m[row + 2] * b + m[row + 3] * a + m[row + 4] * 255;
        }
      }
      ctx.putImageData(data, 0, 0);
    }, 'matrix' + m);
  }

  static curve(name, f) {
    const table = Uint8ClampedArray.from({ length: 256 }, (_, i) => Math.round(f(i / 255) * 255));
    return new ColorFilter((ctx, w, h) => {
      const data = ctx.getImageData(0, 0, w, h), p = data.data;
      for (let i = 0; i < p.length; i++) if (i % 4 !== 3) p[i] = table[p[i]];
      ctx.putImageData(data, 0, 0);
    }, name);
  }
  static MakeLinearToSRGBGamma() {
    return ColorFilter.curve('toGamma', (v) => v <= 0.0031308 ? v * 12.92 : 1.055 * v ** (1 / 2.4) - 0.055);
  }
  static MakeSRGBToLinearGamma() {
    return ColorFilter.curve('toLinear', (v) => v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
  }
  static MakeCompose(outer, inner) {
    if (!outer || !inner) return outer ?? inner;
    return new ColorFilter((ctx, w, h) => { inner.run(ctx, w, h); outer.run(ctx, w, h); },
      outer.key + '|' + inner.key);
  }

  /// One colour, filtered.
  color(color) {
    if (this.one) return this.one(color);
    const key = this.key + '>' + color;
    let done = filtered.get(key);
    if (done === undefined) {
      const ctx = scratch();
      ctx.save();
      ctx.setTransform(1, 0, 0, 1, 0, 0);
      ctx.clearRect(0, 0, 1, 1);
      ctx.fillStyle = css(color);
      ctx.fillRect(0, 0, 1, 1);
      this.run(ctx, 1, 1);
      ctx.restore();
      const [r, g, b, a] = ctx.getImageData(0, 0, 1, 1).data;
      done = pack([r / 255, g / 255, b / 255, a / 255]);
      if (filtered.size > 500) filtered.clear();
      filtered.set(key, done);
    }
    return done;
  }
  /// A picture, filtered; kept for as long as the picture is.
  image(source, w, h) {
    let made = pictures.get(source);
    if (!made) pictures.set(source, made = new Map());
    let canvas = made.get(this.key);
    if (!canvas) {
      canvas = newCanvas(w, h);
      const ctx = canvas.getContext('2d');
      ctx.drawImage(source, 0, 0, w, h);
      this.run(ctx, w, h);
      // A mark fading in asks for a new shade every frame.
      if (made.size >= 24) made.delete(made.keys().next().value);
      made.set(this.key, canvas);
    }
    return canvas;
  }
}
const filtered = new Map();
const pictures = new WeakMap();

/// Something done to a whole layer: a list of steps, the first one first. A step
/// is {blur: [x, y]}, {matrix}, {color} or {spread} (thicker or thinner).
export class ImageFilter extends Native {
  constructor(steps) { super(); this.steps = steps; }
  static MakeBlur(x, y) { return new ImageFilter([{ blur: [x, y] }]); }
  static MakeMatrixTransform(rows) { return new ImageFilter([{ matrix: fromRows(rows) }]); }
  static MakeColorFilter(color) { return new ImageFilter([{ color }]); }
  static MakeCompose(outer, inner) { return new ImageFilter([...inner.steps, ...outer.steps]); }
  static MakeDilate(x, y) { return new ImageFilter([{ spread: [x, y] }]); }
  static MakeErode(x, y) { return new ImageFilter([{ spread: [-x, -y] }]); }
  /// Where a layer that lay in [box] shows once filtered.
  reach(box, steps = this.steps, turned = (m) => m) {
    for (const step of steps) {
      if (step.matrix) box = mapBox(turned(step.matrix) ?? identity(), box);
      const by = step.blur ? 3 * Math.max(...step.blur) : step.spread ? Math.max(0, ...step.spread) : 0;
      if (by) box = grow(box, by);
    }
    return box;
  }
  /// What of a layer has to be there for [box] to show it all: the way back.
  needs(box) { return this.reach(box, [...this.steps].reverse(), inverse); }
  getOutputBounds(box) { return new Int32Array(roundOut(this.reach(Array.from(box)))); }
}

/// A blur where the canvas has none of its own (Safari): three averages over a
/// box, which come close enough to the bell curve, on a smaller copy where it is
/// a wide one.
export const soften = (ctx, sigma) => {
  const { width, height } = ctx.canvas, less = Math.max(1, Math.floor(sigma / 3));
  const w = Math.ceil(width / less), h = Math.ceil(height / less);
  const small = newCanvas(w, h).getContext('2d', { willReadFrequently: true });
  small.imageSmoothingQuality = 'high';
  small.drawImage(ctx.canvas, 0, 0, width / less, height / less);
  const data = small.getImageData(0, 0, w, h), p = data.data;
  let from = new Float32Array(p.length), to = new Float32Array(p.length);
  for (let i = 0; i < p.length; i += 4) {
    const a = p[i + 3] / 255;
    from[i] = p[i] * a; from[i + 1] = p[i + 1] * a; from[i + 2] = p[i + 2] * a; from[i + 3] = p[i + 3];
  }
  const reach = Math.max(1, Math.round((sigma / less * 1.88 - 1) / 2)), over = 2 * reach + 1;
  const pass = (lines, length, line, step) => {
    for (let n = 0; n < lines; n++) {
      for (let k = 0; k < 4; k++) {
        const start = n * line + k;
        let sum = 0;
        for (let i = 0; i < reach && i < length; i++) sum += from[start + i * step];
        for (let i = 0; i < length; i++) {
          if (i + reach < length) sum += from[start + (i + reach) * step];
          if (i > reach) sum -= from[start + (i - reach - 1) * step];
          to[start + i * step] = sum / over;
        }
      }
    }
    [from, to] = [to, from];
  };
  for (let i = 0; i < 3; i++) { pass(h, w, 4 * w, 4); pass(w, h, 4, 4 * w); }
  for (let i = 0; i < p.length; i += 4) {
    const a = from[i + 3] / 255 || 1;
    p[i] = from[i] / a; p[i + 1] = from[i + 1] / a; p[i + 2] = from[i + 2] / a; p[i + 3] = from[i + 3];
  }
  small.putImageData(data, 0, 0);
  ctx.save();
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.globalCompositeOperation = 'copy';
  ctx.imageSmoothingQuality = 'high';
  ctx.drawImage(small.canvas, 0, 0, w * less, h * less);
  ctx.restore();
};
