/// What a planned meal is: a recipe to cook, leftovers (of a recipe, or of
/// nothing in particular) or eating out. Each may carry a short [note].
///
/// Only a [RecipeMeal] is cooked, so only it adds ingredients to a list and
/// counts as having had the recipe; leftovers name the recipe they reuse just
/// to show it.
sealed class MealEntry {
  const MealEntry();

  /// The kind as the API spells it.
  String get kind;

  /// The recipe this meal names, if any: the one cooked, or the one whose
  /// leftovers are eaten.
  String? get recipeId;

  /// A short line a person added ("at Mira's"); null when there is none.
  String? get note;

  /// [note] gone or changed, the rest the same.
  MealEntry withNote(String? note);

  /// The longest note the server keeps.
  static const maxNoteLength = 200;

  static const _recipe = 'recipe';
  static const _leftovers = 'leftovers';
  static const _out = 'out';

  /// Reads the `kind`, `recipe_id` and `note` of a meal-plan row. A row
  /// without `kind` is from a server that predates it: a recipe meal.
  /// Throws [FormatException] for a kind this app does not know or a recipe
  /// meal without its recipe.
  factory MealEntry.fromJson(Map<String, dynamic> json) {
    final recipeId = json['recipe_id'] as String?;
    final rawNote = (json['note'] as String?)?.trim();
    final note = rawNote == null || rawNote.isEmpty ? null : rawNote;
    switch (json['kind'] as String? ?? _recipe) {
      case _recipe:
        if (recipeId == null) {
          throw const FormatException('a recipe meal without its recipe');
        }
        return RecipeMeal(recipeId, note: note);
      case _leftovers:
        return Leftovers(recipeId: recipeId, note: note);
      case _out:
        return EatingOut(note: note);
      case final other:
        throw FormatException('unknown meal kind', other);
    }
  }

  /// The fields of a create request, or of a change that sets the whole
  /// entry. A plain recipe meal writes only `recipe_id`, the shape every
  /// server takes; anything else writes `kind` (and `note`), which only a
  /// server reporting `meal_plan_entries` accepts.
  Map<String, dynamic> toRequestJson() => {
        if (this is! RecipeMeal || note != null) 'kind': kind,
        if (recipeId != null) 'recipe_id': recipeId,
        if (note != null) 'note': note,
      };

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'recipe_id': recipeId,
        if (note != null) 'note': note,
      };
}

final class RecipeMeal extends MealEntry {
  @override
  final String recipeId;
  @override
  final String? note;

  const RecipeMeal(this.recipeId, {this.note});

  @override
  String get kind => MealEntry._recipe;

  @override
  RecipeMeal withNote(String? note) => RecipeMeal(recipeId, note: note);

  @override
  bool operator ==(Object other) =>
      other is RecipeMeal && other.recipeId == recipeId && other.note == note;

  @override
  int get hashCode => Object.hash(kind, recipeId, note);
}

final class Leftovers extends MealEntry {
  @override
  final String? recipeId;
  @override
  final String? note;

  const Leftovers({this.recipeId, this.note});

  @override
  String get kind => MealEntry._leftovers;

  @override
  Leftovers withNote(String? note) => Leftovers(recipeId: recipeId, note: note);

  @override
  bool operator ==(Object other) =>
      other is Leftovers && other.recipeId == recipeId && other.note == note;

  @override
  int get hashCode => Object.hash(kind, recipeId, note);
}

final class EatingOut extends MealEntry {
  @override
  final String? note;

  const EatingOut({this.note});

  @override
  String get kind => MealEntry._out;

  @override
  String? get recipeId => null;

  @override
  EatingOut withNote(String? note) => EatingOut(note: note);

  @override
  bool operator ==(Object other) => other is EatingOut && other.note == note;

  @override
  int get hashCode => Object.hash(kind, note);
}

class MealPlan {
  final String id;
  final String groupId;
  final DateTime date;
  final String slot;
  final MealEntry entry;
  final int servings;
  final String? cookUserId;
  final DateTime createdAt;
  final DateTime updatedAt;

