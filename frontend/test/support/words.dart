import 'dart:io';

import 'package:mitlist/services/words/word_assets.dart' show wordReference;
import 'package:mitlist/services/words/word_layer.dart';
import 'package:mitlist/services/words/word_model.dart';
import 'package:mitlist/services/words/words.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/storage/grocery_reference_database.dart';

/// [Words.shipped] with everything loaded, from the files the app ships.
Words shippedWords() {
  final words = Words.shipped;
  if (words.model == null) {
    words.list.keep(File('assets/words/kept.tsv').readAsStringSync());
    words.model = WordModel.read(
        File('assets/words/model.bin').readAsBytesSync().buffer.asByteData());
    wordReference.readAisles(
        File('assets/grocery/store_aisles.json').readAsStringSync());
  }
  return words;
}

/// [db] with whatever the app ships ([kTinyWords]).
void attachCatalog(AppDatabase db) {
  if (kTinyWords) return attachWords(db);
  final dir = Directory.systemTemp.createTempSync('ref');
  final path = '${dir.path}/ref.sqlite';
  File(path).writeAsBytesSync(gzip
      .decode(File('assets/grocery/grocery_ref.sqlite.gz').readAsBytesSync()));
  db.attachReference(GroceryReferenceDatabase.open(path));
}

/// [db] with the shipped words under the household's own rows.
void attachWords(AppDatabase db) {
  shippedWords();
  db.attachReference(wordReference);
}
