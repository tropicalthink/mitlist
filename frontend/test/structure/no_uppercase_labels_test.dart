import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Labels are shown as written, in sentence case (AGENTS.md): no screen,
// sheet or widget upper-cases a label. Upper-casing an invite code, a
// currency code or a person's initials is fine; those patterns are allowed.
final RegExp _allowed = RegExp(
  r'(\]\.toUpperCase|\]\}'
  "'"
  r'\.toUpperCase|substring\(0, 1\)\.toUpperCase'
  r'|(code|Code|invite|val|\bc|normalized)[\w.()]*\.toUpperCase)',
);

void main() {
  test('no label is upper-cased in code', () {
    final offenders = <String>[];
    for (final dir in ['lib/screens', 'lib/sheets', 'lib/widgets']) {
      for (final file in Directory(dir).listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (!line.contains('toUpperCase()')) continue;
          if (_allowed.hasMatch(line)) continue;
          offenders.add('${file.path}:${i + 1}: ${line.trim()}');
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
