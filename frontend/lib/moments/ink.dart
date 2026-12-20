import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/member_colors.dart';

/// A person's hand (plan 072, law 1): how their marks are drawn. Derived
/// from the person's id alone, so every phone draws Sam's ticks the same
/// way without storing anything, and nobody is ever told.
@immutable
class InkHand {
  const InkHand._({
    required this.seed,
    required this.angle,
    required this.overshoot,
    required this.taper,
    required this.pace,
    required this.lean,
    required this.weight,
  });

  /// The FNV-1a hash of the id the hand came from.
  final int seed;

  /// How far the whole tick is turned, in radians, within ±6°.
  final double angle;

  /// How far the long stroke runs past where it means to stop, as a share
  /// of its length (0.02 to 0.12).
  final double overshoot;

  /// The share of the long stroke the pen spends lifting (0.25 to 0.45).
  final double taper;

  /// How long a stroke takes against the average hand (0.85 to 1.2).
  final double pace;

  /// Where the tick turns, as a share of its width (0.30 to 0.42): a low
  /// turn makes a short first stroke.
  final double lean;

  /// How hard the pen presses (0.85 to 1.15).
  final double weight;

  /// A hand nobody owns: the middle of every range. Ticks whose maker is
  /// not known are drawn in it.
  static const InkHand plain = InkHand._(
    seed: 0,
    angle: 0,
    overshoot: 0.06,
    taper: 0.35,
    pace: 1,
    lean: 0.36,
    weight: 1,
  );

  static final Map<String, InkHand> _cache = {};

  /// [userId]'s hand. The same id gives the same hand on every device.
  static InkHand of(String? userId) {
    if (userId == null || userId.isEmpty) return plain;
    return _cache.putIfAbsent(userId, () => _derive(userId));
  }

  static InkHand _derive(String userId) {
    var hash = 0x811c9dc5;
    for (final unit in userId.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    // Five independent-looking draws from one hash (a small xorshift).
    var state = hash == 0 ? 0x9e3779b9 : hash;
    double next() {
      state ^= (state << 13) & 0xffffffff;
      state ^= state >> 17;
      state ^= (state << 5) & 0xffffffff;
      state &= 0xffffffff;
      return state / 0xffffffff;
    }

    double between(double a, double b) => a + (b - a) * next();
    return InkHand._(
      seed: hash,
      angle: between(-6, 6) * math.pi / 180,
      overshoot: between(0.02, 0.12),
      taper: between(0.25, 0.45),
      pace: between(0.85, 1.2),
      lean: between(0.30, 0.42),
      weight: between(0.85, 1.15),
    );
  }

  @override
  bool operator ==(Object other) => other is InkHand && other.seed == seed;

  @override
  int get hashCode => seed;
}

/// A person's ink: their member colour (theme/member_colors.dart) as a pen
/// would write it. The note colours are pastel; ink keeps their hue and
/// deepens (light mode) or brightens (dark mode) until a mark reads at 3:1
/// on the surface it is written on, the contrast a checkbox's state needs
/// (WCAG 1.4.11).
abstract final class InkColor {
  static final Map<(int, Brightness, int), Color> _cache = {};

  /// The full-strength ink of [userId] in [roster] (a tick's own stroke).
  static Color of(
    String userId,
    Brightness brightness, {
    Iterable<String> roster = const [],
    required Color surface,
  }) {
    final slot = MemberColors.indexFor(userId, roster);
    return _cache.putIfAbsent(
      (slot, brightness, surface.toARGB32()),
      () => _ink(
        MemberColors.of(userId, brightness, roster).background,
        brightness,
        surface,
      ),
    );
  }

  /// Ink nobody owns: a pencil grey that holds 3:1 on [surface].
  static Color plain(ColorScheme scheme) => scheme.outline;

  /// The faint strength a dry mark keeps on words (a strike, an
  /// underline): a pencil, never a filled colour.
  static const double faint = 0.55;

  /// The ink of someone who no longer lives there (plan 072, thread 8):
  /// their colour stays on everything they did, faded toward the pencil
  /// grey, never removed. Between two inks that each hold 3:1 on the
  /// surface, so the mark still reads.
  static Color faded(Color ink, ColorScheme scheme) =>
      Color.lerp(ink, plain(scheme), 0.5)!;

  static Color _ink(Color note, Brightness brightness, Color surface) {
    final hsl = HSLColor.fromColor(note);
    final dark = brightness == Brightness.dark;
    var candidate = hsl
        .withSaturation(math.max(hsl.saturation, dark ? 0.55 : 0.5))
        .withLightness(dark ? 0.68 : 0.40);
    for (var i = 0; i < 20 && contrast(candidate.toColor(), surface) < 3; i++) {
      candidate = candidate.withLightness(
        (candidate.lightness + (dark ? 0.03 : -0.03)).clamp(0.0, 1.0),
      );
    }
    return candidate.toColor();
  }

  /// WCAG contrast ratio of [a] on [b].
  static double contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = math.max(la, lb);
    final lo = math.min(la, lb);
    return (hi + 0.05) / (lo + 0.05);
  }
}
