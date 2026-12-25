import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/scan/line_decoder.dart';
import 'package:mitlist/services/scan/ocr_line.dart';
import 'package:mitlist/services/scan/page_layout.dart';
import 'package:mitlist/services/scan/page_photo.dart';
import 'package:mitlist/services/scan/scan_engine.dart';

/// A white page with dark bars, each `(left, top, width)` on a page turned by
/// [radians] around its middle: lines of text, as the detector sees them.
PagePhoto _page(
  int width,
  int height,
  List<(double, double, double)> bars, {
  double radians = 0,
  double thick = 20,
}) {
  final rgb = Uint8List(width * height * 3)
    ..fillRange(0, width * height * 3, 255);
  final ca = math.cos(radians), sa = math.sin(radians);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final dx = x + 0.5 - width / 2, dy = y + 0.5 - height / 2;
      final px = width / 2 + dx * ca + dy * sa;
      final py = height / 2 - dx * sa + dy * ca;
      if (bars.any((bar) =>
          px >= bar.$1 &&
          px < bar.$1 + bar.$3 &&
          py >= bar.$2 &&
          py < bar.$2 + thick)) {
        rgb.fillRange((y * width + x) * 3, (y * width + x) * 3 + 3, 0);
      }
    }
  }
  return PagePhoto(rgb, width, height);
}

/// What a detector would say of [_page]: sure wherever it is dark.
List<List<double>> _detect(Float32List data, List<int> shape) => [
      for (var y = 0; y < shape[2]; y++)
        [
          for (var x = 0; x < shape[3]; x++)
            data[y * shape[3] + x] < 0 ? 0.9 : 0.0,
        ],
    ];

const _characters = ['a', 'b'];

/// Reads every strip as "a", or "b" when its left end is dark on top.
List<List<double>> _read(Float32List data, List<int> shape) => [
      [0.0, 1.0, 0.0, 0.0],
    ];

