import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../theme/colors.dart';
import 'brand/brand_mark.dart';

/// A code to scan with a phone's camera: an invite, a server's address.
///
/// Ink on paper whatever the theme: a camera reads dark on light, and many
/// read nothing else. Where the code has room, the squirrel sits on a paper
/// tile in its middle. The tile hides part of the code, so that code is
/// written with the most correction there is (30 %), which makes its squares
/// smaller; where they would get too small for a camera at arm's length (a
/// long address, a small code) it is written as codes always were, without
/// the squirrel. Squares are whole pixels of the screen and never reach into
/// the paper round them.
///
/// [roomySquare], [tileSquares] and the correction were tried with two
/// decoders on the rendered pictures, small, blurred and tilted, beside the
/// plain code: change them only by trying again.
class ScanCode extends StatelessWidget {
  const ScanCode({
    super.key,
    required this.data,
    required this.size,
    this.padding = 10,
    this.semanticsLabel = '',
    this.unreadable,
  });

  final String data;

  /// Width and height, the paper round the code included.
  final double size;

  /// Paper round the code, inside [size].
  final double padding;
  final String semanticsLabel;

  /// Shown instead when [data] is more than a code holds.
  final WidgetBuilder? unreadable;

  static const paper = MitlistColors.neutral50;
  static const ink = MitlistColors.textPrimary;

  /// The smallest square a code with the squirrel may have.
  static const roomySquare = 3.5;

  /// Below this the squirrel is a smudge.
  static const smallestSquirrel = 16.0;

  /// How many of a code's [squares] across the tile covers: about 23 %, odd
  /// as their number is (so it sits on the code's own grid), never more than
  /// a quarter.
  static int tileSquares(int squares) {
    var tile = (squares * 0.23).round();
    if (tile.isEven) tile += squares * 0.23 > tile ? 1 : -1;
    while (tile > squares * 0.25) {
      tile -= 2;
    }
    return tile;
  }

  /// How [data] is drawn in [size] on a screen with [ratio] pixels a point:
  /// the code, the width of a square, where the code starts, and how many
  /// squares the squirrel's tile covers (0: none). Null when [data] is more
  /// than a code holds.
  static ScanCodePlan? plan(
    String data, {
    required double size,
    double padding = 10,
    double ratio = 1,
  }) {
    ScanCodePlan? written(int correction, {required bool squirrel}) {
      final QrCode code;
      try {
        code = QrCode.fromData(data: data, errorCorrectLevel: correction);
        // Laying it out is what finds that it does not fit.
        QrImage(code);
      } on InputTooLongException {
        return null;
      }
      final squares = code.moduleCount;
      final room = (size - padding * 2) / squares;
      var square = (room * ratio).floorToDouble() / ratio;
      if (square <= 0) square = room;
      final tile = tileSquares(squares);
      final fits = squirrel &&
          square >= roomySquare &&
          (tile - 2) * square >= smallestSquirrel;
      if (squirrel && !fits) return null;
      return ScanCodePlan(
        code: code,
        square: square,
        at: ((size - square * squares) / 2 * ratio).floorToDouble() / ratio,
        tile: fits ? tile : 0,
      );
    }

    return written(QrErrorCorrectLevel.H, squirrel: true) ??
        written(QrErrorCorrectLevel.M, squirrel: false);
  }

  @override
  Widget build(BuildContext context) {
    final plan = ScanCode.plan(
      data,
      size: size,
      padding: padding,
      ratio: MediaQuery.devicePixelRatioOf(context),
    );
    if (plan == null) {
      return SizedBox.square(
        dimension: size,
        child: unreadable?.call(context),
      );
    }
    final squares = plan.code.moduleCount;
    final square = plan.square;
    final tileAt = plan.at + (squares - plan.tile) / 2 * square;
    return ColoredBox(
      color: paper,
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          children: [
            Positioned(
              left: plan.at,
              top: plan.at,
              child: QrImageView.withQr(
                qr: plan.code,
                size: square * squares,
                padding: EdgeInsets.zero,
                backgroundColor: paper,
                eyeStyle: const QrEyeStyle(
                  eyeShape: QrEyeShape.square,
                  color: ink,
                ),
                dataModuleStyle: const QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: ink,
                ),
                semanticsLabel: semanticsLabel,
              ),
            ),
            if (plan.tile > 0)
              Positioned(
                left: tileAt,
                top: tileAt,
                child: ColoredBox(
                  color: paper,
                  child: SizedBox.square(
                    dimension: plan.tile * square,
                    // A square of paper all round the squirrel.
                    child: Center(
                      child: BrandSquirrel(size: (plan.tile - 2) * square),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// How a [ScanCode] is drawn.
class ScanCodePlan {
  const ScanCodePlan({
    required this.code,
    required this.square,
    required this.at,
    required this.tile,
  });

  final QrCode code;

  /// The width of one of the code's squares.
  final double square;

  /// Where the code starts, from the left and from the top.
  final double at;

  /// How many squares across the squirrel's tile covers; 0 without one.
  final int tile;
}
