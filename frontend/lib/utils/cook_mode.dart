import '../l10n/app_localizations.dart';
import '../models/recipe_models.dart';

/// A match between a substring of a step's text and a recipe ingredient.
class IngredientMatch {
  /// The matched ingredient.
  final RecipeIngredient ingredient;

  /// Start byte offset in the original step text.
  final int start;

  /// End byte offset (exclusive) in the original step text.
  final int end;

  const IngredientMatch({
    required this.ingredient,
    required this.start,
    required this.end,
  });
}

/// Returns the scale factor: [selectedServings] / [baseServings].
///
/// Guards against [baseServings] < 1 by returning 1.0 (no scaling).
double cookScale(int baseServings, int selectedServings) {
  if (baseServings < 1) return 1.0;
  return selectedServings / baseServings;
}

/// Formats a scaled quantity for display.
///
/// Rules:
///  - Multiply [quantity] by [scale].
///  - Round to 2 decimal places, strip trailing zeros.
///  - Exact fractional parts of .5 → ½, .25 → ¼, .75 → ¾.
String formatScaledQuantity(double quantity, double scale) {
  final scaled = quantity * scale;

  final intPart = scaled.truncate();
  final frac = scaled - intPart;

  // Check for exact vulgar fractions.
  const epsilon = 1e-9;
  String? fracSymbol;
  if ((frac - 0.5).abs() < epsilon) {
    fracSymbol = '½';
  } else if ((frac - 0.25).abs() < epsilon) {
    fracSymbol = '¼';
  } else if ((frac - 0.75).abs() < epsilon) {
    fracSymbol = '¾';
  }

  if (fracSymbol != null) {
    if (intPart == 0) return fracSymbol;
    return '$intPart$fracSymbol';
  }

  // Round to 2dp, strip trailing zeros.
  String s = scaled.toStringAsFixed(2);
  // Strip trailing zeros after decimal point.
  if (s.contains('.')) {
    s = s.replaceAll(RegExp(r'0+$'), '');
    s = s.replaceAll(RegExp(r'\.$'), '');
  }
  return s;
}

/// A wait a step asks for: one length, or a range ("10–12 min") whose timer
/// runs to the short end.
class StepDuration {
  final Duration low;
  final Duration? high;

  const StepDuration(this.low, [this.high]);

  @override
  bool operator ==(Object other) =>
      other is StepDuration && other.low == low && other.high == high;

  @override
  int get hashCode => Object.hash(low, high);

  @override
  String toString() => high == null ? '$low' : '$low–$high';
}

// Seconds in each unit word a step may use.
const _hourUnits = <String, int>{
  'hours': 3600, 'hour': 3600, 'hrs': 3600, 'hr': 3600, 'h': 3600, // en
  'stunden': 3600, 'stunde': 3600, 'std': 3600, // de
  'heures': 3600, 'heure': 3600, // fr
  'horas': 3600, 'hora': 3600, // es
  'uur': 3600, 'uren': 3600, // nl
};

const _otherUnits = <String, int>{
  'minutes': 60, 'minute': 60, 'mins': 60, 'min': 60, // en, fr
  'seconds': 1, 'second': 1, 'secs': 1, 'sec': 1,
  'minuten': 60, 'sekunden': 1, 'sekunde': 1, 'sek': 1, // de
  'mn': 60, 'secondes': 1, 'seconde': 1, // fr
  'minutos': 60, 'minuto': 60, 'segundos': 1, 'segundo': 1, 'seg': 1, // es
  'minuut': 60, 'seconden': 1, 'kwartier': 900, 'kwartiertje': 900, // nl
  'viertelstunde': 900, 'halbe stunde': 1800, 'halben stunde': 1800, // de
  'demi-heure': 1800, 'demi heure': 1800, "quart d'heure": 900, // fr
  'quart d’heure': 900,
  'media hora': 1800, 'cuarto de hora': 900, // es
  'half uur': 1800, // nl
};

