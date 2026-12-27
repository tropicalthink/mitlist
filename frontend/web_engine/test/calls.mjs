// Holds calls.txt against the engine itself: whatever it says the engine has must
// be there on the real object, in a browser.
//
//   node web_engine/test/calls.mjs [--engine firefox]

import { readFileSync } from 'node:fs';
import { open } from './browser.mjs';

const has = readFileSync(new URL('../calls.txt', import.meta.url), 'utf8').split('\n')
  .map((line) => /^(\S+) has (.+)$/.exec(line)).filter(Boolean)
  .flatMap(([, type, names]) => names.split(' ').map((name) => [type, name]));
const { page, close } = await open();
const lacking = await page.evaluate((has) => {
  const CK = pair.light, F = (...v) => Float32Array.of(...v);
  const canvas = document.createElement('canvas');
  const surface = CK.MakeSWCanvasSurface(canvas), image = surface.makeImageSnapshot();
  const recorder = new CK.PictureRecorder(), on = recorder.beginRecording(F(0, 0, 9, 9), true);
  const path = new CK.PathBuilder(), color = CK.ColorFilter.MakeBlend(F(0, 0, 0, 1), CK.BlendMode.SrcIn);
  path.lineTo(5, 5);
  const measure = new CK.ContourMeasureIter(path, false, 1);
  const style = CK.ParagraphStyle({ textStyle: CK.TextStyle({ fontFamilies: ['Inter'], fontSize: 14 }) });
  const builder = CK.ParagraphBuilder.MakeFromFontCollection(style, CK.fonts);
  builder.addText('a');
  const paragraph = builder.build();
  paragraph.layout(100);
  const made = {
    CanvasKit: CK, SkSurface: surface, SkImage: image, SkCanvas: [on, surface.getCanvas()], SkPaint: new CK.Paint(),
    SkPath: path.snapshot(), SkPathBuilder: path, SkPathNamespace: CK.Path, SkPictureRecorder: recorder,
    SkContourMeasureIter: measure, SkContourMeasure: measure.next(), SkPicture: recorder.finishRecordingAsPicture(),
    SkShaderNamespace: CK.Shader, SkMaskFilterNamespace: CK.MaskFilter, SkColorFilterNamespace: CK.ColorFilter,
    SkImageFilterNamespace: CK.ImageFilter, SkColorFilter: color, SkImageFilter: CK.ImageFilter.MakeBlur(1, 1, CK.TileMode.Decal, null),
    SkShader: CK.Shader.MakeLinearGradient(F(0, 0), F(1, 1), Uint32Array.of(0, 1), null, CK.TileMode.Clamp),
    SkMaskFilter: CK.MaskFilter.MakeBlur(CK.BlurStyle.Normal, 1, true),
    SkParagraphBuilderNamespace: CK.ParagraphBuilder, SkParagraphBuilder: builder, SkParagraph: paragraph,
    SkLineMetrics: paragraph.getLineMetrics()[0], SkGlyphClusterInfo: paragraph.getGlyphInfoAt(0),
    SkRectWithDirection: paragraph.getRectsForRange(0, 1, CK.RectHeightStyle.Tight, CK.RectWidthStyle.Tight)[0],
    SkTextPosition: paragraph.getGlyphPositionAtCoordinate(1, 1), SkTextRange: paragraph.getWordBoundary(0),
    SkFontCollection: CK.fonts, FontCollectionNamespace: CK.FontCollection, TypefaceFontProviderNamespace: CK.TypefaceFontProvider,
    TypefaceFontProvider: CK.TypefaceFontProvider.Make(), SkTypefaceFactory: CK.Typeface,
    SkTypeface: CK.Typeface.MakeFreeTypeFaceFromData(new ArrayBuffer(4)), SkFont: new CK.Font(null),
    SkTonalColors: CK.computeTonalColors({ ambient: F(0, 0, 0, 1), spot: F(0, 0, 0, 1) }),
    SkFloat32List: CK.Malloc(Float32Array, 2), SkUint32List: CK.Malloc(Uint32Array, 2),
    SkAnimatedImage: CK.MakeAnimatedImageFromEncoded(Uint8Array.of(0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 1, 0, 1, 0)),
    SkRuntimeEffect: CK.RuntimeEffect.Make('uniform vec2 size; out vec4 color; vec4 main(vec2 at) { return vec4(1); }'),
  };
  // What can be let go of. Anything Flutter makes of the engine is.
  made.SkDeletable = Object.entries(made).filter(([type]) => !/Namespace|Factory|CanvasKit|SkCanvas|Metrics|Info|Rect|SkText|Tonal|List|ContourMeasure$/.test(type)).map(([, one]) => one);
  // Enumerations: SkBlendModeEnum is CK.BlendMode, and SkBlendMode one of its values.
  const names = { SkAffinityEnum: 'Affinity', SkTextDecorationStyleEnum: 'DecorationStyle', SkTextBaselineEnum: 'TextBaseline', SkPlaceholderAlignmentEnum: 'PlaceholderAlignment' };
  const of = (type) => {
    if (made[type]) return [made[type]].flat();
    if (type.endsWith('Enum')) return [CK[names[type] ?? type.slice(2, -4)]];
    const all = CK[names[type + 'Enum'] ?? type.slice(2)];
    return all ? Object.values(all) : [undefined];
  };
  const at = (one, name) => name.split('.').reduce((o, part) => o?.[part], one);
  return has.filter(([type, name]) => type === 'window.flutterCanvasKit' ? at(CK, name) === undefined : !of(type).every((one) => one !== undefined && one !== null && name in Object(one))).map((pair) => pair.join('.'));
}, has);
await close();
console.log(lacking.length ? 'not in the engine: ' + lacking.join(', ') : `all ${has.length} are there`);
process.exit(lacking.length ? 1 : 0);
