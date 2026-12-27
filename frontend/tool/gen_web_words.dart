// Writes web/known_words.txt, what a browser knows of things to buy
// (lib/services/words/known_words_web.dart), from what a phone has in its code.
// Run it after changing lib/utils/item_glyph_words.dart; new names
// (intelligence/words/build.sh) run it themselves:
//
//   dart run tool/gen_web_words.dart
import 'dart:io';

import 'package:mitlist/services/words/word_names.dart';
import 'package:mitlist/utils/item_glyph_words.dart';

String webWords() => '${kItemPictures.write()}\n\n$kWordNames';

void main() => File('web/known_words.txt').writeAsStringSync(webWords());
