import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../words/word_list.dart';
import 'line_decoder.dart';
import 'ocr_lexicon.dart';
import 'page_layout.dart';
import 'page_photo.dart';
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

/// What was seen on a page before deciding what it says: each text strip with
/// where it stands, how it reads on its own and, on a list, what the reader
/// saw at every step.
class PageStrips {
  const PageStrips(this.strips, this.evidence, this.place, this.kind);

  final List<PpOcrRecognizedRegion> strips;
  final Map<PpOcrRecognizedRegion, LineEvidence> evidence;

  /// From the straightened page to the photo.
  final PpOcrRegion Function(PpOcrRegion region) place;
  final OcrPageKind kind;
}

/// How much of a line a stroke must cover to cross it out. In a small photo
/// blurred letters run together and reach three quarters by themselves.
const double kStruck = 0.58;
const double kStruckSmall = 0.765;

/// What else the first of [readings] could be, for a person to choose from: at
/// most five, and none that is an earlier one with another ending ("Saucen",
/// "Saucee") or another space, unless it is a name.
List<LineReading> runnersUp(List<LineReading> readings, NameTree names) {
  String letters(String text) => String.fromCharCodes(
      Symbols.fold(text).where((s) => Symbols.isWritten(s)));
  final said = <String>[];
  final kept = <LineReading>[];
  for (final reading in readings) {
    if (reading.splits.isNotEmpty) continue;
    final word = letters(reading.text);
    final again = said.any((s) {
      final (short, long) = s.length < word.length ? (s, word) : (word, s);
      return long.length - short.length <= 2 &&
          long.startsWith(short) &&
          !long.codeUnits.skip(short.length).any(Symbols.isDigit);
    });
    if (again && !names.has(reading.text)) continue;
    said.add(word);
    kept.add(reading);
    if (kept.length == 6) break;
  }
  return [
    for (final reading in kept)
      if (!identical(reading, readings.first)) reading,
  ];
}

final _between = RegExp(r'\s*[,;]\s+|\s+[-–]\s*|[-–]\s+');
final _amount = RegExp(
    r'^\d+(?:[.,/]\d+)?\s*(?:[xX×]|kg|g|ml|cl|dl|l)?\s+|\s+[xX×]?\s?\d+\s?[xX×]?$');

/// The entries of a line several were written on, one behind another: "milk,
/// eggs, bread". Only where every part is a name; anything else ("milk, the
/// fresh one") stays one entry.
List<String> entriesIn(String text, NameTree names) {
  final parts = [
    for (final part in text.split(_between))
      if (part.trim().isNotEmpty) part.trim(),
  ];
  if (parts.length < 2 ||
      !parts
          .every((p) => names.has(p) || names.has(p.replaceAll(_amount, '')))) {
    return [text];
  }
  return parts;
}

/// Reads a photo: everything between the image bytes and the lines of text,
/// except running the two graphs. Plain Dart with no Flutter and no
/// `dart:io`, so a phone's isolate, the browser's worker and the evaluation
/// tool run the same code and give the same answer.
class ScanEngine {
  ScanEngine({
    required RunGraph detector,
    RunGraph? listDetector,
    required RunGraph recognizer,
    required List<String> characters,
    PpOcrProcessor processor = const PpOcrProcessor(),
  })  : _detector = detector,
        _listDetector = listDetector ?? detector,
        _recognizer = recognizer,
        _characters = characters,
        _processor = processor,
        _allowedClasses = PpOcrProcessor.latinClasses(characters);

  final RunGraph _detector;

  /// Finds the lines of a handwritten list; print is found better, and
  /// quicker, by the smaller [_detector].
  final RunGraph _listDetector;
  final RunGraph _recognizer;
  final PpOcrProcessor _processor;
  final List<String> _characters;
  final Int32List _allowedClasses;
  static final Map<String, double> _names = WordList.shipped.weights();
  late final CharacterBigramModel _unknownWords =
      CharacterBigramModel.train(_names.keys);
  late final CatalogShortlist _catalog = CatalogShortlist(_names.keys);
  late final LineDecoder _decoder =
      LineDecoder(words: _names.keys, characters: _characters);
  late final Int32List _symbols = LineEvidence.symbolsOf(_characters);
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

