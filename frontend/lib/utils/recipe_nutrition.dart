import 'dart:convert';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/utils/format_number.dart';

enum Nutrient {
  energy('calories'),
  protein('proteinContent'),
  carbs('carbohydrateContent'),
  fat('fatContent'),
  saturated('saturatedFatContent'),
  sugar('sugarContent'),
  fiber('fiberContent'),
  sodium('sodiumContent'),
  cholesterol('cholesterolContent');

  const Nutrient(this.key);

  /// The field's name in a recipe page's data, which is what is stored.
  final String key;

  bool get _inMilligrams => this == sodium || this == cholesterol;
}

/// A recipe's nutrition, per serving. Imported recipes store what the page
/// wrote ("150,8g", "1500 kJ", "1743"); a person's own words are kept as a
/// note. Reading it here gives every recipe, old ones too, the same line in
/// the reader's language.
class RecipeNutrition {
  const RecipeNutrition._(this._values, this._serving, this.note);

  static const empty = RecipeNutrition._({}, '', '');

  final Map<Nutrient, ({double value, String unit})> _values;
  final String _serving;

  /// What a person typed themselves; '' for an imported recipe.
  final String note;

  bool get isEmpty => _values.isEmpty && note.isEmpty;

  static const _noteKey = 'note';

  static String noteJson(String text) => jsonEncode({_noteKey: text});

  static RecipeNutrition parse(String json) {
    if (json.trim().isEmpty) return empty;
    try {
      final decoded = jsonDecode(json);
      if (decoded is Map) return fromMap(decoded);
    } on FormatException {
      // Not JSON: nothing to show.
    }
    return empty;
  }

  static RecipeNutrition fromMap(Map<dynamic, dynamic> map) {
    final note = map[_noteKey]?.toString().trim() ?? '';
    final values = <Nutrient, ({double value, String unit})>{};
    for (final nutrient in Nutrient.values) {
      final written = map[nutrient.key]?.toString() ?? '';
      final read = nutrient == Nutrient.energy
          ? _energy(written)
          : _weight(written, milligrams: nutrient._inMilligrams);
      if (read != null) values[nutrient] = read;
    }
    // Some sites fill every field with 0 when they never worked it out.
    if (values.values.every((v) => v.value == 0)) values.clear();
    return RecipeNutrition._(
        values, map['servingSize']?.toString().trim() ?? '', note);
  }

  static const _number = r'(\d+(?:[.,]\d+)*)';
  static final _kcal =
      RegExp('$_number\\s*(?:k?cal|kalor|calor)', caseSensitive: false);
  static final _kcalFirst =
      RegExp('(?:k?cal\\w*|kalor\\w*)\\W*$_number', caseSensitive: false);
  static final _kj = RegExp('$_number\\s*kj', caseSensitive: false);
  static final _bare = RegExp('^\\D*$_number\\s*\$');
  static final _weightRe =
      RegExp('$_number\\s*([a-zµμ%]*)', caseSensitive: false);

  static ({double value, String unit})? _energy(String s) {
    final kcal = _kcal.firstMatch(s) ?? _kcalFirst.firstMatch(s);
    final match = kcal ?? _kj.firstMatch(s) ?? _bare.firstMatch(s);
    if (match == null) return null;
    var value = _toDouble(match[1]!, thousands: true);
    if (kcal == null && _kj.hasMatch(s)) value /= 4.184;
    return (value: value, unit: 'kcal');
  }

  static ({double value, String unit})? _weight(String s,
      {required bool milligrams}) {
    final match = _weightRe.firstMatch(s);
    if (match == null) return null;
    final word = match[2]!.toLowerCase();
    if (word.startsWith('%')) return null;
    final unit = switch (word) {
      _ when word.startsWith('mg') || word.startsWith('mil') => 'mg',
      _
          when word.startsWith('µ') ||
              word.startsWith('μ') ||
              word.startsWith('mc') ||
              word.startsWith('mic') =>
        'µg',
      _ when word.startsWith('g') => 'g',
      _ => milligrams ? 'mg' : 'g',
    };
    return (value: _toDouble(match[1]!, thousands: unit != 'g'), unit: unit);
  }

