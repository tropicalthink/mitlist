import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'brand_drawings.dart';

/// One of the brand's drawings (brand/mark), read from its lines in
/// brand_drawings.dart into paths, once. Painted by the app itself, so it is
/// there on the frame it is asked for: a share card that is captured at once,
/// a first screen that must not flash.
class BrandDrawing {
  BrandDrawing._(this.size, this._shapes);

  /// Reads [lines]: the size, then a shape a line (see brand_drawings.dart).
  factory BrandDrawing.read(String lines) {
    final rows = lines.trim().split('\n');
    final box = rows.first.split(' ').map(double.parse).toList();
    final shapes = <(Color?, Path)>[];
    for (final row in rows.skip(1)) {
      final words = row.split(' ');
      // A colour of the drawing itself: the squirrel is the same on every
      // ground and in every theme, so these are no theme tokens.
      final rgb = words[0] == 'ink' ? null : int.parse(words[0], radix: 16);
      final colour = rgb == null
          ? null
          : Color.fromARGB(255, rgb >> 16, (rgb >> 8) & 0xFF, rgb & 0xFF);
      var from = 1;
      Float64List? placed;
      if (words[1].startsWith('@')) {
        final m = words[1].substring(1).split(',').map(double.parse).toList();
        placed = Float64List.fromList([
          m[0], m[1], 0, 0, //
          m[2], m[3], 0, 0, //
          0, 0, 1, 0, //
          m[4], m[5], 0, 1, //
        ]);
        from = 2;
      }
      final outline = _outline(words.skip(from).join(' '));
      shapes
          .add((colour, placed == null ? outline : outline.transform(placed)));
    }
    return BrandDrawing._(Size(box[0], box[1]), shapes);
  }

  /// The squirrel, from 40 px up.
  static final squirrel = BrandDrawing.read(squirrelDrawing);

  /// The squirrel under 40 px.
  static final squirrelSmall = BrandDrawing.read(squirrelSmallDrawing);

  /// The drawn name.
  static final wordmark = BrandDrawing.read(wordmarkDrawing);

  /// The spinner's two parts, in colour and in one ink (BrandSpinner).
  static final spinnerTail = BrandDrawing.read(spinnerTailDrawing);
  static final spinnerAcorn = BrandDrawing.read(spinnerAcornDrawing);
  static final spinnerTailInk = BrandDrawing.read(spinnerTailInkDrawing);
  static final spinnerAcornInk = BrandDrawing.read(spinnerAcornInkDrawing);

  /// The box the drawing is made in.
  final Size size;
  final List<(Color?, Path)> _shapes;

  /// The room its shapes take in that box.
  late final Rect bounds = _shapes
      .map((shape) => shape.$2.getBounds())
      .reduce((all, one) => all.expandToInclude(one));

  static final _words = RegExp(r'([MLHVCQAZ])([^MLHVCQAZ]*)');
  static final _number = RegExp(r'-?(?:\d+\.?\d*|\.\d+)');

  /// SVG path words, the absolute ones the drawings use.
  static Path _outline(String written) {
    final path = Path();
    var x = 0.0, y = 0.0;
    for (final word in _words.allMatches(written)) {
      final n = [
        for (final m in _number.allMatches(word[2]!)) double.parse(m[0]!),
      ];
      switch (word[1]) {
        case 'M':
          path.moveTo(x = n[0], y = n[1]);
          for (var i = 2; i < n.length; i += 2) {
            path.lineTo(x = n[i], y = n[i + 1]);
          }
        case 'L':
          for (var i = 0; i < n.length; i += 2) {
            path.lineTo(x = n[i], y = n[i + 1]);
          }
        case 'H':
          for (final to in n) {
            path.lineTo(x = to, y);
          }
        case 'V':
          for (final to in n) {
            path.lineTo(x, y = to);
          }
        case 'C':
          for (var i = 0; i < n.length; i += 6) {
            path.cubicTo(
                n[i], n[i + 1], n[i + 2], n[i + 3], x = n[i + 4], y = n[i + 5]);
          }
        case 'Q':
          for (var i = 0; i < n.length; i += 4) {
            path.quadraticBezierTo(n[i], n[i + 1], x = n[i + 2], y = n[i + 3]);
          }
        case 'A':
          for (var i = 0; i < n.length; i += 7) {
            path.arcToPoint(
              Offset(x = n[i + 5], y = n[i + 6]),
              radius: Radius.elliptical(n[i], n[i + 1]),
              rotation: n[i + 2],
              largeArc: n[i + 3] != 0,
              clockwise: n[i + 4] != 0,
            );
          }
        case 'Z':
          path.close();
      }
    }
    return path;
  }

  /// Paints the drawing into [box], whole and in the middle of it. [ink] is
  /// the colour of the shapes that follow the theme: the name's letters (the
  /// squirrel has none).
  void paint(Canvas canvas, Rect box, {Color? ink}) {
    final scale = (box.width / size.width) < (box.height / size.height)
        ? box.width / size.width
        : box.height / size.height;
    canvas
      ..save()
      ..translate(
        box.left + (box.width - size.width * scale) / 2,
        box.top + (box.height - size.height * scale) / 2,
      )
      ..scale(scale);
    paintShapes(canvas, ink: ink);
    canvas.restore();
  }