  /// Reads [photo] with each line cut out along its own slant. This is the
  /// reading the one small scanner uses on every platform; [recognise] stays
  /// for the phones' larger models until those go.
  Future<List<OcrLine>> read(
    PagePhoto photo,
    Map<String, int> household,
    OcrPageKind kind,
  ) async =>
      linesOf(await stripsOf(photo, kind), household);

  /// Runs the two graphs over [photo]: the slow half of [read].
  Future<PageStrips> stripsOf(PagePhoto photo, OcrPageKind kind) async {
    var page = photo;
    var turns = 0;
    var layout = await _layoutOf(page, kind);
    if (layout.sideways) {
      page = photo.turned(turns = 1);
      layout = await _layoutOf(page, kind);
    }
    // Upside down reads as nonsense, so a photo that reads badly is tried the
    // other way up. After a quarter turn either way is as likely.
    final upright = await _legibility(page, layout);
    if (upright < (turns == 1 ? 0.97 : 0.7)) {
      final flipped = page.turned(2);
      final other = await _layoutOf(flipped, kind);
      if (await _legibility(flipped, other) > upright + 0.05) {
        page = flipped;
        layout = other;
        turns += 2;
      }
    }

    final list = kind == OcrPageKind.list;
    final strips = layout.strips.toList()..sort((a, b) => a.cy.compareTo(b.cy));
    final recognized = <PpOcrRecognizedRegion>[];
    final evidence = Map<PpOcrRecognizedRegion, LineEvidence>.identity();
    for (final strip
        in strips.take(list ? kMaxListRegions : kMaxDocumentRegions)) {
      final logits = await _readStrip(page, strip);
      final decoded = _processor.decodeCtc(logits, _characters,
          allowedClasses: _allowedClasses);
      if (decoded.text.isEmpty) continue;
      final fragment = PpOcrRecognizedRegion(
        region: list
            ? layout.onPage(strip, page.width, page.height)
            : layout.onFlatPage(strip, page.width, page.height),
        text: decoded.text,
        confidence: decoded.confidence,
        crossedOut: list && _isStruck(page, strip),
        alternatives: list ? const [] : _otherFigures(logits, decoded),
      );
      recognized.add(fragment);
      if (list) {
        evidence[fragment] = LineEvidence.fromRows(logits, _symbols);
      }
    }
    // A list's boxes are marked on the photo; a document's say which price
    // stands on which row, so they stay on the straightened page.
    return PageStrips(
      recognized,
      evidence,
      (region) => list && turns == 0
          ? layout.onPhoto(region, page.width, page.height)
          : region,
      kind,
    );
  }

  static final _figure = RegExp(r'\d'), _figures = RegExp(r'[\d.,\-]');

  /// What else a printed price could say, where a digit is in doubt: the
  /// receipt's total decides between them.
  List<PpOcrDecodedText> _otherFigures(
    List<List<double>> logits,
    PpOcrDecodedText read,
  ) {
    if (read.confidence > 0.995 || !_figure.hasMatch(read.text)) {
      return const [];
    }
    final words = read.text.replaceAll(_figures, '');
    return [
      for (final other in _processor.decodeCtcCandidates(logits, _characters,
          classesPerStep: 4, allowedClasses: _allowedClasses))
        if (other.text != read.text &&
            other.confidence >= 0.01 &&
            other.text.replaceAll(_figures, '') == words)
          other,
    ];
  }

  /// How far apart the strips of a row stand, in line heights.
  static List<double> _gaps(List<PpOcrRecognizedRegion> row) {
    final heights = [for (final strip in row) strip.region.height]..sort();
    final line = math.max(1, heights[heights.length ~/ 2]);
    return [
      for (var i = 1; i < row.length; i++)
        (row[i].region.left - row[i - 1].region.right) / line,
    ];
  }

