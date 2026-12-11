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

/// Returns where [stepText] names each of [ingredients], in text order.
///
/// Words are compared folded (case, accents, "œ") and stemmed, so "Zwiebeln"
/// finds "Zwiebel", "oignons" finds "oignon" and "Äpfel" finds "Apfel". A
/// name is found whole, by one of its alternatives ("salt" in "salt and
/// pepper"), or by one of its own words ("the onion" for "red onion"). In a
/// German or Dutch step, compounds count too: "Knoblauchzehe" names
/// "Knoblauch", "Sahne" names "Schlagsahne" and "kip" names "kippendijen".
/// The longest name wins, then the earlier ingredient; each word is matched
/// once, and one-letter names are skipped.
List<IngredientMatch> matchIngredients(
    String stepText, List<RecipeIngredient> ingredients) {
  final words = [
    for (final m in _wordRe.allMatches(stepText))
      (folded: _fold(m[0]!), start: m.start, end: m.end),
  ];
  final family = _familyOf(words.map((w) => w.folded));
  final keys = [
    for (var i = 0; i < ingredients.length; i++)
      if (_fold(ingredients[i].name.trim()).length >= 2)
        ..._keysOf(ingredients[i], i, family: family),
  ]..sort((a, b) {
      final byLength = b.stems.length.compareTo(a.stems.length);
      if (byLength != 0) return byLength;
      final byRank = a.rank.compareTo(b.rank);
      if (byRank != 0) return byRank;
      return a.order.compareTo(b.order);
    });

  final stems = [for (final w in words) _stem(w.folded)];
  final used = List.filled(words.length, false);
  final results = <IngredientMatch>[];

  void found(_Key key, int from, int to) {
    for (var k = from; k < to; k++) {
      used[k] = true;
    }
    results.add(IngredientMatch(
      ingredient: key.ingredient,
      start: words[from].start,
      end: words[to - 1].end,
    ));
  }

  bool free(int i) => !used[i] && !_functionWords.contains(words[i].folded);

  for (final key in keys) {
    final n = key.stems.length;
    for (var i = 0; i + n <= words.length; i++) {
      var hit = true;
      for (var k = 0; k < n && hit; k++) {
        hit = !used[i + k] && stems[i + k] == key.stems[k];
      }
      if (hit && (n > 1 || free(i))) {
        found(key, i, i + n);
      } else if (n == 1 &&
          i + 1 < words.length &&
          free(i) &&
          free(i + 1) &&
          _stem(words[i].folded + words[i + 1].folded) == key.stems[0]) {
        found(key, i, i + 2); // "sugar snaps" for "Sugarsnaps"
      }
    }
  }
  if (family == _Family.compounding) {
    for (final key in keys) {
      if (key.stems.length != 1 || key.joined) continue;
      for (var i = 0; i < words.length; i++) {
        final short = stems[i].length < 3 && words[i].folded.length > 2;
        if (free(i) && !short && _compound(stems[i], key.stems[0])) {
          found(key, i, i + 1);
        }
      }
    }
  }

  results.sort((a, b) => a.start.compareTo(b.start));
  return results;
}

class _Key {
  final List<String> stems;
  final RecipeIngredient ingredient;

  /// 0: the whole name, 1: one alternative of it, 2: a run of its words
  /// that ends (or, in French and Spanish, starts) at its main noun, 3: one
  /// other word of it.
  final int rank;

  /// The ingredient's place in the recipe.
  final int order;

  /// The name's words written as one ("sugarsnaps"): no compound part.
  final bool joined;

  const _Key(this.stems, this.ingredient, this.rank, this.order,
      {this.joined = false});
}

final _wordRe = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);

// Joins two ingredients on one line: "salt and pepper", "Salz und Pfeffer".
final _alternativesRe = RegExp(
  r'\s*(?:[,/&;]|\b(?:and|or|und|oder|et|ou|y|o|en|of)\b)\s*',
  caseSensitive: false,
);