  /// "150,8", "1,350" (a thousand where [thousands] makes sense), "1.350,5".
  static double _toDouble(String s, {required bool thousands}) {
    final last = s.lastIndexOf(RegExp('[.,]'));
    if (last < 0) return double.parse(s);
    final whole = s.substring(0, last).replaceAll(RegExp('[.,]'), '');
    final tail = s.substring(last + 1);
    final mixed = s.contains('.') && s.contains(',');
    if (thousands && !mixed && tail.length == 3 && whole != '0') {
      return double.parse('$whole$tail');
    }
    return double.parse('$whole.$tail');
  }

  static final _genericServing = RegExp(
      r'^(?:\d+\s*)?(?:servings?|portions?|portionen|personen|persons?|persona?s?|personnes?|parts?|porci[oó]n(?:es)?|raci[oó]n(?:es)?|porties?|recipe)?$',
      caseSensitive: false);
  static final _per100 =
      RegExp(r'^(?:per\s+)?100\s*(g|ml)\b', caseSensitive: false);

  /// "Nutrition per serving", with what the page calls a serving when it
  /// says more than "1 portion".
  String heading(AppLocalizations l10n) {
    if (_values.isEmpty) return l10n.recipeDetailNutrition;
    final per100 = _per100.firstMatch(_serving);
    if (per100 != null) {
      return l10n.recipeNutritionPer('100\u{a0}${per100[1]!.toLowerCase()}');
    }
    if (_genericServing.hasMatch(_serving) || _serving.length > 24) {
      return l10n.recipeNutritionPerServing;
    }
    return l10n.recipeNutritionPerServingSize(_serving);
  }

  static const _main = [
    Nutrient.energy,
    Nutrient.protein,
    Nutrient.carbs,
    Nutrient.fat,
  ];

  /// "417 kcal · 33 g protein · 10 g carbs · 26 g fat", or the note.
  String mainLine(AppLocalizations l10n) =>
      note.isNotEmpty ? note : _line(l10n, _main);

  /// The rest: "7 g saturated fat · 3 g sugar · 143 mg sodium".
  String moreLine(AppLocalizations l10n) => note.isNotEmpty
      ? ''
      : _line(l10n, Nutrient.values.where((n) => !_main.contains(n)));

  String allInOne(AppLocalizations l10n) =>
      [mainLine(l10n), moreLine(l10n)].where((s) => s.isNotEmpty).join(' · ');

  String _line(AppLocalizations l10n, Iterable<Nutrient> nutrients) => [
        for (final n in nutrients)
          if (_values[n] case final v?) _words(l10n, n, _amount(l10n, v)),
      ].join(' · ');

  static String _amount(
          AppLocalizations l10n, ({double value, String unit}) v) =>
      '${formatDecimal(v.value, maxDecimals: v.value < 10 && v.unit != 'kcal' ? 1 : 0, locale: l10n.localeName)}\u{a0}${v.unit}';

  static String _words(AppLocalizations l10n, Nutrient n, String amount) =>
      switch (n) {
        Nutrient.energy => amount,
        Nutrient.protein => l10n.recipeNutritionProtein(amount),
        Nutrient.carbs => l10n.recipeNutritionCarbs(amount),
        Nutrient.fat => l10n.recipeNutritionFat(amount),
        Nutrient.saturated => l10n.recipeNutritionSaturated(amount),
        Nutrient.sugar => l10n.recipeNutritionSugar(amount),
        Nutrient.fiber => l10n.recipeNutritionFiber(amount),
        Nutrient.sodium => l10n.recipeNutritionSodium(amount),
        Nutrient.cholesterol => l10n.recipeNutritionCholesterol(amount),
      };
}
