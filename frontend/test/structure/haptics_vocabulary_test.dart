import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every haptic goes through utils/haptics.dart, so the same kind of moment
/// feels the same on every screen (a tick is light everywhere, finishing is
/// never a heavy thud) and a toast's own haptic is not doubled by a raw call
/// the one_haptic_per_toast check cannot see.
void main() {
  test('no raw HapticFeedback outside utils/haptics.dart', () {
    final raw = RegExp(r'HapticFeedback\.');
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('utils/haptics.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (raw.hasMatch(lines[i])) offenders.add('${entity.path}:${i + 1}');
      }
    }
    expect(offenders, isEmpty, reason: 'Call Haptics.light() and friends.');
  });
}
