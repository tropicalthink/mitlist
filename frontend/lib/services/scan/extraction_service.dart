import '../words/word_list.dart';
import 'line_decoder.dart' show kWrittenUnits;
import 'scan_models.dart';

/// Parses qty / unit / price / item name from a raw OCR line.
/// Handles DE+EN grocery shorthand, metric units, and € prices.
class ExtractionService {
  static final _qtyPrefix = RegExp(
    r'^(\d+[,.]?\d*)\s*[xX×]?\s*',
  );

  // "1/2 c sugar", "1 1/2 cups", "½ Zitrone".
  static final _fractionPrefix = RegExp(
    r'^(?:(\d{1,2})\s+)?(\d{1,2})\s?/\s?(\d{1,2})(?![\d/.])\s*|^(\d{1,2})?\s?([½¼¾⅓⅔])\s*',
  );
  static const _fractions = {
    '½': 1 / 2,
    '¼': 1 / 4,
    '¾': 3 / 4,
    '⅓': 1 / 3,
    '⅔': 2 / 3
  };

  // "12 c scallions": nobody writes twelve of a "c"; the bar of 1/2 was lost.
  static final _lostBar = RegExp(r'^(1[2348]|2[3]|3[4])(?=\s+c\.?\s+\p{L})',
      caseSensitive: false, unicode: true);

  // "1200 Tide": the hour printed on the diary page the list was written on.
  static final _hour = RegExp(
      r'^(?:[01]?\d|2[0-3]):[0-5]\d\s+(?=\p{L})|^(?:0\d|1\d|2[0-3])[03]0\s+(?=\p{L})',
      unicode: true);

  /// What the line's amount says, and where the rest begins.
  static (double, int)? _fraction(String text) {
    final m = _fractionPrefix.firstMatch(text);
    if (m == null) return null;
    if (m[5] case final sign?) {
      return ((double.tryParse(m[4] ?? '') ?? 0) + _fractions[sign]!, m.end);
    }
    final over = int.parse(m[2]!), under = int.parse(m[3]!);
    // "24/12" is a day.
    if (over == 0 || over >= under || under > 8) return null;
    return ((double.tryParse(m[1] ?? '') ?? 0) + over / under, m.end);
  }

  /// Whether "Bund" in "1 Bund Radieschen" only says how much: not when it is
  /// part of a name that means something else ("1 pot roast").
  static bool _countsOnly(String word, String rest) {
    if (!_countWords.contains(word) || rest.isEmpty) return false;
    final whole = WordList.shipped.named('$word $rest', 'en');
    final thing = WordList.shipped.named(rest, 'en');
    if (whole != null) return whole == thing;
    // Words that begin names too count only before a thing we know.
    return thing != null || !_alsoNames.contains(word);
  }

  static const _alsoNames = {
    'pot',
    'tin',
    'can',
    'case',
    'roll',
    'box',
    'bag',
    'c',
    't'
  };
  static final _countWords = kWrittenUnits.toSet()..remove('x');

  static final _metricUnits = {
    'g', 'kg', 'ml', 'l', 'liter', 'ltr',
    'stück', 'stk', 'st', 'dose', 'pkg', 'pckg', 'pack',
    'flasche', 'fl', 'becher', 'beutel', 'pck',
    // English equivalents
    'oz', 'lb', 'lbs', 'pcs', 'piece', 'pieces',
    'bottle', 'can', 'jar', 'bag', 'box',
  };

  // e.g. "3.49", "€3,49", "3,49€", "$3.99" — but not a date like "10.12.".
  static final _pricePattern = RegExp(
    r'(?<![\d.,])(?:€|\$|EUR)?\s*(\d+)[,.](\d{2})(?![\d.,])\s*(?:€|EUR)?',
    caseSensitive: false,
  );

  // List furniture written before the item: bullets, dashes, check boxes.
  static final _leadingBullet = RegExp(
    r'^(?:[\-–—•·∙◦▪▫□☐■●○>+*~]+|\[\s?\]|\(\s?\))\s*',
  );

  // "1. Milch", "2) Eier": a layout number, not a quantity.
  static final _listNumber = RegExp(r'^\d{1,2}[.)]\s*(?=\D)');

  // Quantities written after the name: "milk x2", "Milch 2x", "Eier (10)",
  // "Eier 10".
  static final _qtySuffix = RegExp(
    r'\s+(?:[xX×]\s?(\d{1,3})|(\d{1,3})\s?[xX×]|\((\d{1,3})\)|(\d{1,2}))$',
  );

  static final _leadingPunctuation = RegExp(r'^[\s.,:;)\]\-–—]+');

  // A digit printed between two letters ("T0mate", "P4st4", "h0nig") is a
  // letter OCR misread, not part of the name: product numbers sit at a
  // word's end ("Omega3", "Q10") or alone ("7up" keeps its 7).
  static final _digitInsideWord = RegExp(r'\p{L}[01345]\p{L}', unicode: true);
  static final _wordToken = RegExp(r'[\p{L}01345]+', unicode: true);
  static const _misreadDigits = {
    '0': 'o',
    '1': 'i',
    '3': 'e',
    '4': 'a',
    '5': 's',
  };

