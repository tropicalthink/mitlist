import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The calm direction (AGENTS.md, Motion): no celebrations such as confetti
/// outside the pinwall board.
void main() {
  test('no confetti outside the pinwall board', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.contains('/pinwall')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains('package:confetti') ||
            lines[i].contains('ConfettiWidget(')) {
          offenders.add('$path:${i + 1}');
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
