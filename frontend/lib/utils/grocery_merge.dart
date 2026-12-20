import '../models/list_models.dart';
import 'recipe_units.dart';

/// A line on a shopping list, as merging sees it: what it is and the unit
/// its amount is counted in.
class GroceryLine {
  const GroceryLine({
    required this.name,
    this.unit = '',
    this.canonicalItemId,
  });

  GroceryLine.of(ListItem item)
      : name = item.name,
        unit = item.unit,
        canonicalItemId = item.canonicalItemId;

  final String name;
  final String unit;

  /// The household's grocery item this line is, when it is linked.
  final String? canonicalItemId;
}

/// Where one ingredient goes on a list. [into] is the index of the line it
/// tops up, and then [name] and [unit] are that line's own, with [amount]
/// converted into its unit; null [into] is a new line.
class GroceryAdd {
  const GroceryAdd({
    required this.name,
    required this.unit,
    required this.amount,
    this.canonicalItemId,
    this.into,
  });

  final String name;
  final String unit;
  final double amount;
  final String? canonicalItemId;
  final int? into;
}

/// The index of the line in [lines] that is the same thing as an
/// ingredient: the same grocery item, else the same name. Units are not
/// compared.
int? sameGroceryLine(
  List<GroceryLine> lines, {
  required String name,
  String? canonicalItemId,
}) =>
    _sameThing(lines, name: name, canonicalItemId: canonicalItemId).firstOrNull;

/// How a person adds an ingredient to a list that holds [lines]: onto the
/// line that is the same thing when the amounts add up (500 g onto 1 kg of
/// flour makes 1.5 kg; a teaspoon onto tablespoons; a count onto a count),
/// else as a line of its own rather than a wrong sum. An ingredient with no
/// amount of its own ([measured] false) or a loose one (a pinch, a sprig)
/// that matches a line it cannot add to is already covered: null.
GroceryAdd? planGroceryAdd(
  List<GroceryLine> lines, {
  required String name,
  required double amount,
  String unit = '',
  String? canonicalItemId,
  bool measured = true,
}) {
  final same =
      _sameThing(lines, name: name, canonicalItemId: canonicalItemId).toList();
  for (final i in same) {
    final line = lines[i];
    final converted = convertUnitAmount(amount, from: unit, to: line.unit);
    if (converted == null) continue;
    final rounded = (converted * 1000).roundToDouble() / 1000;
    // Too little to show in the line's unit: the line already covers it.
    if (rounded <= 0) return null;
    return GroceryAdd(
      name: line.name,
      unit: line.unit,
      amount: rounded,
      canonicalItemId: line.canonicalItemId ?? canonicalItemId,
      into: i,
    );
  }
  if (same.isNotEmpty &&
      (!measured || (ingredientUnit(unit)?.loose ?? false))) {
    return null;
  }
  return GroceryAdd(
    name: name,
    unit: unit,
    amount: amount,
    canonicalItemId: canonicalItemId,
  );
}

/// Lines that are the same grocery item first, then lines of the same name.
Iterable<int> _sameThing(
  List<GroceryLine> lines, {
  required String name,
  String? canonicalItemId,
}) sync* {
  if (canonicalItemId != null) {
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].canonicalItemId == canonicalItemId) yield i;
    }
  }
  final key = groceryNameKey(name);
  for (var i = 0; i < lines.length; i++) {
    final id = lines[i].canonicalItemId;
    if ((canonicalItemId == null || id != canonicalItemId) &&
        groceryNameKey(lines[i].name) == key) {
      yield i;
    }
  }
}

