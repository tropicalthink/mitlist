import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/scan/line_decoder.dart';
import 'package:mitlist/services/scan/name_spotter.dart';
import 'package:mitlist/services/scan/ppocr_processor.dart';
import 'package:mitlist/services/scan/scan_engine.dart';
import 'package:mitlist/services/scan/scan_models.dart';

const _characters = 'abcdefghijklmnopqrstuvwxyz';

/// What a reader sure of [text] answers: a step for every letter, and one of
/// nothing after it.
List<List<double>> _rows(String text, {double sure = 0.95}) {
  final classes = _characters.length + 2;
  List<double> step(int at) => [
        for (var c = 0; c < classes; c++)
          c == at ? sure : (1 - sure) / (classes - 1),
      ];
  return [
    for (final letter in text.split('')) ...[
      step(letter == ' '
          ? classes - 1
          : letter == '_'
              ? 0
              : _characters.indexOf(letter) + 1),
      step(0),
    ],
  ];
}

final _symbols = LineEvidence.symbolsOf(_characters.split(''));

RowBand _band(String text, {double middle = 100, double sure = 0.95}) =>
    RowBand(LineEvidence.fromRows(_rows(text, sure: sure), _symbols),
        left: 0, step: 10, middle: middle, height: 40);

List<String> _found(String text, List<String> names, {double sure = 0.95}) => [
      for (final f in NameSpotter(names).find([_band(text, sure: sure)])) f.name
    ];

/// A page whose boxes read as [lines], (text, sure, left, right, middle), and
/// whose rows read as [bands].
List<OcrLine> _read(
  List<(String, double, int, int, int)> lines,
  List<RowBand> bands,
  List<String> household,
) {
  final engine = ScanEngine(
    detector: (_, __) => throw UnimplementedError(),
    recognizer: (_, __) => throw UnimplementedError(),
    characters: _characters.split(''),
  );
  final strips = {
    for (final (text, sure, left, right, middle) in lines)
      PpOcrRecognizedRegion(
        region: PpOcrRegion(
            left: left,
            top: middle - 20,
            right: right,
            bottom: middle + 20,
            score: 1),
        text: text,
        confidence: sure,
      ): LineEvidence.fromRows(_rows(text, sure: sure), _symbols),
  };
  return engine.linesOf(
    PageStrips(strips.keys.toList(), Map.identity()..addAll(strips),
        Map.identity(), (region) => region, OcrPageKind.list,
        bands: bands),
    {for (final name in household) name: 4},
  );
}

void main() {
  test('a name is found wherever it stands on the row', () {
    final found =
        NameSpotter(['Pork butt']).find([_band('rice__pork butt__x')]).single;
    expect(found.score, closeTo(0, 0.5));
    // After four letters and two gaps, two steps each.
    expect(found.from, 12);
    expect(found.left, 120);
    expect(found.right, found.band.step * (found.to + 1));
  });

  test('a name inside another word is no find', () {
    expect(_found('reis', ['Eis']), isEmpty);
    expect(_found('eis', ['Eis']), ['Eis']);
    expect(_found('ein eis', ['Eis']), ['Eis']);
  });

  test('one doubtful letter is forgiven in a long name, not in a short one',
      () {
    expect(_found('hasalnuss', ['Haselnuss'], sure: 0.7), ['Haselnuss']);
    expect(_found('hasalnuss', ['Haselnuss']), isEmpty);
    expect(_found('bret', ['Brot'], sure: 0.7), isEmpty);
  });

  test('an empty row holds nothing, however unsure the reader is', () {
    expect(_found('________', ['Bananen', 'Brie']), isEmpty);
    final faint = _band('________', sure: 0.06);
    expect(NameSpotter(['Bananen', 'Brie']).find([faint]), isEmpty);
  });

  test('the longer name comes before the one inside it', () {
    expect(_found('lunch meat', ['Meat', 'Lunch meat']), ['Lunch meat']);
  });

  test('names under three letters are not looked for', () {
    expect(_found('ei', ['Ei']), isEmpty);
  });

  group('on a page', () {
    test('one box over two entries comes apart', () {
      final lines = _read(
        [('lunch meat xtra ham', 0.99, 0, 380, 100)],
        [_band('lunch meat xtra ham')],
        ['Lunch meat', 'Xtra ham'],
      );
      expect(lines.map((l) => l.text), ['Lunch meat', 'Xtra ham']);
    });

    test('a row nobody boxed is still found, and never settled', () {
      final lines = _read(
        [('milk', 0.99, 0, 80, 100)],
        [_band('milk'), _band('butter', middle: 200)],
        ['Milk', 'Butter'],
      );
      expect(lines.map((l) => l.text.toLowerCase()), ['milk', 'butter']);
      expect(lines.last.confidence, lessThan(kSureReading));
    });

    test('a settled line stays as it was read', () {
      final lines = _read(
        [('butter', 0.99, 0, 120, 100)],
        [_band('batter')],
        ['Batter', 'Butter'],
      );
      expect(lines.map((l) => l.text.toLowerCase()), ['butter']);
    });

    test('a household that has written nothing gets nothing added', () {
      final lines = _read(
        [('milk', 0.99, 0, 80, 100)],
        [_band('butter', middle: 200)],
        [],
      );
      expect(lines, hasLength(1));
    });
  });
}
