// The canvas Flutter draws on, over the browser's own 2D canvas, and the
// recorder that keeps what was drawn to draw it again.

import {
  BlendMode, BlurStyle, ClipOp, FilterMode, MipmapMode, PaintStyle, PointMode, StrokeCap,
} from './enums.js';
import {
  fromRows, grow, identity, inverse, isEmpty, join, mapBox, meet, roundOut, scaleOf, times,
} from './matrix.js';
import { Native } from './native.js';
import { css, operation, Paint, reachesOutside } from './paint.js';
import { soften } from './filters.js';
import { fitRadii } from './path.js';
import { setFill } from './shaders.js';
import { shadowPasses } from './shadow.js';
import { giveBack, takeLayer } from './surface.js';

const RADIANS = Math.PI / 180;

const CAPS = ['butt', 'round', 'square'], JOINS = ['miter', 'round', 'bevel'];

// Shapes, drawn into a context's open path.

const rrectInto = (c, rrect) => {
  const [l, t, r, b, ax, ay, bx, by, cx, cy, dx, dy] = fitRadii(rrect);
  c.roundRect(l, t, r - l, b - t, [{ x: ax, y: ay }, { x: bx, y: by }, { x: cx, y: cy }, { x: dx, y: dy }]);
};
const ovalInto = (c, [l, t, r, b]) =>
  c.ellipse((l + r) / 2, (t + b) / 2, Math.abs(r - l) / 2, Math.abs(b - t) / 2, 0, 0, 2 * Math.PI);

/// What a canvas and a recorder both know: the transform, what of the canvas can
/// still be drawn on, and what to go back to.
class Tracked {
  constructor(clip) {
    this.m = identity();
    this.clip = clip;
    this.stack = [];
  }
  save() { this.stack.push({ m: this.m, clip: this.clip }); return this.stack.length; }
  restore() {
    const before = this.stack.pop();
    if (before) ({ m: this.m, clip: this.clip } = before);
  }
  getSaveCount() { return this.stack.length + 1; }
  restoreToCount(count) { while (this.stack.length >= Math.max(count, 1)) this.restore(); }
  apply(n) { this.m = times(this.m, n); }
  translate(x, y) { this.apply([1, 0, 0, 1, x, y]); }
  scale(x, y) { this.apply([x, 0, 0, y, 0, 0]); }
  skew(x, y) { this.apply([1, y, x, 1, 0, 0]); }
  concat(rows) { this.apply(fromRows(rows)); }
  rotate(degrees, x = 0, y = 0) {
    const a = degrees * RADIANS, cos = Math.cos(a), sin = Math.sin(a);
    this.apply([cos, sin, -sin, cos, x - cos * x + sin * y, y - sin * x - cos * y]);
  }
  narrow(box, op) {
    if (op !== ClipOp.Difference) this.clip = meet(this.clip, mapBox(this.m, box));
  }
  getLocalToDevice() {
    const [a, b, c, d, e, f] = this.m;
    return [a, c, 0, e, b, d, 0, f, 0, 0, 1, 0, 0, 0, 0, 1];
  }
  getDeviceClipBounds() {
    return new Int32Array(isEmpty(this.clip) ? 4 : roundOut(meet(this.clip, [-1e9, -1e9, 1e9, 1e9])));
  }
  quickReject(rect) { return isEmpty(meet(this.clip, mapBox(this.m, rect))); }
}

export class Canvas extends Tracked {
  constructor(ctx, width, height) {
    super([0, 0, width, height]);
    this.ctx = ctx;
  }

  // Where things go.

  save() { this.ctx.save(); return super.save(); }
  apply(n) { super.apply(n); this.ctx.transform(...n); }
  clipTo(into, box, op, rule) {
    const c = this.ctx;
    c.beginPath();
    into(c);
    if (op === ClipOp.Difference) { c.rect(-1e5, -1e5, 2e5, 2e5); rule = 'evenodd'; }
    c.clip(rule);
    this.narrow(box, op);
  }
  clipRect(rect, op) {
    this.clipTo((c) => c.rect(rect[0], rect[1], rect[2] - rect[0], rect[3] - rect[1]), rect, op);
  }
  clipRRect(rrect, op) { this.clipTo((c) => rrectInto(c, rrect), rrect, op); }
  clipPath(path, op) { this.clipTo((c) => path.trace(c), path.bounds(), op, path.rule); }

