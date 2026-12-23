import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../services/scan/scan_models.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';

/// Where a line of [read] stands on its photo: as the scanner says it, else
/// the upright box of the older one.
OcrPlace? placeOf(GroceryPrediction read) =>
    read.place ??
    switch (read.bbox) {
      final box? => OcrPlace(box.left + box.width / 2, box.top + box.height / 2,
          box.width, box.height, 0),
      null => null,
    };

/// Whether [point] of the photo lies on the line at [at].
bool standsOn(OcrPlace at, Offset point) {
  final ca = math.cos(at.radians), sa = math.sin(at.radians);
  final dx = point.dx - at.cx, dy = point.dy - at.cy;
  return (dx * ca + dy * sa).abs() <= at.width / 2 &&
      (dy * ca - dx * sa).abs() <= at.height / 2;
}

/// Where a line that was missed stands, tapped at [point]: as long, as high
/// and as slanted as the ones that were read.
OcrPlace placeAt(Offset point, List<OcrPlace> read, Size photo) {
  if (read.isEmpty) {
    return OcrPlace(photo.width / 2, point.dy, photo.width * 0.9,
        math.max(photo.width, photo.height) * 0.05, 0);
  }
  double middle(double Function(OcrPlace at) of) {
    final all = [for (final at in read) of(at)]..sort();
    return all[all.length ~/ 2];
  }

  final height = middle((at) => at.height);
  final radians = middle((at) => at.radians);
  final width = math.max(middle((at) => at.width) * 1.4, height * 6).toDouble();
  final near = read.reduce((a, b) =>
      (Offset(a.cx, a.cy) - point).distanceSquared <
              (Offset(b.cx, b.cy) - point).distanceSquared
          ? a
          : b);
  // It begins where its neighbour does: a finger lands anywhere on it.
  final ca = math.cos(radians), sa = math.sin(radians);
  final along = (point.dx - near.cx) * ca + (point.dy - near.cy) * sa;
  final from = -near.width / 2;
  final shift = along > from && along < from + width ? from + width / 2 : along;
  return OcrPlace(near.cx + shift * ca - _across(near, point) * sa,
      near.cy + shift * sa + _across(near, point) * ca, width, height, radians);
}

double _across(OcrPlace at, Offset point) =>
    (point.dy - at.cy) * math.cos(at.radians) -
    (point.dx - at.cx) * math.sin(at.radians);

/// The piece of the photo a line stands on, with a little paper round it.
Size _pieceOf(OcrPlace at) =>
    Size(at.width + at.height * 0.7, at.height * 1.35);

/// The piece of [image] at [at], cut out along its slant.
class ScanPiece extends StatelessWidget {
  const ScanPiece({
    super.key,
    required this.image,
    required this.at,
    required this.maxHeight,
    required this.label,
  });

  final ui.Image image;
  final OcrPlace at;
  final double maxHeight;
  final String label;

  /// Below this height nobody reads handwriting: the piece takes a row of
  /// its own instead.
  static const kReadable = 22.0;

  /// How high the piece is in [width].
  static double heightIn(double width, double maxHeight, OcrPlace at) {
    final piece = _pieceOf(at);
    return math.min(maxHeight, width * piece.height / piece.width);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        image: true,
        label: label,
        child: LayoutBuilder(builder: (context, box) {
          final piece = _pieceOf(at);
          final height = heightIn(box.maxWidth, maxHeight, at);
          return ClipRRect(
            child: CustomPaint(
              size: Size(height * piece.width / piece.height, height),
              painter: _PiecePainter(image, at),
            ),
          );
        }),
      );

