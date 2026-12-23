// Scores what tool/scan_bar/read.dart read against the answers.
//
//   dart run tool/scan_bar/score.dart receipts <run dir or file>... \
//     [--split tune|holdout] [--by language|quality|country] [--show]
//   dart run tool/scan_bar/score.dart lines <run dir or file>... \
//     --refs ~/.cache/mitlist-ocr/hand/lines/refs.json [--split tune|holdout]
//   dart run tool/scan_bar/score.dart pages <run dir or file>... --refs ...
//
// `lines`: handwriting, each line cut out already (the reader alone).
// `pages`: whole handwritten pages (finding the lines too), as the share of
// the page's words read right, wherever they stand.
//
// --show lists every mistake, for the tune split only: nobody looks at the
// holdout's mistakes, or it stops being one.
import 'dart:convert';
import 'dart:io';

import 'package:mitlist/services/scan/ocr_line.dart';
import 'package:mitlist/services/scan/receipt_parser.dart';

import 'scoring.dart';

const _columns = [
  'line', 'price', 'name', 'name exact', 'discount', 'deposit', 'weighed', //
  'tax', 'store', 'date', 'total', 'whole receipt', 'no extra line',
  'sum check right',
];

void main(List<String> arguments) {
  final runs = <String>[];
  var mode = 'receipts';
  String? refs;
  var split = 'tune';
  String? by;
  var show = false;
  for (var i = 0; i < arguments.length; i++) {
    switch (arguments[i]) {
      case 'receipts' || 'lines' || 'pages':
        mode = arguments[i];
      case '--refs':
        refs = arguments[++i];
      case '--split':
        split = arguments[++i];
      case '--by':
        by = arguments[++i];
      case '--show':
        show = true;
      default:
        runs.add(arguments[i]);
    }
  }
  if (show && split != 'tune') {
    stderr.writeln('--show works on the tune split only.');
    exit(2);
  }
  if (mode != 'receipts') {
    _handwriting(mode, runs, refs!, split, show);
    return;
  }
  final gold = [
    for (final json in _fixture('receipts.json')['receipts'] as List)
      GoldReceipt.fromJson(json as Map<String, dynamic>),
  ].where((g) => split == 'all' || g.split == split).toList();

  for (final run in runs) {
    final pages = readRun(run);
    final groups = <String, Tally>{};
    final times = <int>[];
    var missing = 0;
    for (final receipt in gold) {
      final page = pages['${receipt.id}'];
      if (page == null) {
        missing++;
        continue;
      }
      times.add(page['ms'] as int? ?? 0);
      final reading = const ReceiptParser().parse(
        ocrLines(page),
        now: DateTime(2026, 12, 23),
        monthFirst: receipt.country == 'US',
      );
      final score = scoreReceipt(receipt, reading);
      groups.putIfAbsent('all', Tally.new).merge(score.tally);
      if (by != null) {
        final key = switch (by) {
          'quality' => receipt.quality,
          'country' => receipt.country,
          _ => receipt.language,
        };
        groups.putIfAbsent(key, Tally.new).merge(score.tally);
      }
      if (show && score.problems.isNotEmpty) {
        stdout.writeln('#${receipt.id} ${receipt.country} ${receipt.quality}');
        score.problems.forEach(stdout.writeln);
      }
    }
    times.sort();
    stdout.writeln('\n$run [$split]'
        '${missing > 0 ? ' ($missing pages not read)' : ''}'
        '${times.isEmpty ? '' : ' median ${times[times.length ~/ 2]} ms'}');
    for (final column in _columns) {
      final cells = [
        for (final entry in groups.entries)
          if (entry.value.counts[column] case (final hit, final all))
            '${entry.key} $hit/$all ${(100 * hit / all).toStringAsFixed(1)}%',
      ];
      if (cells.isNotEmpty) {
        stdout.writeln('${column.padRight(16)}${cells.join('   ')}');
      }
    }
  }
}

Map<String, dynamic> _fixture(String name) => jsonDecode(
    File.fromUri(Platform.script.resolve('../../test/fixtures/scan_bar/$name'))
        .readAsStringSync()) as Map<String, dynamic>;

