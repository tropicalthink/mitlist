import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../words/word_list.dart';
import 'line_decoder.dart';
import 'name_spotter.dart';
import 'ocr_lexicon.dart';
import 'page_layout.dart';
import 'page_photo.dart';
import 'ppocr_processor.dart';
import 'receipt_parser.dart';
import 'receipt_words.dart';
import 'ocr_line.dart';
import 'scan_models.dart' show kSureReading;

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
  const PageStrips(
      this.strips, this.evidence, this.again, this.place, this.kind,
      {this.bands = const [], this.stand, this.lookAt});

  final List<PpOcrRecognizedRegion> strips;
  final Map<PpOcrRecognizedRegion, LineEvidence> evidence;

  /// Second looks at the strips that did not read well, cut out differently.
  final Map<PpOcrRecognizedRegion, List<LineEvidence>> again;

  /// Every row of a list once more, over the whole width of the writing.
  final List<RowBand> bands;

  /// From the straightened page to the photo.
  final PpOcrRegion Function(PpOcrRegion region) place;

  /// The same as the slanted piece of the photo it is, whichever way up the
  /// photo was taken. Lists only.
  final OcrPlace Function(PpOcrRegion region)? stand;

  /// Reads a document's strip once more, cut that many times as high.
  final Future<LineEvidence> Function(PpOcrRecognizedRegion strip, double tall)?
      lookAt;
  final OcrPageKind kind;

  /// The page with [text] printed on [strip].
  PageStrips saying(PpOcrRecognizedRegion strip, String text) => PageStrips(
        [
          for (final other in strips)
            identical(other, strip)
                ? PpOcrRecognizedRegion(
                    region: strip.region,
                    text: text,
                    confidence: strip.confidence,
                  )
                : other,
        ],
        evidence,
        again,
        place,
        kind,
        bands: bands,
        stand: stand,
        lookAt: lookAt,
      );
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
  bool known(String part) {
    final word = part.replaceAll(_amount, '');
    return names.has(word) ||
        names.has(word.replaceFirst(RegExp(r'(?:e?s|e?n)$'), ''));
  }

  // Three or more in a row are a list, even with a word nobody knows.
  final heard = parts.where(known).length;
  return heard == parts.length && heard > 1 ||
          parts.length > 2 && heard * 2 >= parts.length
      ? parts
      : [text];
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
    void Function()? onGraphsDone,
    required List<String> characters,
    String words = '',
    PpOcrProcessor processor = const PpOcrProcessor(),
  })  : _detector = detector,
        _listDetector = listDetector ?? detector,
        _recognizer = recognizer,
        _onGraphsDone = onGraphsDone,
        _characters = characters,
        _words = _wordsIn(words),
        _processor = processor,
        _allowedClasses = PpOcrProcessor.latinClasses(characters);

  final RunGraph _detector;

  /// Finds the lines of a handwritten list; print is found better, and
  /// quicker, by the smaller [_detector].
  final RunGraph _listDetector;
  final RunGraph _recognizer;

  /// Told when what is left of a page needs no graph.
  final void Function()? _onGraphsDone;
  final PpOcrProcessor _processor;
  final List<String> _characters;

  /// What names no one listed are made of (assets/models/scan/words.txt).
  final Map<String, double> _words;
  final Int32List _allowedClasses;

  /// Reads the word file, and adds the words of our own names it lacks.
  static Map<String, double> _wordsIn(String file) {
    if (file.isEmpty) return const {};
    final words = <String, double>{};
    for (final line in file.split('\n')) {
      final [weight, ...some] = line.split(' ');
      if (some.isEmpty) continue;
      final value = double.parse(weight);
      for (final word in some) {
        words[word] = value;
      }
    }
    for (final name in _names.keys) {
      for (final word in name.toLowerCase().split(RegExp('[ -]+'))) {
        if (word.length > 1) words.putIfAbsent(word, () => 4);
      }
    }
    return words;
  }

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
    OcrPageKind kind, {
    void Function(PageSeen seen)? onSeen,
  }) async {
    final strips = await stripsOf(photo, kind,
        bands: household.isNotEmpty, onSeen: onSeen);
    if (kind == OcrPageKind.list) _onGraphsDone?.call();
    final lines = linesOf(strips, household);
    return kind == OcrPageKind.document
        ? _checkedReceipt(photo, strips, lines)
        : lines;
  }

  /// [lines] of a document, and where it is a receipt that lacks something, a
  /// second look at the photo.
  Future<List<OcrLine>> _checkedReceipt(
      PagePhoto photo, PageStrips strips, List<OcrLine> lines) async {
    const parser = ReceiptParser();
    var reading = parser.parse(lines);
    if (reading.items.isEmpty && reading.totalCents == null) return lines;
    if (!reading.itemsMatchTotal && !identical(_detector, _listDetector)) {
      // A receipt that does not add up has a line missed or misread. The other
      // finder misses other lines, and the sum says which of the two is right.
      final others =
          await stripsOf(photo, OcrPageKind.document, otherFinder: true);
      final otherLines = linesOf(others, const {});
      final second = parser.parse(otherLines);
      if (second.itemsMatchTotal ||
          reading.totalCents == null && second.totalCents != null) {
        strips = others;
        lines = otherLines;
        reading = second;
      }
    }
    if (reading.store != null) return lines;
    final named = await _withShop(strips);
    return named == null ? lines : linesOf(named, const {});
  }

  /// A shop's name is often a logo, whose letters read as something else
  /// ("LDE" for Lidl), so the top of a receipt without one is searched for the
  /// names of the chains.
  Future<PageStrips?> _withShop(PageStrips page) async {
    final chains = {
      ...receiptChains,
      for (final name in receiptChains.values) name: name,
    }..removeWhere((name, _) => name.length < 4);
    final names = NameSpotter(chains.keys);
    SpottedName? best;
    PpOcrRecognizedRegion? at;
    for (final strip in page.strips.take(8)) {
      for (final tall in const [1.0, 0.85, 1.2]) {
        final seen = await page.lookAt!(strip, tall);
        for (final name in names.find([
          RowBand(seen, left: 0, step: 1, middle: 0, height: 1),
        ])) {
          // One it is the whole of, not a word of an item.
          if (name.score < -0.35 * name.letters ||
              (name.to - name.from + 1) * 2 < seen.steps) {
            continue;
          }
          if (best == null || name.worth > best.worth) {
            best = name;
            at = strip;
          }
        }
      }
    }
    return best == null ? null : page.saying(at!, chains[best.name]!);
  }

  /// Runs the two graphs over [photo]: the slow half of [read]. Without
  /// [bands] a list's rows are not read once more for the household's names;
  /// [otherFinder] looks at a document with the finder made for lists.
  /// [onSeen] hears where a list's lines are as soon as they are found, and
  /// again after each one read.
  Future<PageStrips> stripsOf(PagePhoto photo, OcrPageKind kind,
      {bool bands = true,
      bool otherFinder = false,
      void Function(PageSeen seen)? onSeen}) async {
    final find =
        kind == OcrPageKind.list || otherFinder ? _listDetector : _detector;
    var page = photo;
    var turns = 0;
    var layout = await _layoutOf(page, kind, find);
    if (layout.sideways) {
      page = photo.turned(turns = 1);
      layout = await _layoutOf(page, kind, find);
    }
    // Upside down reads as nonsense, so a photo that reads badly is tried the
    // other way up. After a quarter turn either way is as likely.
    final upright = await _legibility(page, layout);
    if (upright < (turns == 1 ? 0.97 : 0.7)) {
      final flipped = page.turned(2);
      final other = await _layoutOf(flipped, kind, find);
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
    final cuts = Map<PpOcrRecognizedRegion, TextStrip>.identity();
    final again = Map<PpOcrRecognizedRegion, List<LineEvidence>>.identity();
    OcrPlace stand(PpOcrRegion region) =>
        _stand(region, layout.skew, page.width, page.height, turns);
    final seen = [
      if (list && onSeen != null)
        for (final strip in strips.take(kMaxListRegions))
          stand(layout.onPage(strip, page.width, page.height)),
    ];
    for (final (at, strip)
        in strips.take(list ? kMaxListRegions : kMaxDocumentRegions).indexed) {
      if (seen.isNotEmpty) onSeen!(PageSeen(seen, at));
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
      if (!list) cuts[fragment] = strip;
      if (list) {
        evidence[fragment] = LineEvidence.fromRows(logits, _symbols);
        if (decoded.confidence < kLookAgain) {
          again[fragment] = [
            for (final (tall, turn) in _looks)
              LineEvidence.fromRows(
                await _readStrip(page, _recut(strip, tall, turn)),
                _symbols,
              ),
          ];
        }
      }
    }
    // A list's boxes are marked on the photo; a document's say which price
    // stands on which row, so they stay on the straightened page.
    return PageStrips(
      recognized,
      evidence,
      again,
      (region) => list && turns == 0
          ? layout.onPhoto(region, page.width, page.height)
          : region,
      kind,
      stand: list ? stand : null,
      lookAt: list
          ? null
          : (strip, tall) async => LineEvidence.fromRows(
              await _readStrip(page, _recut(cuts[strip]!, tall, 0)), _symbols),
      bands:
          list && bands ? await _bandsOf(page, layout, recognized) : const [],
    );
  }

  /// Where [region] of the straightened page is on the photo, which was turned
  /// clockwise by [turns] quarters into a page of [width] by [height].
  static OcrPlace _stand(
      PpOcrRegion region, double skew, int width, int height, int turns) {
    final ca = math.cos(skew), sa = math.sin(skew);
    final dx = (region.left + region.right - width) / 2;
    final dy = region.centerY - height / 2;
    final x = width / 2 + dx * ca - dy * sa;
    final y = height / 2 + dx * sa + dy * ca;
    final (px, py) = switch (turns % 4) {
      0 => (x, y),
      1 => (y, width - x),
      2 => (width - x, height - y),
      _ => (height - y, x),
    };
    return OcrPlace(px, py, region.width.toDouble(), region.height.toDouble(),
        skew - turns % 4 * math.pi / 2);
  }

  /// The rows the found boxes stand on, those missing from their rhythm, and
  /// one above and below, each read over the whole width of the writing.
  Future<List<RowBand>> _bandsOf(PagePhoto page, PageLayout layout,
      List<PpOcrRecognizedRegion> found) async {
    double median(Iterable<num> values) {
      final sorted = [for (final v in values) v.toDouble()]..sort();
      return sorted[sorted.length ~/ 2];
    }

    double middle(List<PpOcrRegion> row) =>
        row.fold(0.0, (sum, r) => sum + r.centerY) / row.length;

    if (found.isEmpty) return const [];
    final tall = median(found.map((f) => f.region.height));
    final boxes = [
      for (final f in found)
        if (f.region.height > 0.4 * tall && f.region.height < 2.5 * tall)
          f.region,
    ]..sort((a, b) => a.centerY.compareTo(b.centerY));
    final rows = <List<PpOcrRegion>>[];
    for (final box in boxes) {
      if (rows.isNotEmpty && box.centerY - middle(rows.last) < 0.45 * tall) {
        rows.last.add(box);
      } else {
        rows.add([box]);
      }
    }
    if (rows.length < 2) return const [];
    final at = [for (final row in rows) middle(row)];
    final steps = [for (var i = 1; i < at.length; i++) at[i] - at[i - 1]];
    final pitch = math.max(median(steps), 0.9 * tall);
    final wanted = [
      for (final (i, row) in rows.indexed)
        (at[i], median(row.map((r) => r.height))),
      for (final (i, step) in steps.indexed)
        if (step > 1.55 * pitch)
          for (var k = 1, n = math.min(4, (step / pitch).round()); k < n; k++)
            (at[i] + step * k / n, tall),
      (at.first - pitch, tall),
      (at.last + pitch, tall),
    ];
    final left = found.map((f) => f.region.left).reduce(math.min) - 1.5 * tall;
    final right =
        found.map((f) => f.region.right).reduce(math.max) + 1.5 * tall;
    final ca = math.cos(layout.skew), sa = math.sin(layout.skew);
    final dx = (left + right - page.width) / 2;
    final bands = <RowBand>[];
    for (final (y, height) in wanted.take(kMaxBands)) {
      final dy = y - page.height / 2;
      final strip = TextStrip(
        cx: page.width / 2 + dx * ca - dy * sa,
        cy: page.height / 2 + dx * sa + dy * ca,
        width: right - left,
        height: height,
        radians: layout.skew,
        score: 1,
      );
      if (strip.cy < 0 || strip.cy > page.height) continue;
      final rows = await _readStrip(page, strip);
      // A step is eight of the 48 pixels a strip is high.
      final step = _padded(strip).$2 * 8 / 48;
      bands.add(RowBand(
        LineEvidence.fromRows(rows, _symbols),
        left: (left + right - step * rows.length) / 2,
        step: step,
        middle: y,
        height: height,
      ));
    }
    return bands;
  }

  static const int kMaxBands = 60;

  /// How much of [of] lies under [region], where both stand on one row.
  static double _under(PpOcrRegion region, PpOcrRegion of) {
    final apart = (region.centerY - of.centerY).abs();
    if (apart > 0.6 * math.min(region.height, of.height)) return 0;
    final both =
        math.min(region.right, of.right) - math.max(region.left, of.left);
    return math.max(0, both) / math.max(1, of.width);
  }

  /// [lines] with what the household writes and no line says: names under a
  /// box that was cut short, that held two entries, or that was never found.
  static List<PpOcrRecognizedRegion> _withBought(
    List<PpOcrRecognizedRegion> lines,
    List<RowBand> bands,
    Iterable<String> household,
  ) {
    String key(String text) => String.fromCharCodes(
        Symbols.fold(text).where((s) => Symbols.isWritten(s)));
    final spotted = <(PpOcrRegion, String)>[];
    for (final name in NameSpotter(household).find(bands)) {
      final region = PpOcrRegion(
        left: name.left.round(),
        top: (name.band.middle - name.band.height / 2).round(),
        right: name.right.round(),
        bottom: (name.band.middle + name.band.height / 2).round(),
        score: 1,
      );
      // Rows close together see the same writing.
      if (spotted.every((s) => _under(s.$1, region) <= 0.3)) {
        spotted.add((region, name.name));
      }
    }
    if (spotted.isEmpty) return lines;
    final bought = {for (final name in household) key(name)};
    final out = <PpOcrRecognizedRegion>[];
    final placed = <String>{};
    for (final line in lines) {
      final said = key(line.text);
      final parts = [
        for (final s in spotted)
          if (_under(line.region, s.$1) > 0.7) s,
      ]..sort((a, b) => a.$1.left.compareTo(b.$1.left));
      final heard = parts.fold(0, (sum, p) => sum + key(p.$2).length);
      if (parts.length > 1 &&
          !line.crossedOut &&
          !bought.contains(said) &&
          !said.contains(RegExp(r'\d')) &&
          heard > 0.85 * said.length) {
        for (final (region, name) in parts) {
          placed.add(key(name));
          out.add(PpOcrRecognizedRegion(
              region: region, text: name, confidence: line.confidence));
        }
      } else {
        out.add(line);
      }
    }
    for (final (region, name) in spotted) {
      final k = key(name);
      if (placed.contains(k) || out.any((l) => key(l.text).contains(k))) {
        continue;
      }
      final here = [
        for (final line in out)
          if (_under(line.region, region) > 0.3) line,
      ];
      if (here.any((l) => l.crossedOut || l.confidence >= kSureReading)) {
        continue;
      }
      out
        ..removeWhere((l) => here.contains(l) && _under(region, l.region) > 0.6)
        ..add(PpOcrRecognizedRegion(
          region: region,
          text: name,
          confidence: kSpotted,
          alternatives: [
            for (final line in here) PpOcrDecodedText(line.text, 0),
          ],
        ));
      placed.add(k);
    }
    return out;
  }

  /// A name found this way is likely, and still to be looked at.
  static const double kSpotted = 0.6;

  /// A line read below this on its own is cut out again, a little closer and
  /// a little wider, and the three readings weighed together.
  static const double kLookAgain = 0.9;
  static const _looks = [(0.85, 0.0), (1.2, 0.0)];

  static TextStrip _recut(TextStrip strip, double tall, double turn) =>
      TextStrip(
        cx: strip.cx,
        cy: strip.cy,
        width: strip.width + strip.height * (tall - 1),
        height: strip.height * tall,
        radians: strip.radians + turn,
        score: strip.score,
      );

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
    DecoderWeights weights = const DecoderWeights(),
  }) {
    if (page.kind == OcrPageKind.document) {
      return _placed(
          _processor.mergeLineFragments(page.strips, print: true), page.place);
    }
    final names = NameTree(
        household.isEmpty
            ? _names
            : WordList.shipped.weights(household: household),
        words: _words,
        wordShare: weights.words);
    var lines = <PpOcrRecognizedRegion>[];
    void add(List<PpOcrRecognizedRegion> group, {bool one = false}) {
      List<LineReading> read(LineEvidence Function(PpOcrRecognizedRegion) of) =>
          _decoder.read(
            [for (final strip in group) of(strip)],
            gaps: one ? null : _gaps(group),
            names: names,
            weights: weights,
            readings: 16,
          );
      var readings = read((strip) => page.evidence[strip]!);
      if (readings.isNotEmpty &&
          readings.first.splits.isEmpty &&
          weights.looks > 0 &&
          group.any(page.again.containsKey)) {
        readings = _together([
          readings,
          for (var i = 0; i < _looks.length; i++)
            read((strip) => page.again[strip]?[i] ?? page.evidence[strip]!),
        ]);
      }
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
      final whole = _processor.mergeLineFragments(group, rows: [group]).first;
      lines.add(PpOcrRecognizedRegion(
        region: whole.region,
        text: best.text,
        // What nothing we know is in may be read right and still be a
        // letterhead or half an entry: never settled.
        confidence:
            best.known ? best.share : math.min(best.share, kSureReading - 0.01),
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

    _processor.listRows(page.strips).forEach(add);
    lines = _withBought(lines, page.bands, household.keys)
      ..sort((a, b) => a.region.centerY.compareTo(b.region.centerY));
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
    ], page.place, page.stand);
  }

  /// What several looks at a line say between them.
  static List<LineReading> _together(List<List<LineReading>> looks) {
    final found = <String, LineReading>{};
    for (final look in looks) {
      for (final r in look) {
        if (r.splits.isNotEmpty) continue;
        found.update(
          r.text.toLowerCase(),
          (old) => LineReading(old.text, old.share + r.share / looks.length,
              known: old.known || r.known),
          ifAbsent: () =>
              LineReading(r.text, r.share / looks.length, known: r.known),
        );
      }
    }
    return found.values.toList()..sort((a, b) => b.share.compareTo(a.share));
  }

  Future<PageLayout> _layoutOf(
      PagePhoto photo, OcrPageKind kind, RunGraph find) async {
    final layout = await _found(photo, find);
    if (kind != OcrPageKind.list || !_lost(layout, photo)) {
      return layout;
    }
    // Pale pencil or strong colour: the finder takes the whole paper for
    // text, or none of it. Paper made white shows it the writing.
    final flat = await _found(photo, find, flat: true);
    return _lost(flat, photo) ? layout : flat;
  }

  /// Whether what was found cannot be writing.
  static bool _lost(PageLayout layout, PagePhoto photo) {
    final side = math.min(photo.width, photo.height);
    return layout.strips.isEmpty ||
        layout.strips.any((s) => s.height > side * 0.5);
  }

  Future<PageLayout> _found(PagePhoto photo, RunGraph find,
      {bool flat = false}) async {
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
    if (flat) _whiten(data, width, height);
    return PageLayout.fromDetector(
      await find(data, [1, 3, height, width]),
      photoWidth: photo.width,
      photoHeight: photo.height,
    );
  }

  /// Divides each colour by the paper around it, in place: shade, a coloured
  /// sheet and a dim lamp all become white paper.
  static void _whiten(Float32List data, int width, int height) {
    const mean = [0.485, 0.456, 0.406], spread = [0.229, 0.224, 0.225];
    final plane = width * height;
    final reach = math.max(width, height) ~/ 24;
    final sums = Float64List((width + 1) * (height + 1));
    for (var c = 0; c < 3; c++) {
      double value(int i) => data[c * plane + i] * spread[c] + mean[c];
      for (var y = 0; y < height; y++) {
        var row = 0.0;
        for (var x = 0; x < width; x++) {
          row += value(y * width + x);
          sums[(y + 1) * (width + 1) + x + 1] =
              sums[y * (width + 1) + x + 1] + row;
        }
      }
      for (var y = 0; y < height; y++) {
        final top = math.max(0, y - reach);
        final bottom = math.min(height, y + reach + 1);
        for (var x = 0; x < width; x++) {
          final left = math.max(0, x - reach);
          final right = math.min(width, x + reach + 1);
          final paper = (sums[bottom * (width + 1) + right] -
                  sums[top * (width + 1) + right] -
                  sums[bottom * (width + 1) + left] +
                  sums[top * (width + 1) + left]) /
              ((bottom - top) * (right - left));
          final v = value(y * width + x) / math.max(0.02, paper) * 0.85;
          data[c * plane + y * width + x] =
              (math.min(1.0, v) - mean[c]) / spread[c];
        }
      }
    }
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
    PpOcrRegion Function(PpOcrRegion region) place, [
    OcrPlace Function(PpOcrRegion region)? stand,
  ]) {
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
        place: stand?.call(line.region),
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
