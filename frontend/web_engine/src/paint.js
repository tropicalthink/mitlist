// How a shape is painted: its colour, or a gradient or picture, and what is done
// to it on the way.

import { BlendMode, BlurStyle, PaintStyle, StrokeCap, StrokeJoin } from './enums.js';
import { Native } from './native.js';

export class Paint extends Native {
  constructor() {
    super();
    this.color = 0xff000000;
    this.style = PaintStyle.Fill;
    this.width = 1;
    this.cap = StrokeCap.Butt;
    this.join = StrokeJoin.Miter;
    this.miter = 4;
    this.blend = BlendMode.SrcOver;
    this.shader = this.maskFilter = this.colorFilter = this.imageFilter = null;
  }
  setColorInt(color) { this.color = color >>> 0; }
  setStyle(style) { this.style = style; }
  setStrokeWidth(width) { this.width = width; }
  setStrokeCap(cap) { this.cap = cap; }
  setStrokeJoin(join) { this.join = join; }
  setStrokeMiter(miter) { this.miter = miter; }
  setBlendMode(mode) { this.blend = mode; }
  setShader(shader) { this.shader = shader; }
  setMaskFilter(filter) { this.maskFilter = filter; }
  setColorFilter(filter) { this.colorFilter = filter; }
  setImageFilter(filter) { this.imageFilter = filter; }
  // A canvas smooths every edge and dithers as it likes.
  setAntiAlias() {}
  setDither() {}
  // Flutter makes a paint for one drawing and lets go of it right after; a
  // recording keeps it, so letting go does nothing.

  get alpha() { return (this.color >>> 24) / 255; }
  get stroked() { return this.style === PaintStyle.Stroke; }
  /// Whether a plain fill or stroke in one colour says it all.
  get plain() {
    return !this.shader && !this.maskFilter && !this.colorFilter && !this.imageFilter &&
      this.blend === BlendMode.SrcOver;
  }
  /// How far the paint reaches past the shape's own edge.
  get reach() {
    let by = 0;
    if (this.stroked) {
      by = this.width / 2 || 1;
      if (this.join === StrokeJoin.Miter) by *= Math.max(1, this.miter);
      else if (this.cap === StrokeCap.Square) by *= 1.5;
    }
    if (this.maskFilter) by += this.maskFilter.sigma * 3;
    return by;
  }
}

const hex = Array.from({ length: 256 }, (_, i) => i.toString(16).padStart(2, '0'));
const written = new Map();
/// A colour as Flutter counts it (0xAARRGGBB) in the page's own writing.
export const css = (color) => {
  let text = written.get(color);
  if (!text) {
    if (written.size > 2000) written.clear();
    text = '#' + hex[color >>> 16 & 255] + hex[color >>> 8 & 255] + hex[color & 255] + hex[color >>> 24];
    written.set(color, text);
  }
  return text;
};
/// The same from four parts of 0 to 1, red first, as CanvasKit counts them.
export const pack = (c) => {
  const part = (v) => Math.round(Math.min(1, Math.max(0, v)) * 255);
  return (part(c[3] ?? 1) << 24 | part(c[0]) << 16 | part(c[1]) << 8 | part(c[2])) >>> 0;
};
export const unpack = (color) => [
  (color >>> 16 & 255) / 255, (color >>> 8 & 255) / 255, (color & 255) / 255, (color >>> 24) / 255];

/// What a canvas calls each way of laying one colour over another.
const OPERATIONS = {
  Clear: 'destination-out', Src: 'copy', Dst: 'destination-over', SrcOver: 'source-over',
  DstOver: 'destination-over', SrcIn: 'source-in', DstIn: 'destination-in', SrcOut: 'source-out',
  DstOut: 'destination-out', SrcATop: 'source-atop', DstATop: 'destination-atop', Xor: 'xor',
  Plus: 'lighter', Modulate: 'multiply', ColorDodge: 'color-dodge', ColorBurn: 'color-burn',
  HardLight: 'hard-light', SoftLight: 'soft-light',
};
export const operation = (mode) => OPERATIONS[mode.name] ?? mode.name.toLowerCase();

/// The ones that also change what lies outside the shape on a canvas, where
/// Skia only touches the shape.
export const reachesOutside = (mode) =>
  /^(Src|SrcIn|DstIn|SrcOut|DstATop)$/.test(mode.name);

export class MaskFilter extends Native {
  constructor(style, sigma, respectsScale) {
    super();
    this.style = style; this.sigma = sigma; this.respectsScale = respectsScale;
  }
  static MakeBlur(style, sigma, respectsScale = true) {
    return sigma > 0 ? new MaskFilter(style ?? BlurStyle.Normal, sigma, respectsScale) : null;
  }
}
