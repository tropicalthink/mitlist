import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/item_glyph.dart';

import '../support/font_letters.dart';

void main() {
  test('the bundled font draws every picture the table names', () {
    final mapped = lettersOf(
        File('assets/fonts/NotoEmoji-ItemIcons.ttf').readAsBytesSync());
    final missing = <String>[];
    for (final picture in itemGlyphPictures()) {
      for (final rune in picture.runes) {
        if (!mapped.contains(rune)) {
          missing.add('$picture U+${rune.toRadixString(16)}');
        }
      }
    }
    expect(missing, isEmpty,
        reason: 'run tool/subset_item_font.py after changing the table');
    expect(itemGlyphPictures().length, greaterThan(150));
  });
}
