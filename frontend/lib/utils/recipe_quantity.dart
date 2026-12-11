import 'dart:math' as math;

import 'package:intl/intl.dart';

import 'recipe_units.dart';

/// [quantity] of [unit] at [scale] times the recipe, written the way a cook
/// writes it: "⅓ cup", "1½ tbsp", "12,5 g", "1.25 kg", "2 cloves".
///
/// Unscaled, the author's unit stays and only the number is tidied (0.33 cup
/// is ⅓ cup, 0.5 l is "0,5 l" in German). Scaled:
/// - metric amounts are rounded to what a scale shows and move to kg or l at
///   1000 and back to g or ml under 1;
/// - spoons and cups move within one system to the unit that reads cleanly
///   (3 tsp is 1 tbsp; 4 tbsp is ¼ cup, in English only);
/// - counts go to the nearest half, never under a half (a pinch never under
///   one), and the unit word agrees with the number ("1 clove", "2 cloves").
///
/// A line without an amount ("salt to taste") comes back as written: [unit]
/// alone, or empty.
String formatAmount(
  double quantity,
  String unit, {
  double scale = 1,
  required String locale,
}) {
  final written = unit.trim();
  if (quantity <= 0) return written;
  final value = quantity * scale;
  final known = ingredientUnit(written);
  final style = _styleOf(written, known);
  final scaled = (scale - 1).abs() > 1e-9;

  if (!scaled) return _join(_number(value, style, locale), written);

  switch (style) {
    case _Style.metric:
      final (amount, code) = _metric(value, known!);
      final word = code == known.code ? written : code;
      return _join(_decimal(_roundMetric(amount, code), locale), word);
    case _Style.spoon:
      final spoon = _spoon(value, known!, written, locale);
      if (spoon != null) return spoon;
      return _join(
        _number(value, _Style.fraction, locale),
        _agree(written, known, value),
      );
    case _Style.count:
      final floor = known?.loose ?? false ? 1.0 : 0.5;
      final halves = math.max(floor, (value * 2).round() / 2);
      return _join(
        _number(halves, style, locale),
        known == null ? written : _agree(written, known, halves),
      );
    case _Style.fraction:
      final shown = _snap(value, 0.06) ?? value;
      return _join(
        _number(value, style, locale),
        known == null ? written : _agree(written, known, shown),
      );
  }
}

/// How a unit's amounts are written.
enum _Style {
  /// Grams, millilitres: decimals, rounded to what a scale shows.
  metric,

  /// Teaspoons, tablespoons, cups: kitchen fractions, moved between spoons.
  spoon,

  /// Pieces, cloves, cans, a pinch; and no unit at all.
  count,

  /// Ounces, pounds, pints and the like: kitchen fractions.
  fraction,
}

const _metricCodes = {'mg', 'g', 'kg', 'ml', 'cl', 'dl', 'l', 'cm'};
const _spoonCodes = {'tsp', 'tbsp', 'cup'};

_Style _styleOf(String written, IngredientUnit? unit) {
  if (unit == null) return _Style.count;
  if (_metricCodes.contains(unit.code)) return _Style.metric;
  if (_spoonCodes.contains(unit.code)) return _Style.spoon;
  if (unit.kind == UnitKind.count) return _Style.count;
  return _Style.fraction;
}

// ---------------------------------------------------------------------------
// Metric
// ---------------------------------------------------------------------------

/// [value] of [unit] in the metric unit a cook would read it in: kg or l
/// from 1000 g or ml, g or ml under 1 kg or 1 l (or 1 dl, 1 cl).
(double, String) _metric(double value, IngredientUnit unit) {
  if (unit.factor <= 0) return (value, unit.code);
  final base = value * unit.factor; // grams or millilitres
  final big = unit.kind == UnitKind.mass ? 'kg' : 'l';
  final small = unit.kind == UnitKind.mass ? 'g' : 'ml';
  if (base >= 1000) return (base / 1000, big);
  if (value < 1 && unit.factor > 1) return (base, small);
  if (unit.code == 'mg' && base >= 1) return (base, 'g');
  return (value, unit.code);
}

