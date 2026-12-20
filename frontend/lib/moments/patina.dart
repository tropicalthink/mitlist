import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Things that are loved show it (plan 072, law 6): a recipe cooked often
/// wears a little use, like a card from a recipe box. Static, drawn once
/// with its row: nothing moves and nothing runs at rest. Recipes only
/// (Restraint: no creases on lists).

/// How worn a recipe looks after [cooks] cooks: 0 new, 1 used (3 and up),
/// 2 well used (10 and up). Nothing new looks worn.
int patinaLevel(int cooks) => cooks >= 10
    ? 2
    : cooks >= 3
        ? 1
        : 0;

/// A stable number for [id], the same on every platform (String.hashCode
/// is not), so a recipe's marks sit in the same place everywhere.
int patinaSeed(String id) =>
    id.codeUnits.fold(17, (a, b) => (a * 31 + b) & 0x7fffffff);

/// The fewest cooks the house favourite has.
const houseFavouriteCooks = 5;

/// The house favourite among [cooks] (recipe id to its household count):
/// the one cooked most, at least [houseFavouriteCooks] times. A tie says
/// nothing (law 3: when unsure, nothing).
String? houseFavourite(Map<String, int> cooks) {
  String? best;
  var most = 0;
  var tied = false;
  for (final e in cooks.entries) {
    if (e.value > most) {
      best = e.key;
      most = e.value;
      tied = false;
    } else if (e.value == most) {
      tied = true;
    }
  }
  if (best == null || tied || most < houseFavouriteCooks) return null;
  return best;
}

/// Paints a recipe row's wear behind its content: faint rings where a pot
/// stood ([level] 1 one, 2 two), and a dog-eared corner on the house
/// favourite ([dogEar]). Placed by [seed], the same every time for one
/// recipe.
class RecipePatinaPainter extends CustomPainter {
  const RecipePatinaPainter({
    required this.level,
    required this.dogEar,
    required this.seed,
    required this.mark,
    required this.flap,
    required this.fold,
    required this.paper,
    this.rtl = false,
  });

  final int level;
  final bool dogEar;
  final int seed;

  /// The rings' colour (the text colour, very faint).
  final Color mark;

  /// The dog-ear's turned-over paper, its fold line, and the page under it.
  final Color flap;
  final Color fold;
  final Color paper;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (level > 0) _rings(canvas, size);
    if (dogEar) _corner(canvas, size);
  }

  void _rings(Canvas canvas, Size size) {
    final r = math.min(size.height * 0.36, 22.0);
    // Behind the quiet end of the row, clear of the title's first words.
    final x = size.width * (0.62 + 0.18 * ((seed % 97) / 97));
    final cx = rtl ? size.width - x : x;
    final cy = size.height * (0.42 + 0.16 * ((seed % 89) / 89));
    final start = (seed % 360) * math.pi / 180;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    paint
      ..color = mark.withValues(alpha: mark.a * (level >= 2 ? 1 : 0.7))
      ..strokeWidth = 1.6;
    canvas.drawArc(Rect.fromCircle(center: Offset(cx, cy), radius: r), start,
        math.pi * 1.45, false, paint);
    if (level >= 2) {
      paint.strokeWidth = 1.1;
      canvas.drawArc(
        Rect.fromCircle(center: Offset(cx + r * 0.35, cy - r * 0.2), radius: r),
        start + 2.1,
        math.pi * 0.9,
        false,
        paint,
      );
    }
  }

  void _corner(Canvas canvas, Size size) {
    const d = 12.0;
    final w = size.width;
    final corner = rtl
        ? (Path()
          ..moveTo(0, 0)
          ..lineTo(d, 0)
          ..lineTo(0, d)
          ..close())
        : (Path()
          ..moveTo(w, 0)
          ..lineTo(w - d, 0)
          ..lineTo(w, d)
          ..close());
    final turned = rtl
        ? (Path()
          ..moveTo(d, 0)
          ..lineTo(d, d)
          ..lineTo(0, d)
          ..close())
        : (Path()
          ..moveTo(w - d, 0)
          ..lineTo(w - d, d)
          ..lineTo(w, d)
          ..close());
    canvas
      ..drawPath(corner, Paint()..color = paper)
      ..drawPath(turned, Paint()..color = flap)
      ..drawPath(
        turned,
        Paint()
          ..color = fold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
  }

  @override
  bool shouldRepaint(RecipePatinaPainter old) =>
      old.level != level ||
      old.dogEar != dogEar ||
      old.seed != seed ||
      old.mark != mark ||
      old.flap != flap ||
      old.fold != fold ||
      old.paper != paper ||
      old.rtl != rtl;
}
