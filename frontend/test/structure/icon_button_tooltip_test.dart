import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// An icon button shows no words, so its tooltip is its name: what a screen
/// reader says and what a long press shows (AGENTS.md, Anti-Patterns).
///
/// Flags every `IconButton(` (and its `.filled`, `.outlined` ... forms)
/// whose arguments carry no `tooltip:`.
void main() {
  test('every IconButton has a tooltip', () {
    final call =
        RegExp(r'\bIconButton(?:\.(?:filled|filledTonal|outlined))?\(');
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/l10n/')) continue;
      final source = entity.readAsStringSync();
      for (final match in call.allMatches(source)) {
        if (_arguments(source, match.end).contains('tooltip:')) continue;
        final line = '\n'.allMatches(source.substring(0, match.start)).length;
        offenders.add('$path:${line + 1}');
      }
    }
    expect(offenders, isEmpty,
        reason: 'Give each IconButton a tooltip from l10n.');
  });
}

/// The argument list that opens just before [start], up to its closing
/// bracket.
String _arguments(String source, int start) {
  var depth = 1;
  var i = start;
  while (depth > 0 && i < source.length) {
    final c = source[i];
    if (c == '(') depth++;
    if (c == ')') depth--;
    i++;
  }
  return source.substring(start, i);
}