  /// What is drawn until the matching restore goes on a canvas of its own, which
  /// is then painted here as one picture.
  saveLayer(paint, bounds, backdrop) {
    const filter = paint?.imageFilter;
    let clip = this.clip;
    if (filter) {
      // Also what a filter brings in from outside.
      const from = mapBox(this.m, filter.needs(mapBox(inverse(this.m) ?? identity(), clip)));
      clip = join(clip, meet(from, grow(clip, 2000)));
    }
    const box = roundOut(meet(bounds && !backdrop && !filter ? mapBox(this.m, bounds) : clip, clip));
    const parent = this.ctx;
    this.save();
    if (isEmpty(box)) {
      parent.beginPath();
      parent.clip();
      this.clip = [0, 0, 0, 0];
      return this.stack.length;
    }
    const [l, t, r, b] = box, layer = takeLayer(r - l, b - t);
    const entry = this.stack[this.stack.length - 1];
    Object.assign(entry, { layer, parent, box, paint });
    if (backdrop) {
      this.filtered(layer, backdrop, (c) => c.drawImage(parent.canvas, -l, -t), times([1, 0, 0, 1, -l, -t], this.m));
    }
    layer.save();
    this.ctx = layer;
    this.m = times([1, 0, 0, 1, -l, -t], this.m);
    this.clip = [0, 0, r - l, b - t];
    layer.setTransform(...this.m);
    return this.stack.length;
  }

  /// Draws on [c] through an image filter. Its sizes and moves are counted in the
  /// units of whoever draws, which [m] turns into the pixels of [c].
  filtered(c, filter, draw, m) {
    const scale = scaleOf(m), back = inverse(m) ?? identity();
    const sigma = (step) => step.blur ? (step.blur[0] + step.blur[1]) / 2 * scale : 0;
    const none = c.filter === undefined;
    c.save();
    for (const step of filter.steps) if (sigma(step) && !none) c.filter = `blur(${sigma(step)}px)`;
    // The last step is the outermost.
    for (const step of [...filter.steps].reverse()) if (step.matrix) c.transform(...times(times(m, step.matrix), back));
    draw(c);
    c.restore();
    for (const step of filter.steps) {
      if (sigma(step) && none) soften(c, sigma(step));
      step.color?.run(c, c.canvas.width, c.canvas.height);
    }
  }

  restore() {
    const entry = this.stack.pop();
    if (!entry) return;
    const { layer, parent, box, paint } = entry;
    if (layer) {
      layer.restore();
      const [l, t, r, b] = box;
      let from = layer;
      paint?.colorFilter?.run(layer, r - l, b - t);
      if (paint?.imageFilter) {
        from = takeLayer(r - l, b - t);
        this.filtered(from, paint.imageFilter, (c) => c.drawImage(layer.canvas, 0, 0), times([1, 0, 0, 1, -l, -t], entry.m));
        giveBack(layer);
      }
      parent.save();
      parent.setTransform(1, 0, 0, 1, 0, 0);
      if (paint) {
        parent.globalAlpha = paint.alpha;
        parent.globalCompositeOperation = operation(paint.blend);
      }
      parent.drawImage(from.canvas, 0, 0, r - l, b - t, l, t, r - l, b - t);
      parent.restore();
      giveBack(from);
      this.ctx = parent;
    }
    this.ctx.restore();
    this.m = entry.m;
    this.clip = entry.clip;
  }

  // Shapes.

