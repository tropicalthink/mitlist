import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/item_glyph.dart';
import 'package:mitlist/widgets/icons.dart';

import '../support/first_download.dart';
import '../support/font_letters.dart';

/// The first list in a browser is drawn with small cuts of the fonts, and what
/// it can show has to be in them.
void main() {
  void holds(String font, Iterable<String> texts) {
    final cut = lettersOf(File('web/fonts/first/$font').readAsBytesSync());
    expect({
      for (final text in texts)
        for (final letter in text.runes)
          if (!cut.contains(letter))
            '${String.fromCharCode(letter)} U+${letter.toRadixString(16)}',
    }, isEmpty, reason: 'run tool/subset_web_fonts.py');
  }

  String wordsOf(String language) =>
      File('lib/l10n/first/first_words_$language.dart').readAsStringSync();
  const languages = ['de', 'en', 'es', 'fr', 'nl'];

  test('the words of the first list are in its text face', () {
    holds('InterVariable.ttf', [
      for (final language in languages)
        for (final line in wordsOf(language).split('\n'))
          if (line.contains("'")) line,
    ]);
    final page = File('web/first_list.js').readAsStringSync();
    holds(
        'InterVariable.ttf',
        page
            .substring(
                page.indexOf('var WORDS = {'), page.indexOf('var words ='))
            .split('\n'));
  });

  test('its name is in the title face', () {
    final names = [
      for (final language in languages)
        for (final m
            in RegExp(r"coldStart(?:ListName|HouseholdName) =>\s+'([^']+)'")
                .allMatches(wordsOf(language)))
          m[1]!,
    ];
    expect(names, hasLength(10));
    holds('SpaceGrotesk.ttf', names);
  });

  test('the staples\' pictures are there', () {
    holds('NotoEmoji-ItemIcons.ttf',
        kStaplePictures.values.map((glyph) => glyph.emoji));
  });

  test('the icons its code names are there', () {
    final names = {
      for (final m in RegExp(r'IconData (\w+) =\s+Icons\.(\w+);')
          .allMatches(File('lib/widgets/icons.dart').readAsStringSync()))
        m[2]!: m[1]!,
    };
    final drawn = <String>{};
    for (final file in reachedOnWeb('lib/main.dart').keys) {
      if (file.startsWith('package:') || file == 'lib/widgets/icons.dart') {
        continue;
      }
      final code = File(file).readAsStringSync();
      for (final m in RegExp(r"'(\w+)'|\bIcons\.(\w+)").allMatches(code)) {
        final icon = AppIcons.resolve(m[1] ?? names[m[2]] ?? '');
        expect(icon != null || m[2] == null, isTrue, reason: m[0]);
        if (icon != null) drawn.add(String.fromCharCode(icon.codePoint));
      }
    }
    expect(drawn.length, greaterThan(8));
    holds('MaterialIcons-Regular.otf', drawn);
  });
}
