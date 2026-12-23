// How long the word layer takes, compiled as shipped:
//   dart compile exe tool/words_bench.dart -o /tmp/b && /tmp/b
//   dart compile js -O2 tool/words_bench.dart, run by tool/words_bench.js
import 'package:mitlist/services/words/word_list.dart';
import 'package:mitlist/services/words/word_model.dart';
import 'package:mitlist/services/words/words.dart';

import 'words_bench_io.dart'
    if (dart.library.js_interop) 'words_bench_web.dart';

void main() {
  final model = benchData();
  final watch = Stopwatch()..start();
  final words = Words(WordList.shipped, model: WordModel.read(model));
  print('load ${watch.elapsedMilliseconds} ms');
  watch.reset();
  words.nearest('butternut');
  print('first nearest ${watch.elapsedMilliseconds} ms');
  const typed = [
    'tomatoes',
    'brocoli',
    'hazelnut sprad',
    'xylofon',
    'gemusebruhwurfel'
  ];
  void time(String what, void Function(String) run) {
    final took = <int>[];
    for (var round = 0; round < 6; round++) {
      for (final word in typed) {
        for (var n = 1; n <= word.length; n++) {
          final w = Stopwatch()..start();
          run(word.substring(0, n));
          if (round > 0) took.add(w.elapsedMicroseconds);
        }
      }
    }
    took.sort();
    print('$what median ${took[took.length ~/ 2]} us, '
        'p95 ${took[took.length * 95 ~/ 100]} us, most ${took.last} us');
  }

  time('suggest', (q) => words.suggest(q, lang: 'de'));
  time('read', (q) => words.read(q, lang: 'de'));
}
