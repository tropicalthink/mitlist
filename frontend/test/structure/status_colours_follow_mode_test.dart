import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/accent.dart';
import 'package:mitlist/theme/colors.dart';
import 'package:mitlist/theme/theme.dart';

/// A success or warning shade fixed for both modes cannot read on both: the
/// green that is dark enough for text on the light paper is too dark on the
/// dark one, and the mid shades fail on both (`success500` on white is
/// 2.5:1). Text and icons take the theme's: `colorScheme.tertiary` for
/// success, `MitlistTones.of(context).warningText` for warning
/// (AGENTS.md, Design System).
///
/// Flags `MitlistColors.success…` and `MitlistColors.warning…` outside
/// lib/theme unless the expression picks the shade by brightness
/// (`dark ? … : …`), or the file only strokes or fills with it ([_fills]).
/// A shade picked by brightness must still reach 4.5:1 on its own mode's
/// surfaces, unless it is a background or fill (`success600` on white is
/// 3.8:1).
const _fills = {
  // The boundary drawn over the live camera picture, not on a surface.
  'lib/screens/scanner/live_smart_capture_screen.dart',
};

const _shades = <String, Color>{
  'success50': MitlistColors.success50,
  'success100': MitlistColors.success100,
  'success200': MitlistColors.success200,
  'success300': MitlistColors.success300,
  'success400': MitlistColors.success400,
  'success500': MitlistColors.success500,
  'success600': MitlistColors.success600,
  'success700': MitlistColors.success700,
  'success800': MitlistColors.success800,
  'success900': MitlistColors.success900,
  'success950': MitlistColors.success950,
  'warning50': MitlistColors.warning50,
  'warning100': MitlistColors.warning100,
  'warning200': MitlistColors.warning200,
  'warning300': MitlistColors.warning300,
  'warning400': MitlistColors.warning400,
  'warning500': MitlistColors.warning500,
  'warning600': MitlistColors.warning600,
  'warning700': MitlistColors.warning700,
  'warning800': MitlistColors.warning800,
  'warning900': MitlistColors.warning900,
  'warning950': MitlistColors.warning950,
};

void main() {
  test('no success or warning shade fixed for both modes', () {
    final shade = RegExp(r'\bMitlistColors\.((?:success|warning)\d+)\b');
    final byMode = RegExp(
      r'(?:\b(dark|isDark|light|isLight)|Brightness\.(dark|light))\s*\?',
    );
    final surfaces = {
      for (final dark in [false, true]) dark: _surfaces(dark),
    };
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/theme/') || _fills.contains(path)) continue;
      final source = entity.readAsStringSync();
      for (final match in shade.allMatches(source)) {
        final line = '\n'.allMatches(source.substring(0, match.start)).length;
        final before = _threeLinesBefore(source, match.start);
        final picks = byMode.allMatches(before).lastOrNull;
        if (picks == null) {
          offenders.add('$path:${line + 1} ${match.group(0)}');
          continue;
        }
        final argument = _enclosingArgument(source, match.start) ?? '';
        if (RegExp('background|fill|container', caseSensitive: false)
            .hasMatch(argument)) {
          continue;
        }
        // `dark ? a : b`: a is the dark mode's, b (after the colon) the
        // light one's; `light ? a : b` the other way round.
        final condition = picks.group(1) ?? picks.group(2)!;
        final firstIsDark = condition.toLowerCase().contains('dark');
        final second = before.substring(picks.end).contains(':');
        final dark = firstIsDark != second;
        final colour = _shades[match.group(1)]!;
        for (final s in surfaces[dark]!.entries) {
          final ratio = _contrast(colour, s.value);
          if (ratio < 4.5) {
            offenders.add('$path:${line + 1} ${match.group(0)} on the '
                '${dark ? 'dark' : 'light'} ${s.key} is '
                '${ratio.toStringAsFixed(2)}:1');
            break;
          }
        }
      }
    }
    expect(offenders, isEmpty,
        reason: 'Use colorScheme.tertiary or MitlistTones.warningText.');
  });
}

Map<String, Color> _surfaces(bool dark) {
  final theme = dark
      ? MitlistTheme.darkWith(MitlistAccent.values.first)
      : MitlistTheme.lightWith(MitlistAccent.values.first);
  final cs = theme.colorScheme;
  return {
    'surface': cs.surface,
    'surfaceContainerLow': cs.surfaceContainerLow,
    'scaffold': theme.scaffoldBackgroundColor,
    'card': theme.cardTheme.color!,
  };
}

/// WCAG 2.x contrast ratio between two opaque colours.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// The source from three lines above [offset] up to it: enough to hold the
/// `cond ? a : b` that picks a shade.
String _threeLinesBefore(String source, int offset) {
  var start = offset;
  var lines = 0;
  while (lines < 4 && start > 0) {
    start--;
    if (source[start] == '\n') lines++;
  }
  return source.substring(start, offset);
}

/// The name of the argument whose value holds [offset]: "background" for
/// `background: light ? a : b`; null for a positional one or a return.
String? _enclosingArgument(String source, int offset) {
  var depth = 0;
  var i = offset - 1;
  for (; i >= 0; i--) {
    final c = source[i];
    if (c == ')' || c == ']' || c == '}') {
      depth++;
    } else if (c == '(' || c == '[' || c == '{') {
      if (depth == 0) break;
      depth--;
    } else if (depth == 0 && (c == ',' || c == ';')) {
      break;
    }
  }
  final argument = source.substring(i + 1, offset);
  return RegExp(r'^\s*(\w+)\s*:').firstMatch(argument)?.group(1);
}
