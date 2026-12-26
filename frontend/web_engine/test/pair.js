// Runs in a browser page: the engine we wrote and the real CanvasKit side by
// side, with the app's fonts in both, given the same work.

import { engine } from '/src/index.js';

const FONTS = {
  Inter: '/fonts/InterVariable.ttf', 'Space Grotesk': '/fonts/SpaceGrotesk.ttf',
  'Noto Emoji Items': '/fonts/NotoEmoji-ItemIcons.ttf', MaterialIcons: '/fonts/MaterialIcons-Regular.otf',
};

export const load = async () => {
  const { default: init } = await import('/real/canvaskit.js');
  const real = await init({ locateFile: (file) => '/real/' + file });
  const pair = { real, light: engine };
  for (const [name, CK] of Object.entries(pair)) {
    const provider = CK.TypefaceFontProvider.Make(), fonts = CK.FontCollection.Make();
    fonts.setDefaultFontManager(provider);
    for (const [family, url] of Object.entries(FONTS)) {
      provider.registerFont(new Uint8Array(await (await fetch(url)).arrayBuffer()), family);
    }
    CK.fonts = fonts;
    CK.is = name;
  }
  return pair;
};

const byName = (CK, group, name) => name === undefined ? undefined : CK[group][name];
const textStyle = (CK, s = {}) => CK.TextStyle({
  color: s.color ?? Float32Array.of(0, 0, 0, 1),
  fontFamilies: s.families ?? ['Inter'], fontSize: s.size ?? 14,
  fontStyle: { weight: CK.FontWeight[s.weight ?? 'Normal'], slant: CK.FontSlant[s.slant ?? 'Upright'] },
  fontVariations: [{ axis: 'wght', value: s.wght ?? CK.FontWeight[s.weight ?? 'Normal'].value }],
  fontFeatures: s.features, letterSpacing: s.letterSpacing, wordSpacing: s.wordSpacing,
  heightMultiplier: s.height, halfLeading: s.evenly,
  decoration: s.decoration, decorationThickness: s.thickness, decorationColor: s.decorationColor,
  decorationStyle: byName(CK, 'DecorationStyle', s.decorationStyle), shadows: s.shadows,
});

/// A paragraph from its description: `{ spans: [{ text, style }|{ hole }], … }`.
export const paragraph = (CK, d) => {
  const style = CK.ParagraphStyle({
    textAlign: byName(CK, 'TextAlign', d.align), textDirection: byName(CK, 'TextDirection', d.rtl ? 'RTL' : 'LTR'),
    maxLines: d.maxLines, ellipsis: d.ellipsis, replaceTabCharacters: true, applyRoundingHack: false,
    textHeightBehavior: byName(CK, 'TextHeightBehavior', d.behavior), textStyle: textStyle(CK, d.style),
    strutStyle: d.strut && {
      strutEnabled: true, fontFamilies: d.strut.families ?? ['Inter'], fontSize: d.strut.size,
      heightMultiplier: d.strut.height, halfLeading: d.strut.evenly, leading: d.strut.leading,
      fontStyle: { weight: CK.FontWeight.Normal }, forceStrutHeight: d.strut.forced,
    },
  });
  const builder = CK.ParagraphBuilder.MakeFromFontCollection(style, CK.fonts);
  for (const { text, style, hole } of d.spans) {
    if (hole) {
      builder.addPlaceholder(hole.width, hole.height, CK.PlaceholderAlignment[hole.align], CK.TextBaseline.Alphabetic, hole.offset ?? hole.height);
      continue;
    }
    if (style) builder.pushStyle(textStyle(CK, { ...d.style, ...style }));
    builder.addText(text);
    if (style) builder.pop();
  }
  const made = builder.build();
  builder.delete();
  return made;
};

const box = (rect) => Array.from(rect);
/// Everything Flutter can ask of a paragraph, as plain numbers.
export const measured = (CK, d, asks) => {
  const p = paragraph(CK, d);
  p.layout(d.width ?? Infinity);
  const glyph = (g) => g && [box(g.graphemeLayoutBounds ?? g.graphemeLayoutBounds), g.graphemeClusterTextRange.start, g.graphemeClusterTextRange.end, g.dir.value];
  const out = {
    height: p.getHeight(), longest: p.getLongestLine(), most: p.getMaxIntrinsicWidth(), least: p.getMinIntrinsicWidth(),
    base: p.getAlphabeticBaseline(), ideographic: p.getIdeographicBaseline(), exceeded: p.didExceedMaxLines(),
    lines: p.getLineMetrics().map((l) => [l.startIndex, l.endIndex, l.endExcludingWhitespaces, l.endIncludingNewline,
      l.isHardBreak, l.ascent, l.descent, l.height, l.width, l.left, l.baseline]),
    holes: p.getRectsForPlaceholders().map((r) => box(r.rect)),
  };
  const length = d.spans.reduce((n, s) => n + (s.text?.length ?? 1), 0);
  if (asks) {
    out.rects = asks.ranges.map(([a, b, high, wide]) =>
      p.getRectsForRange(Math.floor(a * (length + 1)), Math.floor(b * (length + 2)), CK.RectHeightStyle[high], CK.RectWidthStyle[wide])
        .map((r) => [...box(r.rect), r.dir.value]));
    out.places = asks.points.map(([x, y]) => {
      const at = p.getGlyphPositionAtCoordinate(x * (Number.isFinite(d.width) ? d.width : 300) * 1.2 - 20, y * (p.getHeight() + 20) - 10);
      return [at.pos, at.affinity.value];
    });
    out.glyphs = asks.at.map((a) => glyph(p.getGlyphInfoAt(Math.floor(a * length))));
    out.words = asks.at.map((a) => { const w = p.getWordBoundary(Math.floor(a * length)); return [w.start, w.end]; });
  }
  p.delete();
  return out;
};

/// Where two results differ by more than [by], as "path: real / light".
export const differences = (a, b, by, path = '') => {
  if (typeof a === 'number' && typeof b === 'number') {
    return Math.abs(a - b) <= by || a === b || (Number.isNaN(a) && Number.isNaN(b)) ? [] : [`${path}: ${+a.toFixed(3)} / ${+b.toFixed(3)}`];
  }
  if (a && b && typeof a === 'object' && typeof b === 'object') {
    const keys = new Set([...Object.keys(a), ...Object.keys(b)]);
    if (Array.isArray(a) && a.length !== b.length) return [`${path}: ${a.length} / ${b.length} of them`];
    return [...keys].flatMap((k) => differences(a[k], b[k], by, path ? path + '.' + k : k));
  }
  return a === b ? [] : [`${path}: ${JSON.stringify(a)} / ${JSON.stringify(b)}`];
};
