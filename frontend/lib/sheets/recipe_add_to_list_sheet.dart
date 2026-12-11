import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/list_models.dart';
import '../models/recipe_models.dart';
import '../utils/cook_mode.dart';
import '../utils/grocery_merge.dart';
import '../utils/recipe_ingredient_sections.dart';
import '../providers/grocery_provider.dart';
import '../providers/group_provider.dart';
import '../providers/list_provider.dart';
import '../providers/recipe_provider.dart';
import '../repositories/list_repository.dart';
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

import '../widgets/app_toast.dart';

class RecipeAddToListSheet extends ConsumerStatefulWidget {
  final String recipeId;
  final String recipeTitle;
  final int defaultServings;

  /// The ingredients the opener already shows (the recipe screen); fetched
  /// when null or empty.
  final List<RecipeIngredient>? ingredients;

  const RecipeAddToListSheet({
    super.key,
    required this.recipeId,
    required this.recipeTitle,
    required this.defaultServings,
    this.ingredients,
  });

  static Future<void> show(
    BuildContext context, {
    required String recipeId,
    required String recipeTitle,
    required int defaultServings,
    List<RecipeIngredient>? ingredients,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    return showAppBottomSheet(
      context: context,
      title: l10n.sheetRecipeAddToListTitle,
      body: RecipeAddToListSheet(
        recipeId: recipeId,
        recipeTitle: recipeTitle,
        defaultServings: defaultServings,
        ingredients: ingredients,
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

  bool get _isBusy => _isSubmitting || _isSubmittingMissing;

  @override
  void initState() {
    super.initState();
    _servings = widget.defaultServings;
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

      setState(() {
        _ingredients.addAll(ingredients);
        _selectedIngredientIds.addAll(ingredients.map((i) => i.id));
        _lists.addAll(lists);
        _selectedListId = recipeTargetListId(lists, lastUsed: lastUsed);
        _isLoading = false;
      });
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
    setState(() {
      _ingredients
        ..clear()
        ..addAll(fresh);
      _selectedIngredientIds
        ..clear()
        ..addAll(fresh.map((i) => i.id).where((id) => !unticked.contains(id)));
    });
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
    try {
      // Added locally and queued, like typing the items in by hand, with
      // the server's scaling and note. Each ingredient is linked to the
      // household's grocery item and tops up the open line that is the same
      // thing, its amount converted into that line's unit.
      final listRepo = await ref.read(listRepositoryProvider.future);
      final scale =
          widget.defaultServings > 0 ? _servings / widget.defaultServings : 1.0;
      final lines = [
        for (final item in await listRepo.getItemsByListOnce(_selectedListId!))
          if (!item.checked) GroceryLine.of(item),
      ];
      final link = await _groceryLinker(lines);
      for (final ing in _ingredients) {
        if (!_selectedIngredientIds.contains(ing.id)) continue;
        final name = _ingredientName(ing);
        if (name.isEmpty) continue;
        await _addIngredient(listRepo, lines, ing, scale, await link(name));
      }
      _rememberList();
      if (mounted) {
        Navigator.of(context).pop();
        final l10n = AppLocalizations.of(context)!;
        AppToast.success(context,
            l10n.sheetRecipeAddToListAdded(_selectedIngredientIds.length));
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

  /// Adds only the ingredients not already on the target list, as the same
  /// grocery item or under the same name; servings and selection don't apply
  /// here. Handy when you already have some of the ingredients.
  Future<void> _submitMissing() async {
    if (_selectedListId == null) return;

    setState(() => _isSubmittingMissing = true);
    try {
      // Diffed against the local copy of the list, which also holds items
      // added offline that the server has not seen yet.
      final listRepo = await ref.read(listRepositoryProvider.future);
      final items = await listRepo.getItemsByListOnce(_selectedListId!);
      final present = [for (final item in items) GroceryLine.of(item)];
      final lines = [
        for (final item in items)
          if (!item.checked) GroceryLine.of(item),
      ];
      final link = await _groceryLinker(present);
      var added = 0;
      for (final ing in _ingredients) {
        final name = _ingredientName(ing);
        if (name.isEmpty) continue;
        final canonicalItemId = await link(name);
        if (sameGroceryLine(present,
                name: name, canonicalItemId: canonicalItemId) !=
            null) {
          continue;
        }
        await _addIngredient(listRepo, lines, ing, 1.0, canonicalItemId);
        added++;
      }
      _rememberList();
      if (mounted) {
        Navigator.of(context).pop();
        final l10n = AppLocalizations.of(context)!;
        AppToast.success(context, l10n.recipeAddMissingAdded(added));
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

  void _rememberList() {
    final groupId = _groupId;
    final listId = _selectedListId;
    if (groupId == null || listId == null) return;
    SharedPreferences.getInstance()
        .then((p) => p.setString(_lastListPref(groupId), listId));
  }

  static String _ingredientName(RecipeIngredient ing) =>
      ing.name.trim().isNotEmpty ? ing.name.trim() : ing.rawText.trim();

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

  /// Adds [ing] onto the open [lines] of the target list: onto the line that
  /// is the same thing when the amounts add up, else as a line of its own
  /// that later ingredients can top up.
  Future<void> _addIngredient(
    ListRepository listRepo,
    List<GroceryLine> lines,
    RecipeIngredient ing,
    double scale,
    String? canonicalItemId,
  ) async {
    final measured = ing.quantity > 0;
    // No parsable amount counts as one portion, as on the server.
    final amount = measured ? ing.quantity * scale : scale;
    final add = planGroceryAdd(
      lines,
      name: _ingredientName(ing),
      amount: (amount * 100).roundToDouble() / 100,
      unit: ing.unit,
      canonicalItemId: canonicalItemId,
      measured: measured,
    );
    if (add == null) return;
    final item = await listRepo.addItemAmountOfflineFirst(
      _selectedListId!,
      name: add.name,
      amount: add.amount,
      unit: add.unit,
      canonicalItemId: add.canonicalItemId,
      // The server's wording for the same action, so items look alike
      // whichever path added them. A line the person already had keeps
      // their note.
      note: add.into == null
          ? AppLocalizations.of(context)!
              .recipeAddToListNoteFrom(widget.recipeTitle)
          : '',
    );
    if (add.into == null) lines.add(GroceryLine.of(item));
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
        Text(l10n.recipeDetailIngredients, style: textTheme.titleSmall),
        const SizedBox(height: MitlistSpacing.sm),
        if (_ingredients.isEmpty)
          AppEmptyState(
            title: l10n.recipeAddToListNoIngredients,
            description: l10n.recipeAddToListNoIngredientsDesc,
          )
        else
          ..._ingredients.map((ing) {
            final isSelected = _selectedIngredientIds.contains(ing.id);
            final scaleFactor = widget.defaultServings > 0
                ? _servings / widget.defaultServings
                : 1.0;
            final qtyText = ing.quantity > 0
                ? '${formatScaledQuantity(ing.quantity, scaleFactor)} ${ing.unit}'
                    .trim()
                : ing.unit.isNotEmpty
                    ? ing.unit
                    : '';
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
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            displayIngredientName(
                                ing.name.isNotEmpty ? ing.name : ing.rawText),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        Text(
                          qtyText.trim(),
                          style: MitlistTypography.labelXSmall(),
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
              onPressed:
                  _selectedListId != null && !_isBusy ? _submitMissing : null,
            ),
          ),
        ],
      ],
    );
  }
}