  /// The same piece as a picture, to be read once more.
  static Future<Uint8List?> cut(ui.Image image, OcrPlace at) async {
    final piece = _pieceOf(at);
    final grow = (60 / at.height).clamp(1.0, 4.0);
    final size = Size(at.width + at.height * 2, at.height * 1.4) * grow;
    final recorder = ui.PictureRecorder();
    _PiecePainter(image, at, Size(at.width + at.height * 2, piece.height))
        .paint(Canvas(recorder), size);
    final drawn = recorder.endRecording();
    try {
      final cut = await drawn.toImage(size.width.ceil(), size.height.ceil());
      final bytes = await cut.toByteData(format: ui.ImageByteFormat.png);
      cut.dispose();
      return bytes?.buffer.asUint8List();
    } finally {
      drawn.dispose();
    }
  }
}

class _PiecePainter extends CustomPainter {
  _PiecePainter(this.image, this.at, [this.shown]);

  final ui.Image image;
  final OcrPlace at;
  final Size? shown;

  @override
  void paint(Canvas canvas, Size size) {
    final piece = shown ?? _pieceOf(at);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.width / piece.width)
      ..rotate(-at.radians)
      ..translate(-at.cx, -at.cy)
      ..drawImage(
          image, Offset.zero, Paint()..filterQuality = FilterQuality.medium)
      ..restore();
  }

  @override
  bool shouldRepaint(_PiecePainter old) => old.image != image || old.at != at;
}

/// How a line is drawn on the page.
enum PageMark {
  /// Goes on the list: it steps back behind a veil, so what is left stands out.
  done,

  /// Found, not read yet.
  found,

  /// Read a moment ago.
  read,

  /// The line in hand.
  here,
}

/// The whole photo with its lines marked. [onTap] hears where on the photo.
class ScanPage extends StatelessWidget {
  const ScanPage({
    super.key,
    required this.image,
    required this.marks,
    required this.label,
    this.onTap,
  });

  final ui.Image image;
  final List<(OcrPlace, PageMark)> marks;
  final String label;
  final ValueChanged<Offset>? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.topCenter,
      child: AspectRatio(
        aspectRatio: image.width / image.height,
        child: LayoutBuilder(builder: (context, box) {
          final painted = CustomPaint(
            size: Size.infinite,
            painter: _PagePainter(
              image,
              marks,
              veil: colors.surface.withValues(alpha: 0.72),
              pen: MitlistTones.of(context).primaryText,
              marker: colors.primary.withValues(alpha: 0.28),
            ),
          );
          return Semantics(
            image: true,
            label: label,
            child: onTap == null
                ? painted
                : MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTapUp: (tap) => onTap!(
                          tap.localPosition * (image.width / box.maxWidth)),
                      child: painted,
                    ),
                  ),
          );
        }),
      ),
    );
  }
}

class _PagePainter extends CustomPainter {
  _PagePainter(
    this.image,
    this.marks, {
    required this.veil,
    required this.pen,
    required this.marker,
  });

  final ui.Image image;
  final List<(OcrPlace, PageMark)> marks;
  final Color veil, pen, marker;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / image.width;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..scale(scale)
      ..drawImage(
          image, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
    for (final (at, mark) in marks) {
      final line = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset.zero,
          width: at.width + at.height * 0.3,
          height: at.height,
        ),
        Radius.circular(MitlistSpacing.xs / scale),
      );
      canvas
        ..save()
        ..translate(at.cx, at.cy)
        ..rotate(at.radians)
        ..drawRRect(
          line,
          switch (mark) {
            PageMark.done => Paint()..color = veil,
            PageMark.read => Paint()..color = marker,
            PageMark.found || PageMark.here => Paint()
              ..color = pen.withValues(alpha: mark == PageMark.here ? 1 : 0.5)
              ..style = PaintingStyle.stroke
              ..strokeWidth = (mark == PageMark.here ? 2 : 1) / scale,
          },
        )
        ..restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PagePainter old) =>
      old.image != image ||
      old.veil != veil ||
      old.pen != pen ||
      old.marks.length != marks.length ||
      [for (final (i, mark) in marks.indexed) mark != old.marks[i]]
          .any((changed) => changed);
}
