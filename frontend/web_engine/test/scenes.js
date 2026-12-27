// What the app draws, a little of each: drawn by both engines and compared by
// draw.mjs. A scene gets the engine, its canvas (240 by 160 at twice the size)
// and a few helpers.

import { paragraph } from './pair.js';

const ORANGE = [0.976, 0.451, 0.086, 1], INK = [0.11, 0.1, 0.09, 1], GREEN = [0.1, 0.5, 0.3, 1];
const color = ([r, g, b, a]) => ((Math.round(a * 255) << 24) | (Math.round(r * 255) << 16) | (Math.round(g * 255) << 8) | Math.round(b * 255)) >>> 0;
const rrect = (l, t, r, b, ...radii) => Float32Array.of(l, t, r, b, ...(radii.length === 1 ? Array(8).fill(radii[0]) : radii.flatMap((x) => [x, x])));
const rect = (...x) => Float32Array.of(...x);

export const helpers = (CK, picture) => {
  const paint = (c = INK, more = {}) => {
    const p = new CK.Paint();
    p.setColorInt(color(c));
    p.setAntiAlias(true);
    if (more.width !== undefined) { p.setStyle(CK.PaintStyle.Stroke); p.setStrokeWidth(more.width); }
    if (more.cap) p.setStrokeCap(CK.StrokeCap[more.cap]);
    if (more.join) p.setStrokeJoin(CK.StrokeJoin[more.join]);
    if (more.blend) p.setBlendMode(CK.BlendMode[more.blend]);
    if (more.shader) p.setShader(more.shader);
    if (more.blur) p.setMaskFilter(CK.MaskFilter.MakeBlur(CK.BlurStyle[more.style ?? 'Normal'], more.blur, true));
    if (more.filter) p.setColorFilter(more.filter);
    if (more.image) p.setImageFilter(more.image);
    return p;
  };
  const words = (canvas, text, x, y, style = {}, more = {}) => {
    const p = paragraph(CK, { spans: [{ text }], style: { size: 16, ...style }, ...more });
    p.layout(more.width ?? 220);
    canvas.drawParagraph(p, x, y);
    return p;
  };
  const path = (draw) => { const p = new (CK.PathBuilder ?? CK.Path)(); draw(p); return p.snapshot ? p.snapshot() : p; };
  const colors = (...list) => Uint32Array.from(list, color);
  return { paint, words, path, colors, picture };
};

const heart = (p) => {
  p.moveTo(60, 110); p.cubicTo(-10, 60, 20, 10, 60, 40); p.cubicTo(100, 10, 130, 60, 60, 110); p.close();
};
const sepia = [0.39, 0.77, 0.19, 0, 0, 0.35, 0.69, 0.17, 0, 0, 0.27, 0.53, 0.13, 0, 0, 0, 0, 0, 1, 0];

