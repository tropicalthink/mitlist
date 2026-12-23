// How many items of a handwritten list land right on the list: the name and
// the amount, after everything the app does with a photo.
//
//   MITLIST_ORT_LIB=... dart run tool/scan_bar/items.dart \
//     --det DET.onnx --rec REC.onnx --chars CHARS.json --photos DIR \
//     --lists test/fixtures/scan_bar/lists.json[,manifest.json...] \
//     --split tune [--path today] [--set picture=0.5,beam=64] [--dump FILE]
//
// Two households: a new one, and one with a few months behind it, which has
// written three of every four things on the list before (drawn at random, not
// the misspelling but the word) among 110 others it also buys. The second is
// the mean of three draws.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:mitlist/services/scan/extraction_service.dart';
import 'package:mitlist/services/scan/known_names.dart';
import 'package:mitlist/services/scan/line_decoder.dart';
import 'package:mitlist/services/scan/ocr_lexicon.dart';
import 'package:mitlist/services/scan/page_photo.dart';
import 'package:mitlist/services/scan/resolution/string_sim.dart';
import 'package:mitlist/services/scan/scan_engine.dart';
import 'package:mitlist/services/scan/scan_line_filter.dart';
import 'package:mitlist/services/scan/scan_models.dart';

import 'ort_host.dart';

final _extraction = ExtractionService();

/// One line of the answers.
class Wanted {
  Wanted(String line)
      : crossed = line.startsWith('~'),
        skip = line.contains('!') && line.indexOf('!') <= 1,
        texts = line
            .replaceFirst(RegExp(r'^~?!?'), '')
            .split(' ¦ ')
            .map((t) => t.trim())
            .toList();

  final bool crossed;
  final bool skip;
  final List<String> texts;
  late final List<ParsedItem> items = [
    for (final text in texts) _extraction.extract(OcrLine(text: text)),
  ];

  /// What a household that buys it calls it.
  String get name => items.last.itemName;
}

String fold(String text) => [
      for (final s in Symbols.fold(text))
        if (RegExp('[a-z0-9ßœæø]').hasMatch(Symbols.char(s))) Symbols.char(s),
    ].join();

class Tally {
  int wanted = 0, right = 0, named = 0, found = 0, sure = 0, sureWrong = 0;
  int extra = 0, crossed = 0, crossedFound = 0, fresh = 0, bent = 0;
  int bentSure = 0;

  static String of(int a, int b) {
    final share = b == 0 ? '-' : (100 * a / b).toStringAsFixed(1);
    return '$a/$b ($share%)';
  }

  String get line => 'right ${of(right, wanted)}, name ${of(named, wanted)}, '
      'found ${of(found, wanted)}, sure ${of(sure, wanted)}, '
      'sure but wrong $sureWrong, extra $extra, '
      'crossed out ${of(crossedFound, crossed)}, '
      'new words bent ${of(bent, fresh)}, surely $bentSure';
}