  /// Decides what the page says. [household] is every spelling
  /// the household has used and how often.
  List<OcrLine> linesOf(
    PageStrips page,
    Map<String, int> household, {
    DecoderWeights? weights,
  }) {
    if (page.kind == OcrPageKind.document) {
      return _placed(
          _processor.mergeLineFragments(page.strips, print: true), page.place);
    }
    final names = NameTree(household.isEmpty
        ? _names
        : WordList.shipped.weights(household: household));
    final lines = <PpOcrRecognizedRegion>[];
    void add(List<PpOcrRecognizedRegion> group, {bool one = false}) {
      final readings = _decoder.read(
        [for (final strip in group) page.evidence[strip]!],
        gaps: one ? null : _gaps(group),
        names: names,
        weights: weights,
        readings: 16,
      );
      if (readings.isEmpty) return;
      final best = readings.first;
      if (best.splits.isNotEmpty) {
        // Two columns met in this row: each entry is read on its own.
        var from = 0;
        for (final split in [...best.splits, group.length - 1]) {
          add(group.sublist(from, split + 1), one: true);
          from = split + 1;
        }
        return;
      }
      final whole = _processor.mergeLineFragments(group).first;
      lines.add(PpOcrRecognizedRegion(
        region: whole.region,
        text: best.text,
        confidence: best.share,
        crossedOut: whole.crossedOut,
        alternatives: [
          for (final other in runnersUp(readings, names))
            PpOcrDecodedText(other.text, other.share / best.share),
          // How it looked letter by letter, for the person checking.
          if (readings.every((r) => r.text != whole.text))
            PpOcrDecodedText(whole.text, 0),
        ],
      ));
    }

    _processor.lineGroups(page.strips).forEach(add);
    lines.sort((a, b) => a.region.centerY.compareTo(b.region.centerY));
    return _placed([
      for (final line in lines)
        for (final text in entriesIn(line.text, names))
          text == line.text
              ? line
              : PpOcrRecognizedRegion(
                  region: line.region,
                  text: text,
                  confidence: line.confidence,
                  crossedOut: line.crossedOut,
                ),
    ], page.place);
  }

  Future<PageLayout> _layoutOf(PagePhoto photo, OcrPageKind kind) async {
    // About two million pixels however the page is shaped: a long receipt
    // gets more of them along its length than a square one.
    final scale = [
      1600 / math.max(photo.width, photo.height),
      math.min(math.sqrt(1.9e6 / (photo.width * photo.height)),
          2400 / math.max(photo.width, photo.height)),
    ].reduce(math.max);
    int side(int length) => math.max(32, (length * scale / 32).round() * 32);
    final width = side(photo.width), height = side(photo.height);
    final plane = width * height;
    final data = Float32List(plane * 3);
    photo.sample(
      cx: photo.width / 2,
      cy: photo.height / 2,
      boxWidth: photo.width.toDouble(),
      boxHeight: photo.height.toDouble(),
      radians: 0,
      outWidth: width,
      outHeight: height,
      write: (x, y, r, g, b) {
        final i = y * width + x;
        data[i] = (b / 255 - 0.485) / 0.229;
        data[plane + i] = (g / 255 - 0.456) / 0.224;
        data[2 * plane + i] = (r / 255 - 0.406) / 0.225;
      },
    );
    return PageLayout.fromDetector(
      await (kind == OcrPageKind.list ? _listDetector : _detector)(
          data, [1, 3, height, width]),
      photoWidth: photo.width,
      photoHeight: photo.height,
    );
  }

  /// The strip with the little air around it the recogniser expects.
  static (double, double) _padded(TextStrip strip) =>
      (strip.width + strip.height * 0.08, strip.height * 1.16);