/// What a kitchen scale or jug shows: 2.5 g, 12.5 g, 13 g, 135 g, 1.25 kg.
double _roundMetric(double v, String code) {
  if (code == 'kg' || code == 'l') {
    return v < 10 ? (v * 20).round() / 20 : (v * 2).round() / 2;
  }
  if (v >= 100) return (v / 5).round() * 5.0;
  if (v >= 10) {
    final half = (v * 2).round() / 2;
    return (v - half).abs() < 0.01 ? half : v.roundToDouble();
  }
  if (v >= 1) return (v * 2).round() / 2;
  // Under one: two significant digits (0.25 g of saffron, 0.05 g).
  final digits = (-math.log(v) / math.ln10).ceil() + 1;
  final p = math.pow(10, digits);
  return (v * p).round() / p;
}

// ---------------------------------------------------------------------------
// Spoons and cups
// ---------------------------------------------------------------------------

/// How each language writes the spoon units it moves between. A cup only in
/// English: elsewhere a recipe in tablespoons stays in tablespoons.
const _spoonWords = <String, Map<String, String>>{
  'en': {'cup': 'cup', 'tbsp': 'tbsp', 'tsp': 'tsp'},
  'de': {'tbsp': 'EL', 'tsp': 'TL'},
  'fr': {'tbsp': 'c. à s.', 'tsp': 'c. à c.'},
  'es': {'tbsp': 'cda', 'tsp': 'cdta'},
  'nl': {'tbsp': 'el', 'tsp': 'tl'},
};

/// The language a spoon was written in, from its word.
String? _spoonLanguage(String written, String locale) {
  final key = written.toLowerCase().replaceAll(RegExp(r'[.\s]'), '');
  if (key == 'tl' || key == 'el') {
    return _language(locale) == 'nl' ? 'nl' : 'de';
  }
  for (final MapEntry(key: lang, value: words) in _spoonLanguageWords.entries) {
    if (words.contains(key)) return lang;
  }
  return null;
}

const _spoonLanguageWords = <String, Set<String>>{
  'en': {
    'tsp', 'tsps', 'teaspoon', 'teaspoons', 'tbsp', 'tbsps', 'tbs', 'tbl', //
    'tblsp', 'tablespoon', 'tablespoons', 'cup', 'cups', 'c',
  },
  'de': {'teelöffel', 'esslöffel', 'eßlöffel'},
  'fr': {'càc', 'cac', 'càs', 'cas', 'cuillèreàcafé', 'cuillèreàsoupe'},
  'es': {'cdta', 'cdita', 'cucharadita', 'cucharaditas', 'cda', 'cucharada'},
  'nl': {'theelepel', 'theelepels', 'eetlepel', 'eetlepels'},
};

/// [value] of a spoon or cup in the largest of cup, tbsp, tsp that holds it
/// as a whole number or kitchen fraction: 4½ tsp is 1½ tbsp, 4 tbsp is ¼ cup,
/// ½ tbsp is 1½ tsp. Null when the written word's language is unknown.
String? _spoon(
  double value,
  IngredientUnit unit,
  String written,
  String locale,
) {
  final lang = _spoonLanguage(written, locale);
  final words = lang == null ? null : _spoonWords[lang];
  if (words == null || !words.containsKey(unit.code)) return null;
  final ml = value * unit.factor;
  final ladder = [
    for (final code in const ['cup', 'tbsp', 'tsp'])
      if (words.containsKey(code)) (code, ingredientUnit(code)!.factor),
  ];
  String show(String code, double amount) {
    final word = code == unit.code ? written : words[code]!;
    final agreed = code == unit.code
        ? _agree(word, unit, amount)
        : code == 'cup' && amount > 1
            ? 'cups'
            : word;
    return _join(_fraction(amount), agreed);
  }

  // A unit that holds it cleanly (within 3%): cups from a quarter, spoons
  // from one.
  for (final (code, factor) in ladder) {
    final v = ml / factor;
    final min = code == 'cup' ? 0.25 : (code == ladder.last.$1 ? 0 : 1);
    if (v < min) continue;
    final snapped = _snap(v, v * 0.03);
    if (snapped != null && snapped > 0) return show(code, snapped);
  }
  // Else the largest one it fills, near enough.
  for (final (code, factor) in ladder) {
    final v = ml / factor;
    if (v < 1 && code != ladder.last.$1) continue;
    final snapped = _snap(v, 0.06);
    if (snapped != null && snapped > 0) return show(code, snapped);
    return _join(
      _decimal(_oneDecimal(v), locale),
      code == unit.code ? written : words[code]!,
    );
  }
  return null;
}