  /// Paints the shapes where the drawing has them, in its own [size]: for a
  /// canvas that is already placed (the spinner turns its parts).
  void paintShapes(Canvas canvas, {Color? ink}) {
    final paint = Paint()..isAntiAlias = true;
    for (final (colour, path) in _shapes) {
      canvas.drawPath(path, paint..color = colour ?? ink!);
    }
  }
}

/// The name as it is said and read. Never written any other way (D-116).
const brandName = 'mitlist';

/// The squirrel, still: acorn in both paws, smiling. From 40 px up the full
/// drawing, under it the one with the bigger acorn and a face of dots
/// (brand/README.md). A picture beside the name, so it says nothing to a
/// screen reader.
class BrandSquirrel extends StatelessWidget {
  const BrandSquirrel({super.key, required this.size});

  /// Width and height.
  final double size;

  /// The drawing for a squirrel [size] high.
  static BrandDrawing drawingFor(double size) =>
      size < 40 ? BrandDrawing.squirrelSmall : BrandDrawing.squirrel;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _BrandPainter(squirrel: Offset.zero & Size.square(size)),
      );
}

/// The acorn alone, as the spinner has it: a small mark beside something
/// (a supporter's name). In its own colours, or in one [ink].
class BrandAcorn extends StatelessWidget {
  const BrandAcorn({super.key, required this.size, this.ink});

  /// Width and height; the acorn is as high as this.
  final double size;
  final Color? ink;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _AcornPainter(ink),
      );
}

class _AcornPainter extends CustomPainter {
  const _AcornPainter(this.ink);

  final Color? ink;

  @override
  void paint(Canvas canvas, Size size) {
    final drawing =
        ink == null ? BrandDrawing.spinnerAcorn : BrandDrawing.spinnerAcornInk;
    final acorn = drawing.bounds;
    final scale = size.height / acorn.height;
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(scale)
      ..translate(-acorn.center.dx, -acorn.center.dy);
    drawing.paintShapes(canvas, ink: ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_AcornPainter old) => old.ink != ink;
}

/// The drawn name: the theme's ink, the first dot the squirrel's orange.
/// Said once, as "mitlist"; [header] where it is the page's heading.
class BrandName extends StatelessWidget {
  const BrandName({
    super.key,
    required this.height,
    this.ink,
    this.header = false,
  });

  /// The height of the name's box: its tallest letter fills it.
  final double height;

  /// The letters' colour; the theme's ink ([ColorScheme.onSurface]) when null.
  final Color? ink;

  final bool header;

  /// How wide the name is at [height].
  static double widthAt(double height) =>
      height * BrandDrawing.wordmark.size.aspectRatio;

  @override
  Widget build(BuildContext context) {
    final size = Size(widthAt(height), height);
    return Semantics(
      label: brandName,
      header: header,
      child: CustomPaint(
        size: size,
        painter: _BrandPainter(
          name: Offset.zero & size,
          ink: ink ?? Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}

/// The squirrel with the name, placed as brand/mark/lockup.svg places them:
/// the letters stand on the ground the squirrel sits on. Said once, as
/// "mitlist".
class BrandLockup extends StatelessWidget {
  const BrandLockup({
    super.key,
    required this.height,
    this.ink,
    this.header = false,
    this.squirrel,
  });

  /// The squirrel's height, which is the lockup's.
  final double height;

  /// The letters' colour; the theme's ink when null.
  final Color? ink;

  final bool header;

  /// What stands in the squirrel's place, [height] square, instead of the
  /// still drawing: the one that moves.
  final Widget? squirrel;

  // lockup.svg: a 902 x 256 box, the squirrel in the first 256, the name
  // (380 x 102) at 284, 80.1 and 1.62 times its size.
  static const _nameLeft = 284 / 256, _nameTop = 80.1 / 256;
  static const _nameScale = 1.62 / 256;

  /// How wide the lockup is at [height].
  static double widthAt(double height) =>
      height * (_nameLeft + 380 * _nameScale);

  @override
  Widget build(BuildContext context) {
    final name = Rect.fromLTWH(height * _nameLeft, height * _nameTop,
        height * 380 * _nameScale, height * 102 * _nameScale);
    final drawn = CustomPaint(
      size: Size(widthAt(height), height),
      painter: _BrandPainter(
        squirrel: squirrel == null ? Offset.zero & Size.square(height) : null,
        name: name,
        ink: ink ?? Theme.of(context).colorScheme.onSurface,
      ),
    );
    return Semantics(
      label: brandName,
      header: header,
      child: squirrel == null
          ? drawn
          : Stack(
              clipBehavior: Clip.none,
              children: [
                drawn,
                Positioned(
                  left: 0,
                  top: 0,
                  width: height,
                  height: height,
                  child: ExcludeSemantics(child: squirrel),
                ),
              ],
            ),
    );
  }
}

class _BrandPainter extends CustomPainter {
  const _BrandPainter({this.squirrel, this.name, this.ink});

  final Rect? squirrel;
  final Rect? name;
  final Color? ink;

  @override
  void paint(Canvas canvas, Size size) {
    if (squirrel case final box?) {
      BrandSquirrel.drawingFor(box.height).paint(canvas, box);
    }
    if (name case final box?) {
      BrandDrawing.wordmark.paint(canvas, box, ink: ink);
    }
  }

  @override
  bool shouldRepaint(_BrandPainter old) =>
      old.squirrel != squirrel || old.name != name || old.ink != ink;
}
