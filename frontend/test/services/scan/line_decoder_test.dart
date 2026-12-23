import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/scan/line_decoder.dart';
import 'package:mitlist/services/words/word_list.dart';

const _letters = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ'
    'äöüéèêçñß0123456789.,-/+()&';
final _characters = _letters.split('');

/// What a reader would answer for [text]: each letter once, a step of nothing
/// between two. "[ae]" is a letter it cannot tell: the first a little likelier.
LineEvidence _seen(String text, {required double sure}) {
  final rows = <List<double>>[];
  void row(Map<String, double> found) {
    final all = List<double>.filled(_characters.length + 2, 0);
    var rest = 1.0;
    found.forEach((c, p) {
      all[c == ' ' ? _characters.length + 1 : _characters.indexOf(c) + 1] = p;
      rest -= p;
    });
    all[0] = rest;
    rows.add(all);
  }

  row({});
  for (final m in RegExp(r'\[(.)(.)\]|(.)').allMatches(text)) {
    if (m[3] case final c?) {
      row({c: sure});
    } else {
      row({m[1]!: 0.55, m[2]!: 0.4});
    }
    row({});
  }
  return LineEvidence.fromRows(rows, LineEvidence.symbolsOf(_characters));
}

void main() {
  final shipped = WordList.shipped.weights();
  final decoder = LineDecoder(words: shipped.keys, characters: _characters);

  List<LineReading> read(
    List<String> parts, {
    Map<String, int> household = const {},
    List<double>? gaps,
  }) =>
      decoder.read(
        [for (final part in parts) _seen(part, sure: 0.995)],
        gaps: gaps,
        names: NameTree(WordList.shipped.weights(household: household)),
      );

  test('a name wins where the letters are in doubt', () {
    final found = read(['T[ao]m[ec]ten']);
    expect(found.first.text, 'Tomaten');
    expect(found.first.known, isTrue);
  });

  test('a word nobody knows stays as it was written', () {
    final found = read(['Zereshk']);
    expect(found.first.text, 'Zereshk');
    expect(found.first.known, isFalse);
    expect(read(['klah']).first.text, 'klah');
  });

  test('what the household writes beats a look-alike', () {
    expect(read(['Fas[as]i']).first.text, isNot('Fassi'));
    final found = read(['Fas[as]i'], household: {'Fassi': 20, 'Milch': 20});
    expect(found.first.text, 'Fassi');
  });

  test('a phrase is read by the words it is made of, and is no name', () {
    LineReading first(NameTree names) => decoder
        .read([_seen('Zer[ec]shk b[an]gs', sure: 0.995)], names: names).first;
    const words = {'zereshk': 1.0, 'bags': 1.0};
    final found = first(NameTree(const {'Milk': 1}, words: words));
    expect(found.text, 'Zereshk bags');
    expect(found.known, isFalse, reason: 'words alone settle nothing');
    final named = first(NameTree(const {'Zereshk': 1}, words: words));
    expect(named.text, 'Zereshk bags');
    expect(named.known, isTrue);
  });

  test('a stray stroke after a name is no ending', () {
    expect(read(['Chili[s.]']).first.text, startsWith('Chili'));
    expect(read(['agneau[e-]']).first.text.toLowerCase(), 'agneau');
  });

  test('amounts and units stand beside the name', () {
    expect(read(['2 kg Kartoffeln']).first.text, '2 kg Kartoffeln');
    expect(read(['500g Hackfleisch']).first.text, '500g Hackfleisch');
    expect(read(['Milk x2']).first.text, 'Milk x2');
    expect(read(['Avocado (4)']).first.text, 'Avocado (4)');
  });

  test('a bullet is not part of the entry', () {
    expect(read(['- Butter']).first.text, 'Butter');
  });

  test('two columns are two entries, one name in two pieces is one', () {
    final two = read(['Corn', 'Garlic'], gaps: [1.4]).first;
    expect(two.text, 'Corn\nGarlic');
    expect(two.splits, [0]);
    expect(read(['Olive', 'oil'], gaps: [0.4]).first.text, 'Olive oil');
    expect(read(['Zahn', 'pasta'], gaps: [0.1]).first.text, 'Zahnpasta');
  });

  test('the runners-up come with their share', () {
    final found = read(['M[ia]l[ck]']);
    expect(found.length, greaterThan(1));
    expect(found.first.share, greaterThan(found[1].share));
    expect(found.fold(0.0, (sum, r) => sum + r.share), lessThan(1.0001));
  });
}