void main() {
  test('a strip is cut out along its slant', () {
    final photo = _page(400, 300, [(100, 140, 200)], radians: 0.3);
    final out = List.generate(10, (_) => List<double>.filled(100, -1));
    photo.sample(
      cx: 200,
      cy: 150,
      boxWidth: 180,
      boxHeight: 12,
      radians: 0.3,
      outWidth: 100,
      outHeight: 10,
      write: (x, y, r, g, b) => out[y][x] = r,
    );
    expect(out.expand((row) => row), everyElement(lessThan(1)));
  });

  test('quarter turns bring every pixel back', () {
    final photo = _page(30, 20, [(3, 4, 9)], thick: 5);
    expect(photo.turned(1).width, 20);
    expect(photo.turned(1).turned(3).rgb, photo.rgb);
    expect(photo.turned(2).turned(2).rgb, photo.rgb);
    expect(photo.turned(1).turned(1).rgb, photo.turned(2).rgb);
  });

  test('a slanted page keeps its rows, laid straight', () {
    const slant = 0.12;
    final photo = _page(
        640,
        640,
        [
          (60, 150, 220),
          (460, 150, 90),
          (60, 300, 260),
          (460, 300, 90),
          (60, 450, 200),
        ],
        radians: slant);
    final data = Float32List(640 * 640 * 3);
    for (var i = 0; i < 640 * 640; i++) {
      data[i] = photo.rgb[i * 3] / 127.5 - 1;
    }
    final layout = PageLayout.fromDetector(
      _detect(data, [1, 3, 640, 640]),
      photoWidth: 640,
      photoHeight: 640,
    );
    expect(layout.sideways, isFalse);
    expect(layout.skew, closeTo(slant, 0.02));
    expect(layout.strips, hasLength(5));
    final rows = [
      for (final strip in layout.strips) layout.onPage(strip, 640, 640).centerY,
    ]..sort();
    expect(rows[0], closeTo(rows[1], 4));
    expect(rows[2], closeTo(rows[3], 4));
    expect(rows[2] - rows[0], closeTo(150, 6));
  });

  test('a photo taken a quarter turned is read upright', () async {
    final photo = _page(640, 480, [
      for (var y = 60.0; y < 440; y += 80) (80, y, 400),
    ]).turned(1);
    final lines = await ScanEngine(
      detector: _detect,
      recognizer: _read,
      characters: _characters,
    ).read(photo, const {}, OcrPageKind.document);
    expect(lines, hasLength(5));
    for (final line in lines) {
      expect(line.text, 'a');
      expect(line.bbox!.width, greaterThan(line.bbox!.height * 4));
    }
  });

  // In a browser each graph lives in a worker of its own, which is started
  // anew at every change from one to the other and ends when all are done.
  test('the lines are found once, then read, then the graphs are let go',
      () async {
    final asked = <String>[];
    await ScanEngine(
      detector: (data, shape) {
        asked.add('find');
        return _detect(data, shape);
      },
      recognizer: (data, shape) {
        asked.add('read');
        return _read(data, shape);
      },
      onGraphsDone: () => asked.add('done'),
      characters: _characters,
    ).read(
        _page(640, 480, [
          for (var y = 60.0; y < 440; y += 80) (80, y, 400),
        ]),
        const {},
        OcrPageKind.list);
    expect(asked.first, 'find');
    expect(asked.last, 'done');
    expect(asked.where((a) => a != 'read'), ['find', 'done']);
  });

  test('a receipt that does not add up is read with the other finder',
      () async {
    // Each bar's shade says what is printed there.
    const printed = {
      10: 'milk 1,00',
      30: 'brot 2,00',
      50: 'total 3,00',
      70: 'total 9,00',
    };
    final characters = {...printed.values.join().split('')}.toList();
    PagePhoto receipt(List<int> shades) {
      final photo = _page(480, 640, const []);
      for (final (i, shade) in shades.indexed) {
        for (var y = 100 + i * 90; y < 130 + i * 90; y++) {
          photo.rgb.fillRange((y * 480 + 60) * 3, (y * 480 + 420) * 3, shade);
        }
      }
      return photo;
    }

    var second = 0;
    ScanEngine engine({required bool misses}) => ScanEngine(
          // The first finder may overlook the second line.
          detector: (data, shape) => [
            for (final (y, row) in _detect(data, shape).indexed)
              misses && (y / shape[2] * 640 - 205).abs() < 40
                  ? List.filled(row.length, 0.0)
                  : row,
          ],
          listDetector: (data, shape) {
            second++;
            return _detect(data, shape);
          },
          recognizer: (data, shape) {
            final middle = shape[2] ~/ 2 * shape[3] + shape[3] ~/ 2;
            final shade = (data[middle] + 1) * 127.5;
            final text = printed[printed.keys.reduce(
                (a, b) => (a - shade).abs() < (b - shade).abs() ? a : b)]!;
            return [
              for (final letter in text.split(''))
                for (final c in [0, characters.indexOf(letter) + 1])
                  [
                    for (var i = 0; i < characters.length + 2; i++)
                      i == c ? 1.0 : 0.0,
                  ],
            ];
          },
          characters: characters,
        );
    Future<List<String>> read(List<int> shades, {required bool misses}) async =>
        [
          for (final line in await engine(misses: misses)
              .read(receipt(shades), const {}, OcrPageKind.document))
            line.text,
        ];

    expect(await read([10, 30, 50], misses: true),
        ['milk 1,00', 'brot 2,00', 'total 3,00']);
    expect(second, greaterThan(0));

    // One that adds up is not read again.
    second = 0;
    expect(await read([10, 30, 50], misses: false), hasLength(3));
    expect(second, 0);

    // Neither adds up: what was read first stays.
    expect(await read([10, 30, 70], misses: true), ['milk 1,00', 'total 9,00']);

    // Not a receipt.
    second = 0;
    expect(await read([], misses: true), isEmpty);
    expect(second, 0);
  });

  test('a logo at the top of a receipt is looked at for a known shop',
      () async {
    const printed = {10: 'lde', 30: 'milk 1,00', 50: 'total 1,00'};
    final characters = {...printed.values.join().split(''), 'z'}.toList();
    Future<List<String>> read(double sure) async {
      final photo = _page(480, 640, const []);
      for (final (i, shade) in printed.keys.indexed) {
        for (var y = 100 + i * 90; y < 130 + i * 90; y++) {
          photo.rgb.fillRange((y * 480 + 60) * 3, (y * 480 + 420) * 3, shade);
        }
      }
      final lines = await ScanEngine(
        detector: _detect,
        recognizer: (data, shape) {
          final middle = shape[2] ~/ 2 * shape[3] + shape[3] ~/ 2;
          final shade = (data[middle] + 1) * 127.5;
          final text = printed[printed.keys.reduce(
              (a, b) => (a - shade).abs() < (b - shade).abs() ? a : b)]!;
          List<double> step(Map<String, double> likely) => [
                likely[''] ?? 0,
                for (final c in characters) likely[c] ?? 0,
                0,
              ];
          if (text == 'lde') {
            // Read as "lde", with "lidl" close behind.
            return [
              step({'l': 1}),
              step({'': 1 - sure, 'i': sure}),
              step({'d': 1}),
              step({'e': 1 - sure, 'l': sure}),
            ];
          }
          return [
            for (final letter in text.split('')) ...[
              step({'': 1}),
              step({letter: 1}),
            ],
          ];
        },
        characters: characters,
      ).read(photo, const {}, OcrPageKind.document);
      return [for (final line in lines) line.text];
    }

    expect(await read(0.4), ['Lidl', 'milk 1,00', 'total 1,00']);
    expect(await read(0.001), ['lde', 'milk 1,00', 'total 1,00']);
  });

  for (final turns in [0, 1, 2, 3]) {
    test('a line can be cut out of a photo turned $turns quarters', () async {
      final photo = _page(640, 480, [
        for (var y = 60.0; y < 440; y += 80) (80, y, 400),
      ]).turned(turns);
      final steps = <PageSeen>[];
      final page = await ScanEngine(
        detector: _detect,
        recognizer: _read,
        characters: _characters,
      ).stripsOf(photo, OcrPageKind.list, bands: false, onSeen: steps.add);
      expect(page.strips, hasLength(5));
      final places = [for (final s in page.strips) page.stand!(s.region)];
      for (final at in places) {
        final pixels = <double>[];
        photo.sample(
          cx: at.cx,
          cy: at.cy,
          boxWidth: 380,
          boxHeight: 12,
          radians: at.radians,
          outWidth: 40,
          outHeight: 4,
          write: (x, y, r, g, b) => pixels.add(r),
        );
        expect(pixels, everyElement(lessThan(1)));
      }
      // Whoever looks on hears of the same places, one read after another.
      expect([for (final s in steps) s.read], [0, 1, 2, 3, 4]);
      expect(steps.first.places.map((p) => (p.cx.round(), p.cy.round())),
          places.map((p) => (p.cx.round(), p.cy.round())));
    });
  }

  test('lines survive the trip out of a worker', () {
    const lines = [
      OcrLine(
        text: 'Käse',
        confidence: 0.5,
        bbox: OcrBBox(1, 2, 3, 4),
        markStatus: MarkStatus.crossedOut,
        alternatives: [OcrAlternative(text: 'Kase', relativeScore: 0.25)],
        place: OcrPlace(1, 2, 3, 4, 0.5),
      ),
      OcrLine(text: 'x'),
    ];
    final back = decodeOcrLines(encodeOcrLines(lines));
    expect(encodeOcrLines(back), encodeOcrLines(lines));
    expect(back.first.bbox!.height, 4);
    expect(back.last.bbox, isNull);
    expect(back.first.place!.radians, 0.5);
    expect(back.last.place, isNull);
  });

  test('entries written one behind another become lines of their own', () {
    final names = NameTree(const {
      'Milk': 3,
      'Eggs': 2,
      'Brot': 2,
      'Mozzarella': 1,
      'Fromage blanc': 1
    });
    expect(entriesIn('milk, 6 eggs, brot', names), ['milk', '6 eggs', 'brot']);
    expect(entriesIn('Fromage blanc - Brot', names), ['Fromage blanc', 'Brot']);
    expect(entriesIn('Milk- Eggs- Mozzarella', names),
        ['Milk', 'Eggs', 'Mozzarella']);
    // Not a name behind the comma: a note on the milk.
    expect(entriesIn('milk, the fresh one', names), ['milk, the fresh one']);
    expect(entriesIn('Brot 1,5 kg', names), ['Brot 1,5 kg']);
    // Three in a row are a list, with a word nobody knows or without.
    expect(
        entriesIn('milks, eggs, zereshk', names), ['milks', 'eggs', 'zereshk']);
  });

  // Seen on camera (2026-12-24): "olive oil" went on the list as "dive Oil",
  // settled, because "Oil" is a word we know.
  test('a line that is nearly a name is offered that name', () {
    final names = NameTree(const {
      'Olive oil': 3,
      'Oil': 2,
      'Pasta': 3,
      'Oat milk': 2,
      'Milk': 5,
      'Tomatoes': 4,
    }, words: const {
      'fresh': 1
    });
    expect(almostName('dive Oil', names), 'Olive oil');
    expect(almostName('2 dive oil', names), 'Olive oil');
    // Names, words names are made of, and words that are simply their own.
    expect(almostName('Olive oil', names), isNull);
    expect(almostName('fresh milk', names), isNull);
    expect(almostName('Barilla pasta', names), isNull);
    expect(almostName('kids milk', names), isNull);
    expect(almostName('dive', names), isNull);
  });

  test('runners-up are other words, not other endings', () {
    final names = NameTree(const {'Pepper': 3, 'Peppers': 2, 'Paper': 1});
    LineReading r(String text) => LineReading(text, 0.1, known: false);
    expect(
      runnersUp([
        r('Pepper'),
        r('Peppern'),
        r('Peppers'),
        r('Pepper-'),
        r('Paper'),
        r('Pepper 2'),
      ], names)
          .map((r) => r.text),
      ['Peppers', 'Paper', 'Pepper 2'],
    );
  });
}
