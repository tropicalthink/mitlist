import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/list_models.dart';
import '../models/recipe_models.dart';
import '../utils/cook_mode.dart' show cookScale;
import '../utils/grocery_merge.dart';
import '../utils/recipe_ingredient_sections.dart';
import '../utils/recipe_quantity.dart';
import '../utils/recipe_units.dart';
import 'list_plan_review_sheet.dart' show probablyHaveReasonText;
import '../providers/grocery_provider.dart';
import '../providers/group_provider.dart';
import '../providers/list_provider.dart';
import '../providers/recipe_provider.dart';
import '../repositories/list_repository.dart';
import '../repositories/meal_plan_repository.dart'
    show MealPlanRepository, ingredientListName, writeListLines;
import '../services/household_staples.dart';
import '../router.dart' show currentGroupIdProvider;
import '../theme/spacing.dart';
import '../theme/typography.dart';
import '../utils/active_group_context.dart';
import '../utils/friendly_error.dart';
import '../widgets/animated_check_toggle.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_card.dart';
import '../widgets/app_dropdown.dart';
import '../widgets/app_icon.dart';
import '../l10n/app_localizations.dart';
import '../widgets/empty_state.dart';
import '../widgets/item_icon.dart';

import '../widgets/app_toast.dart';

class RecipeAddToListSheet extends ConsumerStatefulWidget {
  final String recipeId;
  final String recipeTitle;

  /// How many the recipe is written for: what its amounts are scaled from.
  final int recipeServings;

  /// The servings the sheet opens at (the recipe page's stepper, a meal
  /// plan's), else [recipeServings].
  final int? servings;

  /// The ingredients the opener already shows (the recipe screen); fetched
  /// when null or empty.
  final List<RecipeIngredient>? ingredients;

  /// The planned meal the recipe page was opened from, when it was: the
  /// lines added are for it (plans/072 threads).
  final String? mealPlanId;

  const RecipeAddToListSheet({
    super.key,
    required this.recipeId,
    required this.recipeTitle,
    required this.recipeServings,
    this.servings,
    this.ingredients,
    this.mealPlanId,
  });

  static Future<void> show(
    BuildContext context, {
    required String recipeId,
    required String recipeTitle,
    required int recipeServings,
    int? servings,
    List<RecipeIngredient>? ingredients,
    String? mealPlanId,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    return showAppBottomSheet(
      context: context,
      title: l10n.sheetRecipeAddToListTitle,
      body: RecipeAddToListSheet(
        recipeId: recipeId,
        recipeTitle: recipeTitle,
        recipeServings: recipeServings,
        servings: servings,
        ingredients: ingredients,
        mealPlanId: mealPlanId,
      ),
    );
  }

  @override
  ConsumerState<RecipeAddToListSheet> createState() =>
      _RecipeAddToListSheetState();
}

/// Which list a recipe's ingredients go to unless the person picks another:
/// the one they used last time while it still exists, else the shopping list
/// with the most on it (the household's groceries, rather than whichever
/// list comes first by name), else the first list.
@visibleForTesting
String? recipeTargetListId(List<ItemList> lists, {String? lastUsed}) {
  if (lists.isEmpty) return null;
  if (lastUsed != null && lists.any((l) => l.id == lastUsed)) return lastUsed;
  final shopping = lists.where((l) => l.type == 'shopping').toList();
  if (shopping.isEmpty) return lists.first.id;
  shopping.sort((a, b) => (b.itemCount ?? 0).compareTo(a.itemCount ?? 0));
  return shopping.first.id;
}

String _lastListPref(String groupId) => 'recipe_add_to_list_last:$groupId';

class _RecipeAddToListSheetState extends ConsumerState<RecipeAddToListSheet> {
  bool _isLoading = true;
  String? _error;
  final List<RecipeIngredient> _ingredients = [];
  final Set<String> _selectedIngredientIds = {};
  int _servings = 2;
  final List<ItemList> _lists = [];
  String? _selectedListId;
  String? _groupId;
  bool _isSubmitting = false;
  bool _isSubmittingMissing = false;

  /// Ingredients left unticked as "Probably have", by id, with why.
  final Map<String, ProbablyHaveReason> _probablyHave = {};

  /// Ingredients the person ticked or unticked themselves.
  final Set<String> _touched = {};

  /// What the household taught about staples ([HouseholdStaples]), and the
  /// "Probably have" staples it buys after all, by id: these start ticked.
  Set<String> _lessons = const {};
  late final _staples = HouseholdStaples(ref.read(learningServiceProvider));
  final Set<String> _learned = {};

