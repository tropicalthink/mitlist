import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// AGENTS.md, design system: no offset shadows; `MitlistShadows.lifted` only
/// for what floats over the screen. The cork, tape and pinned-paper shadows
/// belong to the pinwall board alone. A shadow drawn anywhere else is the old
/// heavy style coming back.
void main() {
  test('offset shadows only on the pinwall board', () {
    const board = [
      'lib/theme/',
      'lib/widgets/pinwall/',
      'lib/widgets/board/',
      'lib/screens/pinwall/',
    ];
    final shadow = RegExp(r'BoxShadow\(|MitlistShadows\.(?!lifted\b)\w+');
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (board.any(path.startsWith)) continue;
      final source = entity.readAsStringSync();
      for (final match in shadow.allMatches(source)) {
        final line = '\n'.allMatches(source.substring(0, match.start)).length;
        offenders.add('$path:${line + 1} ${match[0]}');
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Use MitlistShadows.lifted for something that floats over the '
          'screen, else a 1px outlineVariant hairline.',
    );
  });
}
