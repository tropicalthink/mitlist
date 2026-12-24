// Writes down what the scanner says of the tuning photos, line by line with
// its other readings and its place, for check.dart to put right.
//
//   MITLIST_ORT_LIB=... dart run tool/scan_bar/lines.dart --models assets/models/scan \
//     --photos DIR --own DIR --lists lists.json,manifest.json --out FILE
//
// The households are those of items.dart: a new one, then three with months
// behind them.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:mitlist/services/scan/page_photo.dart';
import 'package:mitlist/services/scan/scan_engine.dart';
import 'package:mitlist/services/scan/scan_models.dart';
import 'package:mitlist/services/words/word_list.dart';

import 'items.dart' show Wanted, fold;
import 'ort_host.dart';

Future<void> main(List<String> arguments) async {
  final args = <String, String>{
    for (var i = 0; i + 1 < arguments.length; i += 2)
      arguments[i].substring(2): arguments[i + 1],
  };
  final words = WordList.shipped;
  final spokenIn = {
    for (final lang in kWordLanguages)
      lang: [
        for (final thing in words.things)
          if (thing.names(lang).isNotEmpty) thing.names(lang).first,
      ],
  };
  final foldedIn = {
    for (final MapEntry(:key, :value) in spokenIn.entries)
      key: value.map(fold).toSet(),
  };
  final models = args['models']!;
  HostSession load(String name) =>
      HostOrt.instance.load('$models/$name', threads: 4);
  final detector = load('list_detector.onnx');
  final recognizer = load('recognizer.onnx');
  final engine = ScanEngine(
    detector: (data, shape) => detector.run(data, shape),
    recognizer: (data, shape) => recognizer.run(data, shape),
    characters:
        (jsonDecode(File('$models/characters.json').readAsStringSync()) as List)
            .cast<String>(),
    words: File('$models/words.txt').readAsStringSync(),
  );

  final out = <Object?>[];
  var index = 0;
  for (final path in args['lists']!.split(',')) {
    final json = jsonDecode(File(path).readAsStringSync()) as Map;
    for (final sample in (json['samples'] as List).cast<Map>()) {
      if ((sample['split'] ?? 'tune') != 'tune') continue;
      final own = (sample['filename'] as String?)?.split('/').last;
      final file = [
        '${args['photos']}/${sample['id']}.jpg',
        '${args['own']}/$own',
      ].firstWhere((f) => File(f).existsSync());
      final written = [
        for (final line in sample['lines'] as List)
          if (line is String)
            line
          else if ((line as Map)['text'] != null)
            [
              if (line['status'] == 'crossed_out') '~',
              if (line['heading'] == true) '!',
              line['text'],
              if (line['meant'] != null) ' ¦ ${line['meant']}',
            ].join(),
      ];
      final active = [
        for (final line in written)
          if (Wanted(line) case final w when !w.skip && !w.crossed) w,
      ];
      final others = spokenIn[kWordLanguages.reduce((a, b) {
        int count(String lang) =>
            active.where((w) => foldedIn[lang]!.contains(fold(w.name))).length;
        return count(b) > count(a) ? b : a;
      })]!
          .take(700)
          .toList();
      final photo = PagePhoto.decode(File(file).readAsBytesSync());
      final strips = await engine.stripsOf(photo, OcrPageKind.list);
      final reads = <Object?>[];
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
            final at = pow(random.nextDouble(), 2) * others.length;
            vocabulary.putIfAbsent(
                others[at.floor()], () => 1 + random.nextInt(6));
          }
        }
        reads.add({
          'household': vocabulary,
          'lines': encodeOcrLines(engine.linesOf(strips, vocabulary)),
        });
      }
      out.add({
        'photo': file,
        'width': photo.width,
        'height': photo.height,
        'written': written,
        'reads': reads,
      });
      stderr.write('.');
      index++;
    }
  }
  File(args['out']!).writeAsStringSync(jsonEncode(out));
}
