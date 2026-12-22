import 'dart:convert';

String _normalizeJsonForApi(String value, {String emptyFallback = '{}'}) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return emptyFallback;

  // If it already looks like JSON, validate it so we don't send invalid JSON
  // into json/jsonb columns.
  if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
    try {
      jsonDecode(trimmed);
      return trimmed;
    } catch (_) {
      // fall through to wrapping as safe JSON
    }
  }

  // For freeform user-entered text, store it as valid JSON.
  return jsonEncode({'text': trimmed});
}

/// A picture's address, or null for none: the server says `""` for that.
String? _link(Object? value) =>
    value is String && value.trim().isNotEmpty ? value : null;

/// Recipe visibility values, mirroring the backend's models.Recipe constants.
class RecipeVisibility {
  const RecipeVisibility._();

  /// Owner-only, plus anyone holding an explicit share.
  static const String private = 'private';

  /// Readable by every member of the recipe's household.
  static const String household = 'household';
}

/// One entry in the tag filter bar: a tag and how many visible recipes use it.
class RecipeTagCount {
  final String tag;
  final int count;

  const RecipeTagCount({required this.tag, required this.count});

  factory RecipeTagCount.fromJson(Map<String, dynamic> json) => RecipeTagCount(
        tag: json['tag'] as String? ?? '',
        count: json['count'] as int? ?? 0,
      );
}

class Recipe {
  final String id;

  /// Who owns it. Only the owner may edit, share or delete it (the server
  /// refuses anyone else); see [canChange]. Null when unknown: a copy saved
  /// on the device, or one made here that has not synced.
  final String? userId;
  final String title;
  final String description;
  final String descriptionShort;
  final String author;
  final double ratingValue;
  final int ratingCount;
  final String nutritionJson;
  final String videoUrl;
  final String equipmentJson;
  final String sourceUrl;
  final int prepTime;
  final int cookTime;

  /// The whole time in minutes as the source gave it, 0 when unknown. Not
  /// [prepTime] plus [cookTime]: many pages give only a total.
  final int totalTime;
  final int servings;
  final String? imageUrl;
  final List<String> imageOptions;
  final List<String> tags;

  /// 'private' or 'household'. There is no server-wide public state — see
  /// backend migration 000058.
  final String visibility;

  /// The household this recipe is shared with, or null when private.
  final String? groupId;

  final DateTime createdAt;
  final DateTime updatedAt;

  /// How often the household cooked it and when last (plans/064). Null when
  /// not known: an older server, a read naming no household, or a copy
  /// read back from the device cache.
  final int? cookCount;
  final DateTime? lastCookedAt;

  /// Whether housemates can actually see this. False for a household recipe
  /// whose group was deleted, which the server reports as visibility
  /// 'household' with no group.
  bool get isSharedWithHousehold =>
      visibility == RecipeVisibility.household && groupId != null;

  /// Whether [personId] may edit, share or delete it. With the owner or the
  /// person unknown it is offered, and the server has the last word.
  bool canChange(String? personId) =>
      userId == null || personId == null || userId == personId;

  const Recipe({
    required this.id,
    this.userId,
    required this.title,
    required this.description,
    this.descriptionShort = '',
    this.author = '',
    this.ratingValue = 0,
    this.ratingCount = 0,
    this.nutritionJson = '',
    this.videoUrl = '',
    this.equipmentJson = '',
    this.sourceUrl = '',
    required this.prepTime,
    required this.cookTime,
    this.totalTime = 0,
    required this.servings,
    this.imageUrl,
    this.imageOptions = const [],
    this.tags = const [],
    this.visibility = RecipeVisibility.private,
    this.groupId,
    required this.createdAt,
    required this.updatedAt,
    this.cookCount,
    this.lastCookedAt,
  });

  /// The time a person plans around: the source's total, else prep plus cook.
  int get totalMinutes => totalTime > 0 ? totalTime : prepTime + cookTime;