export const scenes = {
  'boxes and hairlines': (CK, c, { paint }) => {
    c.drawRect(rect(10, 10, 110, 60), paint(ORANGE));
    c.drawRect(rect(120.5, 10.5, 220.5, 60.5), paint(INK, { width: 1 }));
    c.drawRect(rect(10, 70, 110, 71), paint([0, 0, 0, 0.2]));
    c.drawLine(10, 80, 230, 80, paint(INK, { width: 0 }));
    c.drawLine(10, 90, 230, 90, paint(INK, { width: 1 }));
    c.drawLine(10, 100, 230, 130, paint(GREEN, { width: 4, cap: 'Round' }));
    c.drawLine(20, 120, 80, 150, paint(GREEN, { width: 6, cap: 'Square' }));
  },
  'round boxes': (CK, c, { paint }) => {
    c.drawRRect(rrect(10, 10, 110, 60, 8), paint(ORANGE));
    c.drawRRect(rrect(120, 10, 220, 60, 25), paint(INK, { width: 2 }));
    c.drawRRect(rrect(10, 70, 110, 120, 20, 0, 20, 4), paint(GREEN));
    c.drawDRRect(rrect(120, 70, 220, 120, 16), rrect(123, 73, 217, 117, 13), paint(INK));
    c.drawRRect(rrect(10, 130, 230, 150, 40), paint([0.9, 0.85, 0.8, 1]));
  },
  'circles, ovals and arcs': (CK, c, { paint }) => {
    c.drawCircle(40, 40, 30, paint(ORANGE));
    c.drawCircle(110, 40, 30, paint(INK, { width: 3 }));
    c.drawOval(rect(150, 10, 230, 50), paint(GREEN));
    c.drawArc(rect(10, 90, 70, 150), -90, 230, false, paint(INK, { width: 4, cap: 'Round' }));
    c.drawArc(rect(90, 90, 150, 150), 20, 120, true, paint(ORANGE));
    c.drawArc(rect(170, 90, 230, 150), 0, 359.9, false, paint(GREEN, { width: 5 }));
  },
  paths: (CK, c, { paint, path }) => {
    c.drawPath(path(heart), paint(ORANGE));
    c.save(); c.translate(110, 0); c.drawPath(path(heart), paint(INK, { width: 3, join: 'Round' })); c.restore();
    c.drawPath(path((p) => { p.moveTo(10, 150); p.lineTo(40, 120); p.lineTo(70, 150); p.lineTo(100, 120); }), paint(GREEN, { width: 5, join: 'Miter' }));
    c.drawPath(path((p) => { p.moveTo(130, 150); p.quadTo(150, 100, 170, 150); p.conicTo(200, 100, 230, 150, 0.7); }), paint(GREEN, { width: 2 }));
  },
  'a star, both fillings': (CK, c, { paint, path }) => {
    for (const [i, type] of ['Winding', 'EvenOdd'].entries()) {
      c.drawPath(path((p) => {
        p.setFillType(CK.FillType[type]);
        for (let k = 0; k < 5; k++) p[k ? 'lineTo' : 'moveTo'](65 + i * 110 + 50 * Math.sin(k * 4 * Math.PI / 5), 80 - 50 * Math.cos(k * 4 * Math.PI / 5));
        p.close();
      }), paint(ORANGE));
    }
  },
  'paths built as Flutter does': (CK, c, { paint, path }) => {
    c.drawPath(path((p) => { p.addRRect(rrect(10, 10, 90, 60, 12), false); p.addOval(rect(60, 30, 130, 80), false, 1); }), paint(ORANGE));
    c.drawPath(path((p) => { p.arcToOval(rect(140, 10, 220, 70), 180, 90, false); p.lineTo(220, 70); p.close(); }), paint(GREEN));
    c.drawPath(path((p) => { p.moveTo(20, 140); p.arcToRotated(30, 30, 0, true, false, 100, 140); p.close(); }), paint(INK, { width: 2 }));
    c.drawPath(path((p) => { p.addArc(rect(130, 90, 220, 150), 10, 200); }), paint(INK, { width: 2 }));
  },
  gradients: (CK, c, { paint, colors }) => {
    const { Shader, TileMode } = CK;
    c.drawRect(rect(10, 10, 110, 60), paint(INK, { shader: Shader.MakeLinearGradient([10, 10], [110, 60], colors(ORANGE, GREEN), [0, 1], TileMode.Clamp) }));
    c.drawRect(rect(120, 10, 230, 60), paint(INK, { shader: Shader.MakeRadialGradient([175, 35], 40, colors(ORANGE, [1, 1, 1, 0]), [0, 1], TileMode.Clamp) }));
    c.drawRect(rect(10, 70, 110, 150), paint(INK, { shader: Shader.MakeSweepGradient(60, 110, colors(ORANGE, GREEN, ORANGE), [0, 0.5, 1], TileMode.Clamp) }));
    c.drawRect(rect(120, 70, 230, 150), paint([0, 0, 0, 0.5], { shader: Shader.MakeLinearGradient([120, 0], [160, 0], colors(ORANGE, GREEN), [0.2, 0.8], TileMode.Mirror) }));
  },
  'a fade over a turned box': (CK, c, { paint, colors }) => {
    c.save(); c.rotate(15, 120, 80); c.scale(0.8, 0.8);
    c.drawRRect(rrect(40, 40, 240, 140, 16), paint(INK, { shader: CK.Shader.MakeLinearGradient([40, 0], [240, 0], colors(ORANGE, [0.98, 0.45, 0.09, 0]), [0, 1], CK.TileMode.Clamp) }));
    c.restore();
  },
  'soft shapes': (CK, c, { paint }) => {
    c.drawRRect(rrect(20, 20, 100, 60, 8), paint([0, 0, 0, 0.4], { blur: 6 }));
    c.drawRRect(rrect(140, 20, 220, 60, 8), paint(ORANGE, { blur: 5, style: 'Outer' }));
    c.drawCircle(60, 115, 25, paint(GREEN, { blur: 5, style: 'Inner' }));
    c.drawCircle(170, 115, 25, paint(GREEN, { blur: 5, style: 'Solid' }));
  },
  'shadows under cards': (CK, c, { paint, path }) => {
    const card = (l, t, up) => {
      const shape = path((p) => p.addRRect(rrect(l, t, l + 90, t + 45, 10), false));
      const { ambient, spot } = CK.computeTonalColors({ ambient: Float32Array.of(0, 0, 0, 0.039), spot: Float32Array.of(0, 0, 0, 0.25) });
      c.drawShadow(shape, Float32Array.of(0, 0, up * 2), Float32Array.of(0, -1, 1), 800 / 600, ambient, spot, 4);
      c.drawPath(shape, paint([1, 1, 1, 1]));
    };
    card(15, 15, 1); card(130, 15, 3); card(15, 90, 8); card(130, 90, 16);
  },
  'layers let through': (CK, c, { paint, words }) => {
    c.drawRect(rect(0, 60, 240, 100), paint(ORANGE));
    c.saveLayer(paint([0, 0, 0, 0.5]), rect(0, 0, 240, 160));
    c.drawRect(rect(20, 20, 120, 120), paint(GREEN)); c.drawRect(rect(60, 40, 180, 140), paint(INK));
    c.restore();
    c.saveLayer(paint([0, 0, 0, 0.6]), null);
    words(c, 'Half here', 130, 20);
    c.restore();
  },
  'blurred layers': (CK, c, { paint, words }) => {
    c.saveLayer(paint(INK, { image: CK.ImageFilter.MakeBlur(4, 4, CK.TileMode.Decal, null) }), null);
    c.drawRect(rect(20, 20, 90, 70), paint(ORANGE)); words(c, 'Blurred', 110, 20, { size: 24 });
    c.restore();
    words(c, 'Behind the glass, some words', 10, 100, { size: 18 });
    c.save(); c.clipRect(rect(60, 90, 200, 140), CK.ClipOp.Intersect, true);
    c.saveLayer(paint([0, 0, 0, 1]), null, CK.ImageFilter.MakeBlur(3, 3, CK.TileMode.Clamp, null));
    c.drawRect(rect(60, 90, 200, 140), paint([1, 1, 1, 0.4]));
    c.restore(); c.restore();
  },
  'cut out': (CK, c, { paint, path }) => {
    c.save(); c.clipRRect(rrect(10, 10, 110, 70, 20), CK.ClipOp.Intersect, true); c.drawPaint(paint(ORANGE)); c.restore();
    c.save(); c.clipPath(path((p) => p.addOval(rect(130, 10, 230, 70), false, 1)), CK.ClipOp.Intersect, true); c.clipRect(rect(150, 0, 240, 160), CK.ClipOp.Intersect, true);
    c.drawColorInt(color(GREEN), CK.BlendMode.SrcOver); c.restore();
    c.save(); c.clipRect(rect(40, 100, 80, 130), CK.ClipOp.Difference, true); c.drawRect(rect(10, 80, 110, 150), paint(INK)); c.restore();
    c.save(); c.translate(180, 115); c.rotate(30, 0, 0); c.clipRect(rect(-30, -20, 30, 20), CK.ClipOp.Intersect, true); c.drawCircle(0, 0, 32, paint(ORANGE)); c.restore();
  },
  mixing: (CK, c, { paint }) => {
    const modes = ['Src', 'SrcIn', 'SrcOut', 'SrcATop', 'DstOver', 'DstIn', 'DstOut', 'DstATop', 'Xor', 'Plus', 'Multiply', 'Screen', 'Overlay', 'Darken', 'Clear'];
    modes.forEach((blend, i) => {
      c.save(); c.translate(4 + (i % 5) * 47, 4 + Math.floor(i / 5) * 52); c.clipRect(rect(0, 0, 44, 48), CK.ClipOp.Intersect, true);
      c.saveLayer(null, null);
      c.drawRect(rect(4, 4, 30, 34), paint(ORANGE)); c.drawRect(rect(14, 14, 40, 44), paint([0.1, 0.5, 0.3, 0.8], { blend }));
      c.restore(); c.restore();
    });
  },
  photos: (CK, c, { paint, picture }) => {
    const all = rect(0, 0, picture.width(), picture.height());
    c.drawImageRectOptions(picture, all, rect(10, 10, 110, 70), CK.FilterMode.Linear, CK.MipmapMode.Linear, paint());
    c.drawImageRectCubic(picture, rect(10, 10, 50, 40), rect(120, 10, 230, 70), 1 / 3, 1 / 3, paint());
    c.drawImageRectOptions(picture, all, rect(10, 80, 60, 140), CK.FilterMode.Linear, CK.MipmapMode.Linear, paint([0, 0, 0, 0.4]));
    c.drawImageRectOptions(picture, all, rect(70, 80, 120, 140), CK.FilterMode.Linear, CK.MipmapMode.None, paint(INK, { filter: CK.ColorFilter.MakeMatrix(Float32Array.from(sepia)) }));
    c.save(); c.clipRRect(rrect(130, 80, 190, 140, 30), CK.ClipOp.Intersect, true);
    c.drawImageRectOptions(picture, all, rect(130, 80, 190, 140), CK.FilterMode.Linear, CK.MipmapMode.Linear, paint()); c.restore();
    c.drawImageRectOptions(picture, all, rect(200, 80, 230, 110), CK.FilterMode.Nearest, CK.MipmapMode.None, paint(INK, { filter: CK.ColorFilter.MakeBlend(Float32Array.from(GREEN), CK.BlendMode.SrcIn) }));
  },
  'a picture that repeats': (CK, c, { paint, picture }) => {
    c.drawRRect(rrect(10, 10, 230, 150, 16), paint(INK, { shader: picture.makeShaderOptions(CK.TileMode.Repeat, CK.TileMode.Repeat, CK.FilterMode.Linear, CK.MipmapMode.None, Float32Array.of(0.5, 0, 0, 0, 0.5, 0, 0, 0, 1)) }));
  },
  words: (CK, c, { words }) => {
    words(c, 'Milk, 2 l', 10, 8); words(c, 'Groceries', 10, 30, { size: 22, families: ['Space Grotesk'], weight: 'SemiBold' });
    words(c, '\u{20ac}12.50', 150, 8, { features: [{ name: 'tnum', value: 1 }], weight: 'SemiBold' });
    words(c, 'What do you need? Two lines of it, with dots at the end of the second', 10, 62, { size: 14, height: 1.4 }, { maxLines: 2, ellipsis: '\u{2026}', width: 200 });
    words(c, 'K7PM', 10, 110, { size: 24, letterSpacing: 4 }); words(c, 'right', 10, 115, {}, { align: 'Right', width: 220 });
  },
  'words with lines': (CK, c, { words }) => {
    words(c, 'Struck through', 10, 8, { decoration: CK.LineThroughDecoration, decorationColor: Float32Array.from(ORANGE) });
    words(c, 'Underlined gjpqy', 10, 34, { decoration: CK.UnderlineDecoration });
    words(c, 'Dotted', 10, 60, { decoration: CK.UnderlineDecoration, decorationStyle: 'Dotted', thickness: 2 });
    words(c, 'Dashed', 90, 60, { decoration: CK.UnderlineDecoration, decorationStyle: 'Dashed' });
    words(c, 'Wavy', 170, 60, { decoration: CK.UnderlineDecoration, decorationStyle: 'Wavy', decorationColor: Float32Array.of(1, 0, 0, 1) });
    words(c, 'Double', 10, 90, { decoration: CK.UnderlineDecoration, decorationStyle: 'Double' });
    words(c, 'With a shadow', 90, 90, { shadows: [{ color: Float32Array.of(0, 0, 0, 0.5), offset: [2, 2], blurRadius: 3 }] });
  },
  'leaning words': (CK, c, { words }) => {
    words(c, 'Written by hand', 10, 10, { size: 20, slant: 'Italic' });
    words(c, 'Leaning and struck', 10, 50, { slant: 'Italic', weight: 'SemiBold', decoration: CK.LineThroughDecoration });
  },
  'under the magnifier': (CK, c, { paint, words }) => {
    // As RawMagnifier does it: what lies behind, larger, in a lens.
    words(c, 'Oats and honey', 10, 100, { size: 18 }); c.drawRect(rect(150, 100, 180, 120), paint(ORANGE));
    c.save(); c.translate(30, 20); c.clipRRect(rrect(0, 0, 150, 50, 24), CK.ClipOp.Intersect, true);
    const enlarge = Float32Array.of(1.25, 0, -18, 0, 1.25, -100, 0, 0, 1);
    c.saveLayer(paint([0, 0, 0, 1]), null, CK.ImageFilter.MakeMatrixTransform(enlarge, { filter: CK.FilterMode.Linear, mipmap: CK.MipmapMode.None }, null));
    c.restore(); c.restore();
  },
  'a layer moved by a filter': (CK, c, { paint, words }) => {
    c.translate(20, 10);
    const move = (...m) => CK.ImageFilter.MakeMatrixTransform(Float32Array.from(m), { filter: CK.FilterMode.Linear, mipmap: CK.MipmapMode.None }, null);
    c.saveLayer(paint([0, 0, 0, 1], { image: move(1.2, 0, 10, 0, 1.2, 20, 0, 0, 1) }), null);
    c.drawRect(rect(10, 10, 60, 40), paint(GREEN)); words(c, 'Moved', 70, 12); c.restore();
    c.saveLayer(paint([0, 0, 0, 1], { image: CK.ImageFilter.MakeCompose(move(0.9, 0, 0, 0, 0.9, 80, 0, 0, 1), move(1, 0, 30, 0, 1, 0, 0, 0, 1)) }), null);
    c.drawRect(rect(10, 10, 60, 40), paint(ORANGE)); c.restore();
  },
  icons: (CK, c, { words }) => {
    words(c, '\u{1F955}\u{1F96C}\u{1F9C0}\u{1F95B}', 10, 10, { size: 22, families: ['Noto Emoji Items'] });
    words(c, '\u{e047}\u{e15f}\u{e5fc}', 10, 60, { size: 24, families: ['MaterialIcons'] });
  },
  'turned and grown words': (CK, c, { words }) => {
    c.save(); c.translate(40, 40); c.rotate(-8, 0, 0); words(c, 'Pinned here', 0, 0, { size: 18 }); c.restore();
    c.save(); c.scale(1.7, 1.7); words(c, 'Zoomed in', 10, 50, { size: 13 }); c.restore();
  },
  'words in a gradient': (CK, c, { paint, colors }) => {
    const style = CK.ParagraphStyle({ textAlign: CK.TextAlign.Left, textDirection: CK.TextDirection.LTR, textStyle: CK.TextStyle({ fontFamilies: ['Inter'], fontSize: 30 }) });
    const builder = CK.ParagraphBuilder.MakeFromFontCollection(style, CK.fonts);
    builder.pushPaintStyle(CK.TextStyle({ fontFamilies: ['Inter'], fontSize: 30, fontVariations: [{ axis: 'wght', value: 700 }] }),
      paint(INK, { shader: CK.Shader.MakeLinearGradient([10, 0], [200, 0], colors(ORANGE, GREEN), [0, 1], CK.TileMode.Clamp) }), paint([1, 0.95, 0.8, 1]));
    builder.addText('Two colours'); const p = builder.build(); p.layout(230); c.drawParagraph(p, 10, 40);
  },
  'pictures in pictures': (CK, c, { paint, words }) => {
    const recorder = new CK.PictureRecorder(), on = recorder.beginRecording(rect(0, 0, 100, 60), true);
    on.drawRRect(rrect(5, 5, 95, 55, 8), paint(ORANGE)); words(on, 'Card', 15, 20);
    const picture = recorder.finishRecordingAsPicture();
    c.drawPicture(picture); c.save(); c.translate(120, 40); c.scale(1.2, 1.2); c.rotate(5, 0, 0); c.drawPicture(picture); c.restore();
  },
  'dots and lines': (CK, c, { paint }) => {
    const points = Float32Array.of(20, 20, 60, 50, 100, 20, 140, 50, 180, 20, 220, 50);
    c.drawPoints(CK.PointMode.Points, points, paint(ORANGE, { width: 10, cap: 'Round' }));
    c.save(); c.translate(0, 45); c.drawPoints(CK.PointMode.Lines, points, paint(INK, { width: 3 })); c.restore();
    c.save(); c.translate(0, 90); c.drawPoints(CK.PointMode.Polygon, points, paint(GREEN, { width: 3 })); c.restore();
  },
  'part of a stroke': (CK, c, { paint, path }) => {
    const whole = path(heart), it = new CK.ContourMeasureIter(whole, false, 1), contour = it.next();
    c.drawPath(contour.getSegment(contour.length() * 0.1, contour.length() * 0.6, true), paint(INK, { width: 4, cap: 'Round' }));
    for (let k = 0; k < 6; k++) { const [x, y] = contour.getPosTan(contour.length() * k / 6); c.drawCircle(x + 110, y, 4, paint(ORANGE)); }
  },
};
for (const name of ['ink', 'inkflow', 'paper']) {
  scenes['the ' + name + ' shader'] = (CK, c, { paint, path }) => {
    const effect = CK.effects[name], numbers = {
      ink: [...ORANGE, 0.8, 3], inkflow: [220, 40, ...ORANGE, ...GREEN, 0.4], paper: [96, 96, 24],
    }[name];
    const uniforms = CK.Malloc(Float32Array, numbers.length);
    uniforms.toTypedArray().set(numbers);
    const shader = effect.makeShader(uniforms);
    if (name === 'ink') c.drawPath(path(heart), paint(INK, { width: 6, shader }));
    else { c.translate(10, 10); c.drawRect(name === 'paper' ? rect(0, 0, 96, 96) : rect(0, 0, 220, 40), paint(INK, { shader })); }
  };
}
