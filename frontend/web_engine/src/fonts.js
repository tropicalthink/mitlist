// The app's fonts: what their tables say about a line's height, and how wide each
// letter is.
//
// The browser draws and shapes the letters. It is asked for widths at the size
// a font is drawn in (1000 or 2048 units), where every width is a whole number
// and nothing has been rounded to a pixel, and they are scaled from there: that
// is what Skia's layout counts with, so lines break at the same words.

import { context, newCanvas } from './surface.js';

const tag = (view, at) => String.fromCharCode(...[0, 1, 2, 3].map((i) => view.getUint8(at + i)));

/// What a line needs to know about a font, in parts of its size.
const read = (bytes) => {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const tables = {};
  for (let i = 0, n = view.getUint16(4); i < n; i++) {
    const at = 12 + i * 16;
    tables[tag(view, at)] = view.getUint32(at + 8);
  }
  const { head, hhea, post, fvar, GSUB } = tables, os2 = tables['OS/2'];
  const units = view.getUint16(head + 18);
  const signed = (at) => view.getInt16(at) / units;
  // The typographic heights where the font asks for them, else the plain ones.
  const typographic = os2 && view.getUint16(os2 + 62) & 128;
  const [at, gap] = typographic ? [os2 + 68, os2 + 72] : [hhea + 4, hhea + 8];
  const font = {
    units, ascent: -signed(at), descent: -signed(at + 2), leading: signed(gap),
    underline: { thickness: signed(post + 10), position: -signed(post + 8) },
    strike: os2 ? { thickness: signed(os2 + 26), position: -signed(os2 + 28) } : { thickness: 0, position: 0 },
    weights: null, features: {},
  };
  if (fvar) {
    const first = fvar + view.getUint16(fvar + 4), size = view.getUint16(fvar + 10);
    for (let i = 0; i < view.getUint16(fvar + 8); i++) {
      const axis = first + i * size;
      if (tag(view, axis) === 'wght') font.weights = [view.getInt32(axis + 4) >> 16, view.getInt32(axis + 12) >> 16];
    }
  }
  if (GSUB) {
    const list = GSUB + view.getUint16(GSUB + 6);
    for (let i = 0; i < view.getUint16(list); i++) {
      const place = list + 2 + i * 6;
      (font.features[tag(view, place)] ??= []).push(place);
    }
  }
  return font;
};

/// A canvas cannot be told to use a font's figures of one width, so such a face
/// is the same file with that feature's name changed to one that is always on
/// (and a feature turned off gets a name nobody knows). Only one feature of a
/// name counts, so it has to be a name the font does not use yet.
const withFeatures = (font, wanted) => {
  const bytes = font.bytes.slice(), free = ['rlig', 'rclt', 'clig', 'calt'].filter((name) => !font.features[name]);
  for (const [name, on] of wanted) {
    const as = on && font.features[name] && free.shift() || 'none';
    for (const at of font.features[name] ?? []) {
      for (let i = 0; i < 4; i++) bytes[at + i] = as.charCodeAt(i);
    }
  }
  return bytes;
};

const families = new Map(); // family → the font registered under it
let made = 0;

const load = (font, bytes) => {
  const name = 'e' + made++;
  // One file holds every weight; asked for one outside it, the nearest is used
  // and nothing is made bold or slanted that the font does not have.
  const [least, most] = font.weights ?? [1, 1000];
  const face = new FontFace(name, bytes, { weight: `${least} ${most}` });
  // From memory it is there at once, in every browser.
  document.fonts.add(face);
  return name;
};

/// Flutter hands over all fonts again whenever one is added. A second one for a
/// family takes the place of the first (a first visit begins with cuts of them);
/// what was laid out with that keeps it until it is laid out again.
export const register = (bytes, family) => {
  const seen = families.get(family)?.seen ?? new Set();
  if (seen.has(bytes.byteLength)) return;
  const font = read(bytes);
  font.seen = seen.add(bytes.byteLength);
  font.bytes = bytes;
  font.name = load(font, bytes);
  font.variants = {};
  families.set(family, font);
  faces.clear();
  generation_++;
};

