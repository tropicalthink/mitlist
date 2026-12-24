import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mitlist/services/scan/ppocr_processor.dart';

void main() {
  const processor = PpOcrProcessor();

  test('recognition tensor preserves aspect ratio and zero pads to 320', () {
    final image = img.Image(width: 96, height: 48)
      ..clear(img.ColorRgb8(255, 255, 255));

    final tensor = processor.recognitionTensor(image);

    expect(tensor.width, 320);
    expect(tensor.height, 48);
    expect(tensor.data.first, closeTo(1, 1e-5));
    expect(tensor.data[95], closeTo(1, 1e-5));
    expect(tensor.data[96], 0);
  });

  test('CTC decoder removes blanks and repeated classes and supports spaces',
      () {
    List<double> classAt(int index) => [
          for (var i = 0; i < 4; i++) i == index ? 0.95 : 0.01,
        ];

    final decoded = processor.decodeCtc(
      [classAt(1), classAt(1), classAt(0), classAt(2), classAt(3), classAt(1)],
      ['a', 'b'],
    );

    expect(decoded.text, 'ab a');
    expect(decoded.confidence, closeTo(0.95, 1e-5));
  });

  test('CTC beam keeps a plausible non-greedy whole-word alternative', () {
    List<double> probabilities(double a, double b) => [0.05, a, b];

    final candidates = processor.decodeCtcCandidates(
      [
        probabilities(0.55, 0.40),
        probabilities(0.05, 0.90),
      ],
      ['a', 'b'],
      beamWidth: 6,
      classesPerStep: 3,
    );

    expect(candidates.first.text, 'ab');
    expect(candidates.map((candidate) => candidate.text), contains('b'));
    expect(
      candidates.skip(1).every(
            (candidate) =>
                candidate.confidence >= 0 && candidate.confidence <= 1,
          ),
      isTrue,
    );
  });

  test('line merger joins same-row fragments in left-to-right order', () {
    const right = PpOcrRecognizedRegion(
      region: PpOcrRegion(
        left: 90,
        top: 12,
        right: 150,
        bottom: 42,
        score: 0.9,
      ),
      text: 'oil',
      confidence: 0.8,
    );
    const left = PpOcrRecognizedRegion(
      region: PpOcrRegion(
        left: 10,
        top: 10,
        right: 80,
        bottom: 40,
        score: 0.95,
      ),
      text: 'Olive',
      confidence: 0.9,
    );

    final merged = processor.mergeLineFragments([right, left]);

    expect(merged, hasLength(1));
    expect(merged.single.text, 'Olive oil');
    expect(merged.single.confidence, 0.8);
    expect(merged.single.region.left, 10);
    expect(merged.single.region.right, 150);
  });

  group('photo geometry', () {
    const processor = PpOcrProcessor();

    test('pieces over one another are never one row of a list', () {
      PpOcrRecognizedRegion at(int left, int top, int right, String text,
              {bool struck = false}) =>
          PpOcrRecognizedRegion(
            region: PpOcrRegion(
                left: left, top: top, right: right, bottom: top + 40, score: 1),
            text: text,
            confidence: 1,
            crossedOut: struck,
          );
      List<String> rows(List<PpOcrRecognizedRegion> pieces) => [
            for (final row in processor.listRows(pieces))
              row.map((r) => r.text).join(' '),
          ]..sort();
      // Two lines so tight that their boxes overlap.
      expect(rows([at(10, 100, 200, 'Milk'), at(20, 118, 220, 'Eggs')]),
          ['Eggs', 'Milk']);
      expect(rows([at(150, 108, 260, 'oil'), at(10, 100, 140, 'Olive')]),
          ['Olive oil']);
      // What is crossed out is no part of what stands beside it.
      expect(
          rows([
            at(10, 100, 140, 'Milk', struck: true),
            at(150, 100, 260, 'Eggs'),
          ]),
          ['Eggs', 'Milk']);
    });
  });
}