void _handwriting(
    String mode, List<String> runs, String refs, String split, bool show) {
  final inSplit = <String>{
    for (final set in _fixture('handwriting.json')['sets'] as List)
      for (final name in split == 'all' ? ['tune', 'holdout'] : [split])
        ...((set as Map<String, dynamic>)[name] as List).cast<String>(),
  };
  final lines = [
    for (final ref in jsonDecode(File(refs).readAsStringSync()) as List)
      if (inSplit.contains((ref as Map<String, dynamic>)['page']))
        ref.cast<String, String>(),
  ];
  for (final run in runs) {
    final pages = readRun(run);
    stdout.writeln('\n$run [$split]');
    for (final set in {for (final line in lines) line['set']!}) {
      final own = lines.where((line) => line['set'] == set).toList();
      if (mode == 'pages') {
        _scorePages(set, own, pages);
      } else {
        _scoreLines(set, own, pages, show: show);
      }
    }
  }
}

void _scorePages(String set, List<Map<String, String>> lines,
    Map<String, Map<String, dynamic>> pages) {
  final gold = <String, List<String>>{};
  for (final line in lines) {
    (gold[line['page']!] ??= []).addAll(plainWords(line['text']!));
  }
  var hit = 0, all = 0;
  for (final entry in gold.entries) {
    final page = pages[entry.key];
    if (page == null) continue;
    final read = [
      for (final line in ocrLines(page)) ...plainWords(line.text),
    ];
    all += entry.value.length;
    for (final word in entry.value) {
      if (read.remove(word)) hit++;
    }
  }
  if (all == 0) return;
  stdout.writeln('$set: words right $hit/$all '
      '${(100 * hit / all).toStringAsFixed(1)}%');
}

void _scoreLines(String set, List<Map<String, String>> lines,
    Map<String, Map<String, dynamic>> pages,
    {required bool show}) {
  var edits = 0, chars = 0, exact = 0, words = 0, wordHits = 0;
  final times = <int>[];
  for (final line in lines) {
    final page = pages[line['id']];
    if (page == null) continue;
    times.add(page['ms'] as int? ?? 0);
    final want = plainLine(line['text']!);
    final got = plainLine(page['text'] as String? ?? '');
    final wrong = levenshtein(want, got);
    edits += wrong;
    chars += want.length;
    if (wrong == 0) exact++;
    final wantWords = plainWords(want);
    final gotWords = plainWords(got);
    words += wantWords.length;
    for (final word in wantWords) {
      if (gotWords.remove(word)) wordHits++;
    }
    if (show && wrong > 0) stdout.writeln('  "$want" -> "$got"');
  }
  if (times.isEmpty) return;
  times.sort();
  String share(int part, int whole) =>
      '${(100 * part / whole).toStringAsFixed(1)}%';
  stdout.writeln('$set: ${times.length} lines, '
      'letters wrong ${share(edits, chars)}, '
      'words right ${share(wordHits, words)}, '
      'lines exact ${share(exact, times.length)}, '
      'median ${times[times.length ~/ 2]} ms');
}

/// The pages of a run: one file, or a directory of them.
Map<String, Map<String, dynamic>> readRun(String path) => {
      for (final file in FileSystemEntity.isDirectorySync(path)
          ? Directory(path).listSync().whereType<File>()
          : [File(path)])
        if (file.path.endsWith('.json'))
          ...((jsonDecode(file.readAsStringSync())
                  as Map<String, dynamic>)['pages'] as Map<String, dynamic>)
              .cast<String, Map<String, dynamic>>(),
    };

List<OcrLine> ocrLines(Map<String, dynamic> page) => [
      for (final line in page['lines'] as List)
        OcrLine(
          text: (line as Map<String, dynamic>)['text'] as String,
          confidence: (line['confidence'] as num?)?.toDouble(),
          markStatus: line['crossed'] == true
              ? MarkStatus.crossedOut
              : MarkStatus.normal,
          bbox: switch (line['box']) {
            [final num l, final num t, final num w, final num h] =>
              OcrBBox(l.toDouble(), t.toDouble(), w.toDouble(), h.toDouble()),
            _ => null,
          },
          alternatives: [
            for (final other in (line['others'] as List? ?? const []))
              OcrAlternative(
                text: (other as List)[0] as String,
                relativeScore: (other[1] as num).toDouble(),
              ),
          ],
        ),
    ];
