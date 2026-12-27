// Canvases: the ones on the page, the ones kept aside for layers, and pictures
// made from them.

import { AlphaType, ColorType } from './enums.js';
import { Canvas } from './canvas.js';
import { Native } from './native.js';

/// A canvas nobody sees.
export const newCanvas = (width, height) => {
  if (typeof OffscreenCanvas === 'function') return new OffscreenCanvas(width, height);
  const canvas = document.createElement('canvas');
  canvas.width = width; canvas.height = height;
  return canvas;
};

/// The 2D context of [canvas], set to write text the way the app lays it out:
/// letters where they belong rather than on whole pixels, kerned, left to right
/// unless a run says otherwise. Resizing a canvas forgets it.
export const context = (canvas, options) => {
  const ctx = canvas.getContext('2d', options);
  ctx.textRendering = 'geometricPrecision';
  ctx.fontKerning = 'normal';
  ctx.direction = 'ltr';
  ctx.textAlign = 'left';
  return ctx;
};

let scratch_ = null;
/// A context of one pixel, to measure and to ask.
export const scratch = () => scratch_ ??= context(newCanvas(1, 1), { willReadFrequently: true });

// Layers come and go with every frame of a fade: a few canvases are kept, and
// let go when nothing has needed one for a while.
const spare = [];
let emptied = 0;
export const takeLayer = (width, height) => {
  const w = Math.ceil(width / 64) * 64, h = Math.ceil(height / 64) * 64;
  const i = spare.findIndex((ctx) => ctx.canvas.width === w && ctx.canvas.height === h);
  if (i < 0) return context(newCanvas(w, h));
  const [ctx] = spare.splice(i, 1);
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.clearRect(0, 0, w, h);
  return ctx;
};
export const giveBack = (ctx) => {
  spare.push(ctx);
  if (spare.length > 4) spare.shift();
  clearTimeout(emptied);
  emptied = setTimeout(() => { spare.length = 0; }, 3000);
};

const PNG = 'data:image/png;base64,';

/// A picture. What it was made from is kept as it is and never drawn on again;
/// the browser lets go of it with the last picture that draws it.
export class Image extends Native {
  constructor(source, width, height) {
    super();
    this.source = source; this.w = width; this.h = height;
  }
  width() { return this.w; }
  height() { return this.h; }
  isAliasOf(other) { return this.source === other.source; }
  /// The picture on a canvas of its own, to read it.
  drawn(canvas = newCanvas(this.w, this.h)) {
    const ctx = canvas.getContext('2d', { willReadFrequently: true });
    ctx.drawImage(this.source, 0, 0);
    return ctx;
  }
  readPixels(x, y, info) {
    const { data } = this.drawn().getImageData(x, y, info.width, info.height);
    const bytes = new Uint8Array(data.buffer);
    if (info.alphaType === AlphaType.Premul) {
      for (let i = 0; i < bytes.length; i += 4) {
        const a = bytes[i + 3];
        if (a === 255) continue;
        for (let k = 0; k < 3; k++) bytes[i + k] = Math.round(bytes[i + k] * a / 255);
      }
    }
    return bytes;
  }
  /// The picture as a PNG file. Asked for at once, which only a canvas of the
  /// page can answer.
  encodeToBytes() {
    const canvas = document.createElement('canvas');
    canvas.width = this.w; canvas.height = this.h;
    this.drawn(canvas);
    const text = atob(canvas.toDataURL('image/png').slice(PNG.length));
    return Uint8Array.from(text, (c) => c.charCodeAt(0));
  }
}

const copyOf = (source, width, height) => {
  const canvas = newCanvas(width, height);
  canvas.getContext('2d').drawImage(source, 0, 0);
  return new Image(canvas, width, height);
};

export const imageFromSource = (source) => {
  const width = source.displayWidth ?? source.naturalWidth ?? source.width;
  const height = source.displayHeight ?? source.naturalHeight ?? source.height;
  // A canvas is made for this and left alone; a bitmap or a video frame is
  // closed by whoever made it, maybe while a picture still shows it.
  return source.getContext ? new Image(source, width, height) : copyOf(source, width, height);
};

export const imageFromPixels = ({ width, height, alphaType, colorType }, pixels, bytesPerRow) => {
  const data = new ImageData(width, height), out = data.data;
  const swap = colorType === ColorType.BGRA_8888 ? 2 : 0;
  for (let y = 0, o = 0; y < height; y++) {
    for (let i = y * bytesPerRow, end = i + width * 4; i < end; i += 4, o += 4) {
      const a = colorType === ColorType.RGB_888x ? 255 : pixels[i + 3];
      const k = alphaType === AlphaType.Premul && a ? 255 / a : 1;
      out[o] = pixels[i + swap] * k; out[o + 1] = pixels[i + 1] * k;
      out[o + 2] = pixels[i + 2 - swap] * k; out[o + 3] = a;
    }
  }
  const canvas = newCanvas(width, height);
  canvas.getContext('2d').putImageData(data, 0, 0);
  return new Image(canvas, width, height);
};

export class Surface extends Native {
  constructor(canvas) {
    super();
    this.canvas = canvas;
    this.target = new Canvas(context(canvas), canvas.width, canvas.height);
  }
  getCanvas() { return this.target; }
  flush() {}
  width() { return this.canvas.width; }
  height() { return this.canvas.height; }
  dispose() {}
  makeImageSnapshot() { return copyOf(this.canvas, this.canvas.width, this.canvas.height); }
}