// Starts what an ingredient comes with ("tuna in olive oil"), without
// ("leche condensada sin azúcar") or is for ("Baguette zum Aufbacken"): what
// follows is not the ingredient.
const _modifierWords = {
  'with', 'in', 'mit', 'avec', 'con', 'met', 'without', 'ohne', 'sans',
  'sin', //
  'zonder', 'for', 'zum', 'zur', 'fur', 'pour', 'para', 'voor',
};

// Articles, linking words and pronouns (folded): never an ingredient.
const _functionWords = {
  'a', 'an', 'the', 'and', 'or', 'of', 'to', 'in', 'on', 'at', 'for', 'with', //
  'by', 'it', 'is', 'as', 'from', 'into', 'onto', 'until', 'then', 'this',
  'that', 'your', 'you', 'if', 'so', 'each', 'all', 'one',
  'ein', 'eine', 'einen', 'einer', 'einem', 'eines', 'der', 'die', 'das',
  'den', 'dem', 'des', 'und', 'oder', 'mit', 'im', 'am', 'auf', 'aus', 'bei',
  'bis', 'zu', 'zum', 'zur', 'vom', 'von', 'fur', 'ca', 'es', 'sie', 'er',
  'ist', 'nicht', 'noch', 'dann', 'nach',
  'un', 'une', 'le', 'la', 'les', 'l', 'd', 'de', 'du', 'et', 'ou', 'au',
  'aux', 'en', 'dans', 'sur', 'avec', 'pour', 'par', 'puis', 'y', 'se',
  'uno', 'una', 'unos', 'unas', 'el', 'los', 'las', 'lo', 'del', 'al', 'o',
  'con', 'por', 'para', 'que', 'hasta',
  'een', 'het', 'op', 'van', 'tot', 'te', 'aan', 'voor', 'je', 'om', 'nog',
  'met', 'deze', 'dit', 'toe', 'ohne', 'ich', 'wir', 'ihr', 'man', 'sich',
  'sin', 'sans', 'without', 'zonder',
};

// Words of a name that do not say which ingredient it is (folded): the
// colours, sizes, states, forms and brands a step leaves out.
const _notIngredientWords = {
  // en
  'fresh', 'dried', 'ground', 'whole', 'large', 'small', 'medium', 'chopped',
  'sliced', 'diced', 'minced', 'red', 'green', 'yellow', 'white', 'black',
  'brown', 'dark', 'light', 'sweet', 'hot', 'cold', 'raw', 'cooked',
  'extra', 'virgin', 'fine', 'coarse', 'plain', 'unsalted', 'salted',
  'smoked', 'frozen', 'canned', 'low', 'fat', 'free', 'range', 'sodium',
  'reduced', 'full', 'skinless', 'boneless', 'organic', 'ready', 'rolled',
  'mixed', 'flat', 'style', 'pure', 'unbleached', 'purpose', 'sea', 'king',
  'arthur', 'optional', 'vegetable', 'baking', 'cooking', 'table', 'paper',
  'cookie', 'sauce', 'paste', 'powder', 'juice', 'extract', 'spray', 'mix',
  // de
  'frisch', 'frische', 'frischer', 'gemahlen', 'gemahlene', 'getrocknet',
  'getrocknete', 'weiss', 'weisse', 'braun', 'brauner', 'braune', 'rot',
  'rote', 'grun', 'grune', 'schwarz', 'schwarzer', 'gross', 'grosse',
  'klein', 'kleine', 'fein', 'feine', 'ganze', 'gehackt', 'gehackte',
  'type', 'typ', 'glatt', 'bio', 'tk', 'dr', 'oetker', 'original', 'saure',
  'vegane', 'vegan', 'gekocht', 'gekochte', 'gekochter', 'blatter',
  'pulver', 'sosse', 'scheiben',
  // fr
  'frais', 'fraiche', 'sec', 'seche', 'moulu', 'blanc', 'blanche', 'noir',
  'noire', 'rouge', 'vert', 'verte', 'doux', 'douce', 'entier', 'entiere',
  'liquide', 'fin', 'gros', 'petit', 'petite', 'poudre', 'glace', 'filiere',
  'jus', 'feuilles',
  // es
  'fresco', 'fresca', 'seco', 'seca', 'molido', 'molida', 'blanco',
  'blanca', 'negro', 'negra', 'rojo', 'roja', 'verde', 'dulce', 'virgen',
  'picante', 'grande', 'pequeno', 'entero', 'entera', 'liquida', 'cocinar',
  'montar', 'polvo', 'rama', 'zumo', 'hojas',
  // nl
  'verse', 'vers', 'gedroogde', 'gemalen', 'rode', 'rood', 'groene', 'groen',
  'witte', 'wit', 'zwarte', 'zwart', 'grote', 'fijne', 'biologische',
  'diepvries', 'kruimige', 'plantaardige', 'geraspte', 'gebrande',
  'gezeefde', 'ongezouten', 'jumbo', 'poeder', 'saus', 'plakjes',
};

