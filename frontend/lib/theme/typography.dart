import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'colors.dart';

/// Space Grotesk carries the brand in titles; Inter, a neutral text face,
/// sets everything a person reads or operates; JetBrains Mono is for money
/// amounts only. Body text has no extra tracking.
class MitlistTypography {
  /// Bundled brand face for titles and headings. See pubspec `fonts:`.
  static const String groteskFamily = 'Space Grotesk';

  /// Bundled neutral text face for body copy, labels and controls.
  static const String bodyFamily = 'Inter';

  /// Bundled monospace face, for money amounts only.
  static const String monoFamily = 'JetBrains Mono';

  static TextStyle _style(
    String family, {
    required double size,
    required FontWeight weight,
    required double height,
    double spacing = 0,
    required Color color,
  }) {
    return TextStyle(
      fontFamily: family,
      // Every face is in the app. Flutter's own list for desktops of what may
      // be installed would be looked up in the system for each new style.
      fontFamilyFallback: const [],
      fontSize: size,
      fontWeight: weight,
      height: height,
      letterSpacing: spacing,
      color: color,
    );
  }

  /// One step heavier, for the "bold text" readability setting: w400/w500 →
  /// w600, w600 → w700, w700 stays put. The bundled faces are variable fonts,
  /// so the in-between weights render as real weights rather than a synthetic
  /// smear.
  static TextStyle? _heavier(TextStyle? style) {
    if (style == null) return style;
    return switch (style.fontWeight) {
      FontWeight.w400 ||
      FontWeight.w500 =>
        style.copyWith(fontWeight: FontWeight.w600),
      FontWeight.w600 => style.copyWith(fontWeight: FontWeight.w700),
      _ => style,
    };
  }

  static TextTheme _bolder(TextTheme base) => TextTheme(
        displayLarge: _heavier(base.displayLarge),
        displayMedium: _heavier(base.displayMedium),
        displaySmall: _heavier(base.displaySmall),
        headlineLarge: _heavier(base.headlineLarge),
        headlineMedium: _heavier(base.headlineMedium),
        headlineSmall: _heavier(base.headlineSmall),
        titleLarge: _heavier(base.titleLarge),
        titleMedium: _heavier(base.titleMedium),
        titleSmall: _heavier(base.titleSmall),
        bodyLarge: _heavier(base.bodyLarge),
        bodyMedium: _heavier(base.bodyMedium),
        bodySmall: _heavier(base.bodySmall),
        labelLarge: _heavier(base.labelLarge),
        labelMedium: _heavier(base.labelMedium),
        labelSmall: _heavier(base.labelSmall),
      );

  /// The light text theme, optionally in the heavier weights the readability
  /// setting asks for.
  static TextTheme lightTextThemeWith({bool bold = false}) {
    final base = _textTheme(
      ink: MitlistColors.textPrimary,
      muted: MitlistColors.textSecondary,
      faint: MitlistColors.textTertiary,
    );
    return bold ? _bolder(base) : base;
  }

  /// The dark text theme, optionally in the heavier weights the readability
  /// setting asks for.
  static TextTheme darkTextThemeWith({bool bold = false}) {
    final base = _textTheme(
      ink: MitlistColors.surfaceSoft,
      muted: MitlistColors.neutral300,
      faint: MitlistColors.neutral400,
    );
    return bold ? _bolder(base) : base;
  }

  static TextTheme _textTheme({
    required Color ink,
    required Color muted,
    required Color faint,
  }) {
    TextStyle title(double size, double height, {double spacing = 0}) =>
        _style(groteskFamily,
            size: size,
            weight: FontWeight.w700,
            height: height,
            spacing: spacing,
            color: ink);
    TextStyle text(double size, FontWeight weight, double height,
            {Color? color}) =>
        _style(bodyFamily,
            size: size, weight: weight, height: height, color: color ?? ink);
    return TextTheme(
      displayLarge: title(57, 64 / 57, spacing: -0.25),
      displayMedium: title(45, 52 / 45),
      displaySmall: title(36, 44 / 36),
      headlineLarge: title(32, 40 / 32),
      headlineMedium: title(28, 36 / 28),
      headlineSmall: title(24, 32 / 24),
      titleLarge: title(22, 28 / 22),
      titleMedium: text(16, FontWeight.w600, 24 / 16),
      titleSmall: text(14, FontWeight.w600, 20 / 14),
      bodyLarge: text(16, FontWeight.w400, 24 / 16),
      bodyMedium: text(14, FontWeight.w400, 20 / 14),
      bodySmall: text(12, FontWeight.w400, 16 / 12, color: muted),
      labelLarge: text(14, FontWeight.w600, 20 / 14),
      labelMedium: text(12, FontWeight.w500, 16 / 12, color: muted),
      labelSmall: text(11, FontWeight.w500, 16 / 11, color: faint),
    );
  }

  /// The caller names the colour: a fixed one cannot be read in both themes.
  static TextStyle labelXSmall({required Color color}) => _style(
        bodyFamily,
        size: 10,
        weight: FontWeight.w500,
        height: 1.2,
        color: color,
      );

  /// The size to set a heading of [size] in, so that with large letters it
  /// grows by as much as the text around it and no more: what a heading is
  /// larger by stays as it is, or a few words of it fill the page.
  static double headingSize(TextScaler scaler, double size) {
    const reading = 16.0;
    final scaled = scaler.scale(size);
    final most = scaler.scale(reading) + math.max(0, size - reading);
    return scaled > most ? size * most / scaled : size;
  }

  /// A money amount: monospace with tabular figures, so amounts line up in a
  /// column. Nothing else is set in mono.
  static TextStyle money({Color? color, FontWeight weight = FontWeight.w700}) =>
      TextStyle(
        fontFamily: monoFamily,
        fontFeatures: const [FontFeature.tabularFigures()],
        fontSize: 14,
        fontWeight: weight,
        height: 1.43,
        letterSpacing: 0,
        color: color ?? MitlistColors.textPrimary,
      );

  /// [amount] set in [style] (a [money] style), with the spaces in it
  /// ("18,20 €", "€ 2,49", "1 234,56 €") in the text face: a monospace space
  /// is a whole digit wide, which reads as a gap before the currency.
  static TextSpan moneySpan(String amount, TextStyle? style) {
    final spaces = RegExp('[\u0020\u00a0\u2009\u202f]+');
    final spaceStyle = (style ?? const TextStyle())
        .copyWith(fontFamily: bodyFamily, fontFeatures: const []);
    final children = <TextSpan>[];
    var at = 0;
    for (final m in spaces.allMatches(amount)) {
      if (m.start > at) {
        children.add(TextSpan(text: amount.substring(at, m.start)));
      }
      children.add(TextSpan(text: m[0], style: spaceStyle));
      at = m.end;
    }
    if (at < amount.length) children.add(TextSpan(text: amount.substring(at)));
    return TextSpan(style: style, children: children);
  }

  /// A value that is not money (a count, a quantity, a step number, a code):
  /// the text face with tabular figures.
  static TextStyle figure(
          {Color? color, FontWeight weight = FontWeight.w700}) =>
      TextStyle(
        fontFamily: bodyFamily,
        fontFeatures: const [FontFeature.tabularFigures()],
        fontSize: 14,
        fontWeight: weight,
        height: 1.43,
        letterSpacing: 0,
        color: color ?? MitlistColors.textPrimary,
      );
}