  factory Recipe.fromJson(Map<String, dynamic> json) => Recipe(
        id: json['id'] as String,
        userId: json['user_id'] as String?,
        title: json['title'] as String,
        description: json['description'] as String? ?? '',
        descriptionShort: json['description_short'] as String? ?? '',
        author: json['author'] as String? ?? '',
        ratingValue: (json['rating_value'] as num?)?.toDouble() ?? 0,
        ratingCount: json['rating_count'] as int? ?? 0,
        nutritionJson: json['nutrition_json'] as String? ?? '',
        videoUrl: json['video_url'] as String? ?? '',
        equipmentJson: json['equipment_json'] as String? ?? '',
        sourceUrl: json['source_url'] as String? ?? '',
        prepTime: json['prep_time'] as int? ?? 0,
        cookTime: json['cook_time'] as int? ?? 0,
        totalTime: json['total_time'] as int? ?? 0,
        servings: json['servings'] as int? ?? 1,
        imageUrl: _link(json['image_url']),
        imageOptions: (json['image_options'] is List)
            ? (json['image_options'] as List).whereType<String>().toList()
            : const [],
        tags: (json['tags'] is List)
            ? (json['tags'] as List).whereType<String>().toList()
            : const [],
        visibility: json['visibility'] as String? ?? RecipeVisibility.private,
        groupId: json['group_id'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
        updatedAt: DateTime.parse(json['updated_at'] as String),
        cookCount: json['cook_count'] as int?,
        lastCookedAt:
            DateTime.tryParse(json['last_cooked_at'] as String? ?? ''),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        if (userId != null) 'user_id': userId,
        'title': title,
        'description': description,
        'description_short': descriptionShort,
        'author': author,
        'rating_value': ratingValue,
        'rating_count': ratingCount,
        'nutrition_json': nutritionJson,
        'video_url': videoUrl,
        'equipment_json': equipmentJson,
        'source_url': sourceUrl,
        'prep_time': prepTime,
        'cook_time': cookTime,
        'total_time': totalTime,
        'servings': servings,
        'image_url': imageUrl,
        'image_options': imageOptions,
        'tags': tags,
        'visibility': visibility,
        'group_id': groupId,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        if (cookCount != null) 'cook_count': cookCount,
        if (lastCookedAt != null)
          'last_cooked_at': lastCookedAt!.toIso8601String(),
      };
}

/// One time the household cooked a recipe (plans/064). [id] is made on the
/// device that recorded it, so a replay of the same cook stays one cook.
class RecipeCook {
  final String id;
  final String groupId;
  final String recipeId;

  /// Who cooked; null once that account is gone.
  final String? userId;
  final DateTime cookedAt;
  final int? servings;

  /// The planned meal this was, if any.
  final String? mealPlanId;

  const RecipeCook({
    required this.id,
    required this.groupId,
    required this.recipeId,
    this.userId,
    required this.cookedAt,
    this.servings,
    this.mealPlanId,
  });

  factory RecipeCook.fromJson(Map<String, dynamic> json) => RecipeCook(
        id: json['id'] as String,
        groupId: json['group_id'] as String,
        recipeId: json['recipe_id'] as String,
        userId: json['user_id'] as String?,
        cookedAt: DateTime.parse(json['cooked_at'] as String),
        servings: json['servings'] as int?,
        mealPlanId: json['meal_plan_id'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'group_id': groupId,
        'recipe_id': recipeId,
        if (userId != null) 'user_id': userId,
        'cooked_at': cookedAt.toUtc().toIso8601String(),
        if (servings != null) 'servings': servings,
        if (mealPlanId != null) 'meal_plan_id': mealPlanId,
      };
}

class RecipeStep {
  final String id;
  final String recipeId;
  final String name;
  final String description;
  final int position;

  const RecipeStep({
    required this.id,
    required this.recipeId,
    this.name = '',
    required this.description,
    this.position = 0,
  });

  factory RecipeStep.fromJson(Map<String, dynamic> json) => RecipeStep(
        id: json['id'] as String,
        recipeId: json['recipe_id'] as String,
        name: json['name'] as String? ?? '',
        description: json['description'] as String? ?? '',
        position: json['position'] as int? ?? 0,
      );
}

class RecipeCollection {
  final String id;

  /// Who owns it. Only the owner may edit, share or delete it (the server
  /// refuses anyone else); see [canChange]. Null when unknown: a copy saved
  /// on the device, or one made here that has not synced.
  final String? userId;
  final String name;
  final int? recipeCount;