// Words that stand for a number before a unit ("an hour", "eine Stunde").
const _numberWords = <String, double>{
  'a': 1, 'an': 1, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, // en
  'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'twelve': 12,
  'fifteen': 15, 'twenty': 20, 'thirty': 30, 'forty': 40, 'sixty': 60,
  'ein': 1, 'eine': 1, 'einer': 1, 'einen': 1, 'zwei': 2, 'drei': 3, // de
  'vier': 4, 'fünf': 5, 'sechs': 6, 'sieben': 7, 'acht': 8, 'neun': 9,
  'zehn': 10, 'elf': 11, 'zwölf': 12, 'fünfzehn': 15, 'zwanzig': 20,
  'dreißig': 30, 'vierzig': 40, 'sechzig': 60,
  'un': 1, 'une': 1, 'deux': 2, 'trois': 3, 'quatre': 4, 'cinq': 5, // fr
  'sept': 7, 'huit': 8, 'neuf': 9, 'dix': 10, 'douze': 12, 'quinze': 15,
  'vingt': 20, 'trente': 30, 'quarante': 40, 'soixante': 60,
  'una': 1, 'uno': 1, 'dos': 2, 'tres': 3, 'cuatro': 4, 'cinco': 5, // es
  'seis': 6, 'siete': 7, 'ocho': 8, 'nueve': 9, 'diez': 10, 'doce': 12,
  'quince': 15, 'veinte': 20, 'treinta': 30, 'cuarenta': 40, 'sesenta': 60,
  'een': 1, 'één': 1, 'twee': 2, 'drie': 3, 'vijf': 5, 'zes': 6, // nl
  'zeven': 7, 'negen': 9, 'tien': 10, 'twaalf': 12, 'vijftien': 15,
  'twintig': 20, 'dertig': 30, 'veertig': 40, 'zestig': 60,
};

// Phrases that name a length without a number ("half an hour").
const _phraseSeconds = <String, int>{
  'half an hour': 1800, 'half hour': 1800, 'quarter of an hour': 900, // en
  'halbe stunde': 1800, 'viertelstunde': 900, 'dreiviertelstunde': 2700,
  'anderthalb stunden': 5400, 'eineinhalb stunden': 5400, // de
  'demi-heure': 1800, 'demi heure': 1800, // fr
  'media hora': 1800, // es
  'half uur': 1800, 'halfuur': 1800, 'anderhalf uur': 5400, // nl
};

// Words between the two ends of a range ("10 to 12 minutes").
const _rangeWords = <String>[
  'to', 'or', // en
  'bis', 'oder', // de
  'à', 'ou', // fr
  'a', 'o', // es
  'tot', 'of', // nl
];

// Words after a unit that add half of it ("an hour and a half").
const _halfWords = <String>[
  'and a half',
  'et demie',
  'et demi',
  'y media',
  'y medio',
  'en een half',
];

// Dutch "een minuut of 8": the unit, "of", then how many of it.
const _aboutUnits = <String, int>{
  'minuut': 60,
  'minuutje': 60,
  'kwartier': 900,
  'uur': 3600,
  'uurtje': 3600,
};

String _alternation(Iterable<String> words) {
  final sorted = words.toList()..sort((a, b) => b.length.compareTo(a.length));
  return sorted.isEmpty ? r'(?!)' : sorted.map(RegExp.escape).join('|');
}

final RegExp _durationRe = () {
  final number = r'(?:\d+(?:[.,]\d+)?(?:\s*[½¼¾⅓⅔])?|[½¼¾⅓⅔]|\d+/\d+|'
      '(?:${_alternation(_numberWords.keys)})(?![\\p{L}]))';
  final range = '(?:\\s*[-–—]\\s*|\\s+(?:${_alternation(_rangeWords)})\\s+)';
  final half = '(?:\\s+(${_alternation(_halfWords)}))?';
  const end = r'(?![\p{L}])\.?';
  return RegExp(
    '(?<![\\p{L}\\d])(?:'
    '(${_alternation(_phraseSeconds.keys)})(?![\\p{L}])'
    '|(?:een\\s+)?(${_alternation(_aboutUnits.keys)})\\s+of\\s+(\\d+)(?![\\d\\p{L}])'
    '|($number)(?:$range($number))?[\\s-]*(?:'
    '(${_alternation(_hourUnits.keys)})$end$half'
    '(?:\\s*(\\d{1,2})(?![\\d\\p{L}])(?!\\s*(?:g|kg|ml|cl|cm|mm|°|%)(?![\\p{L}])))?'
    '|(${_alternation(_otherUnits.keys)})$end$half'
    '))',
    caseSensitive: false,
    unicode: true,
  );
}();