  const MealPlan({
    required this.id,
    required this.groupId,
    required this.date,
    required this.slot,
    required this.entry,
    required this.servings,
    this.cookUserId,
    required this.createdAt,
    required this.updatedAt,
  });

  /// The recipe this meal cooks: null for leftovers and eating out, which
  /// add nothing to a list and are not had again.
  String? get cookedRecipeId => switch (entry) {
        RecipeMeal(:final recipeId) => recipeId,
        _ => null,
      };

  factory MealPlan.fromJson(Map<String, dynamic> json) => MealPlan(
        id: json['id'] as String,
        groupId: json['group_id'] as String,
        date: DateTime.parse(json['date'] as String),
        slot: json['slot'] as String? ?? 'dinner',
        entry: MealEntry.fromJson(json),
        servings: json['servings'] as int? ?? 1,
        cookUserId: json['cook_user_id'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
        updatedAt: DateTime.parse(json['updated_at'] as String),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'group_id': groupId,
        'date': date.toIso8601String().split('T')[0],
        'slot': slot,
        ...entry.toJson(),
        'servings': servings,
        if (cookUserId != null) 'cook_user_id': cookUserId,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };
}

class CreateMealPlanRequest {
  final String groupId;
  final String date;
  final String slot;
  final MealEntry entry;
  final int servings;
  final String? cookUserId;

  const CreateMealPlanRequest({
    required this.groupId,
    required this.date,
    this.slot = 'dinner',
    required this.entry,
    this.servings = 1,
    this.cookUserId,
  });

  Map<String, dynamic> toJson() => {
        'group_id': groupId,
        'date': date,
        'slot': slot,
        ...entry.toRequestJson(),
        'servings': servings,
        if (cookUserId != null) 'cook_user_id': cookUserId,
      };
}

class UpdateMealPlanRequest {
  final String? date;
  final String? slot;

  /// A plain change of recipe, the shape every server takes.
  final String? recipeId;

  /// What the meal is, set as a whole (kind, recipe and note); only a server
  /// reporting `meal_plan_entries` takes it. See [UpdateMealPlanRequest.entry].
  final MealEntry? entry;
  final int? servings;
  final String? cookUserId;

  const UpdateMealPlanRequest({
    this.date,
    this.slot,
    this.recipeId,
    this.servings,
    this.cookUserId,
  }) : entry = null;

  /// Makes [current] the meal [next]: a recipe meal becoming another recipe
  /// with no note on either side is a plain recipe change; anything else
  /// sets the whole entry.
  factory UpdateMealPlanRequest.entry(MealEntry current, MealEntry next,
      {int? servings}) {
    if (current is RecipeMeal &&
        current.note == null &&
        next is RecipeMeal &&
        next.note == null) {
      return UpdateMealPlanRequest(recipeId: next.recipeId, servings: servings);
    }
    return UpdateMealPlanRequest._entry(next, servings: servings);
  }

  const UpdateMealPlanRequest._entry(MealEntry this.entry, {this.servings})
      : date = null,
        slot = null,
        recipeId = null,
        cookUserId = null;

  Map<String, dynamic> toJson() {
    final m = <String, dynamic>{};
    if (date != null) m['date'] = date;
    if (slot != null) m['slot'] = slot;
    if (recipeId != null) m['recipe_id'] = recipeId;
    if (entry case final entry?) m.addAll(entry.toEntryPatchJson());
    if (servings != null) m['servings'] = servings;
    if (cookUserId != null) m['cook_user_id'] = cookUserId;
    return m;
  }
}

extension on MealEntry {
  /// A change that sets the whole entry always names its kind: the server
  /// clears what such a change leaves out.
  Map<String, dynamic> toEntryPatchJson() => {
        'kind': kind,
        if (recipeId != null) 'recipe_id': recipeId,
        if (note != null) 'note': note,
      };
}

/// Whether a queued meal-plan request body needs a server that takes kinds
/// (`meal_plan_entries`): it names a kind or a note.
bool mealRequestNeedsEntries(Map<String, dynamic> body) =>
    body.containsKey('kind') || body.containsKey('note');
