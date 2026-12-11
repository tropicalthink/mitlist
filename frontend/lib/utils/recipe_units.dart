import 'dart:convert';

import 'recipe_units_data.dart';

/// What a unit measures.
enum UnitKind { mass, volume, count, length }

/// One unit of the server's ingredient lexicon
/// (contracts/recipes/units.json).
class IngredientUnit {
  const IngredientUnit({
    required this.code,
    required this.kind,
    required this.factor,
    required this.loose,
  });

  /// The unit in one vocabulary for every language ("tbsp").
  final String code;
  final UnitKind kind;

  /// The unit in grams (mass), millilitres (volume) or pieces (count); 0
  /// when it has no fixed size.
  final double factor;

  /// Stands without a number: a pinch, a sprig, a handful.
  final bool loose;
}

/// The unit [written] names ("EL", "c. à s.", "Esslöffel" are tbsp), or null
/// for a word the lexicon does not know and for no unit at all.
IngredientUnit? ingredientUnit(String written) =>
    _unitsByForm[_unitKey(written)];

/// [amount] of [from] expressed in [to]: 500 g is 0.5 kg, 1 tsp is a third
/// of a tbsp. No unit counts as pieces, so "2" and "1 Stück" add up. Null
/// when the two cannot be added: different kinds (a spoon and grams), or
/// counts of different things (cloves and pieces).
double? convertUnitAmount(
  double amount, {
  required String from,
  required String to,
}) {
  final a = ingredientUnit(from) ?? _bare(from);
  final b = ingredientUnit(to) ?? _bare(to);
  if (a == null || b == null) {
    // A word the lexicon does not know only adds to itself.
    return _unitKey(from) == _unitKey(to) ? amount : null;
  }
  if (a.code == b.code) return amount;
  if (a.kind != b.kind || a.factor <= 0 || b.factor <= 0) return null;
  return amount * a.factor / b.factor;
}

const _piece = IngredientUnit(
    code: 'piece', kind: UnitKind.count, factor: 1, loose: false);

/// No unit written is a count of the thing itself.
IngredientUnit? _bare(String written) =>
    _unitKey(written).isEmpty ? _piece : null;

final Map<String, IngredientUnit> _unitsByForm = () {
  final table = jsonDecode(recipeUnitsJson)['units'] as List;
  final byForm = <String, IngredientUnit>{};
  for (final raw in table.cast<Map<String, dynamic>>()) {
    final unit = IngredientUnit(
      code: raw['code'] as String,
      kind: UnitKind.values.byName(raw['kind'] as String),
      factor: (raw['factor'] as num).toDouble(),
      loose: raw['loose'] as bool? ?? false,
    );
    for (final form in [unit.code, ...(raw['forms'] as List).cast<String>()]) {
      byForm.putIfAbsent(_unitKey(form), () => unit);
    }
  }
  return byForm;
}();

/// A written unit as the lexicon matches it: case-blind, without accents,
/// dots and spaces ("c. à s." = "c.à.s" = "cas"), a glued "(s)" ignored.
String _unitKey(String written) {
  final lower = written.toLowerCase();
  final out = StringBuffer();
  for (final rune in lower.runes) {
    var ch = String.fromCharCode(rune);
    final accent = _accented.indexOf(ch);
    if (accent >= 0) ch = _plain[accent];
    if (_letter.hasMatch(ch)) out.write(ch);
  }
  return out.toString();
}

final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);
const _accented = 'àáâäãåçèéêëìíîïñòóôöõùúûü';
const _plain = 'aaaaaaceeeeiiiinooooouuuu';
