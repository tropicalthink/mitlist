// mitlist's own drawing engine for the web: what Flutter calls CanvasKit, drawn
// with the browser's canvas and written with the browser's text instead of a
// megabyte and a half of WebAssembly. README.md says how it is put together and
// what it leaves out.

import { animatedImage } from './animated.js';
import * as names from './enums.js';
import { PictureRecorder } from './canvas.js';
import { ColorFilter, ImageFilter } from './filters.js';
import { register } from './fonts.js';
import { Native } from './native.js';
import { MaskFilter, Paint } from './paint.js';
import { Paragraph, ParagraphBuilder, paragraphStyle, TextStyle } from './paragraph.js';
import { combine, ContourMeasureIter, Path } from './path.js';
import { RuntimeEffect } from './runtime.js';
import { ImageShader, Shader } from './shaders.js';
import { computeTonalColors } from './shadow.js';
import { Image, imageFromPixels, imageFromSource, newCanvas, Surface } from './surface.js';

Path.MakeFromOp = combine;

Image.prototype.makeShaderOptions = function (x, y, filter, mipmap, rows) {
  return new ImageShader(this, x, y, filter !== names.FilterMode.Nearest || mipmap !== names.MipmapMode.None, rows);
};
Image.prototype.makeShaderCubic = function (x, y, b, c, rows) { return new ImageShader(this, x, y, true, rows); };

// Memory of its own, which WebAssembly needs and this does not.
const Malloc = (Kind, length) => Object.assign(new Kind(length), {
  toTypedArray() { return this; },
});

class Typeface extends Native {
  constructor(bytes) { super(); this.bytes = bytes; }
  static MakeFreeTypeFaceFromData(buffer) { return new Typeface(new Uint8Array(buffer)); }
  getFamilyName() { return null; }
}
/// Asked which letters a font lacks: none, as the browser finds a font for them.
class Font extends Native {
  getGlyphIDs(text) { return new Uint16Array(Array.from(text).length).fill(1); }
  getGlyphBounds() { return new Float32Array(4); }
}
class TypefaceFontProvider extends Native {
  static Make() { return new TypefaceFontProvider(); }
  registerFont(bytes, family) { register(bytes, family); }
}
class FontCollection extends Native {
  static Make() { return new FontCollection(); }
  setDefaultFontManager() {}
  enableFontFallback() {}
}

export const engine = {
  ...names,
  ColorFilter, ContourMeasureIter, Font, FontCollection, ImageFilter, MaskFilter, Paint, Paragraph,
  ParagraphBuilder, Path, PathBuilder: Path, PictureRecorder, RuntimeEffect, Shader, Surface, Typeface,
  TypefaceFontProvider,
  ColorSpace: { SRGB: {} },
  Malloc, Free() {},
  ParagraphStyle: paragraphStyle,
  TextStyle: (given) => new TextStyle(given),
  computeTonalColors,
  MakeSWCanvasSurface: (canvas) => new Surface(canvas),
  MakeSurface: (width, height) => new Surface(newCanvas(width, height)),
  MakeAnimatedImageFromEncoded: animatedImage,
  MakeImage: imageFromPixels,
  MakeImageFromCanvasImageSource: imageFromSource,
};
