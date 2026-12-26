import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/theme.dart';

/// Every face the app writes with is in the app. A style that names others to
/// fall back on (Flutter's own do on a desktop) has each of them looked up in
/// the system the first time it is used, in the frame that uses it.
void main() {
  for (final (name, theme) in [
    ('light', MitlistTheme.light),
    ('dark', MitlistTheme.dark),
  ]) {
    test('no text style of the $name theme names a font to fall back on', () {
      for (final text in [theme.textTheme, theme.primaryTextTheme]) {
        for (final style in [
          text.displayLarge,
          text.displayMedium,
          text.displaySmall,
          text.headlineLarge,
          text.headlineMedium,
          text.headlineSmall,
          text.titleLarge,
          text.titleMedium,
          text.titleSmall,
          text.bodyLarge,
          text.bodyMedium,
          text.bodySmall,
          text.labelLarge,
          text.labelMedium,
          text.labelSmall,
        ]) {
          expect(style!.fontFamilyFallback ?? const [], isEmpty,
              reason: '$style');
        }
      }
    });
  }
}
