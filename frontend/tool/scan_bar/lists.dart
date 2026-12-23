// Reads our own handwritten lists the way the app does, for a household that
// has never written any of it, has half of it before, and knows every word.
//
//   MITLIST_ORT_LIB=... dart run tool/scan_bar/lists.dart \
//     --det DET.onnx --rec REC.onnx --chars CHARS.json --photos <dir> \
//     --manifest test/fixtures/ocr_eval_commons_manifest.json [--path old]
//
// A household is 250 catalog names drawn at random and each written line with
// the given chance (OCR_HANDWRITING_BAKEOFF.md); half is the mean of three.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:mitlist/services/scan/ocr_lexicon.dart';
import 'package:mitlist/services/scan/ocr_line.dart';
import 'package:mitlist/services/scan/page_photo.dart';
import 'package:mitlist/services/scan/ppocr_processor.dart'
    show OcrLexiconEntry;
import 'package:mitlist/services/scan/scan_engine.dart';

import '../ocr_eval_support.dart';
import 'ort_host.dart';

Future<void> main(List<String> arguments) async {
  final args = <String, String>{
    for (var i = 0; i + 1 < arguments.length; i += 2)
      arguments[i].substring(2): arguments[i + 1],
  };
  final threads = int.parse(args['threads'] ?? '4');
  final detector = HostOrt.instance.load(args['det']!, threads: threads);
  final recognizer = HostOrt.instance.load(args['rec']!, threads: threads);
  final catalog = [
    for (final entry in (jsonDecode(
            File('assets/grocery/autocomplete.json').readAsStringSync())
        as Map<String, dynamic>)['entries'] as List)
      (entry as List)[2] as String,
  ];
  // The households differ only in their words, so each photo's graphs run
  // once, always in the same order.
  final kept = <List<List<double>>>[];
  var call = 0;
  List<List<double>> once(HostSession session, Float32List data, List<int> s) {
    if (call == kept.length) kept.add(session.run(data, s));
    return kept[call++];
  }

  final engine = ScanEngine(
    detector: (data, shape) => once(detector, data, shape),
    recognizer: (data, shape) => once(recognizer, data, shape),
    characters: (jsonDecode(File(args['chars']!).readAsStringSync()) as List)
        .cast<String>(),
    catalogNames: catalog,
  );
  final manifest =
      OcrEvalManifest.decode(File(args['manifest']!).readAsStringSync());

  final runs = <String, (double, int)>{
    'new household': (0, 0),
    for (var i = 1; i <= 3; i++) 'half known #$i': (0.5, i),
    'all known': (1, 4),
  };
  final results = <String, List<Object>>{for (final run in runs.keys) run: []};
  final times = <int>[];
  for (final sample in manifest.samples) {
    kept.clear();
    final file = File('${args['photos']}/${sample.filename.split('/').last}');
    final bytes = file.readAsBytesSync();
    for (final MapEntry(key: name, value: (chance, seed)) in runs.entries) {
      final random = Random(seed);
      final lexicon = chance == 0
          ? const <OcrLexiconEntry>[]
          : householdLexiconEntries({
              for (var i = 0; i < 250; i++)
                catalog[random.nextInt(catalog.length)]: 1,
              for (final other in manifest.samples)
                for (final line in other.lines)
                  if (line.text != null && random.nextDouble() < chance)
                    line.text!: 1,
            });
      call = 0;
      final clock = Stopwatch()..start();
      final lines = args['path'] == 'old'
          ? await engine.recognise(bytes, lexicon, OcrPageKind.list)
          : await engine.read(
              PagePhoto.decode(bytes), lexicon, OcrPageKind.list);
      if (chance == 0) times.add(clock.elapsedMilliseconds);
      results[name]!.add({
        'id': sample.id,
        'latency_ms': clock.elapsedMilliseconds,
        'lines': [
          for (final line in lines)
            {'text': line.text, 'mark_status': line.markStatus.name},
        ],
      });
    }
  }
  times.sort();
  stdout.writeln('median ${times[times.length ~/ 2]} ms a photo');
  for (final MapEntry(key: name, value: samples) in results.entries) {
    final score = scoreOcrEvaluation(manifest, {'samples': samples});
    if (args.containsKey('dump')) {
      File('${args['dump']}/$name.json')
          .writeAsStringSync(jsonEncode({...score, 'read': samples}));
    }
    String share(String key) =>
        '${(100 * (score[key] as num)).toStringAsFixed(1)}%';
    final lines = score['readable_line_count'] as int;
    stdout.writeln('$name: '
        '${((score['exact_line_rate'] as num) * lines).round()}/$lines exact, '
        'letters wrong ${share('cer')}, lines found '
        '${share('readable_line_recall')}, strikes found '
        '${share('crossed_out_detection_recall')}, extra lines '
        '${score['unmatched_prediction_count']}');
  }
}
