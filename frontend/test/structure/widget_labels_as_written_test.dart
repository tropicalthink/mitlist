import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// AGENTS.md: sentence case everywhere, no uppercased labels. The home screen
/// widgets are native (Glance on Android, WidgetKit on iOS), so the Dart
/// checks never read them.
void main() {
  test('home screen widgets show labels as written', () {
    const roots = [
      'android/app/src/main/kotlin/me/mitlist/widgets',
      'ios/MitlistWidgets',
      'ios/WidgetShared',
    ];
    final upper = RegExp(
      r'\.uppercase\(|\.uppercased\(|toUpperCase\(|textCase\(\.uppercase\)',
    );
    final offenders = <String>[];
    for (final root in roots) {
      expect(Directory(root).existsSync(), isTrue, reason: root);
      for (final entity in Directory(root).listSync(recursive: true)) {
        if (entity is! File) continue;
        final path = entity.path.replaceAll(r'\', '/');
        if (!path.endsWith('.kt') && !path.endsWith('.swift')) continue;
        final source = entity.readAsStringSync();
        for (final match in upper.allMatches(source)) {
          final line = '\n'.allMatches(source.substring(0, match.start)).length;
          offenders.add('$path:${line + 1} ${match[0]}');
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
