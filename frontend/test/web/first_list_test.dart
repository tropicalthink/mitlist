import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_language.dart';
import 'package:mitlist/l10n/first/first_words_of_app.dart';
import 'package:mitlist/moments/ink.dart';
import 'package:mitlist/moments/pen.dart';
import 'package:mitlist/services/first_home.dart';
import 'package:mitlist/services/first_list_words.dart';
import 'package:mitlist/services/scan/everyday_groceries.dart';
import 'package:mitlist/services/scan/household_suggestion_engine.dart';
import 'package:mitlist/services/words/display_lang.dart';
import 'package:mitlist/utils/item_glyph.dart';
import 'package:mitlist/utils/list_composer_parser.dart';
import 'package:mitlist/utils/list_line_match.dart';
import 'package:mitlist/widgets/list/list_item_line.dart';
import 'package:mitlist/widgets/list/staple_chips.dart';

/// web/first_list.js draws the first list before the app is there, so it
/// carries its own copy of the screen's words, pictures and tick; what it
/// knows of groceries is the app's own code ([firstListWords]). Whether it
/// stands where the app's screen does is for tool/first_visit_journey.mjs,
/// which compares the pixels.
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
    'here': 'composerSuggestionOnList',
    'ticked': 'composerSuggestionCheckedOff',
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

  Map<String, Object?> ask(Map<String, Object?> asked) =>
      jsonDecode(jsonEncode(firstListWords({
        'lang': 'en',
        'lines': <String>[],
        'ticked': <int>[],
        'text': '',
        ...asked,
      }))) as Map<String, Object?>;

  test('a line reads as it will on the list', () {
    const lines = [
      'Milk',
      '2 kg potatoes',
      '3 lemons',
      '1,5 l water',
      '1 onion, finely chopped',
      'xyzzy',
    ];
    final rows = (ask({'lines': lines})['rows']! as List).cast<Map>();
    for (final (i, row) in rows.indexed) {
      final item = firstListItem(lines, const {}, i);
      final line = ListItemLine(item: item, onToggle: (_) {}, onEdit: () {});
      final amount = row['amount'] as String, unit = row['unit'] as String;
      // As row() in the page puts them together.
      final facts = unit.isNotEmpty
          ? '$amount $unit'
          : num.parse(amount) > 1
              ? '$amount×'
              : null;
      expect(row['name'], item.name);
      expect(facts, line.facts(locale: 'en'), reason: lines[i]);
      expect(row['note'], item.note);
      expect(row['picture'], _picture(item.name));
    }
  });

  test('what is typed is offered the lines the app offers', () {
    const lines = ['Milk', '2 Tomatoes', 'Bread'];
    const ticked = {2};
    for (final (lang, text) in [
      ('en', 'mil'),
      ('en', 'tom'),
      ('en', '2 br'),
      ('en', 'chees'),
      ('de', 'kart'),
      ('fr', 'pom'),
      ('es', 'le'),
      ('nl', 'kaa'),
      ('en', 'zzzz'),
    ]) {
      setGroceryDisplayLang(lang);
      final query = composerQuery(text);
      final app = (HouseholdSuggestionEngine()
            ..beginQuery(query)
            ..setListItemSuggestions(
                linesLike(firstListItems(lines, ticked), query))
            ..setEveryday(everydayGroceries(query, lang: lang)))
          .suggestions
          .take(4);
      final page = ask({
        'lang': lang,
        'lines': lines,
        'ticked': [...ticked],
        'text': text,
      })['offers']! as List;
      expect([
        for (final offer in page)
          (offer['name'], offer['here'], offer['ticked'])
      ], [
        for (final s in app) (s.name, s.isOnList, s.onListChecked)
      ], reason: '$lang $text');
    }
  });

  test('the same thing twice is one line, and a pasted list several', () {
    final twice = ask({
      'lines': ['Milk'],
      'add': 'milk',
    });
    expect(twice['lines'], ['Milk']);
    expect(twice['already'], 'Milk');
    // A ticked one comes back.
    final back = ask({
      'lines': ['Milk', 'Bread'],
      'ticked': [0, 1],
      'add': 'Milk',
    });
    expect(back['ticked'], [1]);
    expect(back['already'], isNull);
    expect(
        ask({
          'lines': ['Milk'],
          'add': 'Eggs\nmilk\n2 kg rice',
        })['lines'],
        ['Milk', 'Eggs', '2 kg rice']);
  });

  test('picking an offer keeps the amount typed', () {
    expect(ask({'text': '2 mil', 'pick': 'Milk'})['text'], '2 Milk');
    expect(ask({'text': 'mil', 'pick': 'Milk', 'here': true})['text'], 'Milk');
  });
}

String? _picture(String name) => itemGlyphFor(name: name)?.glyph.emoji;