  Future<List<List<double>>> _readStrip(PagePhoto photo, TextStrip strip) {
    const height = 48;
    final (boxWidth, boxHeight) = _padded(strip);
    final content = (height * boxWidth / boxHeight).ceil().clamp(1, 3200);
    // The paper goes on to the right: the reader has seen no grey walls.
    final width = math.max(48, (content / 16).ceil() * 16);
    final plane = width * height;
    final data = Float32List(plane * 3);
    photo.sample(
      cx: strip.cx,
      cy: strip.cy,
      boxWidth: boxHeight * width / height,
      boxHeight: boxHeight,
      radians: strip.radians,
      outWidth: width,
      outHeight: height,
      write: (x, y, r, g, b) {
        final i = y * width + x;
        data[i] = b / 127.5 - 1;
        data[plane + i] = g / 127.5 - 1;
        data[2 * plane + i] = r / 127.5 - 1;
      },
    );
    return Future.value(_recognizer(data, [1, 3, height, width]));
  }

  /// Whether a pen crossed out what stands in [strip]: a stroke through most
  /// of it that ends where it ends. A ruled line goes on.
  bool _isStruck(PagePhoto page, TextStrip strip) {
    final run = _processor.strikeRun(_stripImage(page, strip));
    final small = strip.height < 60;
    if (run < (small ? kStruckSmall : kStruck)) return false;
    final (width, height) = _padded(strip);
    final around = _processor.strikeRun(_stripImage(page, strip, beside: 1));
    // 1: the stroke is as long with paper beside it. A ruled line is longer.
    final longer = around / run * (width + 2 * height) / width;
    if (run >= 0.9) {
      return longer < math.min(1.35, 1 + 1.3 * height / width);
    }
    return longer < 1.1 && (!small || longer > 0.9);
  }

  /// The strip upright, with [beside] line heights of paper on either side.
  img.Image _stripImage(PagePhoto photo, TextStrip strip, {double beside = 0}) {
    var (boxWidth, boxHeight) = _padded(strip);
    boxWidth += 2 * beside * boxHeight;
    final scale = math.min(1.0, 96 / boxHeight);
    final image = img.Image(
      width: math.max(1, (boxWidth * scale).round()),
      height: math.max(1, (boxHeight * scale).round()),
    );
    photo.sample(
      cx: strip.cx,
      cy: strip.cy,
      boxWidth: boxWidth,
      boxHeight: boxHeight,
      radians: strip.radians,
      outWidth: image.width,
      outHeight: image.height,
      write: (x, y, r, g, b) =>
          image.setPixelRgb(x, y, r.round(), g.round(), b.round()),
    );
    return image;
  }

  /// How sure the recogniser is of the page's longest lines, 0 to 1.
  Future<double> _legibility(PagePhoto photo, PageLayout layout) async {
    final longest = layout.strips.toList()
      ..sort((a, b) => (b.width / b.height).compareTo(a.width / a.height));
    var sum = 0.0, count = 0;
    for (final strip in longest.take(5)) {
      sum += _processor
          .decodeCtc(await _readStrip(photo, strip), _characters,
              allowedClasses: _allowedClasses)
          .confidence;
      count++;
    }
    return count == 0 ? 1 : sum / count;
  }

  /// Reads the photo in [imageBytes]. [household] is used only for a
  /// [OcrPageKind.list].
  Future<List<OcrLine>> recognise(
    Uint8List imageBytes,
    Map<String, int> household,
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

    return _lines(recognized, evidence, householdLexiconEntries(household),
        kind, geometry.mapBack);
  }

  List<OcrLine> _lines(
    List<PpOcrRecognizedRegion> recognized,
    Map<PpOcrRecognizedRegion, PpOcrLineEvidence> evidence,
    List<OcrLexiconEntry> lexicon,
    OcrPageKind kind,
    PpOcrRegion Function(PpOcrRegion region) place,
  ) {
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

    return _placed(_processor.mergeLineFragments(decided), place);
  }

  static List<OcrLine> _placed(
    List<PpOcrRecognizedRegion> lines,
    PpOcrRegion Function(PpOcrRegion region) place,
  ) {
    return lines.map((line) {
      final region = place(line.region);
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
