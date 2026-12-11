import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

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
const _fills = {
  // The boundary drawn over the live camera picture, not on a surface.
  'lib/screens/scanner/live_smart_capture_screen.dart',
};

void main() {
  test('no success or warning shade fixed for both modes', () {
    final shade = RegExp(r'\bMitlistColors\.(?:success|warning)\d+\b');
    final byMode = RegExp(
      r'(?:\b(?:dark|isDark|light|isLight)|Brightness\.(?:dark|light))\s*\?',
    );
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/theme/') || _fills.contains(path)) continue;
      final source = entity.readAsStringSync();
      for (final match in shade.allMatches(source)) {
        if (byMode.hasMatch(_threeLinesBefore(source, match.start))) continue;
        final line = '\n'.allMatches(source.substring(0, match.start)).length;
        offenders.add('$path:${line + 1} ${match.group(0)}');
      }
    }
    expect(offenders, isEmpty,
        reason: 'Use colorScheme.tertiary or MitlistTones.warningText.');
  });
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