  /// Reads each word that has a misread digit inside it with the letters
  /// OCR confuses those digits with.
  static String _repairMisreadDigits(String text) =>
      text.replaceAllMapped(_wordToken, (m) {
        final word = m.group(0)!;
        if (!_digitInsideWord.hasMatch(word)) return word;
        return word.replaceAllMapped(
            RegExp('[01345]'), (d) => _misreadDigits[d.group(0)]!);
      });

  // Simple strikethrough heuristic: OCR sometimes renders struck-out text with
  // dashes or brackets around it, e.g. "-milk-", "[milk]", "~~milk~~".
  static final _crossedOutPattern = RegExp(
    r'^[\-~]+(.+?)[\-~]+$|^\[(.+?)\]$',
  );

  ParsedItem extract(OcrLine line) {
    var text = line.text.trim();

    // Crossed-out detection.
    final crossMatch = _crossedOutPattern.firstMatch(text);
    MarkStatus markStatus = line.markStatus;
    if (crossMatch != null) {
      text = (crossMatch.group(1) ?? crossMatch.group(2) ?? text).trim();
      markStatus = MarkStatus.crossedOut;
    }

    // Bullets and layout numbering carry no meaning, and a leading "-" or "•"
    // defeats every lookup keyed on the item's first character.
    text = text.replaceFirst(_leadingBullet, '');
    text = text.replaceFirst(_listNumber, '').trim();
    text = text.replaceFirstMapped(_lostBar, (m) => '${m[1]![0]}/${m[1]![1]}');
    if (_hour.firstMatch(text) case final hour?) {
      final rest = text.substring(hour.end);
      final words = WordList.shipped;
      // "1000 Island" is a name; "1000 g Mehl" an amount.
      if (!_metricUnits.contains(rest.split(' ').first.toLowerCase()) &&
          words.named(text, 'en') == words.named(rest, 'en')) {
        text = rest;
      }
    }

    // Price extraction (strip from text before further parsing).
    int? priceCents;
    text = text.replaceAllMapped(_pricePattern, (m) {
      final euros = int.tryParse(m.group(1)!) ?? 0;
      final cents = int.tryParse(m.group(2)!) ?? 0;
      priceCents = euros * 100 + cents;
      return '';
    }).trim();

    // Quantity prefix: "2x ", "3 ", "500g" at start.
    double quantity = 1;
    String unit = '';

    final fraction = _fraction(text);
    final qtyMatch = fraction == null ? _qtyPrefix.firstMatch(text) : null;
    var counted = fraction != null;
    if (fraction != null) {
      quantity = fraction.$1;
      text = text.substring(fraction.$2).trim();
    } else if (qtyMatch != null) {
      final raw = qtyMatch.group(1)!.replaceAll(',', '.');
      final parsed = double.tryParse(raw);
      if (parsed != null && parsed > 0 && parsed < 1000) {
        quantity = parsed;
        counted = true;
        text = text.substring(qtyMatch.end).trim();
      }
    }

    // Unit right after quantity or at the start of the remainder.
    if (text.isNotEmpty) {
      final parts = text.split(RegExp(r'\s+'));
      if (parts.isNotEmpty) {
        final candidate = parts.first.toLowerCase().replaceAll('.', '');
        if (_metricUnits.contains(candidate) ||
            counted && _countsOnly(candidate, parts.skip(1).join(' '))) {
          unit = parts.first;
          text = parts.skip(1).join(' ').trim();
        }
      }
    }

    // Inline size like "500g" or "1,5l" attached to item name — extract unit
    // and scale quantity if needed.
    text = text.replaceAllMapped(
      RegExp(r'(\d+[,.]?\d*)\s*(g|kg|ml|l|oz|lb)\b', caseSensitive: false),
      (m) {
        if (unit.isEmpty) {
          quantity =
              double.tryParse(m.group(1)!.replaceAll(',', '.')) ?? quantity;
          unit = m.group(2)!;
        }
        return '';
      },
    ).trim();

    if (quantity == 1 && unit.isEmpty) {
      final suffix = _qtySuffix.firstMatch(text);
      if (suffix != null) {
        final raw = suffix.group(1) ??
            suffix.group(2) ??
            suffix.group(3) ??
            suffix.group(4)!;
        final parsed = double.tryParse(raw);
        final remainder = text.substring(0, suffix.start).trim();
        if (parsed != null && parsed > 0 && remainder.isNotEmpty) {
          quantity = parsed;
          text = remainder;
        }
      }
    }

    text =
        _repairMisreadDigits(text.replaceFirst(_leadingPunctuation, '').trim());
    final itemName = text.isEmpty ? line.text.trim() : text;

    return ParsedItem(
      rawText: line.text.trim(),
      itemName: itemName,
      bbox: line.bbox,
      place: line.place,
      quantity: quantity,
      unit: unit,
      priceCents: priceCents,
      markStatus: markStatus,
      ocrConfidence: line.confidence,
      alternatives: [
        for (final alternative in line.alternatives)
          OcrAlternative(
            text: extract(OcrLine(
              text: alternative.text,
              markStatus: line.markStatus,
            )).itemName,
            relativeScore: alternative.relativeScore,
          ),
      ],
    );
  }

  List<ParsedItem> extractAll(List<OcrLine> lines) =>
      lines.map(extract).where((p) => p.itemName.isNotEmpty).toList();
}