/// A name as the server compares list items: lower case, runs of space as
/// one.
String groceryNameKey(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// One ingredient line of a planned meal as the recipe writes it: [quantity]
/// 0 for none ("salt"), with the household's grocery item when linked.
class MealIngredient {
  const MealIngredient({
    required this.name,
    this.quantity = 0,
    this.unit = '',
    this.canonicalItemId,
  });

  final String name;
  final double quantity;
  final String unit;
  final String? canonicalItemId;
}

/// A meal on the plan: its day, its recipe's title, how far the recipe is
/// scaled (planned over recipe servings), and its ingredients, null when
/// they could not be read on this device.
class PlannedMeal {
  const PlannedMeal({
    required this.date,
    required this.title,
    required this.ingredients,
    this.scale = 1,
    this.id,
  });

  final DateTime date;
  final String title;
  final double scale;
  final List<MealIngredient>? ingredients;

  /// The planned meal's id, when the meal is on the plan: the lines it adds
  /// say they are for it ([ListLine.forMealPlanId], plans/072 threads).
  final String? id;
}

/// A line the plan puts on a list. [amount] is null for a thing with no
/// amount ("garlic" with nothing before it); it goes on the list bare.
/// [into] is the index of the open line it tops up, and then [name] and
/// [unit] are that line's. [alsoNeeded] are amounts the recipes ask for in
/// units that do not add up with [unit] (200 g next to 1.5 cups of rice),
/// written into the line's note rather than as a second line.
class ListLine {
  const ListLine({
    required this.name,
    this.unit = '',
    this.amount,
    this.canonicalItemId,
    this.into,
    this.alsoNeeded = const [],
    this.forMealPlanId,
  });

  final String name;
  final String unit;
  final double? amount;
  final String? canonicalItemId;
  final int? into;
  final List<(double, String)> alsoNeeded;

  /// The planned meal the line is for (plans/072 threads): the earliest meal
  /// from [now]'s day on that needs it, the one the shop has to be in for
  /// first. A line two meals share is for the first; a later meal reads
  /// lines for earlier meals too ([mealLinesAllTicked]). Null when no meal
  /// with an id needs it.
  final String? forMealPlanId;
}

/// Why a line is left off as "Probably have".
sealed class ProbablyHaveReason {
  const ProbablyHaveReason();
}

/// The household bought it on [on], within [kProbablyHaveWindow].
class BoughtRecently extends ProbablyHaveReason {
  const BoughtRecently(this.on);
  final DateTime on;
}

/// Salt, pepper, oil or sugar with no amount: in the cupboard.
class PantryStaple extends ProbablyHaveReason {
  const PantryStaple();
}

class ProbablyHave {
  const ProbablyHave(this.line, this.reason, {this.learned = false});
  final ListLine line;
  final ProbablyHaveReason reason;

  /// A staple the household added anyway before: it starts ticked, and
  /// leaving it off unlearns that.
  final bool learned;
}

/// What adding a plan to a list does: [toAdd] goes on it, [alreadyOnList]
/// names the open lines that already cover something, [probablyHave] is
/// left off unless the person adds it anyway, and [skippedRecipes] are the
/// titles whose ingredients could not be read.
class ListPlan {
  const ListPlan({
    this.toAdd = const [],
    this.alreadyOnList = const [],
    this.probablyHave = const [],
    this.skippedRecipes = const [],
    this.covering = const {},
  });

  final List<ListLine> toAdd;
  final List<String> alreadyOnList;

  /// Open lines (by index into the `open` lines given) that already cover
  /// what a meal needs, with the earliest such meal: the line is for that
  /// meal too (plans/072 threads), and the writer links it when it is for
  /// nothing yet.
  final Map<int, String> covering;
  final List<ProbablyHave> probablyHave;
  final List<String> skippedRecipes;

  /// The [probablyHave] lines that start ticked: staples the household
  /// buys after all.
  Set<int> get learned => {
        for (final (i, p) in probablyHave.indexed)
          if (p.learned) i,
      };

  /// Nothing to add, nothing found on the list, nothing to offer.
  bool get isEmpty =>
      toAdd.isEmpty && alreadyOnList.isEmpty && probablyHave.isEmpty;
}

/// How far back a purchase makes a line "Probably have".
const kProbablyHaveWindow = Duration(days: 3);

/// The list [meals] make from [now]'s day on, merged with the [open] lines
/// of the list they go into.
///
/// Ingredients merge by grocery item, else by name ([sameGroceryLine]):
/// amounts add up when their units do (a can and a half of tomatoes), an
/// amount in a unit that does not (grams next to cups) goes into the
/// line's note, and a thing with no amount is covered by any line of it.
/// Counts round up to whole things (2.5 eggs is 3). Against the open
/// lines, an amount tops up the line when the units add up; otherwise the
/// line is already there and stays as it is. A new line bought within
/// [kProbablyHaveWindow] ([purchases], by grocery item) or a pantry staple
/// with no amount is "Probably have", the staples the household buys after
/// all ([buysStaples], [stapleLessonKey]) starting ticked; water never goes
/// on a list.
ListPlan planList({
  required List<PlannedMeal> meals,
  required List<GroceryLine> open,
  required DateTime now,
  List<({String canonicalItemId, DateTime at})> purchases = const [],
  Set<String> buysStaples = const {},
}) {
  final today = DateTime(now.year, now.month, now.day);
  final skipped = <String>[];
  final drafts = <_Draft>[];
  for (final meal in meals) {
    // The meal's own day: a date read as UTC midnight is still that day.
    final day = DateTime(meal.date.year, meal.date.month, meal.date.day);
    if (day.isBefore(today)) continue;
    final ingredients = meal.ingredients;
    if (ingredients == null) {
      if (!skipped.contains(meal.title)) skipped.add(meal.title);
      continue;
    }
    for (final ing in ingredients) {
      final name = ing.name.trim();
      if (name.isEmpty || isWater(name)) continue;
      final unit = ing.unit.trim();
      final bare = ing.quantity <= 0 || (ingredientUnit(unit)?.loose ?? false);
      _mergeDraft(
        drafts,
        name: name,
        canonicalItemId: ing.canonicalItemId,
        amount: bare ? null : ing.quantity * meal.scale,
        unit: bare ? '' : unit,
        mealId: meal.id,
        day: day,
      );
    }
  }

  final bought = <String, DateTime>{};
  final since = now.subtract(kProbablyHaveWindow);
  for (final p in purchases) {
    if (p.at.isBefore(since)) continue;
    final seen = bought[p.canonicalItemId];
    if (seen == null || p.at.isAfter(seen)) bought[p.canonicalItemId] = p.at;
  }

  final toAdd = <ListLine>[];
  final already = <String>[];
  final probablyHave = <ProbablyHave>[];
  final covering = <int, (String, DateTime)>{};
  void alreadyThere(int i, _Draft d) {
    if (!already.contains(open[i].name)) already.add(open[i].name);
    final meal = d.mealId;
    if (meal == null) return;
    final had = covering[i];
    if (had == null || d.day.isBefore(had.$2)) covering[i] = (meal, d.day);
  }

  for (final d in drafts) {
    final same =
        _sameThing(open, name: d.name, canonicalItemId: d.canonicalItemId)
            .toList();
    if (same.isNotEmpty) {
      final amount = d.amount;
      final into = amount == null
          ? null
          : same
              .where((i) =>
                  convertUnitAmount(amount, from: d.unit, to: open[i].unit) !=
                  null)
              .firstOrNull;
      if (amount == null || into == null) {
        alreadyThere(same.first, d);
        continue;
      }
      final line = open[into];
      final topUp = roundListAmount(
          convertUnitAmount(amount, from: d.unit, to: line.unit)!, line.unit);
      if (topUp <= 0) {
        alreadyThere(into, d);
        continue;
      }
      toAdd.add(ListLine(
        name: line.name,
        unit: line.unit,
        amount: topUp,
        canonicalItemId: line.canonicalItemId ?? d.canonicalItemId,
        into: into,
        forMealPlanId: d.mealId,
      ));
      continue;
    }
    final line = ListLine(
      name: d.name,
      unit: d.unit,
      amount: d.amount == null ? null : roundListAmount(d.amount!, d.unit),
      canonicalItemId: d.canonicalItemId,
      alsoNeeded: [
        for (final (amount, unit) in d.alsoNeeded)
          (roundListAmount(amount, unit), unit),
      ],
      forMealPlanId: d.mealId,
    );
    final boughtOn = bought[d.canonicalItemId];
    final reason = boughtOn != null
        ? BoughtRecently(boughtOn)
        : d.amount == null && isPantryStaple(d.name)
            ? const PantryStaple()
            : null;
    if (reason == null) {
      toAdd.add(line);
    } else {
      probablyHave.add(ProbablyHave(line, reason,
          learned: reason is PantryStaple &&
              buysStaple(buysStaples, d.name, d.canonicalItemId)));
    }
  }
  return ListPlan(
    toAdd: toAdd,
    alreadyOnList: already,
    probablyHave: probablyHave,
    skippedRecipes: skipped,
    covering: {for (final e in covering.entries) e.key: e.value.$1},
  );
}

/// An amount as a list shows it: whole things rounded up (1.5 eggs is 2,
/// half a can is a can), anything measured to two decimals.
double roundListAmount(double amount, String unit) {
  final kind =
      unit.trim().isEmpty ? UnitKind.count : ingredientUnit(unit)?.kind;
  if (kind == UnitKind.count) return (amount - 1e-9).ceilToDouble();
  return (amount * 100).roundToDouble() / 100;
}

/// One thing on the plan while it is being merged.
class _Draft {
  _Draft(this.name, this.unit, this.amount, this.canonicalItemId, this.mealId,
      this.day);

  final String name;
  String unit;
  double? amount;
  String? canonicalItemId;

  /// The earliest meal that needs this thing, and its day.
  String? mealId;
  DateTime day;
  final alsoNeeded = <(double, String)>[];

  GroceryLine get line =>
      GroceryLine(name: name, unit: unit, canonicalItemId: canonicalItemId);
}

void _mergeDraft(
  List<_Draft> drafts, {
  required String name,
  required String? canonicalItemId,
  required double? amount,
  required String unit,
  required String? mealId,
  required DateTime day,
}) {
  final same = _sameThing([for (final d in drafts) d.line],
          name: name, canonicalItemId: canonicalItemId)
      .toList();
  if (same.isEmpty) {
    drafts.add(_Draft(name, unit, amount, canonicalItemId, mealId, day));
    return;
  }
  final first = drafts[same.first];
  first.canonicalItemId ??= canonicalItemId;
  // The line is for the earliest meal that needs it (meals may come in any
  // order).
  for (final i in same) {
    final d = drafts[i];
    if (mealId != null && (d.mealId == null || day.isBefore(d.day))) {
      d
        ..mealId = mealId
        ..day = day;
    }
  }
  if (amount == null) return;
  for (final i in same) {
    final d = drafts[i];
    final had = d.amount;
    if (had == null) {
      d
        ..amount = amount
        ..unit = unit;
      return;
    }
    final converted = convertUnitAmount(amount, from: unit, to: d.unit);
    if (converted != null) {
      d.amount = had + converted;
      return;
    }
  }
  for (final (i, (had, hadUnit)) in first.alsoNeeded.indexed) {
    final converted = convertUnitAmount(amount, from: unit, to: hadUnit);
    if (converted != null) {
      first.alsoNeeded[i] = (had + converted, hadUnit);
      return;
    }
  }
  first.alsoNeeded.add((amount, unit));
}

/// What a household's lesson about a staple is kept under: its grocery item
/// when it is linked, else its name without remarks ("Salz nach Geschmack"
/// is "salz").
String stapleLessonKey(String name, String? canonicalItemId) =>
    canonicalItemId != null
        ? 'id:$canonicalItemId'
        : 'name:${_stapleKey(name)}';

/// Every key a lesson about this staple could be kept under.
List<String> stapleLessonKeys(String name, String? canonicalItemId) => [
      'name:${_stapleKey(name)}',
      if (canonicalItemId != null) 'id:$canonicalItemId',
    ];

/// Whether [lessons] say the household buys this staple after all.
bool buysStaple(Set<String> lessons, String name, String? canonicalItemId) =>
    stapleLessonKeys(name, canonicalItemId).any(lessons.contains);

/// Water, in any of the app's languages, hot or cold: never bought.
bool isWater(String name) => _water.contains(_stapleKey(name));

/// Salt, pepper, oil or sugar (or "salt and pepper"), however it is ground
/// or which oil: what a kitchen has unless the recipe asks for an amount.
bool isPantryStaple(String name) {
  final parts = _stapleKey(name)
      .split(_joiners)
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();
  return parts.isNotEmpty && parts.every(_staples.contains);
}

/// A name with its remarks ("to taste", "(optional)") and its describing
/// words ("freshly ground", "extra virgin", "cold") taken off.
String _stapleKey(String name) {
  var key = groceryNameKey(name).replaceAll(RegExp(r'\([^)]*\)'), ' ');
  for (final remark in _remarks) {
    key = key.replaceAll(remark, ' ');
  }
  return key
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !_qualifiers.contains(w))
      .join(' ');
}