  /// The household this cookbook is shared with, or null when it is personal.
  final String? groupId;
  final DateTime createdAt;

  const RecipeCollection({
    required this.id,
    this.userId,
    required this.name,
    this.recipeCount,
    this.groupId,
    required this.createdAt,
  });

  bool get isSharedWithHousehold => groupId != null;

  /// Whether [personId] may edit, share or delete it. With the owner or the
  /// person unknown it is offered, and the server has the last word.
  bool canChange(String? personId) =>
      userId == null || personId == null || userId == personId;

  factory RecipeCollection.fromJson(Map<String, dynamic> json) =>
      RecipeCollection(
        id: json['id'] as String,
        userId: json['user_id'] as String?,
        name: json['name'] as String,
        recipeCount: json['recipe_count'] as int?,
        groupId: json['group_id'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}

class CreateIngredientRequest {
  final String name;
  final String quantity;
  final String unit;
  final String rawText;

  /// The preparation or remark after the name ("finely chopped").
  final String note;

  /// The group heading the line sits under ("For the sauce").
  final String section;
  const CreateIngredientRequest({
    this.name = '',
    this.quantity = '',
    this.unit = '',
    this.rawText = '',
    this.note = '',
    this.section = '',
  });

  /// The line as the import read it.
  factory CreateIngredientRequest.fromClip(RecipeClipIngredient clip) =>
      CreateIngredientRequest(
        name: clip.name.isNotEmpty ? clip.name : clip.rawText,
        quantity: _formatClipQuantity(clip.quantity),
        unit: clip.unit,
        rawText: clip.rawText,
        note: clip.note,
        section: clip.section,
      );

  /// A saved ingredient as it is, for an edit that keeps it.
  factory CreateIngredientRequest.fromSaved(RecipeIngredient saved) =>
      CreateIngredientRequest(
        name: saved.name,
        quantity: _formatClipQuantity(saved.quantity),
        unit: saved.unit,
        rawText: saved.rawText,
        note: saved.note,
        section: saved.section,
      );

  static String _formatClipQuantity(double quantity) {
    if (quantity <= 0) return '';
    if (quantity == quantity.roundToDouble()) {
      return quantity.toInt().toString();
    }
    return quantity.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '');
  }

  /// Leaves out an empty [note] and [section], so a hand-typed recipe never
  /// sends a field a server from before plans/062 refuses.
  Map<String, dynamic> toJson() => {
        'name': name,
        'quantity': quantity,
        'unit': unit,
        'raw_text': rawText,
        if (note.isNotEmpty) 'note': note,
        if (section.isNotEmpty) 'section': section,
      };
}

class CreateStepRequest {
  final String name;
  final String description;
  const CreateStepRequest({this.name = '', required this.description});
  Map<String, dynamic> toJson() => {
        'name': name,
        'description': description,
      };
}

class CreateRecipeRequest {
  final String title;
  final String description;
  final String descriptionShort;
  final String author;
  final double ratingValue;
  final int ratingCount;
  final String nutritionJson;
  final String videoUrl;
  final String equipmentJson;
  final String sourceUrl;
  final int prepTime;
  final int cookTime;
  final int totalTime;
  final int servings;
  final String? imageUrl;
  final List<String> imageOptions;
  final List<String> tags;
  final String visibility;
  final String? groupId;
  final List<CreateIngredientRequest> ingredients;
  final List<CreateStepRequest> steps;
  const CreateRecipeRequest({
    required this.title,
    this.description = '',
    this.descriptionShort = '',
    this.author = '',
    this.ratingValue = 0,
    this.ratingCount = 0,
    this.nutritionJson = '{}',
    this.videoUrl = '',
    this.equipmentJson = '{}',
    this.sourceUrl = '',
    this.prepTime = 0,
    this.cookTime = 0,
    this.totalTime = 0,
    this.servings = 1,
    this.imageUrl,
    this.imageOptions = const [],
    this.tags = const [],
    this.visibility = RecipeVisibility.private,
    this.groupId,
    this.ingredients = const [],
    this.steps = const [],
  });
  Map<String, dynamic> toJson() => {
        'title': title,
        'description': description,
        'description_short': descriptionShort,
        'author': author,
        'rating_value': ratingValue,
        'rating_count': ratingCount,
        'nutrition_json': _normalizeJsonForApi(nutritionJson),
        'video_url': videoUrl,
        'equipment_json': _normalizeJsonForApi(equipmentJson),
        'source_url': sourceUrl,
        'prep_time': prepTime,
        'cook_time': cookTime,
        if (totalTime > 0) 'total_time': totalTime,
        'servings': servings,
        'image_url': imageUrl,
        'image_options': imageOptions,
        'tags': tags,
        'visibility': visibility,
        if (groupId != null) 'group_id': groupId,
        'ingredients': ingredients.map((i) => i.toJson()).toList(),
        'steps': steps.map((s) => s.toJson()).toList(),
      };
}

class UpdateRecipeRequest {
  final String? title;
  final String? description;
  final String? descriptionShort;
  final String? author;
  final double? ratingValue;
  final int? ratingCount;
  final String? nutritionJson;
  final String? videoUrl;
  final String? equipmentJson;
  final String? sourceUrl;
  final int? prepTime;
  final int? cookTime;
  final int? servings;
  final String? imageUrl;
  final List<String>? imageOptions;
  final List<String>? tags;
  final String? visibility;
  final String? groupId;

