import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/accent.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/app_button.dart';

/// WCAG 2.x contrast ratio between two opaque colours.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

String _hex(Color c) =>
    '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';

void _expectAtLeast(double min, Color fg, Color bg, String what) {
  final ratio = _contrast(fg, bg);
  expect(ratio, greaterThanOrEqualTo(min),
      reason: '$what: ${_hex(fg)} on ${_hex(bg)} is '
          '${ratio.toStringAsFixed(2)}:1, needs $min:1');
}

void main() {
  for (final accent in MitlistAccent.values) {
    for (final dark in [false, true]) {
      final theme =
          dark ? MitlistTheme.darkWith(accent) : MitlistTheme.lightWith(accent);
      final cs = theme.colorScheme;
      final mode = '${accent.name} ${dark ? 'dark' : 'light'}';
      final surfaces = {
        'surface': cs.surface,
        'surfaceContainerLow': cs.surfaceContainerLow,
        'scaffold': theme.scaffoldBackgroundColor,
        'card': theme.cardTheme.color!,
      };

      test('$mode: asked for high contrast, text reaches 7:1 and lines 4.5:1',
          () {
        final strong = dark
            ? MitlistTheme.darkWith(accent, highContrast: true)
            : MitlistTheme.lightWith(accent, highContrast: true);
        final t = strong.textTheme;
        final c = strong.colorScheme;
        final tones = strong.extension<MitlistTones>()!;
        for (final s in [c.surface, c.surfaceContainerLow]) {
          for (final (what, ink) in [
            ('quiet text', c.onSurfaceVariant),
            ('small text', t.bodySmall!.color!),
            ('labels', t.labelSmall!.color!),
            ('accent text', tones.primaryText),
            ('hint', strong.inputDecorationTheme.hintStyle!.color!),
          ]) {
            _expectAtLeast(7, ink, s, what);
          }
          for (final (what, ink) in [
            ('success', c.tertiary),
            ('error', c.error),
            ('warning', tones.warningText),
            ('controls', c.outline),
            ('dividers', c.outlineVariant),
          ]) {
            _expectAtLeast(4.5, ink, s, what);
          }
        }
      });

      test('$mode: text reaches 4.5:1 on every surface', () {
        final t = theme.textTheme;
        final inks = {
          'onSurface': cs.onSurface,
          'onSurfaceVariant': cs.onSurfaceVariant,
          'success text (tertiary)': cs.tertiary,
          'warning text': theme.extension<MitlistTones>()!.warningText,
          'error text': cs.error,
          'bodySmall': t.bodySmall!.color!,
          'labelMedium': t.labelMedium!.color!,
          'labelSmall': t.labelSmall!.color!,
          'hint': theme.inputDecorationTheme.hintStyle!.color!,
        };
        for (final s in surfaces.entries) {
          for (final i in inks.entries) {
            _expectAtLeast(4.5, i.value, s.value, '${i.key} on ${s.key}');
          }
        }
      });

      test('$mode: labels on filled colours reach 4.5:1', () {
        _expectAtLeast(4.5, cs.onPrimary, cs.primary, 'onPrimary');
        _expectAtLeast(4.5, cs.onTertiary, cs.tertiary, 'onTertiary (success)');
        _expectAtLeast(4.5, cs.onError, cs.error, 'onError');
        _expectAtLeast(4.5, cs.onPrimaryContainer, cs.primaryContainer,
            'onPrimaryContainer');
        // The tab you are on, in 11 px.
        _expectAtLeast(7, cs.onPrimaryFixed, cs.primaryFixed, 'onPrimaryFixed');
        _expectAtLeast(4.5, cs.onTertiaryContainer, cs.tertiaryContainer,
            'onTertiaryContainer');
        _expectAtLeast(
            4.5, cs.onErrorContainer, cs.errorContainer, 'onErrorContainer');
      });

      test('$mode: control borders reach 3:1 on every surface', () {
        for (final s in surfaces.entries) {
          _expectAtLeast(3, cs.outline, s.value, 'outline on ${s.key}');
        }
      });

      test('$mode: success is green, not a neutral', () {
        final hsl = HSLColor.fromColor(cs.tertiary);
        expect(hsl.hue, inInclusiveRange(120, 180),
            reason: 'tertiary ${_hex(cs.tertiary)} should read as green');
        expect(hsl.saturation, greaterThan(0.5));
      });

      testWidgets('$mode: every AppButton label reaches 4.5:1', (tester) async {
        for (final variant in AppButtonVariant.values) {
          for (final color in AppButtonColor.values) {
            await tester.pumpWidget(MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Center(
                  child: AppButton(
                    text: 'Go',
                    variant: variant,
                    color: color,
                    onPressed: () {},
                  ),
                ),
              ),
            ));
            final label = tester.widget<Text>(find.descendant(
                of: find.byType(AppButton), matching: find.byType(Text)));
            final box = tester.widget<AnimatedContainer>(find
                .descendant(
                    of: find.byType(AppButton),
                    matching: find.byType(AnimatedContainer))
                .first);
            final fill = (box.decoration! as BoxDecoration).color!;
            final bg = fill.a == 0 ? theme.scaffoldBackgroundColor : fill;
            _expectAtLeast(4.5, label.style!.color!, bg,
                '${variant.name} ${color.name} button');
          }
        }
      });
    }
  }
}