final _joiners =
    RegExp(r'\s*(?:,|&|/|\+)\s*|\s+(?:and|or|und|oder|et|ou|y|o|en|of)\s+');

const _remarks = [
  'to taste',
  'as needed',
  'for frying',
  'for greasing',
  'for serving',
  'to serve',
  'to season',
  'for seasoning',
  'optional',
  'nach geschmack',
  'nach belieben',
  'zum braten',
  'zum abschmecken',
  'au goût',
  'selon le goût',
  'pour la cuisson',
  'al gusto',
  'para freír',
  'naar smaak',
  'om te bakken',
];

const _qualifiers = {
  // en
  'freshly', 'ground', 'fine', 'finely', 'coarse', 'sea', 'kosher',
  'table', 'flaky', 'black', 'white', 'extra', 'virgin', 'extra-virgin',
  'cold', 'warm', 'lukewarm', 'boiling', 'tap', 'some', 'a', 'little',
  // de
  'frisch', 'gemahlen', 'gemahlener', 'gemahlenes',
  'schwarzer', 'schwarzen', 'weißer', 'weißen', 'grobes', 'grober',
  'feines', 'feiner', 'kaltes', 'kaltem', 'warmes', 'warmem', 'lauwarmes',
  'lauwarmem', 'kochendes', 'kochendem', 'heißes', 'heißem', 'etwas',
  // fr
  'moulu', 'noir', 'blanc', 'fin', 'gros', 'froide', 'chaude', 'tiède',
  'bouillante', 'fraîchement', 'vierge',
  // es
  'molida', 'negra', 'blanca', 'fina', 'gruesa', 'fría', 'caliente',
  'templada', 'recién', 'virgen',
  // nl
  'gemalen', 'versgemalen', 'zwarte', 'witte', 'fijne', 'grove', 'koud',
  'koude', 'lauw', 'lauwwarm', 'heet', 'kokend',
};

const _staples = {
  'salt',
  'pepper',
  'oil',
  'olive oil',
  'vegetable oil',
  'sunflower oil',
  'canola oil',
  'rapeseed oil',
  'neutral oil',
  'cooking oil',
  'sugar',
  'salz',
  'pfeffer',
  'öl',
  'olivenöl',
  'sonnenblumenöl',
  'rapsöl',
  'pflanzenöl',
  'speiseöl',
  'zucker',
  'sel',
  'poivre',
  'huile',
  "huile d'olive",
  'huile de tournesol',
  'huile végétale',
  'huile neutre',
  'sucre',
  'sal',
  'pimienta',
  'aceite',
  'aceite de oliva',
  'aceite de girasol',
  'aceite vegetal',
  'azúcar',
  'zout',
  'peper',
  'olie',
  'olijfolie',
  'zonnebloemolie',
  'plantaardige olie',
  'suiker',
};

const _water = {'water', 'hot water', 'ice water', 'wasser', 'eau', 'agua'};
