// Paragraphs: text in one or more styles, broken into lines, placed, measured and
// drawn. The rules for where a line ends, how high it is and where a finger
// lands are SkParagraph's (TextWrapper.cpp, TextLine.cpp, Run.cpp), which is what
// the app is laid out with everywhere else; test/engine holds the two together.

import {
  Affinity, DecorationStyle, LineThroughDecoration, OverlineDecoration, PlaceholderAlignment,
  RectHeightStyle, TextAlign, TextBaseline, TextDirection, TextHeightBehavior,
  UnderlineDecoration,
} from './enums.js';
import { hasRight, levels, visualOrder } from './bidi.js';
import { HARD, isHeldSpace, isSpace, letterStarts, lineBreaks, wordAround } from './breaks.js';
import { faceFor, generation } from './fonts.js';
import { Native } from './native.js';
import { css, pack } from './paint.js';
import { setFill } from './shaders.js';

const f32 = Math.fround;

/// How high a font stands over and under the line it is written on, both counted
/// away from it. [rawUp] and [rawDown] are the font's own, without the style's
/// line height.
class Heights {
  constructor(up, down, rawUp = up, rawDown = down) {
    this.up = up; this.down = down; this.rawUp = rawUp; this.rawDown = rawDown;
  }
  copy() { return new Heights(this.up, this.down, this.rawUp, this.rawDown); }
  add(other) {
    this.up = Math.max(this.up, other.up); this.down = Math.max(this.down, other.down);
    this.rawUp = Math.max(this.rawUp, other.rawUp); this.rawDown = Math.max(this.rawDown, other.rawDown);
  }
  get height() { return Math.round(this.down + this.up); }
}
const NOTHING = -1e9;
const noHeights = () => new Heights(NOTHING, NOTHING);

/// A font's heights at [size], and with a line height of [times] that size.
const heightsOf = (font, size, times, evenly) => {
  const rawUp = f32(f32(font.ascent) * -size), rawDown = f32(f32(font.descent) * size);
  const leading = f32(f32(font.leading) * size);
  let up = f32(rawUp + leading * 0.5), down = f32(rawDown + leading * 0.5);
  if (times) {
    const wanted = f32(f32(times) * size), own = f32(down + up);
    if (evenly) {
      const extra = f32(f32(wanted - own) / 2);
      up = f32(up + extra); down = f32(down + extra);
    } else {
      const k = f32(wanted / own);
      up = f32(up * k); down = f32(down * k);
    }
  }
  return new Heights(up, down, rawUp, rawDown);
};

/// One style of writing. Flutter sends every setting each time.
export class TextStyle {
  constructor(given) {
    const { fontStyle, fontVariations, fontFeatures, shadows } = given;
    this.families = given.fontFamilies ?? [];
    this.size = given.fontSize ?? 14;
    this.weight = fontVariations?.find((v) => v.axis === 'wght')?.value ?? fontStyle?.weight?.value ?? 400;
    // Our fonts have no slanted letters: the upright ones are leaned over.
    this.slanted = fontStyle?.slant?.value > 0;
    this.features = Object.fromEntries((fontFeatures ?? []).map(({ name, value }) => [name, value]));
    this.letterSpacing = given.letterSpacing ?? 0;
    this.wordSpacing = given.wordSpacing ?? 0;
    this.times = given.heightMultiplier ?? 0;
    this.evenly = given.halfLeading ?? false;
    this.color = given.foregroundColor ?? given.color ? pack(given.foregroundColor ?? given.color) : 0xff000000;
    this.background = given.backgroundColor ? pack(given.backgroundColor) : 0;
    // Letters come in sizes of a 64th of a pixel.
    this.drawn = Math.floor(this.size * 64) / 64;
    this.decoration = given.decoration ?? 0;
    this.decorationColor = given.decorationColor ? pack(given.decorationColor) : 0;
    this.decorationStyle = given.decorationStyle ?? DecorationStyle.Solid;
    this.decorationThickness = given.decorationThickness ?? 1;
    this.shadows = (shadows ?? []).map(({ color, offset, blurRadius }) => ({
      color: css(pack(color ?? [0, 0, 0, 1])), x: offset?.[0] ?? 0, y: offset?.[1] ?? 0, blur: blurRadius ?? 0,
    }));
    this.foreground = this.behind = null;
    this.made = -1;
  }
  painted(foreground, behind) {
    const style = Object.assign(Object.create(TextStyle.prototype), this);
    style.foreground = foreground; style.behind = behind;
    return style;
  }
  /// The font this is written in, as far as the fonts are here by now.
  get face() {
    if (this.made !== generation()) {
      this.made = generation();
      // Letters set apart are not drawn as one.
      const apart = this.letterSpacing > 0 ? { liga: 0 } : null;
      this.face_ = faceFor(this.families, this.weight, { ...this.features, ...apart });
      this.heights_ = heightsOf(this.face_.font, this.size, this.times, this.evenly);
    }
    return this.face_;
  }
  get heights() { return this.face && this.heights_; }
  /// Whether two texts next to each other are shaped as one.
  joins(other) {
    return this.face === other.face && this.size === other.size && this.letterSpacing === other.letterSpacing;
  }
}