// Main nouns that name a kind or a cut of something, so the word before
// (after, in French and Spanish) names the ingredient too (folded).
const _classHeads = {
  'cheese',
  'leaves',
  'leaf',
  'flakes',
  'breasts',
  'breast',
  'thighs',
  'cloves',
  'wedges',
  'sticks',
  'stick',
  'fillets',
  'slices',
  'pieces',
  'cubes',
  'wrappers',
  'juice',
  'zest',
  'powder',
  'sauce',
  'paste',
  'extract',
  'seeds',
  'spray',
  'blatter',
  'scheiben',
  'zehen',
  'zehe',
  'pulver',
  'sosse',
  'saft',
  'blokjes',
  'sterretjes',
  'plakjes',
  'filets',
  'gehakt',
  'poeder',
  'saus',
  'jus',
  'zeste',
  'feuilles',
  'gousses',
  'gousse',
  'tranches',
  'des',
  'paves',
  'cuisses',
  'extrait',
  'poudre',
  'zumo',
  'esencia',
  'hojas',
  'dientes',
  'diente',
  'filetes',
  'pechuga',
  'pechugas',
  'contramuslos',
  'muslos',
  'rodajas',
  'polvo',
  'salsa',
};

Iterable<_Key> _keysOf(RecipeIngredient ing, int order,
    {required _Family family}) sync* {
  final name = ing.name.replaceAll(RegExp(r'\([^)]*\)|[®™]'), ' ');
  List<String> folded(String s) =>
      [for (final m in _wordRe.allMatches(s)) _fold(m[0]!)];
  List<String> stems(Iterable<String> words) =>
      [for (final w in words) _stem(w)];
  bool content(String w) =>
      w.length >= 3 &&
      !_functionWords.contains(w) &&
      !_notIngredientWords.contains(w) &&
      !RegExp(r'^\d+$').hasMatch(w);

  final whole = folded(name);
  if (whole.isEmpty) return;
  yield _Key(stems(whole), ing, 0, order);
  if (whole.length > 1) {
    yield _Key([_stem(whole.join())], ing, 0, order, joined: true);
  }
  for (final part in name.split(_alternativesRe)) {
    final all = folded(part);
    final cut = all.indexWhere(_modifierWords.contains);
    final words = cut > 0 ? all.sublist(0, cut) : all;
    if (words.isEmpty) continue;
    if (words.length != whole.length && words.any(content)) {
      yield _Key(stems(words), ing, 1, order);
    }
    if (words.length == 1) continue;
    final directions = switch (family) {
      _Family.romance => [true],
      _Family.unknown => [false, true],
      _ => [false],
    };
    for (final headFirst in directions) {
      // Runs through the main noun: "bell pepper", "pepper" of "red bell
      // pepper"; "huile" of "huile d'olive".
      for (var n = words.length - 1; n >= 1; n--) {
        final run =
            headFirst ? words.sublist(0, n) : words.sublist(words.length - n);
        if (!_functionWords.contains(run.first) &&
            !_functionWords.contains(run.last) &&
            run.any(content)) {
          yield _Key(stems(run), ing, 2, order);
        }
      }
      // The other words name it only when the main noun is a kind or a cut
      // ("feta cheese", "jus de citron", "pompoen blokjes"), or when they are
      // the start of a German or Dutch compound ("Puddingpulver").
      final head = headFirst ? words.first : words.last;
      if (family == _Family.compounding || _classHeads.contains(head)) {
        for (final w in words) {
          if (w != head && content(w)) yield _Key([_stem(w)], ing, 3, order);
        }
      }
    }
  }
}