const _fractions = {'½': 0.5, '¼': 0.25, '¾': 0.75, '⅓': 1 / 3, '⅔': 2 / 3};

double _number(String text) {
  final s = text.trim().toLowerCase();
  final word = _numberWords[s];
  if (word != null) return word;
  final slash = RegExp(r'^(\d+)/(\d+)$').firstMatch(s);
  if (slash != null) {
    return int.parse(slash[1]!) / int.parse(slash[2]!);
  }
  final m = RegExp(r'^(\d+(?:[.,]\d+)?)?\s*([½¼¾⅓⅔])?$').firstMatch(s)!;
  final whole = m[1] == null ? 0.0 : double.parse(m[1]!.replaceAll(',', '.'));
  return whole + (_fractions[m[2]] ?? 0);
}

typedef _Found = ({int start, int end, int low, int? high, int unit});

_Found? _read(RegExpMatch m) {
  final phrase = m[1];
  if (phrase != null) {
    final s = _phraseSeconds[phrase.toLowerCase()];
    if (s == null) return null;
    return (start: m.start, end: m.end, low: s, high: null, unit: s);
  }
  final about = m[2];
  if (about != null) {
    final unit = _aboutUnits[about.toLowerCase()];
    if (unit == null) return null;
    final n = int.parse(m[3]!);
    return (start: m.start, end: m.end, low: n * unit, high: null, unit: unit);
  }
  final hourWord = m[6];
  final unit = hourWord != null
      ? _hourUnits[hourWord.toLowerCase()]
      : _otherUnits[m[9]!.toLowerCase()];
  // "a second", "une seconde": an ordinal, not a wait.
  if (unit == null || (unit == 1 && !m[4]!.contains(RegExp(r'\d')))) {
    return null;
  }
  final extra = (hourWord != null ? m[7] : m[10]) != null ? unit / 2 : 0;
  final bareMinutes = hourWord != null && m[8] != null ? int.parse(m[8]!) : 0;
  int seconds(double n) => (n * unit + extra + bareMinutes * 60).round();
  final low = seconds(_number(m[4]!));
  final high = m[5] == null ? null : seconds(_number(m[5]!));
  return (start: m.start, end: m.end, low: low, high: high, unit: unit);
}

final _joinGap =
    RegExp(r'^\s*(?:,|and|et|y|und|en)?\s*$', caseSensitive: false);
final _rangeGap = RegExp(
  '^(?:\\s*[-–—]\\s*|\\s+(?:${_alternation(_rangeWords)})\\s+)\$',
  caseSensitive: false,
);

/// Reads the waits a step's text asks for, in order: "10 min", "1 Stunde",
/// "1 heure 30", "media hora", "10-12 Min.", "45 minutos o una hora".
///
/// A length written in two units ("1 hr 30 min") is one wait, and a range
/// keeps both ends.
List<StepDuration> parseStepDurations(String text) {
  final found = _durationRe.allMatches(text).map(_read).nonNulls.toList();
  final result = <StepDuration>[];
  for (var i = 0; i < found.length; i++) {
    final a = found[i];
    if (i + 1 < found.length && a.high == null) {
      final b = found[i + 1];
      final gap = text.substring(a.end, b.start);
      final smaller = b.high == null && b.low < a.unit && b.unit < a.unit;
      if (smaller && _joinGap.hasMatch(gap)) {
        result.add(StepDuration(Duration(seconds: a.low + b.low)));
        i++;
        continue;
      }
      if (b.high == null && b.low > a.low && _rangeGap.hasMatch(gap)) {
        result.add(
            StepDuration(Duration(seconds: a.low), Duration(seconds: b.low)));
        i++;
        continue;
      }
    }
    result.add(StepDuration(
      Duration(seconds: a.low),
      a.high == null || a.high! <= a.low ? null : Duration(seconds: a.high!),
    ));
  }
  return result;
}

