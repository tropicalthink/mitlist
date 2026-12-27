import '../../utils/item_glyph_words.dart';
import '../../utils/item_pictures.dart';
import 'word_names.dart';

/// Null while they are on their way.
String? get wordNames => kWordNames;
ItemPictures? get itemPictures => kItemPictures;

Future<void> loadKnownWords() async {}
