// How much work it is to put a scanned list right: for each mistake the
// scanner makes on the tuning photos, whether the check points at it, and the
// taps and letters until the list says what the paper says.
//
//   dart run tool/scan_bar/check.dart --lines FILE [--form old] [--show wrong]
//
// FILE comes from lines.dart. A tap is one press; a letter one key; what is
// typed stops at the letter that brings the thing up among the first four
// suggestions. The old form is the one before 2026-12-23. The choices are the
// app's own (scan_choices.dart).
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:mitlist/screens/scanner/scan_choices.dart';
import 'package:mitlist/services/scan/resolve_result.dart';
import 'package:mitlist/services/scan/extraction_service.dart';
import 'package:mitlist/services/scan/resolution/string_sim.dart';
import 'package:mitlist/services/scan/scan_line_filter.dart';
import 'package:mitlist/services/scan/scan_models.dart';
import 'package:mitlist/services/words/word_list.dart';
import 'package:mitlist/services/words/words.dart';

import 'items.dart' show Wanted, fold;

final _extraction = ExtractionService();
final _words = WordList.shipped;

typedef Item = ({ParsedItem item, bool aside, bool crossed, int line});

/// [item] as the check gets it.
GroceryPrediction shown(ParsedItem item) {
  final share = item.ocrConfidence ?? 0;
  return GroceryPrediction(
    id: '',
    rawText: item.rawText,
    itemName: item.itemName,
    displayName: item.itemName,
    place: item.place,
    quantity: item.quantity,
    unit: item.unit,
    confidenceLevel: share >= kSureReading
        ? ConfidenceLevel.autoAccept
        : share >= kGuessedReading
            ? ConfidenceLevel.review
            : ConfidenceLevel.ask,
    alternatives: [
      for (final other in item.alternatives)
        if (other.text.isNotEmpty) ResolveAlternative(displayName: other.text),
    ],
  );
}

bool same(ParsedItem a, ParsedItem b) {
  if (fold(a.itemName) == fold(b.itemName)) return true;
  bool linked(String a, String b) {
    final x = _words.named(a, 'en');
    return x != null && x == _words.named(b, 'en');
  }

  if (linked(a.itemName, b.itemName)) return true;
  final x = a.itemName.split(' '), y = b.itemName.split(' ');
  return x.length == y.length &&
      [
        for (var i = 0; i < x.length; i++)
          fold(x[i]) == fold(y[i]) ||
              linked(x[i], y[i]) &&
                  stringSimilarity(fold(x[i]), fold(y[i])) > 0.7
      ].every((same) => same);
}

/// One kind of mistake: how often, how often the check points at it, and the
/// work to put it right.
class Kind {
  int count = 0, warned = 0, taps = 0, letters = 0;
  void add({required bool warned, required int taps, int letters = 0}) {
    count++;
    this.warned += warned ? 1 : 0;
    this.taps += taps;
    this.letters += letters;
  }
}

/// Letters until [wanted] stands among the first four under the add line.
int lettersFor(Wanted wanted, Iterable<String> household, String lang) {
  final name = wanted.items.last.itemName;
  bool right(String said) => wanted.items
      .any((i) => same(i, ParsedItem(rawText: said, itemName: said)));
  for (var n = 1; n < name.length; n++) {
    final typed = name.substring(0, n).toLowerCase();
    final shown = <String>[
      for (final own in household)
        if (' ${own.toLowerCase()}'.contains(' $typed')) own,
      if (n > 1)
        for (final match in Words.shipped.suggest(typed, lang: lang, limit: 4))
          match.name,
    ];
    if (shown.take(4).any(right)) return n;
  }
  return name.length;
}