  /// When set, replace the recipe's ingredients / steps, in this order (an
  /// empty list clears them). Null leaves them as they are.
  final List<CreateIngredientRequest>? ingredients;
  final List<CreateStepRequest>? steps;

  const UpdateRecipeRequest({
    this.title,
    this.description,
    this.descriptionShort,
    this.author,
    this.ratingValue,
    this.ratingCount,
    this.nutritionJson,
    this.videoUrl,
    this.equipmentJson,
    this.sourceUrl,
    this.prepTime,
    this.cookTime,
    this.servings,
    this.imageUrl,
    this.imageOptions,
    this.tags,
    this.visibility,
    this.groupId,
    this.ingredients,
    this.steps,
  });

  /// Nothing to send: the edit changed nothing.
  bool get isEmpty => toJson().isEmpty;

  Map<String, dynamic> toJson() {
    final m = <String, dynamic>{};
    if (title != null) m['title'] = title;
    if (description != null) m['description'] = description;
    if (descriptionShort != null) m['description_short'] = descriptionShort;
    if (author != null) m['author'] = author;
    if (ratingValue != null) m['rating_value'] = ratingValue;
    if (ratingCount != null) m['rating_count'] = ratingCount;
    if (nutritionJson != null) {
      m['nutrition_json'] = _normalizeJsonForApi(nutritionJson!);
    }
    if (videoUrl != null) m['video_url'] = videoUrl;
    if (equipmentJson != null) {
      m['equipment_json'] = _normalizeJsonForApi(equipmentJson!);
    }
    if (sourceUrl != null) m['source_url'] = sourceUrl;
    if (prepTime != null) m['prep_time'] = prepTime;
    if (cookTime != null) m['cook_time'] = cookTime;
    if (servings != null) m['servings'] = servings;
    if (imageUrl != null) m['image_url'] = imageUrl;
    if (imageOptions != null) m['image_options'] = imageOptions;
    if (tags != null) m['tags'] = tags;
    if (visibility != null) m['visibility'] = visibility;
    if (groupId != null) m['group_id'] = groupId;
    if (ingredients != null) {
      m['ingredients'] = [for (final i in ingredients!) i.toJson()];
    }
    if (steps != null) m['steps'] = [for (final s in steps!) s.toJson()];
    return m;
  }
}

class CreateCollectionRequest {
  final String name;

  /// Shares the cookbook with a household; null keeps it personal.
  final String? groupId;
  const CreateCollectionRequest({required this.name, this.groupId});
  Map<String, dynamic> toJson() => {
        'name': name,
        if (groupId != null) 'group_id': groupId,
      };
}

class UpdateCollectionRequest {
  final String? name;

