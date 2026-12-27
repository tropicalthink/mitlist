// Gradients, pictures as paint, and what turns either into something a canvas
// can fill with.

import { TileMode } from './enums.js';
import { Native } from './native.js';
import { css } from './paint.js';
import { fromRows, identity, inverse, mapBox, roundOut, meet, isEmpty, times } from './matrix.js';
import { newCanvas } from './surface.js';
import { RuntimeShader } from './runtime.js';

const RADIANS = Math.PI / 180;

/// The stops of a gradient that goes on past its ends, between [from] and [to]
/// (0 and 1 being where it was drawn): repeated, mirrored, or nothing there.
const tiled = (stops, mode, from, to) => {
  if (mode === TileMode.Clamp || (from >= 0 && to <= 1)) return { stops, from: 0, to: 1 };
  const out = [];
  if (mode === TileMode.Decal) {
    out.push([from, 0], [0, 0], ...stops, [1, 0], [to, 0]);
  } else {
    from = Math.max(Math.floor(from), -200); to = Math.min(Math.ceil(to), 200);
    for (let i = from; i < to; i++) {
      const back = mode === TileMode.Mirror && i % 2;
      for (const [at, color] of back ? stops.slice().reverse() : stops) {
        out.push([i + (back ? 1 - at : at), color]);
      }
    }
  }
  const span = to - from;
  return { stops: out.map(([at, color]) => [(at - from) / span, color]), from, to };
};

class Gradient extends Native {
  /// [make] draws the gradient's line or circle on a context, stretched to run
  /// from one place to another; [reach] says how far a box needs it to go.
  constructor(colors, stops, mode, rows, make, reach) {
    super();
    colors = Array.from(colors, (c) => c >>> 0);
    this.stops = colors.map((c, i) => [stops ? stops[i] : i / (colors.length - 1 || 1), c]);
    // Before the first stop and after the last their colours go on.
    if (this.stops[0][0] > 0) this.stops.unshift([0, colors[0]]);
    if (this.stops[this.stops.length - 1][0] < 1) this.stops.push([1, colors[colors.length - 1]]);
    this.mode = mode;
    this.matrix = rows ? fromRows(rows) : null;
    this.make = make; this.reach = reach;
    this.kept = null;
  }
  fill(ctx, m, box, filter) {
    const clamped = this.mode === TileMode.Clamp || !this.reach;
    if (clamped && this.kept?.filter === filter) return this.kept.style;
    let from = 0, to = 1;
    if (!clamped) {
      const back = this.matrix ? inverse(this.matrix) : identity();
      if (back) [from, to] = this.reach(mapBox(back, box));
    }
    const line = tiled(this.stops, this.mode, from, to);
    const style = this.make(ctx, line.from, line.to);
    for (const [at, color] of line.stops) {
      style.addColorStop(Math.min(1, Math.max(0, at)), css(filter ? filter.color(color) : color));
    }
    if (clamped) this.kept = { filter, style };
    return style;
  }
}