  /// Paints what [into] draws. [box] is what it covers before the paint's own
  /// reach, [rule] how a path that crosses itself is filled.
  shape(paint, into, box, rule) {
    const c = this.ctx;
    if (paint.maskFilter) { this.blurred(paint, into, box, rule); return; }
    if (paint.imageFilter) {
      const plain = Object.assign(new Paint(), paint, { imageFilter: null, blend: BlendMode.SrcOver });
      this.saveLayer(Object.assign(new Paint(), { imageFilter: paint.imageFilter, blend: paint.blend }), null);
      this.shape(plain, into, box, rule);
      this.restore();
      return;
    }
    const { blend } = paint;
    if (blend === BlendMode.Dst) return;
    if (blend === BlendMode.Clear && paint.color !== 0xff000000) {
      // Whatever its colour, it leaves nothing.
      paint = Object.assign(new Paint(), paint, { color: 0xff000000, shader: null, colorFilter: null });
    }
    const special = blend !== BlendMode.SrcOver, outside = special && reachesOutside(blend);
    c.beginPath();
    into(c);
    if (special || paint.shader) c.save();
    if (outside && !paint.stroked) {
      c.clip(rule);
      c.beginPath();
      c.rect(box[0], box[1], box[2] - box[0], box[3] - box[1]);
    }
    const own = setFill(c, this.m, paint, grow(box, paint.reach), this.clip);
    if (special) c.globalCompositeOperation = operation(blend);
    if (own) c.transform(...own);
    if (paint.stroked) this.stroke(paint, own); else c.fill(rule);
    if (special || paint.shader) c.restore();
  }
  stroke(paint, own) {
    const c = this.ctx;
    // Nothing wide is a line of one pixel, whatever the scale.
    let width = paint.width || 1 / (scaleOf(this.m) || 1);
    if (own) width /= scaleOf(own) || 1;
    c.lineWidth = width;
    c.lineCap = CAPS[paint.cap.value];
    c.lineJoin = JOINS[paint.join.value];
    c.miterLimit = paint.miter;
    c.stroke();
  }
  /// A soft shape: the browser's own shadow of one drawn out of sight.
  blurred(paint, into, box, rule) {
    const { style, sigma, respectsScale } = paint.maskFilter;
    const c = this.ctx, [a, b, d, e, x, y] = this.m;
    const soft = sigma * (respectsScale ? scaleOf(this.m) : 1);
    const away = Math.ceil(mapBox(this.m, grow(box, paint.reach))[2] + 4 * soft) + 100;
    const sharp = () => { c.beginPath(); into(c); };
    c.save();
    if (style === BlurStyle.Outer) { sharp(); c.rect(-1e5, -1e5, 2e5, 2e5); c.clip('evenodd'); }
    if (style === BlurStyle.Inner) { sharp(); c.clip(rule); }
    c.globalCompositeOperation = operation(paint.blend);
    c.shadowColor = css(paint.colorFilter ? paint.colorFilter.color(paint.color) : paint.color);
    c.shadowBlur = 2 * soft;
    c.shadowOffsetX = away;
    c.setTransform(a, b, d, e, x - away, y);
    sharp();
    c.fillStyle = c.strokeStyle = '#000';
    if (paint.stroked) this.stroke(paint); else c.fill(rule);
    c.restore();
    if (style === BlurStyle.Solid) {
      this.shape(Object.assign(new Paint(), paint, { maskFilter: null }), into, box, rule);
    }
  }

