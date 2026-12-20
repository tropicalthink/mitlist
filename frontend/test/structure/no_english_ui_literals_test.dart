import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Words a person reads come from lib/l10n, so a German household never meets
/// an English sentence. This fails on a string literal handed straight to a
/// widget's text, label, tooltip or title, or to a toast.
void main() {
  // Names that read the same in every language.
  const brandNames = {'Google', 'Home Assistant', 'mitlist'};

  // Pages only debug builds have: their words are for the team (plan 072's
  // moments page names each piece by its class).
  const debugOnly = {'lib/moments/moments_page.dart'};

  final uiArgument = RegExp(
    r'''(?:\b(?:Text|SelectableText)\(\s*|\b(?:text|label|tooltip|title|hintText|labelText|helperText|semanticsLabel|semanticLabel|subtitle|body|actionLabel|errorText|confirmLabel|cancelLabel):\s*|AppToast\.\w+\(\s*context,\s*)(['"])([A-Za-z][^'"\$]*)\1''',
  );

  test('no English sentence is written straight into the UI', () {
    final found = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/l10n/') || path.endsWith('.g.dart')) continue;
      if (debugOnly.contains(path)) continue;
      // Comments out, so a doc example never counts; newlines kept, so
      // `Text(\n  'Words',` is caught like `Text('Words')`.
      final source = entity
          .readAsStringSync()
          .replaceAllMapped(RegExp(r'//[^\n]*'), (m) => ' ' * m[0]!.length);
      for (final m in uiArgument.allMatches(source)) {
        final text = m.group(2)!;
        if (brandNames.contains(text)) continue;
        // One lowercase token is an id or a key, not a sentence.
        if (!RegExp(r'[A-Z]|\s').hasMatch(text)) continue;
        final line = '\n'.allMatches(source.substring(0, m.start)).length + 1;
        found.add('$path:$line: $text');
      }
    }
    expect(found, isEmpty,
        reason: 'Put these in lib/l10n/app_en.arb (and de/fr/es/nl):\n'
            '${found.join('\n')}');
  });
}
