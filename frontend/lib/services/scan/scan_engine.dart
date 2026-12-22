import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'ocr_lexicon.dart';
import 'ppocr_processor.dart';
import 'ocr_line.dart';

/// Slant below which a photo is read as it is.
const double kMinDeskewDegrees = 2;

/// Text boxes read from one page. A list rarely has more than a few dozen; a
/// long receipt has a name box and a price box on every row.
const int kMaxListRegions = 80;
const int kMaxDocumentRegions = 240;

/// Runs one model graph on a tensor and returns the rows of its single output
/// (detector: the probability map; recogniser: one row of class scores per
/// time step). ONNX Runtime does this: through FFI on phones and in the
/// evaluation tool, in WebAssembly on web.
typedef RunGraph = FutureOr<List<List<double>>> Function(
  Float32List data,
  List<int> shape,
);

/// Reads a photo: everything between the image bytes and the lines of text,
/// except running the two graphs. Plain Dart with no Flutter and no
/// `dart:io`, so a phone's isolate, the browser's worker and the evaluation
/// tool run the same code and give the same answer.
class ScanEngine {
  ScanEngine({
    required RunGraph detector,
    required RunGraph recognizer,
    required List<String> characters,
    List<String> catalogNames = const [],
    PpOcrProcessor processor = const PpOcrProcessor(),
  })  : _detector = detector,
        _recognizer = recognizer,
        _characters = characters,
        _processor = processor,
        _allowedClasses = PpOcrProcessor.latinClasses(characters),
        _unknownWords = CharacterBigramModel.train(catalogNames),
        _catalog = CatalogShortlist(catalogNames);

  final RunGraph _detector;
  final RunGraph _recognizer;
  final PpOcrProcessor _processor;
  final List<String> _characters;
  final Int32List _allowedClasses;
  final CharacterBigramModel _unknownWords;
  final CatalogShortlist _catalog;
  late final Map<String, int> _positions =
      PpOcrProcessor.positionsByCharacter(_characters, _allowedClasses);

  Future<List<List<double>>> _detect(img.Image source) async {
    final input = _processor.detectorTensor(source);
    return _detector(input.data, [1, 3, input.height, input.width]);
  }

  /// Reads an image that already is one cut-out line.
  Future<PpOcrDecodedText> readLine(Uint8List imageBytes) async {
    final input = _processor.recognitionTensor(_processor.decode(imageBytes));
    return _processor.decodeCtc(
      await _recognizer(input.data, [1, 3, input.height, input.width]),
      _characters,
      allowedClasses: _allowedClasses,
    );
  }