void main(List<String> arguments) {
  final args = <String, String>{
    for (var i = 0; i + 1 < arguments.length; i += 2)
      arguments[i].substring(2): arguments[i + 1],
  };
  final old = args['form'] == 'old';
  final show = args['show'];
  final photos =
      (jsonDecode(File(args['lines']!).readAsStringSync()) as List).cast<Map>();
  for (final (household, seeds) in [
    ('new household', [0]),
    ('months behind it', [1, 2, 3]),
  ]) {
    final kinds = <String, Kind>{};
    var wantedCount = 0, rightSure = 0, rightAsked = 0, scans = 0;
    var perfect = 0, perfectTaps = 0, allTaps = 0, allLetters = 0;
    var ask = <double, List<int>>{};
    final perScan = <int>[];
    for (final photo in photos) {
      final wanted = [
        for (final line in photo['written'] as List) Wanted(line as String),
      ];
      final active = [
        for (final w in wanted)
          if (!w.skip && !w.crossed) w,
      ];
      String lang = 'en';
      var most = -1;
      for (final l in kWordLanguages) {
        final n = active
            .where((w) => Words.shipped
                .suggest(w.name, lang: l, limit: 1)
                .where((m) => fold(m.name) == fold(w.name))
                .isNotEmpty)
            .length;
        if (n > most) (most, lang) = (n, l);
      }
      for (final seed in seeds) {
        final read = (photo['reads'] as List)[seed] as Map;
        final own = (read['household'] as Map).keys.cast<String>();
        final lines = decodeOcrLines(read['lines'] as List);
        final aside = likelyNotListLines(lines, readsWithNames: true);
        final items = <Item>[
          for (final (i, line) in lines.indexed)
            for (final item in _extraction.extractAll([line]))
              (
                item: item,
                aside: aside.contains(i),
                crossed: item.markStatus == MarkStatus.crossedOut,
                line: i,
              ),
        ];
        List<ScanChoice> choicesOf(Item item) {
          final at = items.indexOf(item);
          final next = at + 1 < items.length ? items[at + 1] : null;
          final joins = next != null &&
              !next.crossed &&
              item.item.place != null &&
              next.item.place != null &&
              goesOn(item.item.place!, next.item.place!);
          return scanChoices(
            shown(item.item),
            next: joins ? shown(next.item) : null,
          );
        }

        final free = items.toSet();
        double like(Wanted w, ParsedItem item) => w.items
            .map((i) => stringSimilarity(fold(i.itemName), fold(item.itemName)))
            .reduce(max);
        final pairs = [
          for (final w in wanted)
            for (final item in items)
              (
                w: w,
                item: item,
                score: (w.items.any((i) => same(i, item.item)) ? 2 : 0) +
                    like(w, item.item) -
                    (w.skip ? 0.01 : 0),
              ),
        ]..sort((a, b) => b.score.compareTo(a.score));
        final got = <Wanted, Item>{};
        for (final pair in pairs) {
          if (pair.score < 0.45) break;
          if (got.containsKey(pair.w) || !free.contains(pair.item)) continue;
          got[pair.w] = pair.item;
          free.remove(pair.item);
        }
        bool sure(Item i) => (i.item.ocrConfidence ?? 0) >= kSureReading;
        bool open(Item i) => (i.item.ocrConfidence ?? 0) < kGuessedReading;
        var taps = 0, letters = 0, openRight = 0;
        void add(String kind,
            {required bool warned, required int taps_, int letters_ = 0}) {
          (kinds[kind] ??= Kind())
              .add(warned: warned, taps: taps_, letters: letters_);
          taps += taps_;
          letters += letters_;
        }

        void note(String kind, Object what) {
          if (show == null || !(kind.contains(show) || show == 'all')) return;
          stdout.writeln(
              '$household ${(photo['photo'] as String).split('/').last}'
              ' $kind: $what');
        }

        for (final w in wanted) {
          final item = got[w];
          if (w.skip || w.crossed) {
            if (item == null || item.aside || item.crossed) continue;
            final kind = w.crossed ? 'crossed out, taken' : 'heading or note';
            add(kind, warned: !sure(item), taps_: !old && open(item) ? 0 : 1);
            note(
                kind,
                '${w.texts} ${item.item.rawText} '
                '${item.item.ocrConfidence}');
            continue;
          }
          wantedCount++;
          final typed = lettersFor(w, own, lang);
          if (item == null) {
            // Written on a line that was taken for another entry?
            final joined = items.any((i) =>
                fold(i.item.rawText).contains(fold(w.name)) &&
                fold(w.name).length > 2);
            final kind = joined ? 'two in one' : 'missed line';
            final parts = !old &&
                joined &&
                items.any((i) => choicesOf(i).any((c) =>
                    c.things.length > 1 &&
                    c.things.any((t) => w.items.any((i) => same(
                        i, ParsedItem(rawText: t.name, itemName: t.name))))));
            add(kind,
                warned: false,
                taps_: !old && joined && !parts ? 3 : 2,
                letters_: parts ? 0 : typed);
            note(kind, '${w.texts} parts $parts');
            continue;
          }
          if (item.aside || item.crossed) {
            add('left out, belongs on it', warned: false, taps_: 1);
            note(
                'left out',
                '${w.texts} ${item.item.rawText}'
                    ' crossed ${item.crossed}');
            continue;
          }
          final share = item.item.ocrConfidence ?? 0;
          final named = w.items.any((i) => same(i, item.item));
          final right = w.items.any((i) =>
              same(i, item.item) &&
              i.quantity == item.item.quantity &&
              i.unit.toLowerCase() == item.item.unit.toLowerCase());
          if (!sure(item)) {
            final bin = (share * 10).floor() / 10;
            (ask[bin] ??= [0, 0])[right ? 0 : 1]++;
          }
          if (right) {
            if (sure(item)) {
              rightSure++;
            } else {
              rightAsked++;
              openRight++;
              // Left open until it is picked.
              if (!old && open(item)) taps++;
            }
            continue;
          }
          final split = items.any((i) =>
              free.contains(i) &&
              !i.aside &&
              fold(w.name).contains(fold(i.item.itemName)));
          final kind = named
              ? 'amount wrong'
              : split
                  ? 'one in two'
                  : _words.named(item.item.itemName, 'en') != null
                      ? 'another item'
                      : 'wrong word';
          final seen = {normaliseText(item.item.itemName)};
          final others = [
            for (final other in item.item.alternatives)
              if (other.text.isNotEmpty && seen.add(normaliseText(other.text)))
                other.text,
          ];
          final rank = others.indexWhere((o) =>
              w.items.any((i) => same(i, ParsedItem(rawText: o, itemName: o))));
          final erase = item.item.itemName.length;
          final choices = old ? const <ScanChoice>[] : choicesOf(item);
          final at = choices.indexWhere((c) =>
              c.things.length == 1 &&
              w.items.any((i) => same(
                  i,
                  ParsedItem(
                      rawText: c.label, itemName: c.things.single.name))));
          if (!old) {
            // Opened first, unless it stands open as nothing was read surely.
            final first = open(item) ? 0 : 1;
            if (named) {
              add(kind, warned: !sure(item), taps_: 3, letters_: 2);
            } else if (at >= 0) {
              add(kind, warned: !sure(item), taps_: first + 1);
            } else {
              add(kind, warned: !sure(item), taps_: 2, letters_: typed);
            }
          } else if (sure(item)) {
            // The row cannot be opened: out, and typed on the list later.
            add(kind, warned: false, taps_: 3, letters_: typed);
          } else if (!named && rank >= 0 && rank < 3) {
            add(kind, warned: true, taps_: 1);
          } else if (!named && rank >= 0) {
            add(kind, warned: true, taps_: 3);
          } else if (named) {
            add(kind, warned: true, taps_: 3, letters_: 2);
          } else {
            add(kind, warned: true, taps_: 3, letters_: erase + w.name.length);
          }
          note(
              kind,
              '${w.texts} read ${item.item.rawText} '
              '${(share * 100).round()} rank $rank of $others letters $typed '
              'choice $at of ${[for (final c in choices) c.label]}');
        }
        for (final item in free) {
          if (item.aside || item.crossed) continue;
          add('no item',
              warned: !sure(item), taps_: !old && open(item) ? 0 : 1);
          note('no item', '${item.item.rawText} ${item.item.ocrConfidence}');
        }
        scans++;
        // "Use scan", then "Add", and "Add as read" for what was left open.
        final fixed = taps == 0 && letters == 0;
        // Now one "Add" and no more.
        final base = old ? 2 + (openRight > 0 ? 1 : 0) : 1;
        allTaps += taps + base;
        allLetters += letters;
        perScan.add(taps + base);
        if (fixed) {
          perfect++;
          perfectTaps += base;
        }
      }
    }
    stdout.writeln('\n$household: $scans scans, $wantedCount items; '
        'right and settled $rightSure, right but asked about $rightAsked');
    for (final MapEntry(:key, value: k) in kinds.entries.toList()
      ..sort((a, b) => b.value.count.compareTo(a.value.count))) {
      stdout.writeln('  ${key.padRight(24)} ${'${k.count}'.padLeft(4)}  '
          'warned ${(100 * k.warned / k.count).round()}%  '
          'taps ${(k.taps / k.count).toStringAsFixed(1)}  '
          'letters ${(k.letters / k.count).toStringAsFixed(1)}');
    }
    perScan.sort();
    stdout.writeln('  a scan: ${(allTaps / scans).toStringAsFixed(1)} taps '
        '(median ${perScan[perScan.length ~/ 2]}), '
        '${(allLetters / scans).toStringAsFixed(1)} letters; '
        'nothing wrong: $perfect scans, '
        '${(perfectTaps / max(1, perfect)).toStringAsFixed(1)} taps');
    stdout.writeln('  unsure readings, right / wrong by share: ${[
      for (final bin in ask.keys.toList()..sort()) '$bin ${ask[bin]}',
    ].join(', ')}');
  }
  if (old) return;
}
