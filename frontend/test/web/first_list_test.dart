import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_language.dart';
import 'package:mitlist/l10n/first/first_words_of_app.dart';
import 'package:mitlist/moments/ink.dart';
import 'package:mitlist/moments/pen.dart';
import 'package:mitlist/services/first_lines.dart';
import 'package:mitlist/utils/item_glyph.dart';
import 'package:mitlist/widgets/list/staple_chips.dart';

/// web/first_list.js draws the first list before the app is there, so it
/// carries its own copy of the screen's words, the staples' pictures and the
/// tick. It knows nothing of groceries: a line stands as it was written until
/// the app reads it (test/screens/auth/cold_start_test.dart). Whether it stands
/// where the app's screen does is for tool/first_visit_journey.mjs, which
/// compares the pixels.
void main() {
  final script = File('web/first_list.js').readAsStringSync();
  const languages = ['en', 'de', 'fr', 'es', 'nl'];

  const words = {
    'list': 'coldStartListName',
    'household': 'coldStartHouseholdName',
    'hint': 'coldStartComposerHint',
    'invite': 'coldStartHaveInvite',
    'signIn': 'coldStartSignIn',
    'back': 'commonBack',
    'options': 'listOptionsTooltip',
    'checkAll': 'listDetailCheckAll',
    'clear': 'listDetailClearTitle',
    'addStaple': 'listStapleAdd',
    'tick': 'listItemMarkChecked',
    'untick': 'listItemMarkUnchecked',
    'already': 'listDetailItemAlreadyOnList',
    'count': 'listDetailProgressShort',
    'progress': 'listDetailProgress',
  };

  for (final language in languages) {
    test('the page says in $language what the app says', () {
      final arb =
          jsonDecode(File('lib/l10n/app_$language.arb').readAsStringSync())
              as Map<String, dynamic>;
      final block = RegExp('\\n    $language: \\{([\\s\\S]*?)\\n    \\},')
          .firstMatch(script)![1]!;
      final page = {
        for (final m in RegExp(r'(\w+): (".*?"),').allMatches(block))
          m[1]!: jsonDecode(m[2]!) as String,
      };
      words.forEach((key, message) => expect(
          page[key], (arb[message] as String).replaceAll('{item}', '{name}'),
          reason: '$key is not $message (lib/l10n/app_$language.arb)'));
      final staples =
          jsonDecode(RegExp(r'staples: (\[.*?\])').firstMatch(block)![1]!);
      final l10n = appLocalizationsFor(Locale(language));
      expect(staples, stapleWords(FirstWordsOfApp(l10n)));
      expect([
        for (final word in stapleWords(FirstWordsOfApp(l10n))) _picture(word)
      ], jsonDecode(RegExp(r'STAPLES = (\[.*?\]);').firstMatch(script)![1]!),
          reason: 'the staples\' pictures');
    });
  }

  test('its tick is the pen\'s', () {
    // As InkCheck draws it: 1.3 times a box of 22.
    final tick =
        PenStroke.of(InkHand.plain, StrokeKind.tick, const Size.square(28.6));
    final outline = tick.whole.computeMetrics().single;
    const corners = 40;
    final path = [
      for (var i = 0; i < corners; i++)
        outline.getTangentForOffset(outline.length * i / corners)!.position,
    ].map((p) => '${p.dx.toStringAsFixed(1)} ${p.dy.toStringAsFixed(1)}');
    final written = "TICK = 'M${path.join('L')}z'";
    expect(script.contains(written), isTrue, reason: 'should be $written');
  });

  test('it keeps the lines where the app looks for them', () {
    expect(script, contains("'flutter.${ColdStartLines.key}'"));
  });
}

String? _picture(String name) => itemGlyphFor(name: name)?.glyph.emoji;
