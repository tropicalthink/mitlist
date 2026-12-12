import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// AGENTS.md: use `mitlistColors`, never `Color(0x...)`. A colour written
/// in place skips the theme, so it never follows dark mode or a token change.
void main() {
  test('colours come from lib/theme', () {
    final raw = RegExp(r'Color\(0x');
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/theme/')) continue;
      final source = entity.readAsStringSync();
      for (final match in raw.allMatches(source)) {
        final line = '\n'.allMatches(source.substring(0, match.start)).length;
        offenders.add('$path:${line + 1}');
      }
    }
    expect(offenders, isEmpty, reason: 'Add a token to lib/theme/colors.dart.');
  });
}