/// Counts up whenever fonts were added: what was measured before may be wrong.
let generation_ = 0;
export const generation = () => generation_;

const faces = new Map();
let measuring = null, measuringIn = null;

/// One font at one weight, with the ones that follow for letters it lacks.
class Face {
  constructor(names, weight, features) {
    const fonts = names.map((name) => families.get(name)).filter(Boolean);
    if (!fonts.length) fonts.push(families.get('Roboto') ?? families.values().next().value);
    this.font = fonts[0];
    const wanted = Object.entries(features).filter(([name]) => fonts.some((font) => font.features[name]));
    const list = fonts.map((font) => {
      if (!wanted.length) return font.name;
      const key = wanted.flat().join();
      return font.variants[key] ??= load(font, withFeatures(font, wanted));
    });
    // Then whatever this device writes the rest of the world's scripts and
    // emoji with.
    this.rest = `px ${list.join()},system-ui,sans-serif`;
    this.weight = weight;
    this.widths = new Map();
    this.kerns = new Map();
    this.odd = new Map();
    this.styles = new Map();
  }
  /// How a canvas is told to write with it.
  at(size) {
    let style = this.styles.get(size);
    if (!style) {
      if (this.styles.size > 200) this.styles.clear();
      this.styles.set(size, style = `${this.weight} ${size}${this.rest}`);
    }
    return style;
  }
  measure(text) {
    measuring ??= context(newCanvas(1, 1));
    if (measuringIn !== this) { measuring.font = this.at(this.font.units); measuringIn = this; }
    return measuring.measureText(text).width / this.font.units;
  }
  width(text) {
    let w = this.widths.get(text);
    if (w === undefined) {
      if (this.widths.size > 5000) this.widths.clear();
      this.widths.set(text, w = this.measure(text));
    }
    return w;
  }
  /// How much closer (or further apart) two letters stand than their widths say.
  kern(a, b) {
    const pair = a + b;
    let k = this.kerns.get(pair);
    if (k === undefined) {
      if (this.kerns.size > 5000) this.kerns.clear();
      this.kerns.set(pair, k = this.measure(pair) - this.width(a) - this.width(b));
    }
    return k;
  }
  /// What the widths of [letters] (a word in pieces) and how pairs of them stand
  /// leave out: signs a font joins or moves when they meet ("->", the colon in
  /// 12:30), and scripts whose letters change shape. Null where nothing.
  special(word, letters) {
    let found = this.odd.get(word);
    if (found === undefined) {
      const sums = [];
      letters.reduce((sum, letter, i) =>
        sums[i] = sum + this.width(letter) + (i ? this.kern(letters[i - 1], letter) : 0), 0);
      found = null;
      if (Math.abs(sums[sums.length - 1] - this.measure(word)) > 1e-3) {
        let before = 0, text = '';
        found = letters.map((letter, i) => {
          const off = this.measure(text += letter) - sums[i], more = off - before;
          before = off;
          return more;
        });
        // A pair that does not close up in this word after all ("-V" in "t-V").
        for (let i = 1; i < letters.length; i++) {
          const kern = this.kern(letters[i - 1], letters[i]);
          if (kern && Math.abs(found[i] + kern) < 1e-3) { found[i - 1] += found[i]; found[i] = 0; }
        }
        // Two letters with a sign nobody sees between them still stand as a pair.
        for (let i = 1; i < letters.length - 1; i++) {
          if (UNSEEN.test(letters[i])) { found[i - 1] += found[i + 1]; found[i + 1] = 0; }
        }
      }
      if (this.odd.size > 2000) this.odd.clear();
      this.odd.set(word, found);
    }
    return found;
  }
}
const UNSEEN = /^[\u{ad}\u{200b}-\u{200f}\u{2060}]$/u;

export const faceFor = (names, weight, features) => {
  const key = names + '|' + weight + '|' + Object.entries(features);
  let face = faces.get(key);
  if (!face) faces.set(key, face = new Face(names, weight, features));
  return face;
};