const styleOf = (given, times) => {
  if (times == null) return given instanceof TextStyle ? given : new TextStyle(given);
  return given instanceof TextStyle ? Object.assign(Object.create(TextStyle.prototype), given, { times, made: -1 })
    : new TextStyle({ ...given, heightMultiplier: times });
};
export const paragraphStyle = (given) => ({
  align: given.textAlign ?? TextAlign.Start,
  rightToLeft: given.textDirection === TextDirection.RTL,
  behavior: given.textHeightBehavior ?? TextHeightBehavior.All,
  maxLines: given.maxLines || Infinity,
  ellipsis: given.ellipsis ?? null,
  text: styleOf(given.textStyle ?? {}, given.heightMultiplier),
  strut: given.strutStyle?.strutEnabled ? given.strutStyle : null,
});

/// The least height of every line, whatever is written on it.
const strutHeights = (strut) => {
  const size = strut.fontSize ?? 14, times = strut.heightMultiplier;
  const { font } = faceFor(strut.fontFamilies ?? [], strut.fontStyle?.weight?.value ?? 400, {});
  const plain = heightsOf(font, size, 0), { rawUp, rawDown } = plain;
  const leading = Math.max(0, strut.leading ?? 0) * size;
  let up = rawUp, down = rawDown;
  if (times != null) {
    if (strut.halfLeading) {
      const extra = (times * size - (rawUp + rawDown)) / 2;
      up += extra; down += extra;
    } else {
      const own = f32(f32(rawUp + rawDown) + f32(f32(font.leading) * size));
      const k = own ? f32(f32(f32(times) * size) / own) : times;
      up = f32(up * k); down = f32(down * k);
    }
  }
  const forced = !!strut.forceStrutHeight, half = leading / 2;
  // What a line height adds to the font's own is told apart from the leading,
  // but for a strut that is only a least and has no line height.
  const own = forced || times == null ? half : 0;
  return Object.assign(new Heights(f32(up + half), f32(down + half), rawUp + own, rawDown + own), {
    forced, plainUp: f32(up), plainDown: f32(down), half: forced ? half : 0,
  });
};

const OBJECT = '\u{fffc}';

export class ParagraphBuilder extends Native {
  constructor(style) {
    super();
    this.style = style;
    this.text = '';
    this.runs = [];
    this.styles = [style.text];
  }
  static MakeFromFontCollection(style) { return new ParagraphBuilder(style); }
  /// The app need not work out words and breaks for this engine.
  static RequiresClientICU() { return false; }
  run(text, hole) {
    const style = this.styles[this.styles.length - 1], last = this.runs[this.runs.length - 1];
    if (last && last.style === style && !last.hole && !hole) last.end += text.length;
    else this.runs.push({ start: this.text.length, end: this.text.length + text.length, style, hole });
    this.text += text;
  }
  addText(text) { if (text) this.run(text); }
  /// Room kept in the line for something that is not text.
  addPlaceholder(width, height, align, baseline, offset) {
    this.run(OBJECT, { width, height, align, baseline, offset });
  }
  pushStyle(style) { this.styles.push(style); }
  pushPaintStyle(style, foreground, behind) { this.styles.push(style.painted(foreground, behind)); }
  pop() { if (this.styles.length > 1) this.styles.pop(); }
  getText() { return this.text; }
  build() { return new Paragraph(this.style, this.text, this.runs, this.styles[this.styles.length - 1]); }
}

/// Words whose letters' widths may not simply add up (see Face.special).
const ODD = /[^\s\p{Script=Latin}\p{M}\d]|\d[xX]\d/u;
/// Letters and signs our two fonts draw as one: the caret stands at even steps
/// in them.
const JOINED = { liga: /ff(?!f)[ijl]?|f[ijl]|tt/g, calt: /<?-+>|<-+|<?=+>|<==+/g };

/// Whether a line of [width] is too long for [most]: Skia forgives what a
/// hundredth of a pixel cannot show.
const tooWide = (width, most) => {
  if (width < most - 0.25) return false;
  if (width > most + 0.25) return true;
  const steps = width < 1e4 ? 100 : width < 1e5 ? 10 : 1;
  return f32(Math.floor(f32(f32(width) * steps)) * f32(1 / steps)) > f32(most);
};

export class Paragraph extends Native {
  constructor(style, text, runs, lastStyle) {
    super();
    this.style = style;
    // A tab is a space here, as everywhere in the app.
    this.text = text.includes('\t') ? text.replaceAll('\t', ' ') : text;
    this.runs = runs;
    this.lastStyle = lastStyle;
    this.lines = [];
    this.laidOut = null;
    this.made = -1;
  }

  // The text taken apart, once: letters, their widths, and what may follow what.
  // Everything below counts in letters (as a person counts them), numbered from
  // 0; at[i] is where letter i starts in the text.