/// What a timer chip says before it runs, in the reader's language: "10 min",
/// "10–12 min", "1 h 30 min", "3–3½ h".
String formatStepDuration(StepDuration d, AppLocalizations l10n) {
  final high = d.high;
  if (high == null) return _formatLength(d.low, l10n);
  final lo = d.low.inSeconds, hi = high.inSeconds;
  if (lo >= 3600 && lo % 1800 == 0 && hi % 1800 == 0) {
    return l10n.cookModeTimerHours('${_hours(lo)}–${_hours(hi)}');
  }
  if (lo % 60 == 0 && hi % 60 == 0) {
    return l10n.cookModeTimerMinutes('${lo ~/ 60}–${hi ~/ 60}');
  }
  if (hi < 60) return l10n.cookModeTimerSeconds('$lo–$hi');
  return l10n.cookModeTimerRange(
      _formatLength(d.low, l10n), _formatLength(high, l10n));
}

String _hours(int seconds) {
  final whole = seconds ~/ 3600;
  if (seconds % 3600 == 0) return '$whole';
  return whole == 0 ? '½' : '$whole½';
}

String _formatLength(Duration d, AppLocalizations l10n) {
  final s = d.inSeconds;
  if (s < 60) return l10n.cookModeTimerSeconds('$s');
  if (s % 60 != 0) return formatCountdown(d);
  final minutes = s ~/ 60;
  if (minutes < 60) return l10n.cookModeTimerMinutes('$minutes');
  final h = minutes ~/ 60, m = minutes % 60;
  return m == 0
      ? l10n.cookModeTimerHours('$h')
      : l10n.cookModeTimerHoursMinutes('$h', '$m');
}

/// A running timer's time left, in figures every language reads: "04:05",
/// "1:05:00".
String formatCountdown(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final h = d.inHours;
  final m = two(d.inMinutes.remainder(60));
  final s = two(d.inSeconds.remainder(60));
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// Returns matches of ingredient names within [stepText].
///
/// Rules:
///  - Case-insensitive.
///  - Whole-word match only (word boundaries).
///  - Ingredients with names shorter than 3 characters are skipped.
///  - `name` and `name + 's'` are matched (cheap plural).
///  - Longest name wins when multiple ingredients overlap.
///  - Each text region is matched at most once.
List<IngredientMatch> matchIngredients(
    String stepText, List<RecipeIngredient> ingredients) {
  // Filter out short names.
  final eligible = ingredients.where((ing) => ing.name.length >= 3).toList();

  // Sort by name length descending (longest first) so longest match wins.
  eligible.sort((a, b) => b.name.length.compareTo(a.name.length));

  // Track which character offsets are already matched.
  final matched = <int>{};
  final results = <IngredientMatch>[];

  for (final ing in eligible) {
    final base = RegExp.escape(ing.name);
    // Match name or name+'s' as whole word.
    final pattern = RegExp(
      r'\b(' + base + r's?)\b',
      caseSensitive: false,
    );

    for (final m in pattern.allMatches(stepText)) {
      final start = m.start;
      final end = m.end;
      // Check no overlap with already matched regions.
      bool overlaps = false;
      for (int k = start; k < end; k++) {
        if (matched.contains(k)) {
          overlaps = true;
          break;
        }
      }
      if (overlaps) continue;
      // Register.
      for (int k = start; k < end; k++) {
        matched.add(k);
      }
      results.add(IngredientMatch(ingredient: ing, start: start, end: end));
    }
  }

  // Sort by start offset so callers can build spans in order.
  results.sort((a, b) => a.start.compareTo(b.start));
  return results;
}
