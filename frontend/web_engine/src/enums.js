// The settings CanvasKit names. Dart hands these objects back as they are and
// compares them by identity, so each is made once; `value` is what Skia calls
// the same thing.

const names = (list, value = (i) => i) =>
  Object.fromEntries(list.split(' ').map((name, i) => [name, { value: value(i), name }]));

export const BlendMode = names(
  'Clear Src Dst SrcOver DstOver SrcIn DstIn SrcOut DstOut SrcATop DstATop Xor Plus Modulate ' +
  'Screen Overlay Darken Lighten ColorDodge ColorBurn HardLight SoftLight Difference Exclusion ' +
  'Multiply Hue Saturation Color Luminosity');
export const PaintStyle = names('Fill Stroke');
export const StrokeCap = names('Butt Round Square');
export const StrokeJoin = names('Miter Round Bevel');
export const BlurStyle = names('Normal Solid Outer Inner');
export const TileMode = names('Clamp Repeat Mirror Decal');
export const FilterMode = names('Nearest Linear');
export const MipmapMode = names('None Nearest Linear');
export const FillType = names('Winding EvenOdd');
export const AlphaType = names('Unknown Opaque Premul Unpremul');
export const ColorType = names(
  'Unknown Alpha_8 RGB_565 ARGB_4444 RGBA_8888 RGB_888x BGRA_8888 RGBA_1010102 RGB_101010x ' +
  'Gray_8 RGBA_F16 RGBA_F32');
export const PathOp = names('Difference Intersect Union XOR ReverseDifference');
export const ClipOp = names('Difference Intersect');
export const PointMode = names('Points Lines Polygon');
export const VertexMode = names('Triangles TrianglesStrip TriangleFan');
export const RectHeightStyle = names(
  'Tight Max IncludeLineSpacingMiddle IncludeLineSpacingTop IncludeLineSpacingBottom Strut');
export const RectWidthStyle = names('Tight Max');
export const Affinity = names('Upstream Downstream');
export const TextAlign = names('Left Right Center Justify Start End');
export const TextHeightBehavior = names('All DisableFirstAscent DisableLastDescent DisableAll');
export const TextDirection = names('RTL LTR');
export const FontWeight = names(
  'Invisible Thin ExtraLight Light Normal Medium SemiBold Bold ExtraBold Black ExtraBlack',
  (i) => i * 100);
export const FontSlant = names('Upright Italic Oblique');
export const DecorationStyle = names('Solid Double Dotted Dashed Wavy');
export const TextBaseline = names('Alphabetic Ideographic');
export const PlaceholderAlignment = names('Baseline AboveBaseline BelowBaseline Top Bottom Middle');

export const NoDecoration = 0;
export const UnderlineDecoration = 1;
export const OverlineDecoration = 2;
export const LineThroughDecoration = 4;
