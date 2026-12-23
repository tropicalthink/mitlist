import 'dart:io';

import 'package:mitlist/services/words/word_model.dart';
import 'package:mitlist/services/words/words.dart';

/// [Words.shipped] with everything loaded, from the files the app ships.
Words shippedWords() {
  final words = Words.shipped;
  if (words.model == null) {
    words.list.keep(File('assets/words/kept.tsv').readAsStringSync());
    words.model = WordModel.read(
        File('assets/words/model.bin').readAsBytesSync().buffer.asByteData());
  }
  return words;
}