// How a step's language builds ingredient names, told by its linking words:
// German and Dutch write compounds as one word ("Knoblauchzehe"), French and
// Spanish put the main noun first ("huile d'olive"), English puts it last.
enum _Family { compounding, romance, english, unknown }

_Family _familyOf(Iterable<String> words) {
  final votes = {for (final f in _Family.values) f: 0};
  for (final w in words) {
    final f = _familyWords[w];
    if (f != null) votes[f] = votes[f]! + 1;
  }
  final best = votes.entries.reduce((a, b) => b.value > a.value ? b : a);
  return best.value == 0 ? _Family.unknown : best.key;
}

const _familyWords = {
  'the': _Family.english, 'and': _Family.english, 'with': _Family.english, //
  'until': _Family.english, 'into': _Family.english, 'then': _Family.english,
  'und': _Family.compounding, 'der': _Family.compounding,
  'die': _Family.compounding, 'das': _Family.compounding,
  'mit': _Family.compounding, 'den': _Family.compounding,
  'dem': _Family.compounding, 'ein': _Family.compounding,
  'eine': _Family.compounding, 'im': _Family.compounding,
  'auf': _Family.compounding, 'het': _Family.compounding,
  'een': _Family.compounding, 'met': _Family.compounding,
  'van': _Family.compounding, 'op': _Family.compounding,
  'tot': _Family.compounding, 'je': _Family.compounding,
  'aan': _Family.compounding,
  'le': _Family.romance, 'les': _Family.romance, 'et': _Family.romance,
  'du': _Family.romance, 'des': _Family.romance, 'dans': _Family.romance,
  'avec': _Family.romance, 'puis': _Family.romance, 'une': _Family.romance,
  'el': _Family.romance, 'los': _Family.romance, 'las': _Family.romance,
  'y': _Family.romance, 'con': _Family.romance, 'del': _Family.romance,
  'una': _Family.romance, 'hasta': _Family.romance,
};

// One compound word naming the other: "knoblauchzehe" for "knoblauch",
// "sahne" for "schlagsahne".
bool _compound(String word, String key) {
  if (key.length >= 4 && word.length - key.length >= 3) {
    return word.startsWith(key);
  }
  return word.length >= 2 &&
      key.length - word.length >= 2 &&
      key.endsWith(word);
}

const _foldChars = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'ç': 'c', //
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ì': 'i', 'í': 'i', 'î': 'i',
  'ï': 'i', 'ñ': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ý': 'y', 'ÿ': 'y', 'ß': 'ss',
  'œ': 'oe', 'æ': 'ae',
};

String _fold(String word) {
  final out = StringBuffer();
  for (final ch in word.toLowerCase().split('')) {
    out.write(_foldChars[ch] ?? ch);
  }
  return out.toString();
}

// Strips plural and case endings of the five languages until none is left,
// so each form of a word lands on one stem: onions, onion -> onio;
// Kartoffeln -> kartoffel; uien, ui -> ui; tomates, tomate -> tomat.
String _stem(String word) {
  if (word.length > 5 && word.endsWith('ies')) {
    return '${word.substring(0, word.length - 3)}y';
  }
  var w = word;
  outer:
  while (true) {
    for (final end in const ['en', 'es', 'er', 'e', 'n', 's', 'x']) {
      if (w.endsWith(end) && w.length - end.length >= 2) {
        w = w.substring(0, w.length - end.length);
        continue outer;
      }
    }
    return w;
  }
}
