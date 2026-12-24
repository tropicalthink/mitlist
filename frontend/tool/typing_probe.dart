// Counts what fails when the names of the commonest things are typed letter by
// letter (test/words/typing_probe.dart), and shows it:
//   dart run tool/typing_probe.dart [notOffered|notRead|disagree|anywhere|strange] [how many]
import 'dart:io';

import 'package:mitlist/services/words/word_list.dart';
import 'package:mitlist/services/words/word_model.dart';
import 'package:mitlist/services/words/words.dart';
import '../test/words/typing_probe.dart';

void main(List<String> args) {
  final words = Words(
      WordList.shipped..keep(File('assets/words/kept.tsv').readAsStringSync()),
      model: WordModel.read(File('assets/words/model.bin')
          .readAsBytesSync()
          .buffer
          .asByteData()));
  final numbers = readNumbers(File('test/fixtures/word_numbers.tsv'));
  final watch = Stopwatch()..start();
  final c = countTyping(words, writtenNames(words.list, numbers));
  print('typed ${c.typed}, not offered ${c.notOffered.length}');
  print('names ${c.whole}, not read ${c.notRead.length}, '
      'read is not the first offered ${c.disagree.length}');
  print('names and first words in every app ${c.anywhere}, '
      'read is not the first offered ${c.disagreeAnywhere.length}');
  print('offers ${c.offers}, strange ${c.strange.length}');
  print('${watch.elapsed.inSeconds} s');
  if (args.isEmpty) return;
  final rows = {
    'notOffered': c.notOffered,
    'notRead': c.notRead,
    'disagree': c.disagree,
    'anywhere': c.disagreeAnywhere,
    'strange': c.strange,
  }[args[0]]!;
  final most = args.length > 1 ? int.parse(args[1]) : rows.length;
  for (var i = 0; i < most && i < rows.length; i++) {
    print(rows[i * rows.length ~/ (most < rows.length ? most : rows.length)]);
  }
}
