// What a line costs whose words name nothing the app knows. A list draws
// each such line's picture and aisle from Words.kindOf the first time it is
// on screen, inside that frame, so twenty of them scrolled in at once must
// not cost a frame. Prints its numbers; run with
// `flutter test test/perf/unknown_words_perf_test.dart`.

import 'package:flutter_test/flutter_test.dart';

import '../support/words.dart';
import 'perf_probe.dart';

/// 240 lines as people write what no list of names has: errands, brands,
/// things with a number, two or three words, in the app's languages.
List<String> _lines(int pass) {
  const errands = [
    'Thing',
    'birthday card for mum',
    'return parcel',
    'ask landlord',
    'Geschenk fuer Oma',
    'colis a renvoyer',
    'llamar al fontanero',
    'fietsband plakken',
    'printer ink 304',
    'passport photos',
    'Zorblat',
    'krumplwurst',
    'the blue ones again',
    'stuff for saturday',
    'batteries cr2032',
    'vacuum bags s-bag',
    'Pfandflaschen wegbringen',
    'cadeau pour Lea',
    'regalo para Ines',
    'kaartje voor oma',
  ];
  return [
    for (var i = 0; i < 240; i++)
      i % 3 == 0
          ? '${errands[i % errands.length]} ${pass * 1000 + i + 1}'
          : i % 3 == 1
              ? '${errands[(i * 7) % errands.length]} x${pass * 1000 + i}'
              : '${errands[(i * 11) % errands.length].split(' ').reversed.join(' ')} ${pass * 1000 + i}',
  ];
}

void main() {
  test('a line of unknown words is read in well under a frame', () {
    final words = shippedWords();
    // What the first call builds (indexes over the names) is paid once per
    // run of the app, not by a line.
    words.kindOf('quite unknown words 1', lang: 'en');
    words.kindOf('ganz unbekannte Worte 1', lang: 'de');

    // The best of three passes over lines not read before: a busy machine
    // slows a pass, it does not speed one up.
    var each = 1 << 30, worst = 0;
    for (var pass = 0; pass < 3; pass++) {
      final lines = _lines(pass);
      final all = Stopwatch()..start();
      for (final (i, line) in lines.indexed) {
        final one = Stopwatch()..start();
        words.kindOf(line, lang: const ['en', 'de', 'fr', 'es', 'nl'][i % 5]);
        if (one.elapsedMicroseconds > worst) worst = one.elapsedMicroseconds;
      }
      all.stop();
      final took = all.elapsedMicroseconds ~/ lines.length;
      if (took < each) each = took;
    }
    // ignore: avoid_print
    print('PERF unknown-words: $each us/line first time, worst $worst us');
    // The limit only goes down. A debug build on this laptop reads one in
    // about 480 us (1200 before the names of several words were indexed by
    // the words inside them); twenty in a frame of 16 ms leaves 800 us each.
    expect(each, lessThan(800 * slowMachine),
        reason: 'a line of unknown words took $each us to read');
  });
}
