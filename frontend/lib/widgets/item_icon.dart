import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Colors, Theme;

import '../services/words/known_words.dart' show itemPictures;
import '../utils/item_glyph.dart';
import '../utils/when_quiet.dart';

/// An item's picture at the start of its line: what it is ("milk" shows a
/// glass of milk) the moment its words or catalog link say so, else its
/// kind, else a quiet dot. Decorative: the item's name is what is read out.
///
/// A line drawing in the text's own quiet colour, from Noto Emoji
/// (monochrome, OFL) bundled with the app and cut to the pictures
/// [itemGlyphFor] names, so it looks the same on every phone and on the web
/// and never asks a server for a font.
class ItemIcon extends StatelessWidget {
  const ItemIcon({
    super.key,
    this.canonicalItemId,
    this.name = '',
    this.category = '',
    this.size = 20,
    this.dimmed = false,
  });

  final String? canonicalItemId;
  final String name;
  final String category;
  final double size;

  /// A ticked line: the picture steps back with the words.
  final bool dimmed;

  /// How wide the picture's box is at [size] in [context]'s text scale: what
  /// a line without a picture leaves free to keep its words on the names'
  /// column.
  static double boxWidth(BuildContext context, {double size = 20}) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4).scale(size) *
      1.7;

  /// The key of the drawn [emoji], for finding a picture in tests.
  static Key keyFor(String emoji) => ValueKey('item-icon-$emoji');

  /// The bundled font (pubspec `fonts`).
  static const fontFamily = 'Noto Emoji Items';

  /// Once at start: lists the font's licence with the app's others and
  /// builds the picture words index while the first screen is idle, so the
  /// first list drawn does not pay for it.
  static void prepare() {
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks(
        const ['Noto Emoji'],
        await rootBundle.loadString('assets/fonts/NotoEmoji-OFL.txt'),
      );
    });
    WhenQuiet(warmItemGlyphs);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scaled =
        MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4).scale(size);
    final found = itemGlyphFor(
      canonicalItemId: canonicalItemId,
      name: name,
      category: category,
    );
    return _Glyph(
      key: found == null ? null : keyFor(found.glyph.emoji),
      glyph: found?.glyph.emoji,
      fontSize: scaled,
      // Nothing while a browser has yet to hear what things look like.
      color: found == null
          ? itemPictures == null
              ? Colors.transparent
              : scheme.outlineVariant
          : dimmed
              ? scheme.onSurfaceVariant.withValues(alpha: 0.45)
              : scheme.onSurfaceVariant,
    );
  }
}

/// The picture in a box 1.7 by 1.2 of its size, its drawing centred in it.
class _Glyph extends LeafRenderObjectWidget {
  const _Glyph({
    super.key,
    required this.glyph,
    required this.fontSize,
    required this.color,
  });

  /// Null draws the quiet dot.
  final String? glyph;
  final double fontSize;
  final Color color;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlyph(glyph, fontSize, color);

  @override
  void updateRenderObject(BuildContext context, _RenderGlyph renderObject) {
    renderObject
      ..glyph = glyph
      ..fontSize = fontSize
      ..color = color;
  }
}

class _RenderGlyph extends RenderBox {
  _RenderGlyph(this._glyph, this._fontSize, this._color);

  String? _glyph;
  set glyph(String? value) {
    if (value == _glyph) return;
    _glyph = value;
    markNeedsPaint();
  }

  double _fontSize;
  set fontSize(double value) {
    if (value == _fontSize) return;
    _fontSize = value;
    markNeedsLayout();
  }

  Color _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  // Noto Emoji draws every picture between 0.17 em below the baseline and
  // 0.85 em above it: its middle is this far above the baseline.
  static const _inkMiddle = 0.342;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    PaintingBinding.instance.systemFonts.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    PaintingBinding.instance.systemFonts.removeListener(markNeedsPaint);
    super.detach();
  }

  Size get _box => Size(_fontSize * 1.7, _fontSize * 1.2);

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(_box);

  @override
  double computeMinIntrinsicWidth(double height) => _box.width;
  @override
  double computeMaxIntrinsicWidth(double height) => _box.width;
  @override
  double computeMinIntrinsicHeight(double width) => _box.height;
  @override
  double computeMaxIntrinsicHeight(double width) => _box.height;

  @override
  void performLayout() => size = constraints.constrain(_box);

  /// Where the text beside it stands, so a row aligned by baseline puts the
  /// picture's middle where a word's middle is.
  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      size.height / 2 + _inkMiddle * _fontSize;

  @override
  bool hitTestSelf(Offset position) => false;

  @override
  void paint(PaintingContext context, Offset offset) {
    final middle = offset + size.center(Offset.zero);
    final glyph = _glyph;
    if (glyph == null) {
      context.canvas.drawCircle(middle, 3, Paint()..color = _color);
      return;
    }
    final painter = _painters.of(glyph, _fontSize, _color);
    painter.paint(
      context.canvas,
      middle -
          Offset(
            painter.width / 2,
            painter.computeDistanceToActualBaseline(TextBaseline.alphabetic) -
                _inkMiddle * _fontSize,
          ),
    );
  }
}

/// Laid-out pictures, shared by every line that draws the same one: a list
/// of 200 lines lays out a few dozen pictures once, not 200 each frame.
final _painters = _PainterCache();

class _PainterCache {
  _PainterCache() {
    // A font that arrives later (the web loads it after the first frame)
    // lays the pictures out again.
    PaintingBinding.instance.systemFonts.addListener(clear);
  }

  static const _kept = 256;
  final _cache = <(String, double, int), TextPainter>{};

  TextPainter of(String glyph, double fontSize, Color color) {
    final key = (glyph, fontSize, color.toARGB32());
    final kept = _cache.remove(key);
    if (kept != null) return _cache[key] = kept;
    final painter = TextPainter(
      text: TextSpan(
        text: glyph,
        style: TextStyle(
          fontFamily: ItemIcon.fontFamily,
          fontSize: fontSize,
          height: 1,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
    if (_cache.length >= _kept) _cache.remove(_cache.keys.first)?.dispose();
    return _cache[key] = painter;
  }

  void clear() {
    for (final painter in _cache.values) {
      painter.dispose();
    }
    _cache.clear();
  }
}