  shape() {
    const { text, runs } = this, n = text.length;
    const breaks = lineBreaks(text);
    let at = letterStarts(text);
    // A letter lies in one run: a mark in a style of its own stands alone.
    if (runs.length > 1) {
      const starts = new Set(at);
      const cut = runs.filter((run) => !starts.has(run.start));
      if (cut.length) at = [...at, ...cut.map((run) => run.start)].sort((a, b) => a - b);
    }
    const count = at.length - 1;
    this.at = at;
    this.count = count;
    const widths = this.widths = new Float64Array(count);
    const runOf = this.runOf = new Uint16Array(count);
    const space = this.space = new Uint8Array(count);
    const soft = this.soft = new Uint8Array(count); // a line may end after it
    const hard = this.hard = new Uint8Array(count); // a line ends after it
    for (let i = 0, r = 0; i < count; i++) {
      while (runs[r].end <= at[i]) r++;
      runOf[i] = r;
      const c = text[at[i]];
      space[i] = isSpace(c) ? 1 : isHeldSpace(c) ? 2 : 0;
      const after = breaks[at[i + 1]];
      if (after) soft[i] = 1;
      if (after === HARD && isSpace(c)) hard[i] = 1;
    }
    for (let i = 0; i < count;) {
      const run = runs[runOf[i]], { style } = run;
      let j = i + 1;
      if (run.hole) widths[i] = run.hole.width;
      else {
        while (j < count && (runOf[j] === runOf[i] ||
          (!runs[runOf[j]].hole && runs[runOf[j]].style.joins(style)))) j++;
        this.measure(i, j, style);
      }
      i = j;
    }
    // x[i] is where letter i starts if all stood on one line.
    const x = this.x = new Float64Array(count + 1);
    for (let i = 0; i < count; i++) x[i + 1] = x[i] + widths[i];
    this.depth = this.style.rightToLeft || hasRight(text) ? levels(text, this.style.rightToLeft) : null;
    // All in one font and without a space inside: Skia then takes the width of
    // the whole as its narrowest, whatever may be broken in it.
    this.oneWord = !/^\s|\s\S|\n/.test(text) && !this.depth && runs.every((run) => !run.hole && run.style.joins(runs[0].style));
    this.length = n;
    this.made = generation();
  }

  /// The widths of the letters from [from] to [to], all in the font of [style].
  measure(from, to, style) {
    const { text, at, widths, hard, space } = this, { face, drawn, letterSpacing, wordSpacing } = style;
    const whole = text.slice(at[from], at[to]), joined = new Map();
    if (whole.length === to - from) {
      for (const name in JOINED) {
        if (!face.font.features[name] || (name === 'liga' && letterSpacing > 0)) continue;
        for (const { 0: { length }, index } of whole.matchAll(JOINED[name])) joined.set(from + index, length);
      }
    }
    // Signs, each of one letter or of several drawn as one, and where they start.
    const signs = [], starts = [];
    for (let i = from; i < to; i += joined.get(i) ?? 1) {
      starts.push(i);
      signs.push(text.slice(at[i], at[i + (joined.get(i) ?? 1)]));
    }
    starts.push(to);
    signs.forEach((sign, k) => {
      const i = starts[k], next = starts[k + 1];
      if (hard[i]) { widths[i] = 0; return; }
      widths.fill(face.width(sign) / (next - i), i, next);
      if (k && !hard[i - 1]) widths[i - 1] += face.kern(signs[k - 1], sign);
    });
    if (ODD.test(whole)) {
      for (let k = 0; k < signs.length;) {
        let end = k;
        while (end < signs.length && !space[starts[end]]) end++;
        if (end - k > 1) {
          const word = signs.slice(k, end), joint = word.join('');
          const more = ODD.test(joint) && face.special(joint, word);
          if (more) more.forEach((w, n) => { widths[starts[k + n + 1] - 1] += w; });
        }
        k = end + 1;
      }
    }
    for (let i = from; i < to; i++) {
      widths[i] = widths[i] * drawn + (hard[i] ? 0 : letterSpacing) + (wordSpacing && space[i] ? wordSpacing : 0);
    }
  }

  // Breaking into lines.

  layout(width) {
    width = f32(width);
    if (this.made !== generation()) { this.laidOut = null; if (this.text) this.shape(); }
    if (this.laidOut === width) return;
    this.laidOut = width;
    const { style } = this;
    this.width = width;
    this.strut = style.strut ? strutHeights(style.strut) : null;
    this.lines = [];
    this.exceeded = false;
    if (!this.text) { this.layoutNothing(); return; }
    this.empty = this.emptyHeights(style.text, false);
    this.breakLines(width);
    this.placeLines(width);
  }

  /// The height of a line nothing is written on.
  emptyHeights(textStyle, alone) {
    const { behavior } = this.style;
    const heights = (textStyle.heights).copy();
    if (alone) {
      if (behavior.value & 1) heights.up = heights.rawUp;
      if (behavior.value & 2) heights.down = heights.rawDown;
    }
    return heights;
  }
  layoutNothing() {
    const heights = this.emptyHeights(this.lastStyle, true);
    this.held(heights);
    this.height = heights.height;
    this.first = heights;
    this.longest = -3.4028234663852886e38;
    this.least = this.most = 0;
  }
  /// No line is lower than the strut, and with a forced one none is higher.
  held(heights) {
    const { strut } = this;
    if (!strut) return;
    if (strut.forced) {
      Object.assign(heights, { up: strut.up, down: strut.down, rawUp: strut.rawUp, rawDown: strut.rawDown });
    } else heights.add(strut);
  }