  /// Reads the photo in [imageBytes]. [lexicon] is the household's own
  /// vocabulary, used only for a [OcrPageKind.list].
  Future<List<OcrLine>> recognise(
    Uint8List imageBytes,
    List<OcrLexiconEntry> lexicon,
    OcrPageKind kind,
  ) async {
    final photo = _processor.decode(imageBytes);
    // Thumbnails and screenshots are enlarged so handwriting reaches the
    // recognizer at a readable height.
    var source = _processor.normalizeScale(photo);
    var geometry = PpOcrGeometry(
      originalWidth: photo.width,
      originalHeight: photo.height,
      scale: source.width / photo.width,
    );
    var probability = await _detect(source);
    // A list photographed at an angle gives axis-aligned boxes that cut
    // through neighbouring lines. Straighten it and detect again.
    final skew = _processor.estimateSkewDegrees(probability);
    if (skew.abs() >= kMinDeskewDegrees) {
      source = _processor.rotate(source, -skew);
      geometry = PpOcrGeometry(
        originalWidth: photo.width,
        originalHeight: photo.height,
        scale: geometry.scale,
        rotationDegrees: -skew,
        rotatedWidth: source.width,
        rotatedHeight: source.height,
      );
      probability = await _detect(source);
    }
    final regions = _processor.detectorRegions(
      probability,
      originalWidth: source.width,
      originalHeight: source.height,
    );

    final recognized = <PpOcrRecognizedRegion>[];
    final evidence = Map<PpOcrRecognizedRegion, PpOcrLineEvidence>.identity();
    final maxRegions = switch (kind) {
      OcrPageKind.list => kMaxListRegions,
      OcrPageKind.document => kMaxDocumentRegions,
    };
    for (final region in regions.take(maxRegions)) {
      final crop = _processor.crop(source, region);
      final recognitionInput = _processor.recognitionTensor(crop);
      final logits = await _recognizer(
        recognitionInput.data,
        [1, 3, recognitionInput.height, recognitionInput.width],
      );
      final candidates = _processor.decodeCtcCandidates(
        logits,
        _characters,
        allowedClasses: _allowedClasses,
      );
      final decoded = candidates.first;
      if (decoded.text.isEmpty) continue;
      final fragment = PpOcrRecognizedRegion(
        region: region,
        text: decoded.text,
        confidence: decoded.confidence,
        crossedOut: _processor.hasStrikethrough(crop),
        alternatives: candidates.skip(1).toList(growable: false),
      );
      recognized.add(fragment);
      evidence[fragment] = _processor.lineEvidence(logits, _allowedClasses);
    }

    final decided = <PpOcrRecognizedRegion>[];
    if (kind == OcrPageKind.document) {
      // A receipt or a recipe says what it says: an item called
      // "Apfelschorle" must not be read as the household's "Apfelsaft".
      decided.addAll(recognized);
    } else {
      for (final group in _processor.lineGroups(recognized)) {
        decided.addAll(_readAgainstVocabulary(group, evidence, lexicon));
      }
    }

    return _processor.mergeLineFragments(decided).map((line) {
      // Boxes are reported on the photo the caller sent.
      final region = geometry.mapBack(line.region);
      return OcrLine(
        text: line.text,
        confidence: line.confidence,
        markStatus: line.crossedOut ? MarkStatus.crossedOut : MarkStatus.normal,
        bbox: OcrBBox(
          region.left.toDouble(),
          region.top.toDouble(),
          region.width.toDouble(),
          region.height.toDouble(),
        ),
        alternatives: [
          for (final candidate in line.alternatives)
            OcrAlternative(
              text: candidate.text,
              relativeScore: candidate.confidence,
            ),
        ],
      );
    }).toList(growable: false);
  }

  /// Re-reads one visual line against the household's words and the closest
  /// catalog names. The recognizer's own reading stays the first alternative
  /// whenever a word replaces it.
  List<PpOcrRecognizedRegion> _readAgainstVocabulary(
    List<PpOcrRecognizedRegion> line,
    Map<PpOcrRecognizedRegion, PpOcrLineEvidence> evidence,
    List<OcrLexiconEntry> lexicon,
  ) {
    // A crossed-out line is not added to the list; re-reading it only risks
    // changing how it is matched against the strike.
    if (line.any((fragment) => fragment.crossedOut)) return line;
    final raw = line.map((fragment) => fragment.text).join(' ');
    final chosen = PpOcrProcessor.decodeLineWithLexicon(
      [for (final fragment in line) evidence[fragment]!],
      [for (final fragment in line) fragment.text],
      [...lexicon, ..._catalog.near(raw)],
      _positions,
      rawLogPrior:
          math.log(kUnknownWordMass) + _unknownWords.logProbability(raw),
    );
    if (chosen == null) return line;
    return [
      for (var i = 0; i < line.length; i++)
        PpOcrRecognizedRegion(
          region: line[i].region,
          text: chosen[i],
          confidence: line[i].confidence,
          crossedOut: line[i].crossedOut,
          alternatives: [
            if (chosen[i] != line[i].text) PpOcrDecodedText(line[i].text, 1),
            ...line[i].alternatives,
          ],
        ),
    ];
  }
}