export const Shader = {
  MakeLinearGradient([x0, y0], [x1, y1], colors, stops, mode, rows) {
    const dx = x1 - x0, dy = y1 - y0, length = dx * dx + dy * dy;
    return new Gradient(colors, stops, mode, rows,
      (ctx, from, to) => ctx.createLinearGradient(
        x0 + dx * from, y0 + dy * from, x0 + dx * to, y0 + dy * to),
      ([l, t, r, b]) => {
        const at = [[l, t], [r, t], [l, b], [r, b]]
          .map(([x, y]) => length ? ((x - x0) * dx + (y - y0) * dy) / length : 0);
        return [Math.min(...at), Math.max(...at)];
      });
  },
  MakeRadialGradient([x, y], radius, colors, stops, mode, rows) {
    return new Gradient(colors, stops, mode, rows,
      (ctx, from, to) => ctx.createRadialGradient(x, y, 0, x, y, radius * to),
      ([l, t, r, b]) => [0, Math.hypot(Math.max(x - l, r - x), Math.max(y - t, b - y)) / (radius || 1)]);
  },
  MakeTwoPointConicalGradient([x0, y0], r0, [x1, y1], r1, colors, stops, mode, rows) {
    return new Gradient(colors, stops, TileMode.Clamp, rows,
      (ctx) => ctx.createRadialGradient(x0, y0, r0, x1, y1, r1));
  },
  MakeSweepGradient(x, y, colors, stops, mode, rows, flags, start = 0, end = 360) {
    const turn = (end - start) / 360;
    const sweep = new Gradient(colors, stops, TileMode.Clamp, rows,
      (ctx) => ctx.createConicGradient(start * RADIANS, x, y));
    if (turn < 1) sweep.stops = [...sweep.stops.map(([at, c]) => [at * turn, c]), [1, sweep.stops.at(-1)[1]]];
    return sweep;
  },
};

/// A picture laid out as paint.
export class ImageShader extends Native {
  constructor(image, x, y, smooth, rows) {
    super();
    this.image = image; this.x = x; this.y = y; this.smooth = smooth;
    this.matrix = rows ? fromRows(rows) : identity();
    this.kept = null;
  }
  fill(ctx, m, box, filter) {
    const { image } = this;
    if (this.kept?.filter !== filter) {
      let source = filter ? filter.image(image.source, image.w, image.h) : image.source;
      if (this.x === TileMode.Mirror || this.y === TileMode.Mirror) source = mirrored(source, image.w, image.h);
      const goesOn = (mode) => mode === TileMode.Repeat || mode === TileMode.Mirror;
      const repeat = goesOn(this.x) ? goesOn(this.y) ? 'repeat' : 'repeat-x' : goesOn(this.y) ? 'repeat-y' : 'no-repeat';
      this.kept = { filter, style: ctx.createPattern(source, repeat) };
    }
    ctx.imageSmoothingEnabled = this.smooth;
    this.kept.style.setTransform(new DOMMatrix(this.matrix));
    return this.kept.style;
  }
}
const mirrored = (source, w, h) => {
  const canvas = newCanvas(w * 2, h * 2), ctx = canvas.getContext('2d');
  for (const [a, d] of [[1, 1], [-1, 1], [1, -1], [-1, -1]]) {
    ctx.setTransform(a, 0, 0, d, a < 0 ? 2 * w : 0, d < 0 ? 2 * h : 0);
    ctx.drawImage(source, 0, 0);
  }
  return canvas;
};

/// What [paint] fills with on [ctx], whose transform is [m]. [box] is what the
/// shape covers, before the transform, [clip] what of the canvas can be drawn
/// on. Answers the shader's own transform where the caller has to apply it.
export const setFill = (ctx, m, paint, box, clip) => {
  const { shader, colorFilter, color } = paint;
  const name = paint.stroked ? 'strokeStyle' : 'fillStyle';
  if (!shader) {
    ctx[name] = css(colorFilter ? colorFilter.color(color) : color);
    return null;
  }
  const alpha = color >>> 24;
  if (alpha !== 255) ctx.globalAlpha = alpha / 255;
  if (shader instanceof RuntimeShader) {
    const place = roundOut(meet(mapBox(m, box), clip)), back = inverse(m);
    const drawn = isEmpty(place) || !back ? null : shader.draw(m, place);
    if (!drawn) { ctx[name] = 'transparent'; return null; }
    const style = ctx.createPattern(drawn, 'no-repeat');
    // Pixel for pixel, whatever the transform.
    style.setTransform(new DOMMatrix(times(back, [1, 0, 0, 1, place[0], place[1]])));
    ctx[name] = style;
    return null;
  }
  ctx[name] = shader.fill(ctx, m, box, colorFilter);
  return shader instanceof Gradient ? shader.matrix : null;
};