  breakLines(width) {
    const { widths, space, soft, hard, runOf, runs, count, x, at, style, length } = this;
    const { ellipsis, maxLines, behavior } = style;
    const endless = !Number.isFinite(width), unlimited = maxLines === Infinity;
    const isHole = (i) => !!runs[runOf[i]].hole;
    const sum = (from, to) => x[to] - x[from];
    /// Without the white space at its end.
    const trimmed = (from, to) => { while (to > from && space[to - 1] === 1) to--; return x[to] - x[from]; };
    const firstRaw = behavior.value & 1, lastRaw = behavior.value & 2;

    let least = 0, most = 0, soFar = 0, y = 0, start = 0, number = 1, ended = false, heights = null;
    this.longest = 0;

    while (start < count) {
      const last = (ellipsis !== null && unlimited) || number >= maxLines;
      let shorten = ellipsis !== null && last && !endless;

      // Word by word for as long as they fit. [words] is where the words that
      // fit end, [i] the letter being looked at.
      let words = start, i = start, long = false, dropped = 0;
      ended = false;
      for (; i < count; i++) {
        if (hard[i]) { least = Math.max(least, trimmed(words, i)); words = i + 1; ended = true; break; }
        if (!tooWide(sum(start, i + 1), width)) {
          if (isHole(i)) {
            least = Math.max(least, trimmed(words, i), widths[i]);
            words = i + 1;
          } else if (soft[i]) {
            least = Math.max(least, trimmed(words, i + 1));
            words = i + 1;
          }
          continue;
        }
        if (space[i] === 1) {
          // White space may hang over the edge.
          least = Math.max(least, trimmed(words, i + 1));
          words = i + 1;
          continue;
        }
        if (isHole(i)) {
          if (i > words) { least = Math.max(least, trimmed(words, i)); words = i; }
          if (widths[i] > width && words === start) { i++; long = true; }
          break;
        }
        // How long is the word that does not fit?
        let word = sum(words, i), held = -1, shorter = 0;
        for (let j = i; j < count; j++) {
          // (Skia leaves out the letter a word ends with.)
          if (soft[j] || hard[j] || space[j] === 1 || isHole(j)) break;
          if (word > 0 && word <= width && space[j] === 2) { held = j; shorter = word; }
          word = width === 0 ? Math.max(word, widths[j]) : word + widths[j];
        }
        if (word > width) {
          if (held >= 0) {
            // Two words held together are parted before one is cut.
            if (!tooWide(sum(start, words) + shorter, width)) {
              least = Math.max(least, shorter);
              words = held + 1;
              dropped = widths[held];
            }
            i = words;
            break;
          }
          least = Math.max(least, word);
          // Too long for any line: cut where the line is full, unless hardly
          // any of it would fit after the words before it.
          if (i - words > 1 || words === start) long = true;
        }
        if (widths[i] > width) { i++; long = true; }
        break;
      }

      // The line ends after the words, or inside the last one.
      let end = words;
      if ((long || shorten || words === start) && i > words) end = i;
      if (end === start) end = start + 1;
      shorten &&= end < count;

      let text = end;
      while (text > start && space[text - 1] === 1) text--;
      let next = end;
      if (!ended) while (next < count && space[next] === 1 && !hard[next]) next++;
      let lineWidth = sum(start, text) - dropped, spread = sum(start, next) - dropped;
      if (shorten && !ended) { text = end; lineWidth = spread = sum(start, end); }

      heights = noHeights();
      for (let r = runOf[start]; r <= runOf[end - 1]; r++) if (!runs[r].hole) heights.add(runs[r].style.heights);
      if (heights.up === NOTHING) heights = this.empty.copy();
      for (let r = runOf[start]; r <= runOf[end - 1]; r++) if (runs[r].hole) this.fitHole(runs[r], heights);
      const rawTop = firstRaw && !this.lines.length, rawBottom = lastRaw && (last || (next === count && !ended));
      if (rawTop) heights.up = heights.rawUp;
      if (rawBottom) heights.down = heights.rawDown;
      this.held(heights);

      const line = {
        start, end: text, full: end, next, x: 0, y, width: lineWidth, spread, heights, hard: ended,
        shift: 0, dots: null, number: this.lines.length,
        from: at[start], textEnd: text > start ? at[text] : at[start],
        upTo: next === count ? length : ended ? at[end - 1] : at[end], nextFrom: next === count ? length : at[next],
      };
      line.upTo = Math.max(line.upTo, line.textEnd);
      this.lines.push(line);
      const wide = spread;
      if (shorten && !ended) this.shorten(line, width, ellipsis);
      const seen = line.width + (line.dots?.width ?? 0);
      this.longest = Math.max(this.longest, seen || wide);
      soFar += wide;
      most = Math.max(most, soFar);
      if (ended) soFar = 0;
      y += heights.height;
      start = next;
      if (ellipsis !== null && unlimited) { if (!ended) break; }
      else if (last) { ended = false; break; }
      number++;
    }

    // What no line has room for still says how wide the text would like to be.
    if (start < count) {
      this.exceeded = true;
      let word = 0;
      for (let i = start; i < count; i++) {
        if (hard[i]) {
          most = Math.max(most, soFar); soFar = 0;
          least = Math.max(least, word); word = 0;
        } else if (space[i] === 1) {
          soFar += widths[i];
          least = Math.max(least, word); word = 0;
        } else if (isHole(i)) {
          soFar += widths[i];
          least = Math.max(least, word, widths[i]); word = 0;
        } else {
          soFar += widths[i];
          word += widths[i];
        }
      }
      least = Math.max(least, word);
      most = Math.max(most, soFar);
    }
    if (ended && start === count) {
      // A text that ends in a line break has one more line, as high as the last.
      heights = heights.copy();
      if (lastRaw) heights.down = heights.rawDown;
      this.held(heights);
      this.lines.push({
        start: count, end: count, full: count, next: count, x: 0, y, width: 0, spread: 0, heights,
        hard: true, last: true, shift: 0, dots: null, number: this.lines.length,
        from: at[count - 1], textEnd: length, upTo: length, nextFrom: length,
      });
      y += heights.height;
    }
    this.height = y;
    this.first = this.lines[0]?.heights ?? this.empty;
    this.most = f32(most);
    this.least = f32(least);
    if (this.oneWord && this.lines.length === 1 && most <= width) {
      this.least = this.most;
    } else {
      this.lines[0].rawTop = !!firstRaw;
      this.lines[this.lines.length - 1].rawBottom = !!lastRaw;
    }
    if (maxLines === 1 || (unlimited && ellipsis !== null) || this.least > this.most) this.least = this.most;
    this.longest = f32(this.longest);
  }

