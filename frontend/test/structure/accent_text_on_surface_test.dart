import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The accent's fill shade, `colorScheme.primary` (clementine), is too light
/// for text or an icon on a surface: under 3:1 on white. Text and icons take
/// `MitlistTones.of(context).primaryText` (AGENTS.md, Design System).
///
/// Flags `…primary` anywhere in an argument that colours text or an icon,
/// either branch of a conditional included: `color:` given to a text style
/// (`TextStyle`, a `copyWith` of one, `MitlistTypography.figure` or
/// `.money`) or an icon (`AppIcon`, `Icon`, `IconThemeData`), and any
/// `iconColor:`, `accentColor:`, `textColor:`, `foregroundColor:` or
/// `labelColor:`, whatever it is given to.
/// Fills (a bar, a box, a progress ring) may keep it.
void main() {
  test('no accent fill shade as the colour of text or an icon', () {
    final primary = RegExp(r'\b(?:colorScheme|scheme|cs)\.primary\b');
    const textOrIcon = {
      'TextStyle',
      'copyWith',
      'figure',
      'money',
      'AppIcon',
      'Icon',
      'IconThemeData',
    };
    const textOrIconColour = {
      'iconColor',
      'accentColor',
      'textColor',
      'foregroundColor',
      'labelColor',
    };
    final found = <String, List<int>>{};
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/theme/') || path.startsWith('lib/l10n/')) {
        continue;
      }
      final source = entity.readAsStringSync();
      for (final match in primary.allMatches(source)) {
        final argument = _enclosingArgument(source, match.start);
        final flagged = textOrIconColour.contains(argument) ||
            (argument == 'color' &&
                textOrIcon.contains(_enclosingCall(source, match.start)));
        if (!flagged) continue;
        final line = '\n'.allMatches(source.substring(0, match.start)).length;
        (found[path] ??= []).add(line + 1);
      }
    }

    final offenders = [
      for (final MapEntry(key: path, value: lines) in found.entries)
        '$path:${lines.join(',')}',
    ];
    expect(
      offenders,
      isEmpty,
      reason: 'Use MitlistTones.of(context).primaryText for text and icons '
          'on a surface.',
    );
  });
}

/// The name of the argument whose value holds [offset]: "color" for
/// `color: on ? cs.tertiary : cs.primary`; null for a positional one.
String? _enclosingArgument(String source, int offset) {
  var depth = 0;
  var i = offset - 1;
  for (; i >= 0; i--) {
    final c = source[i];
    if (c == ')' || c == ']' || c == '}') {
      depth++;
    } else if (c == '(' || c == '[' || c == '{') {
      if (depth == 0) break;
      depth--;
    } else if (depth == 0 && (c == ',' || c == ';')) {
      break;
    }
  }
  final argument = source.substring(i + 1, offset);
  return RegExp(r'^\s*(\w+)\s*:').firstMatch(argument)?.group(1);
}

/// The name of the call whose argument list holds [offset]: "AppIcon" for
/// `AppIcon(name: …, color: …)`.
String _enclosingCall(String source, int offset) {
  var depth = 0;
  for (var i = offset - 1; i >= 0; i--) {
    final c = source[i];
    if (c == ')' || c == ']' || c == '}') {
      depth++;
    } else if (c == '(' || c == '[' || c == '{') {
      if (depth == 0) {
        final name = RegExp(r'(\w+)\s*$').firstMatch(source.substring(0, i));
        return c == '(' ? name?.group(1) ?? '' : '';
      }
      depth--;
    }
  }
  return '';
}
