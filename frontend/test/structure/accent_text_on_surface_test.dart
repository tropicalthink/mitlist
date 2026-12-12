import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The accent's fill shade, `colorScheme.primary` (clementine), is too light
/// for text or an icon on a surface: under 3:1 on white. Text and icons take
/// `MitlistTones.of(context).primaryText` (AGENTS.md, Design System).
///
/// Flags `…primary` anywhere in an argument that colours text or an icon,
/// either branch of a conditional included: `color:` given to a text style
/// (`TextStyle`, a `copyWith` of one, any `MitlistTypography` style) or an
/// icon (`AppIcon`, `Icon`, `IconThemeData`), and any `iconColor:`,
/// `accentColor:`, `textColor:`, `foregroundColor:`, `labelColor:` or
/// `accent:`, whatever it is given to. A local the shade is assigned to
/// (`final color = selected ? cs.primary : …`) counts when it is later given
/// as one of those in the same block.
/// Fills (a bar, a box, a progress ring) may keep it.
void main() {
  test('no accent fill shade as the colour of text or an icon', () {
    final primary = RegExp(r'\b(?:colorScheme|scheme|cs|theme)\.primary\b');
    final found = <String, List<int>>{};
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/theme/') || path.startsWith('lib/l10n/')) {
        continue;
      }
      final source = entity.readAsStringSync();
      for (final match in primary.allMatches(source)) {
        if (!_coloursTextOrIcon(source, match.start) &&
            !_localColoursTextOrIcon(source, match.start)) {
          continue;
        }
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

const _textOrIcon = {
  'TextStyle',
  'copyWith',
  'AppIcon',
  'Icon',
  'IconThemeData',
};

const _textOrIconColour = {
  'iconColor',
  'accentColor',
  'textColor',
  'foregroundColor',
  'labelColor',
  'accent',
};

/// Whether the expression at [offset] is the colour of text or an icon.
bool _coloursTextOrIcon(String source, int offset) {
  final argument = _enclosingArgument(source, offset);
  if (_textOrIconColour.contains(argument)) return true;
  if (argument != 'color') return false;
  final call = _enclosingCall(source, offset);
  return call.startsWith('MitlistTypography.') ||
      _textOrIcon.contains(call.split('.').last);
}

/// Whether the expression at [offset] is assigned to a local
/// (`final color = …;`) that the rest of its block gives as the colour of
/// text or an icon.
bool _localColoursTextOrIcon(String source, int offset) {
  final start = _statementStart(source, offset);
  final name = RegExp(r'^\s*(?:final|var|Color\??)\s+(\w+)\s*=[^=]')
      .firstMatch(source.substring(start, offset))
      ?.group(1);
  if (name == null) return false;
  final end = _blockEnd(source, offset);
  final use = RegExp('\\b$name\\b');
  for (final match in use.allMatches(source.substring(0, end), offset)) {
    if (_coloursTextOrIcon(source, match.start)) return true;
  }
  return false;
}

/// The offset just after the `(`, `[`, `{`, `,` or `;` that opens the
/// argument or statement holding [offset].
int _statementStart(String source, int offset) {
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
  return i + 1;
}

/// The offset of the `}` that closes the block holding [offset].
int _blockEnd(String source, int offset) {
  var depth = 0;
  for (var i = offset; i < source.length; i++) {
    final c = source[i];
    if (c == '(' || c == '[' || c == '{') {
      depth++;
    } else if (c == ')' || c == ']' || c == '}') {
      if (depth == 0) return i;
      depth--;
    }
  }
  return source.length;
}

/// The name of the argument whose value holds [offset]: "color" for
/// `color: on ? cs.tertiary : cs.primary`; null for a positional one.
String? _enclosingArgument(String source, int offset) {
  final argument = source
      .substring(_statementStart(source, offset), offset)
      .replaceAll(RegExp(r'//[^\n]*'), '');
  return RegExp(r'^\s*(\w+)\s*:').firstMatch(argument)?.group(1);
}

/// The name of the call whose argument list holds [offset], with its
/// qualifier: "AppIcon" for `AppIcon(name: …, color: …)`,
/// "MitlistTypography.labelXSmall" for `MitlistTypography.labelXSmall(…)`.
String _enclosingCall(String source, int offset) {
  var depth = 0;
  for (var i = offset - 1; i >= 0; i--) {
    final c = source[i];
    if (c == ')' || c == ']' || c == '}') {
      depth++;
    } else if (c == '(' || c == '[' || c == '{') {
      if (depth == 0) {
        final name = RegExp(r'([\w.]+)\s*$').firstMatch(source.substring(0, i));
        return c == '(' ? name?.group(1) ?? '' : '';
      }
      depth--;
    }
  }
  return '';
}