  /// Room for something that is not text, where its alignment puts it.
  fitHole({ hole, style }, heights) {
    const { height, align, baseline, offset } = hole;
    const own = heightsOf(style.face.font, style.size, 0);
    const shift = baseline === TextBaseline.Ideographic ? heights.down / 2 : 0;
    let up, down;
    if (align === PlaceholderAlignment.Baseline) { up = offset - shift; down = shift + height - offset; }
    else if (align === PlaceholderAlignment.AboveBaseline) { up = height - shift; down = shift; }
    else if (align === PlaceholderAlignment.BelowBaseline) { up = -shift; down = shift + height; }
    else if (align === PlaceholderAlignment.Top) { up = own.rawUp; down = height - up; }
    else if (align === PlaceholderAlignment.Bottom) { down = own.rawDown; up = height - down; }
    else { const middle = (own.rawUp - own.rawDown) / 2; down = height / 2 - middle; up = height / 2 + middle; }
    hole.up = f32(up); hole.down = f32(down);
    heights.add(new Heights(hole.up, hole.down));
  }

  /// Letters taken off the end of [line] until the dots fit.
  shorten(line, width, ellipsis) {
    const { runs, runOf, at, x } = this, { start } = line;
    const make = (style) => ({ text: ellipsis, style, width: style.face.width(ellipsis) * style.drawn });
    let i = line.full, dots = null, of = null;
    for (; i > start; i--) {
      const { style } = runs[runOf[i - 1]];
      if (of !== style) { of = style; dots = make(style); }
      if (dots.width <= width && x[i] - x[start] + dots.width <= width) break;
    }
    if (i === start) dots = null;
    line.dots = dots;
    line.width = line.spread = x[i] - x[start];
    line.end = line.full = i;
    line.cut = true;
    line.textEnd = line.upTo = line.nextFrom = at[i];
  }

  placeLines(width) {
    const { align, rightToLeft } = this.style;
    const right = align === TextAlign.Right || align === (rightToLeft ? TextAlign.Start : TextAlign.End) ||
      (align === TextAlign.Justify && rightToLeft);
    const center = align === TextAlign.Center;
    if (!Number.isFinite(width) && (right || center)) { this.lines = []; return; }
    for (const line of this.lines) {
      line.shift = this.runs[this.runOf[Math.min(line.start, this.count - 1)]].style.letterSpacing / 2;
      const room = width - line.width - (line.dots?.width ?? 0);
      if (room > 0 && right) line.shift = room;
      if (room > 0 && center) line.shift = room / 2;
      line.pieces = null;
    }
  }

  /// The parts of [line] that are of one run and one direction, from the left:
  /// {from, to} in letters, {x, width}, and whether it runs right to left.
  piecesOf(line) {
    if (line.pieces) return line.pieces;
    const { runOf, runs, x, depth, at } = this;
    let pieces = [];
    const depthOf = (i) => depth ? depth[at[i]] : 0;
    const until = line.cut ? line.end : line.next;
    for (let i = line.start; i < until;) {
      let j = i + 1;
      const d = depthOf(i);
      while (j < until && runOf[j] === runOf[i] && depthOf(j) === d) j++;
      pieces.push({ from: i, to: j, run: runs[runOf[i]], depth: d, right: d % 2 === 1, width: x[j] - x[i], x: 0 });
      i = j;
    }
    if (line.dots) {
      pieces.push({ from: line.end, to: line.end, dots: line.dots, run: { style: line.dots.style }, depth: pieces[pieces.length - 1]?.depth ?? 0, right: false, width: line.dots.width, x: 0 });
    }
    if (depth && pieces.length) pieces = visualOrder(pieces.map((p) => p.depth)).map((i) => pieces[i]);
    if (!pieces.length) {
      pieces.push({ from: line.start, to: line.start, run: runs[runs.length - 1], depth: 0, right: this.style.rightToLeft, width: 0, x: 0 });
    }
    // White space at the end of a line that runs to the left hangs out there.
    const [first] = pieces;
    let from = first?.right && !first.dots && first.to > line.end ? x[Math.max(line.end, first.from)] - x[first.to] : 0;
    for (const piece of pieces) { piece.x = from; from += piece.width; }
    return line.pieces = pieces;
  }
  /// Where letter [i] of [piece] starts and ends, from the left of the line.
  spanOf(piece, i, j = i + 1) {
    const { x } = this;
    return piece.right ? [piece.x + x[piece.to] - x[j], piece.x + x[piece.to] - x[i]]
      : [piece.x + x[i] - x[piece.from], piece.x + x[j] - x[piece.from]];
  }

