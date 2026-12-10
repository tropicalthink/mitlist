import 'package:flutter/material.dart';

import '../../theme/colors.dart';
import '../../theme/spacing.dart';

/// The household's seats: one solid circle per member already here, dashed
/// circles for the empty chairs. Empty chairs ask to be filled — no sentence
/// required.
class InviteSeats extends StatelessWidget {
  const InviteSeats({
    super.key,
    required this.members,
    this.seats = 3,
    this.emptyColor,
  });

  /// How many people are actually in the household.
  final int members;

  /// Total chairs drawn; clamped so at least one empty chair shows while the
  /// household is short of it.
  final int seats;

  /// Outline of the empty chairs. Defaults to ink on paper; a card on the
  /// app surface passes a theme colour so the chairs show in dark mode.
  final Color? emptyColor;

  @override
  Widget build(BuildContext context) {
    const ink = MitlistColors.textPrimary;
    final total = members >= seats ? members + 1 : seats;
    const size = 22.0;

    return Row(
      children: [
        for (var i = 0; i < total; i++) ...[
          if (i > 0) const SizedBox(width: MitlistSpacing.space2),
          if (i < members)
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: MitlistColors.primary500,
                border: Border.all(
                  color: MitlistColors.borderPrimary,
                  width: 2,
                ),
              ),
              child: const Icon(Icons.person, size: 13, color: Colors.white),
            )
          else
            _DashedBox(
              size: size,
              color: emptyColor ?? ink.withValues(alpha: 0.40),
              circle: true,
            ),
        ],
      ],
    );
  }
}

class _DashedBox extends StatelessWidget {
  const _DashedBox(
      {required this.size, required this.color, this.circle = false});

  final double size;
  final Color color;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _DashedShapePainter(color: color, circle: circle),
    );
  }
}

class _DashedShapePainter extends CustomPainter {
  const _DashedShapePainter({
    required this.color,
    this.circle = false,
    this.strokeWidth = 2,
    this.dash = 3.5,
    this.gap = 3,
  });

  final Color color;
  final bool circle;
  final double strokeWidth;
  final double dash;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    final inset = strokeWidth / 2;
    final rect = Rect.fromLTWH(
      inset,
      inset,
      size.width - strokeWidth,
      size.height - strokeWidth,
    );
    final path = Path();
    if (circle) {
      path.addOval(rect);
    } else {
      path.addRect(rect);
    }

    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(
          metric.extractPath(distance, distance + dash),
          paint,
        );
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedShapePainter oldDelegate) =>
      color != oldDelegate.color ||
      circle != oldDelegate.circle ||
      strokeWidth != oldDelegate.strokeWidth;
}