  /// Shares the cookbook with a household. Shared is an explicit state on the
  /// server, so unsharing goes through [makePrivate] rather than a null id.
  final String? groupId;
  final bool makePrivate;
  const UpdateCollectionRequest({
    this.name,
    this.groupId,
    this.makePrivate = false,
  });
  Map<String, dynamic> toJson() => {
        if (name != null) 'name': name,
        if (groupId != null) 'group_id': groupId,
        if (makePrivate) 'make_private': true,
      };
}

class AddRecipeToCollectionRequest {
  final String recipeId;
  const AddRecipeToCollectionRequest({required this.recipeId});
  Map<String, dynamic> toJson() => {'recipe_id': recipeId};
}

class RecipeClipIngredient {
  final String rawText;
  final String name;
  final double quantity;
  final String unit;
  final String note;
  final String section;
  const RecipeClipIngredient({
    required this.rawText,
    this.name = '',
    this.quantity = 0,
    this.unit = '',
    this.note = '',
    this.section = '',
  });

  factory RecipeClipIngredient.fromJson(Map<String, dynamic> json) =>
      RecipeClipIngredient(
        rawText: json['raw_text'] as String? ?? '',
        name: json['name'] as String? ?? '',
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        unit: json['unit'] as String? ?? '',
        note: (json['note'] as String? ?? '').trim(),
        section: (json['section'] as String? ?? '').trim(),
      );
}

class RecipeClipResponse {
  final String title;
  final String sourceUrl;
  final String description;
  final String author;
  final double ratingValue;
  final int ratingCount;
  final Map<String, dynamic>? nutrition;
  final String videoUrl;
  final List<String> equipment;
  final String instructionsMd;
  final int? prepTimeMinutes;
  final int? cookTimeMinutes;
  final int? totalTimeMinutes;

  /// The page's yield as written ("4 Portionen", "Serves 4").
  final String? servings;

  /// How many servings [servings] names ("Serves 4" is 4), from the server;
  /// null from a server older than that field. Read [servingCount].
  final int? servingsCount;
  final List<RecipeClipIngredient> ingredients;
  final String? imageUrl;
  final List<String> imageOptions;
  final List<String> tags;

  const RecipeClipResponse({
    required this.title,
    required this.sourceUrl,
    this.description = '',
    this.author = '',
    this.ratingValue = 0,
    this.ratingCount = 0,
    this.nutrition,
    this.videoUrl = '',
    this.equipment = const [],
    required this.instructionsMd,
    required this.prepTimeMinutes,
    required this.cookTimeMinutes,
    this.totalTimeMinutes,
    required this.servings,
    this.servingsCount,
    required this.ingredients,
    required this.imageUrl,
    required this.imageOptions,
    required this.tags,
  });

  /// The servings to save: [servingsCount], else the first whole number in
  /// [servings] ("4 servings"); null when neither names one.
  int? get servingCount {
    final count = servingsCount;
    if (count != null && count > 0) return count;
    final match = RegExp(r'\d+').firstMatch(servings ?? '');
    final parsed = match == null ? null : int.tryParse(match.group(0)!);
    return parsed != null && parsed > 0 ? parsed : null;
  }

  factory RecipeClipResponse.fromJson(Map<String, dynamic> json) {
    final ing = json['ingredients'];
    return RecipeClipResponse(
      // Empty for a page without one: the app names it in the reader's
      // language.
      title: json['title'] as String? ?? '',
      sourceUrl: json['source_url'] as String? ?? '',
      description: json['description'] as String? ?? '',
      author: json['author'] as String? ?? '',
      ratingValue: (json['rating_value'] as num?)?.toDouble() ?? 0,
      ratingCount: json['rating_count'] as int? ?? 0,
      nutrition: json['nutrition'] as Map<String, dynamic>?,
      videoUrl: json['video_url'] as String? ?? '',
      equipment: (json['equipment'] is List)
          ? (json['equipment'] as List).whereType<String>().toList()
          : const [],
      instructionsMd: json['instructions_md'] as String? ?? '',
      prepTimeMinutes: json['prep_time_minutes'] as int?,
      cookTimeMinutes: json['cook_time_minutes'] as int?,
      totalTimeMinutes: json['total_time_minutes'] as int?,
      servings: json['servings'] as String?,
      servingsCount: (json['servings_count'] as num?)?.toInt(),
      ingredients: (ing is List)
          ? ing
              .whereType<Map>()
              .map((e) =>
                  RecipeClipIngredient.fromJson(e.cast<String, dynamic>()))
              .toList()
          : const [],
      imageUrl: _link(json['image_url']),
      imageOptions: (json['image_options'] is List)
          ? (json['image_options'] as List).whereType<String>().toList()
          : const [],
      tags: (json['tags'] is List)
          ? (json['tags'] as List).whereType<String>().toList()
          : const [],
    );
  }
}

class RecipeIngredient {
  final String id;
  final String recipeId;
  final String name;