  // Drawing.

  /// What the text covers when drawn at (x, y), with room for what hangs over.
  ink(x, y) {
    let over = 0, right = 0, left = 0;
    for (const { style } of this.runs) over = Math.max(over, style.size);
    for (const line of this.lines) {
      left = Math.min(left, line.shift - (line.spread - line.width));
      right = Math.max(right, line.shift + line.spread + (line.dots?.width ?? 0));
    }
    return [x + left - over, y - over, x + right + over, y + (this.height ?? 0) + over];
  }

  paint(canvas, x, y) {
    const { ctx, m, clip } = canvas;
    let font = '', spacing = 0;
    for (const line of this.lines) {
      const left = x + line.shift, top = y + line.y;
      // Letters stand on whole pixels, counted from the top of the text.
      const base = top + Math.floor(line.heights.up + 0.5);
      const pieces = this.piecesOf(line).filter((piece) => !piece.run.hole && (piece.from < line.end || piece.dots));
      for (const piece of pieces) {
        const { style } = piece.run;
        if (!style.behind && !style.background) continue;
        const { up, down, rawUp, rawDown } = style.heights, on = top + line.heights.height - line.heights.down;
        const rect = [left + piece.x, on - (line.rawTop ? rawUp : up), left + piece.x + piece.width, on + (line.rawBottom ? rawDown : down)];
        if (style.behind) { if (style.behind.color >>> 24 || style.behind.shader) canvas.drawRect(rect, style.behind); }
        else { ctx.fillStyle = css(style.background); ctx.fillRect(rect[0], rect[1], rect[2] - rect[0], rect[3] - rect[1]); }
      }
      for (const piece of pieces) {
        const { style } = piece.run, wanted = style.face.at(style.drawn);
        const to = Math.min(piece.to, Math.max(line.end, piece.from));
        const text = piece.dots ? piece.dots.text : this.text.slice(this.at[piece.from], this.at[to]);
        if (font !== wanted) ctx.font = font = wanted;
        const at = left + piece.x + (piece.right && !piece.dots ? this.x[piece.to] - this.x[to] : 0);
        if (piece.right) ctx.direction = 'rtl';
        const write = (dx, dy) => this.write(ctx, text, at + dx, base + dy, piece, to);
        for (const shadow of style.shadows) {
          ctx.save();
          // The browser's shadow, of letters drawn out of sight.
          const far = 20000;
          ctx.shadowColor = shadow.color;
          ctx.shadowBlur = shadow.blur * Math.hypot(m[0], m[1]);
          ctx.shadowOffsetX = far;
          ctx.setTransform(m[0], m[1], m[2], m[3], m[4] - far, m[5]);
          ctx.fillStyle = '#000';
          write(shadow.x, shadow.y);
          ctx.restore();
        }
        if (style.foreground) {
          ctx.save();
          const { stroked } = style.foreground;
          const own = setFill(ctx, m, style.foreground, [left + piece.x, base - style.heights.up, left + piece.x + piece.width, base + style.heights.down], clip);
          if (stroked) ctx.lineWidth = style.foreground.width;
          if (!own) this.write(ctx, text, at, base, piece, to, stroked);
          else {
            // A gradient with a transform of its own turns with it, not the text.
            ctx.transform(...own);
            this.write(ctx, text, at, base, piece, to, stroked);
          }
          ctx.restore();
        } else {
          ctx.fillStyle = css(style.color);
          write(0, 0);
        }
        if (piece.right) ctx.direction = 'ltr';
      }
      for (const piece of pieces) if (piece.run.style.decoration) this.decorate(ctx, piece, line, left, top + line.heights.height - line.heights.down);
    }
  }

  /// Puts [text] on the canvas, letter by letter where the browser cannot space
  /// letters itself.
  write(ctx, text, x, y, piece, to, stroked) {
    const { letterSpacing, slanted } = piece.run.style;
    const put = (text, x) => {
      if (slanted) { ctx.save(); ctx.transform(1, 0, -0.25, 1, y / 4, 0); }
      if (stroked) ctx.strokeText(text, x, y); else ctx.fillText(text, x, y);
      if (slanted) ctx.restore();
    };
    if (!letterSpacing || piece.dots) { put(text, x); return; }
    if ('letterSpacing' in ctx) {
      ctx.letterSpacing = letterSpacing + 'px';
      put(text, x);
      ctx.letterSpacing = '0px';
      return;
    }
    for (let i = piece.from; i < to; i++) {
      put(this.text.slice(this.at[i], this.at[i + 1]), x + (piece.right ? this.x[to] - this.x[i + 1] : this.x[i] - this.x[piece.from]));
    }
  }