  /// The household's grocery item each linked ingredient is, by id.
  final Map<String, String> _canonicalIds = {};

  bool get _isBusy => _isSubmitting || _isSubmittingMissing;

  @override
  void initState() {
    super.initState();
    _servings = (widget.servings ?? widget.recipeServings).clamp(1, 99);
    _load();
  }

  Future<void> _load() async {
    try {
      // Both reads work offline: ingredients come from the recipe repository
      // (cache, or the queued create of a recipe made offline) and lists from
      // the local list cache, which the lists screen keeps current.
      final recipeRepo = await ref.read(recipeRepositoryProvider.future);
      final listRepo = await ref.read(listRepositoryProvider.future);
      var ingredients = widget.ingredients ?? const <RecipeIngredient>[];
      Future<List<RecipeIngredient>>? live;
      if (ingredients.isEmpty) {
        // Last visit's copy paints at once; the live answer replaces it.
        live = recipeRepo.loadIngredients(widget.recipeId)..ignore();
        ingredients =
            (await recipeRepo.loadSavedDetail(widget.recipeId)).ingredients;
        if (ingredients.isEmpty) {
          ingredients = await live;
          live = null;
        }
      }

      final groupId = await _resolveGroupId();
      _groupId = groupId;
      String? lastUsed;
      if (groupId != null) {
        final prefs = await SharedPreferences.getInstance();
        lastUsed = prefs.getString(_lastListPref(groupId));
        _lessons = await _staples.read(groupId);
      }
      List<ItemList> lists = [];
      if (groupId != null) {
        lists = await listRepo.getListsByGroupOnce(groupId);
        if (lists.isEmpty) {
          try {
            await listRepo.refreshLists(groupId);
            lists = await listRepo.getListsByGroupOnce(groupId);
          } catch (_) {
            // Offline with nothing cached: the sheet says there is no list.
          }
        }
        lists = lists
            .where((l) => l.type == 'shopping' || l.type == 'general')
            .toList();
        lists.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      }

      ingredients = _forList(ingredients);
      setState(() {
        _ingredients.addAll(ingredients);
        _selectedIngredientIds.addAll(ingredients.map((i) => i.id).where(
            (id) => !_probablyHave.containsKey(id) || _learned.contains(id)));
        _lists.addAll(lists);
        _selectedListId = recipeTargetListId(lists, lastUsed: lastUsed);
        _isLoading = false;
      });
      unawaited(_linkAndMarkBought());
      if (live != null) unawaited(_takeLive(live));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorMessage(e, AppLocalizations.of(context)!);
        _isLoading = false;
      });
    }
  }

  /// Swaps the saved ingredients for the server's, keeping the person's
  /// unticks. Ingredients new since the last visit start ticked.
  Future<void> _takeLive(Future<List<RecipeIngredient>> live) async {
    final List<RecipeIngredient> fresh;
    try {
      fresh = await live;
    } catch (_) {
      return;
    }
    if (!mounted || _isBusy || fresh.isEmpty) return;
    final unticked = _ingredients
        .map((i) => i.id)
        .where((id) => !_selectedIngredientIds.contains(id))
        .toSet();
    final ingredients = _forList(fresh);
    setState(() {
      _ingredients
        ..clear()
        ..addAll(ingredients);
      _selectedIngredientIds
        ..clear()
        ..addAll(ingredients.map((i) => i.id).where((id) =>
            !unticked.contains(id) &&
            (_touched.contains(id) ||
                !_probablyHave.containsKey(id) ||
                _learned.contains(id))));
    });
    unawaited(_linkAndMarkBought());
  }

  /// The recipe's lines as a list sees them: water never goes on one, and
  /// salt, pepper or oil with no amount start unticked as "Probably have",
  /// unless the household buys them after all.
  List<RecipeIngredient> _forList(List<RecipeIngredient> ingredients) {
    final kept = [
      for (final ing in ingredients)
        if (!isWater(ingredientListName(ing))) ing,
    ];
    for (final ing in kept) {
      final bare =
          ing.quantity <= 0 || (ingredientUnit(ing.unit)?.loose ?? false);
      final name = ingredientListName(ing);
      if (bare && isPantryStaple(name)) {
        _probablyHave[ing.id] = const PantryStaple();
        if (buysStaple(_lessons, name, null)) _learned.add(ing.id);
      }
    }
    return kept;
  }

  /// Links the ingredients to the household's grocery items (their
  /// pictures follow), ticks the staples the household buys after all by
  /// that item, then unticks the ones it bought in the last days; a line
  /// the person already ticked or unticked stays as they left it.
  Future<void> _linkAndMarkBought() async {
    final groupId = _groupId;
    if (groupId == null) return;
    try {
      final link = await _groceryLinker(const []);
      final linked = <String, String>{};
      for (final ing in List.of(_ingredients)) {
        final id = await link(ingredientListName(ing));
        if (id != null) linked[ing.id] = id;
      }
      if (!mounted) return;
      final learned = [
        for (final ing in _ingredients)
          if (_probablyHave[ing.id] is PantryStaple &&
              !_touched.contains(ing.id) &&
              !_learned.contains(ing.id) &&
              buysStaple(_lessons, ingredientListName(ing), linked[ing.id]))
            ing.id,
      ];
      if (linked.isNotEmpty || learned.isNotEmpty) {
        setState(() {
          _canonicalIds.addAll(linked);
          _learned.addAll(learned);
          if (!_isBusy) _selectedIngredientIds.addAll(learned);
        });
      }
      final now = DateTime.now();
      final rows = await ref.read(appDatabaseProvider).getGroupPurchasesSince(
          groupId: groupId, since: now.subtract(kProbablyHaveWindow));
      if (rows.isEmpty) return;
      final bought = <String, DateTime>{};
      for (final row in rows) {
        final id = row.canonicalItemId;
        if (id == null) continue;
        final seen = bought[id];
        if (seen == null || row.purchasedAt.isAfter(seen)) {
          bought[id] = row.purchasedAt;
        }
      }
      final found = <String, DateTime>{};
      for (final ing in List.of(_ingredients)) {
        final at = bought[linked[ing.id]];
        if (at != null && !_touched.contains(ing.id)) found[ing.id] = at;
      }
      if (!mounted || found.isEmpty || _isBusy) return;
      setState(() {
        for (final MapEntry(:key, :value) in found.entries) {
          if (_touched.contains(key)) continue;
          _probablyHave[key] = BoughtRecently(value);
          _selectedIngredientIds.remove(key);
        }
      });
    } catch (_) {
      // Without the history or the catalog every line stays ticked.
    }
  }

  Future<String?> _resolveGroupId() async {
    try {
      final groups = await ref.read(cachedGroupsProvider.future);
      return resolveActiveGroupId(groups, ref.read(currentGroupIdProvider));
    } catch (_) {
      return null;
    }
  }

  Future<void> _submit() async {
    if (_selectedListId == null || _selectedIngredientIds.isEmpty) return;

    setState(() => _isSubmitting = true);
    final note = AppLocalizations.of(context)!
        .recipeAddToListNoteFrom(widget.recipeTitle);
    try {
      // Added locally and queued, like typing the items in by hand. The
      // ticked ingredients are scaled, linked to the household's grocery
      // items and merged with the list's open lines the way the week's
      // list is (planList); what the person ticked goes on even when it is
      // something they probably have.
      final listRepo = await ref.read(listRepositoryProvider.future);
      final scale = _scale;
      final open = [
        for (final item in await listRepo.getItemsByListOnce(_selectedListId!))
          if (!item.checked) GroceryLine.of(item),
      ];
      final plan = await _plan(
        open,
        _ingredients.where((i) => _selectedIngredientIds.contains(i.id)),
        scale: scale,
      );
      final lines = [
        ...plan.toAdd,
        for (final p in plan.probablyHave) p.line,
      ];
      await _write(listRepo, lines, note);
      _rememberList();
      await _learnStaples();
      if (mounted) {
        Navigator.of(context).pop();
        final l10n = AppLocalizations.of(context)!;
        final listName = _listName;
        final already = plan.alreadyOnList.length;
        AppToast.success(
            context,
            already > 0
                ? l10n.listPlanAddedAlready(lines.length, listName, already)
                : l10n.listPlanAdded(lines.length, listName));
      }
    } catch (e) {
      if (mounted) {
        AppToast.error(
            context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  /// Adds only the ticked ingredients the list does not still have to buy,
  /// as the same grocery item or under the same name, for the servings
  /// shown; one ticked off on the last shop is needed again. "Probably have"
  /// lines are not missing.
  Future<void> _submitMissing() async {
    if (_selectedListId == null || _selectedIngredientIds.isEmpty) return;

    setState(() => _isSubmittingMissing = true);
    final note = AppLocalizations.of(context)!
        .recipeAddToListNoteFrom(widget.recipeTitle);
    try {
      // Diffed against the local copy of the list, which also holds items
      // added offline that the server has not seen yet.
      final listRepo = await ref.read(listRepositoryProvider.future);
      final open = [
        for (final item in await listRepo.getItemsByListOnce(_selectedListId!))
          if (!item.checked) GroceryLine.of(item),
      ];
      final plan = await _plan(
        open,
        _ingredients.where((i) => _selectedIngredientIds.contains(i.id)),
        scale: _scale,
      );
      final lines = [
        for (final line in plan.toAdd)
          if (line.into == null) line,
        for (final p in plan.probablyHave)
          if (p.learned) p.line,
      ];
      await _write(listRepo, lines, note);
      _rememberList();
      if (mounted) {
        Navigator.of(context).pop();
        final l10n = AppLocalizations.of(context)!;
        AppToast.success(context, l10n.recipeAddMissingAdded(lines.length));
      }
    } catch (e) {
      if (mounted) {
        AppToast.error(
            context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
      }
    } finally {
      if (mounted) setState(() => _isSubmittingMissing = false);
    }
  }

  /// From the recipe's own servings to the chosen ones.
  double get _scale => cookScale(widget.recipeServings, _servings);

  String get _listName =>
      _lists.firstWhereOrNull((l) => l.id == _selectedListId)?.name ?? '';

  /// What [ingredients] at [scale] add to a list holding [lines].
  Future<ListPlan> _plan(
    List<GroceryLine> lines,
    Iterable<RecipeIngredient> ingredients, {
    required double scale,
  }) async {
    final link = await _groceryLinker(lines);
    final now = DateTime.now();
    return planList(
      meals: [
        PlannedMeal(
          id: switch (widget.mealPlanId) {
            final id? => MealPlanRepository.resolveId(id),
            null => null,
          },
          date: now,
          title: widget.recipeTitle,
          scale: scale,
          ingredients: [
            for (final ing in ingredients)
              if (ingredientListName(ing) case final name when name.isNotEmpty)
                MealIngredient(
                  name: name,
                  quantity: ing.listQuantity,
                  unit: ing.unit,
                  canonicalItemId: await link(name),
                ),
          ],
        ),
      ],
      open: lines,
      now: now,
      buysStaples: _lessons,
    );
  }

  /// A staple ticked is one the household buys after all; a learned one
  /// unticked no longer is.
  Future<void> _learnStaples() async {
    final groupId = _groupId;
    if (groupId == null) return;
    StapleLine staple(RecipeIngredient ing) =>
        (name: ingredientListName(ing), canonicalItemId: _canonicalIds[ing.id]);
    final staples =
        _ingredients.where((i) => _probablyHave[i.id] is PantryStaple);
    await _staples.update(
      groupId,
      bought: [
        for (final ing in staples)
          if (_selectedIngredientIds.contains(ing.id)) staple(ing),
      ],
      leftOff: [
        for (final ing in staples)
          if (_learned.contains(ing.id) &&
              !_selectedIngredientIds.contains(ing.id))
            staple(ing),
      ],
    );
  }

  /// New lines carry the recipe's name in [note]; a line the person
  /// already had keeps theirs.
  Future<void> _write(
          ListRepository listRepo, List<ListLine> lines, String note) =>
      writeListLines(listRepo, _selectedListId!, lines, note: note);

  void _rememberList() {
    final groupId = _groupId;
    final listId = _selectedListId;
    if (groupId == null || listId == null) return;
    SharedPreferences.getInstance()
        .then((p) => p.setString(_lastListPref(groupId), listId));
  }

  /// Links ingredient names to the household's grocery items, with the
  /// grocery catalog ready and [lines]' items as context.
  Future<Future<String?> Function(String name)> _groceryLinker(
      List<GroceryLine> lines) async {
    final groupId = _groupId;
    if (groupId == null) return (_) async => null;
    try {
      await ref.read(grocerySeedProvider.future);
    } catch (_) {
      // Without the catalog only names already on the list match.
    }
    return ref.read(canonicalLinkServiceProvider).batchLinker(
          groupId,
          listContext: lines
              .map((l) => l.canonicalItemId)
              .whereType<String>()
              .toSet()
              .toList(growable: false),
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;

    if (_isLoading) {
      return const SizedBox(
        height: 200,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return AppEmptyState(
        title: l10n.commonFailedToLoad,
        description: _error,
        action: AppButton(
          variant: AppButtonVariant.outline,
          text: l10n.commonRetry,
          onPressed: _load,
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.recipeTitle,
          style: textTheme.titleMedium,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: MitlistSpacing.md),
        AppCard(
          variant: AppCardVariant.outlined,
          padding: AppCardPadding.md,
          child: Row(
            children: [
              Text(l10n.recipeDetailServings,
                  style: Theme.of(context).textTheme.bodyMedium),
              const Spacer(),
              IconButton(
                icon: AppIcon(name: 'minusCircleOutline'),
                tooltip: l10n.cookModeDecreaseServings,
                onPressed:
                    _servings > 1 ? () => setState(() => _servings--) : null,
              ),
              SizedBox(
                width: 48,
                child: Text(
                  '$_servings',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MitlistTypography.figure(
                      color: Theme.of(context).colorScheme.onSurface),
                ),
              ),
              IconButton(
                icon: const AppIcon(name: 'addCircleOutline'),
                tooltip: l10n.cookModeIncreaseServings,
                onPressed:
                    _servings < 99 ? () => setState(() => _servings++) : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: MitlistSpacing.md),
        if (_lists.isEmpty)
          AppEmptyState(
            title: l10n.recipeAddToListNoLists,
            description: l10n.recipeAddToListCreateListFirst,
          )
        else
          AppDropdown<String>(
            label: l10n.recipeAddToListTargetList,
            value: _selectedListId,
            items: _lists
                .map((list) => DropdownMenuItem<String>(
                      value: list.id,
                      child: Text(list.name,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (value) => setState(() => _selectedListId = value),
          ),
        const SizedBox(height: MitlistSpacing.md),
        Semantics(
          header: true,
          child:
              Text(l10n.recipeDetailIngredients, style: textTheme.titleSmall),
        ),
        const SizedBox(height: MitlistSpacing.sm),
        if (_ingredients.isEmpty)
          AppEmptyState(
            title: l10n.recipeAddToListNoIngredients,
            description: l10n.recipeAddToListNoIngredientsDesc,
          )
        else
          ..._ingredients.map((ing) {
            final isSelected = _selectedIngredientIds.contains(ing.id);
            final qtyText = formatAmount(ing.listQuantity, ing.unit,
                scale: _scale, locale: l10n.localeName);
            final name = ing.name.isNotEmpty ? ing.name : ing.rawText;
            return Padding(
              padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
              child: Row(
                children: [
                  AnimatedCheckToggle(
                    value: isSelected,
                    onChanged: _isBusy
                        ? null
                        : (_) {
                            setState(() {
                              _touched.add(ing.id);
                              if (isSelected) {
                                _selectedIngredientIds.remove(ing.id);
                              } else {
                                _selectedIngredientIds.add(ing.id);
                              }
                            });
                          },
                    semanticLabelOn:
                        l10n.recipeAddToListRemoveFromSelection(ing.name),
                    semanticLabelOff:
                        l10n.recipeAddToListAddToSelection(ing.name),
                  ),
                  const SizedBox(width: MitlistSpacing.sm),
                  ItemIcon(
                    canonicalItemId: _canonicalIds[ing.id],
                    name: name,
                  ),
                  const SizedBox(width: MitlistSpacing.xs),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(displayIngredientName(name),
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(
                          qtyText,
                          style: MitlistTypography.labelXSmall(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant),
                        ),
                        if (_probablyHave[ing.id] case final reason?)
                          Text(
                            probablyHaveReasonText(l10n, reason,
                                now: DateTime.now(),
                                locale: Localizations.localeOf(context)
                                    .toLanguageTag()),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: MitlistTypography.labelXSmall(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        const SizedBox(height: MitlistSpacing.lg),
        SizedBox(
          width: double.infinity,
          child: AppButton(
            variant: AppButtonVariant.solid,
            text: l10n.recipeAddToList,
            isLoading: _isSubmitting,
            onPressed: _selectedListId != null &&
                    _selectedIngredientIds.isNotEmpty &&
                    !_isBusy
                ? _submit
                : null,
          ),
        ),
        if (_ingredients.isNotEmpty && _lists.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.sm),
          SizedBox(
            width: double.infinity,
            child: AppButton(
              variant: AppButtonVariant.outline,
              text: l10n.recipeAddOnlyMissing,
              isLoading: _isSubmittingMissing,
              onPressed: _selectedListId != null &&
                      _selectedIngredientIds.isNotEmpty &&
                      !_isBusy
                  ? _submitMissing
                  : null,
            ),
          ),
        ],
      ],
    );
  }
}
