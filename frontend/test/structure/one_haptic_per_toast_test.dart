import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// AppToast plays its own haptic (success: light, error: failure). A
/// Haptics.success() or Haptics.failure() right before a toast makes one
/// event buzz twice, which reads as two things happening.
void main() {
  test('no haptic directly before an AppToast that plays one', () {
    final haptic = RegExp(r'Haptics\.(success|failure|light|medium)\(\)');
    final toast = RegExp(r'AppToast\.(success|error|show)\(');
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (!haptic.hasMatch(lines[i])) continue;
        // The toast follows within a few lines (an "if (!mounted) return;"
        // may sit between them).
        for (var j = i + 1; j < lines.length && j <= i + 4; j++) {
          // A toast in the catch below answers a different outcome.
          if (lines[j].contains('catch')) break;
          if (toast.hasMatch(lines[j])) {
            offenders.add('${entity.path}:${i + 1}');
            break;
          }
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Drop the Haptics call; the toast already plays one.',
    );
  });
}