  decorate(ctx, piece, line, left, base) {
    const { style } = piece.run, { decoration, decorationStyle: kind, size } = style, { font } = style.face;
    const color = css(style.decorationColor || (style.foreground?.color ?? style.color));
    const { underline, strike } = font;
    const own = decoration === LineThroughDecoration && strike.thickness > 0 ? strike.thickness : underline.thickness;
    const thick = (own > 0 ? own * size : size / 14) * style.decorationThickness;
    const from = left + piece.x, width = this.x[Math.min(piece.to, Math.max(line.end, piece.from))] - this.x[piece.from] || piece.width;
    // (These stand on the line as it was worked out, not on a whole pixel.)
    const middle = [
      [UnderlineDecoration, base + (underline.position > 0 ? underline.position * size : thick)],
      [OverlineDecoration, base - style.heights.up],
      [LineThroughDecoration, base + (strike.position ? strike.position * size : -size / 4)],
    ];
    ctx.save();
    ctx.fillStyle = ctx.strokeStyle = color;
    ctx.lineWidth = thick;
    for (const [is, y] of middle) {
      if (!(decoration & is)) continue;
      if (kind === DecorationStyle.Solid || kind === DecorationStyle.Double) {
        ctx.fillRect(from, y - thick / 2, width, thick);
        if (kind === DecorationStyle.Double) ctx.fillRect(from, y + 3 - thick / 2, width, thick);
        continue;
      }
      const k = size / 14;
      ctx.beginPath();
      if (kind === DecorationStyle.Wavy) {
        let at = 0, up = -1;
        ctx.moveTo(from, y);
        for (; at + thick * 2 < width; at += thick * 2, up = -up) {
          ctx.quadraticCurveTo(from + at + thick, y + up * thick, from + at + thick * 2, y);
        }
        const rest = width - at;
        ctx.quadraticCurveTo(from + at + rest / 2, y + up * rest / 2, from + width, y + up * (rest - rest * rest / (thick * 2)));
      } else {
        ctx.setLineDash(kind === DecorationStyle.Dotted ? [k, 1.5 * k] : [4 * k, 2 * k]);
        ctx.moveTo(from, y);
        ctx.lineTo(from + width, y);
      }
      ctx.stroke();
    }
    ctx.restore();
  }

  // Asking. Positions are in the text's own units, as Flutter counts.

  getHeight() { return this.height; }
  getMaxWidth() { return this.width; }
  getLongestLine() { return this.longest; }
  getMaxIntrinsicWidth() { return this.most; }
  getMinIntrinsicWidth() { return this.least; }
  getAlphabeticBaseline() { return this.first.up; }
  getIdeographicBaseline() { return f32(this.first.up + this.first.down); }
  didExceedMaxLines() { return this.exceeded; }
  getNumberOfLines() { return this.lines.length; }
  /// Whatever our fonts lack, the browser has a font for.
  unresolvedCodepoints() { return []; }

  getLineMetricsAt(i) {
    const line = this.lines[i];
    if (!line) return null;
    // The empty line after a last line break counts as high as the one before.
    const own = noHeights(), { start } = line.start < this.count ? line : this.lines[i - 1];
    for (let r = this.runOf[start]; r <= this.runOf[line.next - 1]; r++) {
      const { hole, style } = this.runs[r];
      own.add(hole ? new Heights(hole.up, hole.down) : style.heights);
    }
    return {
      startIndex: line.from, endIndex: line.upTo, endExcludingWhitespaces: line.textEnd,
      endIncludingNewline: line.nextFrom, isHardBreak: line.hard || !!line.dots || line.next === this.count,
      ascent: own.up, descent: own.down, height: line.heights.height, width: f32(line.width), left: f32(line.shift),
      baseline: line.y + line.heights.height - line.heights.down + (this.strut?.half ?? 0), lineNumber: i,
    };
  }
  getLineMetrics() { return this.lines.map((_, i) => this.getLineMetricsAt(i)); }
  getLineNumberAt(at) { return this.lines.findIndex((line) => at >= line.from && at < line.nextFrom); }

  /// The letter the text's position [at] lies in.
  letterAt(at) {
    let lo = 0, hi = this.count;
    while (lo < hi) { const mid = (lo + hi) >> 1; if (this.at[mid + 1] > at) hi = mid; else lo = mid + 1; }
    return lo;
  }

  /// (Boxes as wide as the widest line, RectWidthStyle.Max, are asked for by nobody.)
  getRectsForRange(start, end, high) {
    if (!this.text) {
      return start === 0 && end > 0 ? [{ rect: new Float32Array([0, 0, 0, this.height]), dir: this.direction }] : [];
    }
    if (start >= end || start > this.length) return [];
    // Only letters that lie wholly between the two.
    let from = this.letterAt(start), to = end >= this.length ? this.count : this.letterAt(end);
    if (from < this.count && this.at[from] < start) from++;
    const boxes = [];
    for (const line of this.lines) {
      const a = Math.max(from, line.start), b = Math.min(to, line.cut ? line.end : line.next);
      // (The empty line after a last line break is asked for by the text's end.)
      if (a < b || (line.start === this.count && start === this.length)) this.boxesOn(line, a, b, high, boxes);
    }
    return boxes.map(({ box, right }) => ({
      rect: new Float32Array(box), dir: right ? TextDirection.RTL : TextDirection.LTR,
    }));
  }
  get direction() { return this.style.rightToLeft ? TextDirection.RTL : TextDirection.LTR; }