  drawRect(rect, paint) {
    const [l, t, r, b] = rect, c = this.ctx;
    if (paint.plain && !paint.stroked) {
      c.fillStyle = css(paint.color);
      c.fillRect(l, t, r - l, b - t);
      return;
    }
    this.shape(paint, (on) => on.rect(l, t, r - l, b - t), rect);
  }
  drawRRect(rrect, paint) { this.shape(paint, (c) => rrectInto(c, rrect), rrect); }
  drawDRRect(outer, inner, paint) {
    this.shape(paint, (c) => { rrectInto(c, outer); rrectInto(c, inner); }, outer, 'evenodd');
  }
  drawOval(rect, paint) { this.shape(paint, (c) => ovalInto(c, rect), rect); }
  drawCircle(x, y, radius, paint) {
    this.shape(paint, (c) => c.arc(x, y, Math.max(0, radius), 0, 2 * Math.PI),
      [x - radius, y - radius, x + radius, y + radius]);
  }
  drawArc(oval, start, sweep, pie, paint) {
    const [l, t, r, b] = oval, x = (l + r) / 2, y = (t + b) / 2;
    const from = start * RADIANS, turn = Math.max(-360, Math.min(360, sweep)) * RADIANS;
    this.shape(paint, (c) => {
      if (pie) c.moveTo(x, y);
      c.ellipse(x, y, (r - l) / 2, (b - t) / 2, 0, from, from + turn, turn < 0);
      if (pie) c.closePath();
    }, oval);
  }
  drawPath(path, paint) { this.shape(paint, (c) => path.trace(c), path.bounds(), path.rule); }
  drawLine(x0, y0, x1, y1, paint) {
    this.shape(asStroke(paint), (c) => { c.moveTo(x0, y0); c.lineTo(x1, y1); },
      [Math.min(x0, x1), Math.min(y0, y1), Math.max(x0, x1), Math.max(y0, y1)]);
  }
  drawPoints(mode, points, paint) {
    const box = boxOf(points);
    if (mode === PointMode.Points) {
      const round = paint.cap === StrokeCap.Round, half = (paint.width || 1 / scaleOf(this.m)) / 2;
      this.shape(Object.assign(new Paint(), paint, { style: PaintStyle.Fill }), (c) => {
        for (let i = 0; i < points.length; i += 2) {
          const x = points[i], y = points[i + 1];
          if (round) { c.moveTo(x + half, y); c.arc(x, y, half, 0, 2 * Math.PI); } else {
            c.rect(x - half, y - half, 2 * half, 2 * half);
          }
        }
      }, grow(box, half));
      return;
    }
    const pairs = mode === PointMode.Lines;
    this.shape(asStroke(paint), (c) => {
      for (let i = 0; i + 1 < points.length; i += 2) {
        if (pairs ? i % 4 === 0 : i === 0) c.moveTo(points[i], points[i + 1]);
        else c.lineTo(points[i], points[i + 1]);
      }
    }, box);
  }
  drawPaint(paint) {
    const back = inverse(this.m);
    if (back) this.drawRect(grow(mapBox(back, this.clip), 1), paint);
  }
  drawColorInt(color, blend) {
    this.drawPaint(Object.assign(new Paint(), { color: color >>> 0, blend }));
  }
  clear(color) {
    const c = this.ctx;
    c.save();
    c.setTransform(1, 0, 0, 1, 0, 0);
    c.clearRect(0, 0, c.canvas.width, c.canvas.height);
    if (color[3]) {
      c.fillStyle = `rgba(${color[0] * 255},${color[1] * 255},${color[2] * 255},${color[3]})`;
      c.fillRect(0, 0, c.canvas.width, c.canvas.height);
    }
    c.restore();
  }
  drawShadow(path, plane, light, lightRadius, ambient, spot, flags) {
    const back = inverse(this.m);
    if (!back) return;
    this.save();
    // What stands on the shadow hides it, unless it can be seen through.
    if (!(flags & 1)) this.clipPath(path, ClipOp.Difference);
    for (const { color, sigma, x, y } of shadowPasses(plane[2], light, lightRadius, ambient, spot)) {
      const paint = Object.assign(new Paint(), {
        color, maskFilter: { style: BlurStyle.Normal, sigma, respectsScale: false },
      });
      this.save();
      // The light stands still while the page turns: the shift is the screen's.
      this.apply(times(back, times([1, 0, 0, 1, x, y], this.m)));
      this.drawPath(path, paint);
      this.restore();
    }
    this.restore();
  }

  // Pictures.