Future<void> main(List<String> arguments) async {
  final args = <String, String>{
    for (var i = 0; i + 1 < arguments.length; i += 2)
      arguments[i].substring(2): arguments[i + 1],
  };
  final catalogFile = File('assets/grocery/autocomplete.json');
  final entries = ((jsonDecode(catalogFile.readAsStringSync())
          as Map<String, dynamic>)['entries'] as List)
      .cast<List>();
  final idOf = <String, Set<String>>{};
  final languages = <String, Set<String>>{};
  for (final entry in entries) {
    final key = fold(entry[2] as String);
    idOf.putIfAbsent(key, () => {}).add(entry[1] as String);
    languages
        .putIfAbsent(key, () => {})
        .addAll((entry[5] as String).split(','));
  }
  final catalog = [for (final e in entries) e[2] as String];
  // Commonest first when a list says so (--names), else as the catalog has
  // them.
  final everyday = args['names'] == null
      ? <List<String>>[]
      : [
          for (final row in File(args['names']!).readAsLinesSync())
            if (!row.startsWith('@')) row.split('\t').skip(3).toList(),
        ];
  final names = weighedByPlace([
    for (final row in everyday)
      for (final cell in row) ...cell.split('/').map((n) => n.trim()),
    ...catalog,
  ].where((n) => n.isNotEmpty));
  final known = {for (final (name, _) in names) fold(name)};

  final threads = int.parse(args['threads'] ?? '4');
  final detector = HostOrt.instance.load(args['det']!, threads: threads);
  final recognizer = HostOrt.instance.load(args['rec']!, threads: threads);
  final engine = ScanEngine(
    detector: (data, shape) => detector.run(data, shape),
    recognizer: (data, shape) => recognizer.run(data, shape),
    characters: (jsonDecode(File(args['chars']!).readAsStringSync()) as List)
        .cast<String>(),
    catalogNames: catalog,
    names: names,
  );

  final photos = <(String, List<Wanted>)>[];
  for (final path in args['lists']!.split(',')) {
    final json = jsonDecode(File(path).readAsStringSync()) as Map;
    for (final sample in (json['samples'] as List).cast<Map>()) {
      if ((sample['split'] ?? 'tune') != (args['split'] ?? 'tune')) continue;
      final id = sample['id'] as String;
      final own = (sample['filename'] as String?)?.split('/').last;
      final file = [
        '${args['photos']}/$id.jpg',
        '${args['own']}/$own',
      ].firstWhere((f) => File(f).existsSync(), orElse: () => '');
      if (file.isEmpty) throw StateError('no photo for $id');
      photos.add((
        file,
        [
          for (final line in sample['lines'] as List)
            if (line is String)
              Wanted(line)
            else if ((line as Map)['text'] != null)
              Wanted((line['status'] == 'crossed_out' ? '~' : '') +
                  (line['text'] as String)),
        ],
      ));
    }
  }

  final settings = [
    for (final set in (args['set'] ?? '').split(';'))
      {
        for (final pair in set.split(','))
          if (pair.contains('='))
            pair.split('=').first: double.parse(pair.split('=').last),
      },
  ];
  final today = args['path'] == 'today';
  final dump = <Map<String, Object?>>[];
  final totals = [
    for (final _ in settings) {'new': Tally(), 'months': Tally()},
  ];
  final reads = <int>[], decodes = <int>[];
  for (final (index, (path, wanted)) in photos.indexed) {
    final bytes = File(path).readAsBytesSync();
    final clock = Stopwatch()..start();
    final strips = today
        ? null
        : await engine.stripsOf(PagePhoto.decode(bytes), OcrPageKind.list);
    reads.add(clock.elapsedMilliseconds);
    final active = wanted.where((w) => !w.skip && !w.crossed).toList();
    final spoken = <String, int>{};
    for (final w in active) {
      for (final l in languages[fold(w.name)] ?? const <String>{}) {
        spoken[l] = (spoken[l] ?? 0) + 1;
      }
    }
    final ranked = spoken.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final mine = ranked.isEmpty ? 'en' : ranked.first.key;
    final column = const ['en', 'de', 'fr', 'es', 'nl'].indexOf(mine);
    final others = everyday.isEmpty
        ? [
            for (final e in entries)
              if ((e[5] as String).split(',').contains(mine)) e[2] as String,
          ]
        : [
            for (final row in everyday.take(700))
              if (row.length > column) row[column].split('/').first,
          ];

    for (final seed in [0, 1, 2, 3]) {
      final random = Random(seed * 100 + index);
      final vocabulary = <String, int>{};
      if (seed > 0) {
        for (final w in active) {
          if (random.nextDouble() < 0.75) {
            vocabulary[w.name] = 1 + random.nextInt(6);
          }
        }
        for (var i = 0; i < 110; i++) {
          // Everyday things more often than rare ones.
          final at = pow(random.nextDouble(), 2) * others.length;
          vocabulary.putIfAbsent(
              others[at.floor()], () => 1 + random.nextInt(6));
        }
      }
      final lexicon = householdLexiconEntries(vocabulary);
      final written = {for (final name in vocabulary.keys) fold(name)};
      bool isKnown(String folded) =>
          known.contains(folded) || written.contains(folded);
      for (final (which, set) in settings.indexed) {
        final decode = Stopwatch()..start();
        final lines = today
            ? await engine.recognise(bytes, lexicon, OcrPageKind.list)
            : engine.linesOf(strips!, lexicon,
                weights: const DecoderWeights().copyWith(set));
        decodes.add(decode.elapsedMilliseconds);
        final aside = likelyNotListLines(lines);
        final items = [
          for (final (i, line) in lines.indexed)
            for (final item in _extraction.extractAll([line]))
              (
                item: item,
                aside: aside.contains(i),
                crossed: item.markStatus == MarkStatus.crossedOut,
                line: line,
              ),
        ];
        final tally = totals[which][seed == 0 ? 'new' : 'months']!;
        bool same(ParsedItem a, ParsedItem b) {
          final x = fold(a.itemName), y = fold(b.itemName);
          return x == y ||
              (idOf[x] ?? const <String>{}).any((idOf[y] ?? const {}).contains);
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
        final taken = <Wanted>{};
        final report = <Object?>[];
        for (final pair in pairs) {
          if (pair.score < 0.45) break;
          if (taken.contains(pair.w) || !free.contains(pair.item)) continue;
          taken.add(pair.w);
          free.remove(pair.item);
          final w = pair.w;
          final got = pair.item;
          if (w.crossed) {
            if (!w.skip) tally.crossedFound += got.crossed ? 1 : 0;
            continue;
          }
          if (w.skip) continue;
          if (got.aside || got.crossed) {
            report.add([w.texts.first, got.line.text, 'set aside']);
            continue;
          }
          final named = w.items.any((i) => same(i, got.item));
          final right = w.items.any((i) =>
              same(i, got.item) &&
              i.quantity == got.item.quantity &&
              i.unit.toLowerCase() == got.item.unit.toLowerCase());
          final sure = (got.line.confidence ?? 0) >= 0.7;
          tally
            ..found += 1
            ..named += named ? 1 : 0
            ..right += right ? 1 : 0
            ..sure += sure && named ? 1 : 0
            ..sureWrong += sure && !named ? 1 : 0;
          final fresh = !w.items.any((i) => isKnown(fold(i.itemName)));
          final bent = fresh && !named && isKnown(fold(got.item.itemName));
          tally
            ..bent += bent ? 1 : 0
            ..bentSure += bent && sure ? 1 : 0;
          if (!right) {
            report.add([
              w.texts.first,
              got.line.text,
              (100 * (got.line.confidence ?? 0)).round(),
              if (!today)
                got.line.alternatives.map((a) => a.text).take(3).join(' | '),
            ]);
          }
        }
        tally
          ..wanted += active.length
          ..fresh += active
              .where((w) => !w.items.any((i) => isKnown(fold(i.itemName))))
              .length
          ..crossed += wanted.where((w) => w.crossed && !w.skip).length
          ..extra += free.where((i) => !i.aside && !i.crossed).length;
        if (which == 0 && args['dump'] != null) {
          dump.add({
            'photo': path.split('/').last,
            'household': seed,
            'wrong': report,
            'missed': [
              for (final w in active)
                if (!taken.contains(w)) w.texts.first,
            ],
            'extra': [
              for (final i in free)
                if (!i.aside && !i.crossed) i.line.text,
            ],
          });
        }
      }
    }
  }
  reads.sort();
  decodes.sort();
  final read = reads[reads.length ~/ 2], decided = decodes[decodes.length ~/ 2];
  stdout.writeln('${photos.length} photos, read $read ms, decided $decided ms '
      '(slowest ${decodes.last} ms)');
  for (final (which, set) in settings.indexed) {
    stdout.writeln('$set');
    for (final MapEntry(:key, :value) in totals[which].entries) {
      stdout.writeln('  $key: ${value.line}');
    }
  }
  if (args['dump'] != null) {
    File(args['dump']!).writeAsStringSync(dump.map(jsonEncode).join('\n'));
  }
}
