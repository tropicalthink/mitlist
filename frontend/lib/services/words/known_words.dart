/// What the code knows of things to buy: the names [WordList.shipped] is made of
/// (word_names.dart) and the words behind the pictures (item_glyph_words.dart).
/// On a phone they are in the app itself, so they answer in the first frame. A
/// browser draws the first list without them and has them as a file, one for
/// all that reads them: the app and the scanner's worker.
library;

export 'known_words_direct.dart'
    if (dart.library.js_interop) 'known_words_web.dart';
