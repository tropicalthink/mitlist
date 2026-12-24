// The commonest things of the app's word list with their pictures, for the
// list a visitor can type into on mitlist.me (landing/src/scripts/words.ts).
//
//   dart run tool/site_words.dart
//
// Writes landing/public/words.txt: id, picture, category, then the names in
// en, de, fr, es and nl, alternatives behind a slash. Afterwards
// landing/scripts/build-fonts.sh cuts the picture font to what is named here.

import 'dart:io';

import 'package:mitlist/services/words/word_list.dart';
import 'package:mitlist/utils/item_glyph.dart';

const _languages = ['en', 'de', 'fr', 'es', 'nl'];
const _count = 640;

void main() {
  final rows = <String>[];
  for (final thing in WordList.shipped.all.where((it) => !it.kept)) {
    if (rows.length == _count) break;
    final names = [for (final lang in _languages) thing.names(lang)];
    if (names.any((of) => of.isEmpty)) continue;
    final found = itemGlyphFor(
        canonicalItemId: thing.id,
        name: names.first.first,
        category: thing.category);
    if (found == null) continue;
    rows.add([
      thing.id,
      found.glyph.emoji,
      thing.category,
      for (final of in names) of.join('/'),
    ].join('\t'));
  }
  final out = File('../landing/public/words.txt')
    ..writeAsStringSync('${rows.join('\n')}\n');
  stdout.writeln('${out.path}: ${rows.length} things, ${out.lengthSync()} B');
}
