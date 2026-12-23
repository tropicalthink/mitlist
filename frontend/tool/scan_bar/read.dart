// Reads photos with the shared scan engine on a desktop and writes the lines
// it found, for tool/scan_bar/score.dart.
//
//   MITLIST_ORT_LIB=/path/libonnxruntime.so dart run tool/scan_bar/read.dart \
//     --det det.onnx --rec rec.onnx --chars characters.json \
//     --kind document --images <dir or a file with one path per line> \
//     --out runs/ours.json
//
// --kind line reads each image as one cut-out line (recogniser only).
// --path old reads the way the phones' first scanner does (whole photo turned,
// upright boxes) instead of the one scanner's way.
import 'dart:convert';
import 'dart:io';

import 'package:mitlist/services/scan/page_photo.dart';
import 'package:mitlist/services/scan/ppocr_processor.dart';
import 'package:mitlist/services/scan/scan_engine.dart';
import 'package:mitlist/services/scan/ocr_line.dart';

import 'ort_host.dart';

Future<void> main(List<String> arguments) async {
  final args = <String, String>{
    for (var i = 0; i + 1 < arguments.length; i += 2)
      arguments[i].replaceFirst('--', ''): arguments[i + 1],
  };
  String need(String name) =>
      args[name] ?? (throw ArgumentError('--$name is required'));

  final threads = int.parse(args['threads'] ?? '4');
  final characters =
      (jsonDecode(File(need('chars')).readAsStringSync()) as List)
          .cast<String>();
  final recognizer = HostOrt.instance.load(need('rec'), threads: threads);
  final kind = need('kind');
  // --det FILE, and --list-det FILE for the finder of a list's lines, which
  // also takes a second look at a receipt that does not add up.
  final second = kind == 'document' && args['list-det'] != null
      ? HostOrt.instance.load(args['list-det']!, threads: threads)
      : null;
  final detector = kind == 'line'
      ? null
      : HostOrt.instance.load(
          kind == 'list' ? args['list-det'] ?? need('det') : need('det'),
          threads: threads);
  var graphMicros = 0;
  final graph = Stopwatch();
  final engine = ScanEngine(
    detector: (data, shape) {
      graph.start();
      final rows = detector!.run(data, shape);
      graph.stop();
      return rows;
    },
    listDetector: second == null
        ? null
        : (data, shape) {
            graph.start();
            final rows = second.run(data, shape);
            graph.stop();
            return rows;
          },
    recognizer: (data, shape) {
      graph.start();
      final rows = recognizer.run(data, shape);
      graph.stop();
      return rows;
    },
    characters: characters,
    words: args['words'] == null ? '' : File(args['words']!).readAsStringSync(),
    processor:
        PpOcrProcessor(detectorMaxSide: int.parse(args['det-side'] ?? '1600')),
  );

  final source = need('images');
  final images = FileSystemEntity.isDirectorySync(source)
      ? (Directory(source).listSync().whereType<File>().map((f) => f.path))
          .toList()
      : File(source).readAsLinesSync().where((l) => l.isNotEmpty).toList();
  images.sort();

  final pages = <String, Object>{};
  for (final path in images) {
    final id = path.split('/').last.split('.').first;
    final bytes = File(path).readAsBytesSync();
    graph.reset();
    final clock = Stopwatch()..start();
    try {
      if (kind == 'line') {
        final read = await engine.readLine(bytes);
        pages[id] = {
          'ms': clock.elapsedMilliseconds,
          'text': read.text,
          'confidence': double.parse(read.confidence.toStringAsFixed(3)),
        };
        continue;
      }
      final page = kind == 'list' ? OcrPageKind.list : OcrPageKind.document;
      final lines = args['path'] == 'old'
          ? await engine.recognise(bytes, const {}, page)
          : await engine.read(PagePhoto.decode(bytes), const {}, page);
      graphMicros = graph.elapsedMicroseconds;
      pages[id] = {
        'ms': clock.elapsedMilliseconds,
        'graph_ms': graphMicros ~/ 1000,
        'lines': [
          for (final line in lines)
            {
              'text': line.text,
              'confidence':
                  double.parse((line.confidence ?? 0).toStringAsFixed(3)),
              if (line.markStatus == MarkStatus.crossedOut) 'crossed': true,
              if (line.alternatives.isNotEmpty)
                'others': [
                  for (final other in line.alternatives)
                    [other.text, other.relativeScore],
                ],
              'box': [
                for (final v in [
                  line.bbox!.left,
                  line.bbox!.top,
                  line.bbox!.width,
                  line.bbox!.height,
                ])
                  v.round(),
              ],
            },
        ],
      };
    } catch (error) {
      pages[id] = {'error': '$error', 'lines': const <Object>[]};
    }
  }
  File(need('out'))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(jsonEncode({
      'engine': args['name'] ?? need('rec').split('/').last,
      'kind': kind,
      'peak_rss_mb': ProcessInfo.maxRss ~/ (1 << 20),
      'pages': pages,
    }));
  stdout.writeln('${pages.length} read, peak ${ProcessInfo.maxRss >> 20} MB');
}