  boxesOn(line, from, to, high, boxes) {
    const { heights } = line, first = boxes.length;
    const isLast = line.number === this.lines.length - 1;
    for (const piece of this.piecesOf(line)) {
      const a = Math.max(from, piece.from), b = Math.min(to, piece.to);
      // The dots belong to the letter they follow.
      if (piece.dots ? to < line.end || from >= line.end : a >= b && line.start < this.count) continue;
      let [l, r] = piece.dots ? [piece.x, piece.x + piece.width] : this.spanOf(piece, a, b);
      const { hole, style } = piece.run;
      const own = hole ? new Heights(hole.up, hole.down) : style.heights;
      const base = line.y + heights.height - heights.down;
      let top = base - (line.rawTop ? own.rawUp : own.up), bottom = base + (line.rawBottom ? own.rawDown : own.down);
      const more = heights.up - heights.rawUp;
      if (high === RectHeightStyle.Tight) {
        if (!hole && style.times > 0) { top = base - own.rawUp; bottom = base + own.rawDown; }
      } else if (high === RectHeightStyle.Strut) {
        const { strut } = this;
        if (strut) { top = line.y + heights.up - strut.plainUp; bottom = line.y + heights.up + strut.plainDown; }
      } else {
        top = line.y + heights.height - heights.up - heights.down; bottom = line.y + heights.height;
        const share = high === RectHeightStyle.IncludeLineSpacingTop ? 0
          : high === RectHeightStyle.IncludeLineSpacingMiddle ? 0.5 : high === RectHeightStyle.IncludeLineSpacingBottom ? 1 : 0;
        if (high !== RectHeightStyle.Max) {
          top += more * share; bottom += more * share;
          if (!line.number) top += more * (1 - share);
          if (isLast) bottom -= more * share;
        }
      }
      l += line.shift; r += line.shift;
      const before = boxes[boxes.length - 1];
      if (boxes.length > first && !hole && !before.hole && before.right === piece.right &&
        before.style.face.font === style.face.font && before.style.weight === style.weight && before.style.size === style.size && before.style.times === style.times &&
        Math.abs(before.box[1] - top) < 1e-3 && Math.abs(before.box[3] - bottom) < 1e-3 &&
        Math.abs(before.box[2] - l) < 1e-2) before.box[2] = r;
      else boxes.push({ box: [l, top, r, bottom], right: piece.right, hole, style });
    }
  }

  getRectsForPlaceholders() {
    const found = [];
    for (const line of this.lines) {
      for (const { run: { hole }, right, x, width } of this.piecesOf(line)) {
        if (!hole) continue;
        const base = line.y + line.heights.height - line.heights.down;
        const l = line.shift + x;
        found.push({
          rect: new Float32Array([l, base - hole.up, l + width, base + hole.down]),
          dir: right ? TextDirection.RTL : TextDirection.LTR,
        });
      }
    }
    return found;
  }

  getGlyphPositionAtCoordinate(x, y) {
    const { lines } = this;
    if (!this.text || !lines.length) return { pos: 0, affinity: Affinity.Downstream };
    const line = lines.find((line) => y < line.y + line.heights.height) ?? lines[lines.length - 1];
    x -= line.shift;
    const down = (pos) => ({ pos, affinity: Affinity.Downstream });
    const up = (pos) => ({ pos, affinity: pos ? Affinity.Upstream : Affinity.Downstream });
    const { at } = this;
    if (!line.spread && !line.width && !line.dots) return down(line.textEnd);
    let nearest = down(line.textEnd);
    for (const piece of this.piecesOf(line)) {
      if (piece.dots) {
        if (x <= piece.x + piece.width) return down(line.upTo);
        nearest = down(line.upTo);
        continue;
      }
      let { from, to } = piece;
      if (this.hard[to - 1]) to--;
      if (from >= to) continue;
      if (x <= piece.x) return piece.right ? up(at[to]) : down(at[from]);
      if (x >= piece.x + piece.width) { nearest = piece.right ? down(at[from]) : up(at[to]); continue; }
      for (let i = from; i < to; i++) {
        const [l, r] = this.spanOf(piece, i);
        if (x < l || x > r || (x === r && !piece.right)) continue;
        return (x < (l + r) / 2) !== piece.right ? down(at[i]) : up(at[i + 1]);
      }
    }
    return nearest;
  }

  getGlyphInfoAt(at) {
    const line = this.lines[this.getLineNumberAt(at)];
    if (!line || at < 0 || at >= this.length) return null;
    const i = this.letterAt(at), boxes = [];
    this.boxesOn(line, i, i + 1, RectHeightStyle.Tight, boxes);
    if (!boxes.length) return null;
    return {
      graphemeLayoutBounds: new Float32Array(boxes[0].box),
      graphemeClusterTextRange: { start: this.at[i], end: this.at[i + 1] },
      dir: boxes[0].right ? TextDirection.RTL : TextDirection.LTR, isEllipsis: false,
    };
  }
  getClosestGlyphInfoAtCoordinate(x, y) {
    const { pos, affinity } = this.getGlyphPositionAtCoordinate(x, y);
    return this.getGlyphInfoAt(affinity === Affinity.Downstream ? pos : pos - 1);
  }
  getWordBoundary(at) { return wordAround(this.text, at); }
}
