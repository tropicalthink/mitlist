import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// AGENTS.md, design system: the heavy 2px border belongs to solid buttons
/// and the one highlight card (AppButton, AppCard(highlight: true)), both
/// drawn in ink. Panels, bars and rows take a 1px outlineVariant hairline,
/// and controls and marks a 1px outline, so a 2px outline border anywhere in
/// a decoration is the calm direction slipping back to the old heavy boxes.
void main() {
  test('no 2px outline borders on containers', () {
    final heavy = RegExp(
      r'(Border\.all\(|(top|bottom|left|right):\s*BorderSide\()\s*'
      r'color:\s*[\w.()]+\.(outline|outlineVariant),\s*width:\s*2(\.0)?\s*[,)]',
    );
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final match in heavy.allMatches(source)) {
        final line = '\n'.allMatches(source.substring(0, match.start)).length;
        offenders.add('${entity.path}:${line + 1}');
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Use a 1px outlineVariant hairline on a container, or a 1px '
          'outline on a control or mark.',
    );
  });
}
