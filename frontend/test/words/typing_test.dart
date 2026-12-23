import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/words/word_model.dart';
import 'package:mitlist/services/words/words.dart';

import 'typing_probe.dart';

/// How many may fail. These only go down.
const _notOffered = 84, _notRead = 13, _disagree = 3, _strange = 2;

void main() {
  test('the 400 commonest things are offered and read as they are typed', () {
    final list = Words.shipped.list
      ..keep(File('assets/words/kept.tsv').readAsStringSync());
    final words = Words(list,
        model: WordModel.read(File('assets/words/model.bin')
            .readAsBytesSync()
            .buffer
            .asByteData()));
    final count = countTyping(
        words,
        writtenNames(
            list, readNumbers(File('test/fixtures/word_numbers.tsv'))));
    // ignore: avoid_print
    print('typed ${count.typed}, not offered ${count.notOffered.length}; '
        'names ${count.whole}, not read ${count.notRead.length}, '
        'not the first offered ${count.disagree.length}; in every app '
        '${count.anywhere}, not the first offered '
        '${count.disagreeAnywhere.length}; strange ${count.strange.length}');
    expect(count.whole, greaterThan(5000));
    expect(count.notOffered.length, lessThanOrEqualTo(_notOffered),
        reason: count.notOffered.join('\n'));
    expect(count.notRead.length, lessThanOrEqualTo(_notRead),
        reason: count.notRead.join('\n'));
    expect(count.disagree.length, lessThanOrEqualTo(_disagree),
        reason: count.disagree.join('\n'));
    expect(count.disagreeAnywhere, isEmpty);
    expect(count.strange.length, lessThanOrEqualTo(_strange),
        reason: count.strange.join('\n'));
  });

  test('everyday words of every country are read', () {
    const said = {
      'en': {
        'mince': 'ground_beef',
        'loo roll': 'toilet_paper',
        'bog roll': 'toilet_paper',
        'tea towel': 'kitchen_towel',
        'tin foil': 'aluminum_foil',
        'gammon': 'ham',
        'rocket': 'arugula',
      },
      'de': {
        'Erdäpfel': 'potato',
        'Paradeiser': 'tomato',
        'Topfen': 'quark',
        'Schlagobers': 'whipping_cream',
        'Rahm': 'cream',
        'Rüebli': 'carrot',
        'Poulet': 'chicken',
        'Weckle': 'bread_roll',
      },
      'fr': {'chicon': 'endive', 'patates': 'potato', 'jus': 'juice'},
      'es': {
        'papa': 'potato',
        'palta': 'avocado',
        'frutilla': 'strawberry',
        'choclo': 'corn',
        'elote': 'corn',
        'ejote': 'green_beans',
        'jitomate': 'tomato',
      },
      'nl': {
        'witloof': 'endive',
        'patatten': 'potato',
        'ajuin': 'onion',
        'pintjes': 'beer',
      },
    };
    for (final MapEntry(key: lang, value: words) in said.entries) {
      for (final MapEntry(key: word, value: id) in words.entries) {
        expect(Words.shipped.read(word, lang: lang).thing?.id, id,
            reason: word);
        expect(Words.shipped.suggest(word, lang: lang).first.thing.id, id,
            reason: word);
      }
    }
  });

  test('a word that begins a name is no slip of another', () {
    for (final word in ['plain', 'maple', 'stain']) {
      expect(Words.shipped.read(word, lang: 'en').thing, isNull, reason: word);
    }
    // Of two as near, the commoner: no torte.
    expect(Words.shipped.read('tomte', lang: 'fr').thing?.id, 'tomato');
  });

  test('another language\'s word is not what a word means here', () {
    expect(Words.shipped.read('bar', lang: 'en').thing, isNull);
    expect(Words.shipped.read('leche', lang: 'en').thing?.id, 'milk');
    expect(
        Words.shipped.suggest('carro', lang: 'en').map((m) => m.name).toList(),
        ['Carrots', 'Carrot juice']);
  });
}