  picture(image, src, dst, paint, smooth, quality) {
    const c = this.ctx;
    if (paint.imageFilter || (paint.blend !== BlendMode.SrcOver && reachesOutside(paint.blend))) {
      this.save();
      this.clipRect(paint.imageFilter ? mapBox(inverse(this.m) ?? identity(), this.clip) : dst);
      this.saveLayer(paint, null);
      this.picture(image, src, dst, new Paint(), smooth, quality);
      this.restore();
      this.restore();
      return;
    }
    const { source, w, h } = image, { alpha } = paint;
    const from = paint.colorFilter ? paint.colorFilter.image(source, w, h) : source;
    c.imageSmoothingEnabled = smooth;
    c.imageSmoothingQuality = quality;
    if (alpha !== 1) c.globalAlpha = alpha;
    if (paint.blend !== BlendMode.SrcOver) c.globalCompositeOperation = operation(paint.blend);
    c.drawImage(from, src[0], src[1], src[2] - src[0], src[3] - src[1],
      dst[0], dst[1], dst[2] - dst[0], dst[3] - dst[1]);
    if (alpha !== 1) c.globalAlpha = 1;
    if (paint.blend !== BlendMode.SrcOver) c.globalCompositeOperation = 'source-over';
  }
  drawImageOptions(image, x, y, filter, mipmap, paint) {
    this.drawImageRectOptions(image, [0, 0, image.w, image.h], [x, y, x + image.w, y + image.h], filter, mipmap, paint);
  }
  drawImageCubic(image, x, y, b, c, paint) {
    this.drawImageRectCubic(image, [0, 0, image.w, image.h], [x, y, x + image.w, y + image.h], b, c, paint);
  }
  drawImageRectOptions(image, src, dst, filter, mipmap, paint) {
    this.picture(image, src, dst, paint, filter !== FilterMode.Nearest || mipmap !== MipmapMode.None,
      mipmap === MipmapMode.None ? 'low' : 'medium');
  }
  drawImageRectCubic(image, src, dst, b, c, paint) { this.picture(image, src, dst, paint, true, 'high'); }
  /// The middle of the picture stretched, its edge kept.
  drawImageNine(image, center, dst, filter, paint) {
    const { w, h } = image, [l, t, r, b] = dst;
    const xs = [0, center[0], center[2], w], ys = [0, center[1], center[3], h];
    const us = [l, l + center[0], r - (w - center[2]), r], vs = [t, t + center[1], b - (h - center[3]), b];
    for (let i = 0; i < 9; i++) {
      const x = i % 3, y = (i - x) / 3;
      if (xs[x + 1] > xs[x] && ys[y + 1] > ys[y] && us[x + 1] > us[x] && vs[y + 1] > vs[y]) {
        this.picture(image, [xs[x], ys[y], xs[x + 1], ys[y + 1]], [us[x], vs[y], us[x + 1], vs[y + 1]],
          paint, filter !== FilterMode.Nearest, 'low');
      }
    }
  }
  /// Many pieces of one picture, each turned and moved: no screen draws one, a
  /// package might.
  drawAtlas(image, rects, transforms, paint) {
    for (let i = 0; i < rects.length; i += 4) {
      const [cos, sin, x, y] = transforms.subarray(i, i + 4), [l, t, r, b] = rects.subarray(i, i + 4);
      this.save();
      this.apply([cos, sin, -sin, cos, x, y]);
      this.picture(image, [l, t, r, b], [0, 0, r - l, b - t], paint, true, 'low');
      this.restore();
    }
  }
  /// Coloured triangles: nothing in the app or in what it is built from here
  /// draws any.
  drawVertices() {}

  drawParagraph(paragraph, x, y) { paragraph.paint(this, x, y); }
  drawPicture(picture) {
    if (this.quickReject(picture.bounds)) return;
    const depth = this.save();
    for (const [draw, ...given] of picture.steps) draw.apply(this, given);
    this.restoreToCount(depth);
  }
}

const asStroke = (paint) => paint.stroked ? paint
  : Object.assign(new Paint(), paint, { style: PaintStyle.Stroke });
const boxOf = (points) => {
  let l = Infinity, t = Infinity, r = -Infinity, b = -Infinity;
  for (let i = 0; i + 1 < points.length; i += 2) {
    l = Math.min(l, points[i]); r = Math.max(r, points[i]);
    t = Math.min(t, points[i + 1]); b = Math.max(b, points[i + 1]);
  }
  return [l, t, r, b];
};