  /// The amount, or the low end of a range ("2-3 tbsp" is 2).
  final double quantity;

  /// The high end of a range ("2-3 tbsp" is 3), null for one amount. Read
  /// from the server's `quantity_max`; a server that does not send it gives
  /// one amount.
  final double? quantityMax;
  final String unit;
  final String rawText;

  /// The preparation or remark after the name ("finely chopped"). Shown, never
  /// added to a list or scaled.
  final String note;

  /// The group heading the line sits under ("For the sauce"), '' for none.
  final String section;
  final int position;

  const RecipeIngredient({
    required this.id,
    required this.recipeId,
    required this.name,
    this.quantity = 0,
    this.quantityMax,
    this.unit = '',
    this.rawText = '',
    this.note = '',
    this.section = '',
    this.position = 0,
  });

  /// What goes on a shopping list: the top of a range, so there is enough.
  double get listQuantity => quantityMax ?? quantity;

  factory RecipeIngredient.fromJson(Map<String, dynamic> json) {
    final quantity = _parseQuantity(json['quantity']);
    final max = _parseQuantity(json['quantity_max']);
    return RecipeIngredient(
      id: json['id'] as String,
      recipeId: json['recipe_id'] as String,
      name: json['name'] as String? ?? '',
      quantity: quantity,
      quantityMax: quantity > 0 && max > quantity ? max : null,
      unit: json['unit'] as String? ?? '',
      rawText: json['raw_text'] as String? ?? '',
      note: json['note'] as String? ?? '',
      section: json['section'] as String? ?? '',
      position: json['position'] as int? ?? 0,
    );
  }

  static double _parseQuantity(dynamic raw) {
    if (raw == null) return 0;
    if (raw is num) return raw.toDouble();
    if (raw is String) {
      if (raw.isEmpty) return 0;
      final n = double.tryParse(raw);
      if (n != null) return n;
      final slash = raw.indexOf('/');
      if (slash > 0) {
        final num = double.tryParse(raw.substring(0, slash).trim());
        final den = double.tryParse(raw.substring(slash + 1).trim());
        if (num != null && den != null && den != 0) return num / den;
      }
    }
    return 0;
  }
}

/// A recipe opened through a share link.
///
/// The server strips owner id, household and visibility before sending this,
/// so a recipient sees the cooking content and nothing about where the recipe
/// lives in the sharer's library.
class SharedRecipe {
  final Recipe recipe;
  final List<RecipeIngredient> ingredients;
  final List<RecipeStep> steps;

  const SharedRecipe({
    required this.recipe,
    this.ingredients = const [],
    this.steps = const [],
  });

  factory SharedRecipe.fromJson(Map<String, dynamic> json) => SharedRecipe(
        recipe:
            Recipe.fromJson((json['recipe'] as Map).cast<String, dynamic>()),
        ingredients: (json['ingredients'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => RecipeIngredient.fromJson(e.cast<String, dynamic>()))
            .toList(),
        steps: (json['steps'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => RecipeStep.fromJson(e.cast<String, dynamic>()))
            .toList(),
      );
}

/// The result of asking the server for a recipe's share link.
class RecipeShareLink {
  final String token;
  final String url;

  const RecipeShareLink({required this.token, required this.url});

  factory RecipeShareLink.fromJson(Map<String, dynamic> json) =>
      RecipeShareLink(
        token: json['token'] as String? ?? '',
        url: json['url'] as String? ?? '',
      );
}