// ---------------------------------------------------------------------------
// Numbers
// ---------------------------------------------------------------------------

const _fractions = <(double, String)>[
  (1 / 8, '⅛'),
  (1 / 4, '¼'),
  (1 / 3, '⅓'),
  (1 / 2, '½'),
  (2 / 3, '⅔'),
  (3 / 4, '¾'),
];

/// [v] at the nearest whole number or kitchen fraction, when that is within
/// [tolerance]; else null.
double? _snap(double v, double tolerance) {
  final whole = v.floorToDouble();
  var best = whole;
  for (final candidate in [
    whole,
    for (final (f, _) in _fractions) whole + f,
    whole + 1,
  ]) {
    if ((candidate - v).abs() < (best - v).abs()) best = candidate;
  }
  return (best - v).abs() <= tolerance + 1e-9 ? best : null;
}

/// A whole number or kitchen fraction as text: "2", "⅓", "1½".
String _fraction(double v) {
  final whole = v.floor();
  final part = v - whole;
  for (final (f, glyph) in _fractions) {
    if ((part - f).abs() < 1e-6) return whole == 0 ? glyph : '$whole$glyph';
  }
  return '${v.round()}';
}

/// [v] as its style writes it: metric as a decimal, the rest as a kitchen
/// fraction when one is near, else a decimal.
String _number(double v, _Style style, String locale) {
  if (style == _Style.metric) return _decimal(v, locale);
  final snapped = _snap(v, 0.06);
  if (snapped != null && snapped > 0) return _fraction(snapped);
  return _decimal(v < 1 ? v : _oneDecimal(v), locale);
}

double _oneDecimal(double v) => (v * 10).round() / 10;

/// [v] with the locale's decimal mark and up to two decimals: "12,5".
String _decimal(double v, String locale) {
  final lang = _language(locale);
  final format = NumberFormat(
    '0.##',
    Intl.verifiedLocale(
      lang,
      NumberFormat.localeExists,
      onFailure: (_) => 'en',
    ),
  );
  return format.format(v);
}

String _language(String locale) => locale.split(RegExp('[-_]')).first;

String _join(String amount, String unit) =>
    unit.isEmpty ? amount : '$amount $unit';

// ---------------------------------------------------------------------------
// Plurals
// ---------------------------------------------------------------------------

/// [word] in the number [value] asks for, when the lexicon knows both forms:
/// "1 clove" / "2 cloves", "1 Zehe" / "3 Zehen", "2 pints". Abbreviations
/// and metric units keep the written word ("2 tbsp", "2 Liter", "500 g").
String _agree(String word, IngredientUnit unit, double value) {
  final agrees = switch (unit.code) {
    'dozen' => false, // "2 dozen"
    'cup' || 'pint' || 'quart' || 'gallon' => true,
    'oz' || 'lb' || 'tsp' || 'tbsp' => word.length > 4, // "2 ounces"
    _ => unit.kind == UnitKind.count,
  };
  if (!agrees) return word;
  bool same(String form) => ingredientUnit(form)?.code == unit.code;
  if (value > 1) {
    for (final end in const ['s', 'es', 'n', 'en']) {
      if (same('$word$end')) return '$word$end';
    }
    return word;
  }
  for (final end in const ['es', 's', 'en', 'n']) {
    if (word.length > end.length + 1 && word.toLowerCase().endsWith(end)) {
      final stem = word.substring(0, word.length - end.length);
      if (same(stem)) return stem;
    }
  }
  return word;
}