/// What was drawn, step by step, and the box it lies in.
class Picture extends Native {
  constructor(steps, bounds) { super(); this.steps = steps; this.bounds = bounds; }
  cullRect() { return new Float32Array(this.bounds); }
  approximateBytesUsed() { return this.steps.length * 80; }
}

class Recording extends Tracked {
  constructor(bounds) {
    super(Array.from(bounds));
    this.steps = [];
    this.bounds = [0, 0, 0, 0];
  }
  /// Something is drawn in [box], as far as [paint] reaches past it.
  mark(box, paint) {
    if (paint) {
      box = grow(box, paint.reach + (paint.stroked && !paint.width ? 1 / (scaleOf(this.m) || 1) : 0));
      if (paint.imageFilter) box = paint.imageFilter.reach(box);
    }
    this.bounds = join(this.bounds, meet(this.clip, mapBox(this.m, box)));
  }
  everywhere() { this.bounds = join(this.bounds, this.clip); }
}
// Every call is kept as it came, and says where it draws. Flutter makes the
// lists it hands over anew each time, but for the points of drawPoints.
const COVERS = {
  save: null, restore: null, translate: null, scale: null, skew: null, rotate: null, concat: null,
  clipRect(rect, op) { this.narrow(rect, op); },
  clipRRect(rrect, op) { this.narrow(rrect, op); },
  clipPath(path, op) { this.narrow(path.bounds(), op); },
  saveLayer(paint, bounds, backdrop) {
    if (backdrop || paint?.imageFilter) this.everywhere();
    return this.stack.push({ m: this.m, clip: this.clip });
  },
  clear() { this.everywhere(); },
  drawPaint() { this.everywhere(); },
  drawColorInt() { this.everywhere(); },
  drawVertices() {},
  drawAtlas() { this.everywhere(); },
  drawRect(rect, paint) { this.mark(rect, paint); },
  drawRRect(rrect, paint) { this.mark(rrect, paint); },
  drawDRRect(outer, inner, paint) { this.mark(outer, paint); },
  drawOval(rect, paint) { this.mark(rect, paint); },
  drawCircle(x, y, r, paint) { this.mark([x - r, y - r, x + r, y + r], paint); },
  drawArc(oval, start, sweep, pie, paint) { this.mark(oval, paint); },
  drawPath(path, paint) { this.mark(path.bounds(), paint); },
  drawLine(x0, y0, x1, y1, paint) { this.mark(boxOf([x0, y0, x1, y1]), asStroke(paint)); },
  drawPoints(mode, points, paint) { this.mark(boxOf(points), asStroke(paint)); },
  drawShadow(path, plane) { this.mark(grow(path.bounds(), 3 * plane[2] + 1)); },
  drawImageOptions(image, x, y, filter, mipmap, paint) { this.mark([x, y, x + image.w, y + image.h], paint); },
  drawImageCubic(image, x, y, b, c, paint) { this.mark([x, y, x + image.w, y + image.h], paint); },
  drawImageRectOptions(image, src, dst, filter, mipmap, paint) { this.mark(dst, paint); },
  drawImageRectCubic(image, src, dst, b, c, paint) { this.mark(dst, paint); },
  drawImageNine(image, center, dst, filter, paint) { this.mark(dst, paint); },
  drawParagraph(paragraph, x, y) { this.mark(paragraph.ink(x, y)); },
  drawPicture(picture) { this.mark(picture.bounds); },
};
for (const [name, covers] of Object.entries(COVERS)) {
  const run = covers ?? Tracked.prototype[name];
  Recording.prototype[name] = function (...given) {
    if (name === 'drawPoints') given[1] = given[1].slice();
    this.steps.push([Canvas.prototype[name], ...given]);
    return run.apply(this, given);
  };
}

export class PictureRecorder extends Native {
  beginRecording(bounds) { return this.recording = new Recording(bounds); }
  finishRecordingAsPicture() {
    this.recording.restoreToCount(1);
    const { steps, bounds } = this.recording;
    return new Picture(steps, bounds);
  }
}
