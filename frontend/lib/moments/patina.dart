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

/// Whether recipe rows show their wear. Off for 1.1.2 (owner, 2026-12-20): the
/// rings and the folded corner read as a drawing glitch, to be redone.
const recipePatinaShown = false;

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

  /// A pot's ring left on the page: a whole circle, wider than the row is
  /// tall, so the row's edge cuts it as a page edge would (a partial arc
  /// alone reads as a spinner). Its tide line is darker on one side.
  void _rings(Canvas canvas, Size size) {
    final r = math.min(size.height * 0.62, 40.0);
    // Scrambled, so ids that differ by a letter still land apart.
    final s = (seed * 2654435761) & 0x7fffffff;
    // Behind the quiet end of the row, clear of the title's first words.
    final x = size.width * (0.5 + 0.28 * ((s % 97) / 97));
    final cx = rtl ? size.width - x : x;
    final cy = size.height * (0.3 + 0.6 * (((s >> 8) % 89) / 89));
    final tide = ((s >> 4) % 360) * math.pi / 180;
    final alpha = mark.a * (level >= 2 ? 1 : 0.75);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    void ring(Offset c, double radius) {
      final box = Rect.fromCircle(center: c, radius: radius);
      canvas.drawCircle(
          c,
          radius,
          paint
            ..color = mark.withValues(alpha: alpha * 0.8)
            ..strokeWidth = 2.4);
      canvas.drawArc(
          box.deflate(0.8),
          tide,
          math.pi * 0.8,
          false,
          paint
            ..color = mark.withValues(alpha: alpha)
            ..strokeWidth = 1.2);
    }

    ring(Offset(cx, cy), r);
    if (level >= 2) ring(Offset(cx + (rtl ? -r : r) * 0.45, cy - r * 0.3), r);
    canvas.restore();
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
