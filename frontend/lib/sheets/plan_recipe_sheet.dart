import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/meal_plan_models.dart';
import '../models/recipe_models.dart';
import '../providers/group_provider.dart';
import '../providers/meal_plan_provider.dart';
import '../providers/recipe_provider.dart';
import '../repositories/meal_plan_repository.dart';
import '../router.dart' show currentGroupIdProvider;
import '../theme/spacing.dart';
import '../utils/active_group_context.dart';
import '../utils/meal_entry_label.dart';
import '../utils/calendar_days.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_icon.dart';
import '../widgets/app_toast.dart';

/// Plans a recipe for dinner from its own page: the next seven days, each
/// with the dinner already planned for it, and a tap on a free day plans
/// this recipe there at [servings]. Works offline like the meal plan.
class PlanRecipeSheet extends ConsumerStatefulWidget {
  const PlanRecipeSheet({
    super.key,
    required this.recipe,
    required this.servings,
  });

  final Recipe recipe;
  final int servings;

  /// Opens the sheet; once a day is planned, says so with Undo.
  static Future<void> show(
    BuildContext context, {
    required Recipe recipe,
    required int servings,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final container = ProviderScope.containerOf(context, listen: false);
    final plan = await showAppBottomSheet<MealPlan>(
      context: context,
      title: l10n.recipePlanForDinner,
      body: PlanRecipeSheet(recipe: recipe, servings: servings),
    );
    if (plan == null || !context.mounted) return;
    final day = DateFormat.MMMEd(l10n.localeName).format(plan.date);
    AppToast.undo(
      context,
      message: l10n.recipePlannedFor(day),
      onUndo: () async {
        try {
          final repo = await container.read(mealPlanRepositoryProvider.future);
          await repo.deleteOfflineFirst(plan);
          _refreshMeals(container, plan.groupId);
        } catch (_) {
          if (context.mounted) {
            AppToast.error(context, l10n.mealPlanCouldNotRemove);
          }
        }
      },
    );
  }

  @override
  ConsumerState<PlanRecipeSheet> createState() => _PlanRecipeSheetState();
}

/// Home's tonight card and the Kitchen tab's count read their own copies.
void _refreshMeals(ProviderContainer container, String groupId) {
  container
    ..invalidate(todayMealPlansProvider(groupId))
    ..invalidate(weekMealPlansSummaryProvider(groupId));
}

class _PlanRecipeSheetState extends ConsumerState<PlanRecipeSheet> {
  static const _days = 7;

  late final DateTime _today;
  String? _groupId;
  bool _isLoading = true;
  bool _isSaving = false;

  /// Each day's planned dinner, by day ('yyyy-MM-dd').
  final Map<String, MealPlan> _dinners = {};

  /// Planned recipes' titles, by recipe id.
  final Map<String, String> _titles = {};

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _today = DateTime(now.year, now.month, now.day);
    _titles[widget.recipe.id] = widget.recipe.title;
    _load();
  }

  Future<void> _load() async {
    try {
      final groups = await ref.read(cachedGroupsProvider.future);
      _groupId = resolveActiveGroupId(groups, ref.read(currentGroupIdProvider));
    } catch (_) {
      _groupId = null;
    }
    final groupId = _groupId;
    if (groupId == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }
    final from = MealPlanRepository.day(_today);
    final to = MealPlanRepository.day(addDays(_today, _days - 1));
    try {
      final repo = await ref.read(mealPlanRepositoryProvider.future);
      final saved = await repo.getCached(groupId, from: from, to: to);
      if (saved != null) await _show(saved);
      await _show(await repo.load(groupId, from: from, to: to));
    } catch (_) {
      // Offline with nothing saved: every day reads as free, as the meal
      // plan does.
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _show(List<MealPlan> plans) async {
    final dinners = <String, MealPlan>{
      for (final p in plans.reversed)
        if (p.slot == 'dinner') MealPlanRepository.day(p.date): p,
    };
    final recipes = await ref.read(recipeRepositoryProvider.future);
    for (final id
        in dinners.values.map((p) => p.entry.recipeId).nonNulls.toSet()) {
      if (_titles.containsKey(id)) continue;
      final title = (await recipes.getRecipeOnce(id))?.title;
      if (title != null && title.isNotEmpty) _titles[id] = title;
    }
    if (!mounted) return;
    setState(() {
      _dinners
        ..clear()
        ..addAll(dinners);
      _isLoading = false;
    });
  }

  Future<void> _plan(DateTime day) async {
    final groupId = _groupId;
    if (groupId == null || _isSaving) return;
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _isSaving = true);
    try {
      // Queued and shown at once everywhere; the outbox sends it.
      final repo = await ref.read(mealPlanRepositoryProvider.future);
      final plan = await repo.createOfflineFirst(
        CreateMealPlanRequest(
          groupId: groupId,
          date: MealPlanRepository.day(day),
          slot: 'dinner',
          entry: RecipeMeal(widget.recipe.id),
          servings: widget.servings,
        ),
        recipeTitle: widget.recipe.title,
      );
      _refreshMeals(container, groupId);
      if (mounted) Navigator.of(context).pop(plan);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppToast.error(
          context, AppLocalizations.of(context)!.mealPlanCouldNotAdd);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final hairline = Divider(
      height: 1,
      thickness: 1,
      color: Theme.of(context).colorScheme.outlineVariant,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < _days; i++) ...[
          if (i > 0) hairline,
          _DayRow(
            name: switch (i) {
              0 => l10n.calendarToday,
              1 => l10n.calendarTomorrow,
              _ => DateFormat.EEEE(l10n.localeName).format(addDays(_today, i)),
            },
            date: DateFormat.MMMd(l10n.localeName).format(addDays(_today, i)),
            planned: switch (
                _dinners[MealPlanRepository.day(addDays(_today, i))]) {
              null => null,
              final p => mealTitle(p.entry, _titles[p.entry.recipeId], l10n) ??
                  l10n.recipePlanDinnerPlanned,
            },
            // The week is there from the first frame; what is planned
            // fills in, in rows of the same height.
            known: !_isLoading,
            onTap: _isLoading || _isSaving || _groupId == null
                ? null
                : () => _plan(addDays(_today, i)),
          ),
        ],
      ],
    );
  }
}

/// One day: its name and date, and the dinner planned for it, if any. A
/// free day is a button that plans the recipe there.
class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.name,
    required this.date,
    required this.planned,
    required this.known,
    required this.onTap,
  });

  final String name;
  final String date;

  /// The planned dinner's title; null when the day is free.
  final String? planned;

  /// Whether the day's dinner has been read yet.
  final bool known;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final free = planned == null;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: MitlistSpacing.space14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (planned != null)
                    Text(
                      planned!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                ],
              ),
            ),
            const SizedBox(width: MitlistSpacing.sm),
            Text(
              date,
              maxLines: 1,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            if (free && known) ...[
              const SizedBox(width: MitlistSpacing.sm),
              AppIcon(name: 'plus', size: 18, color: muted),
            ],
          ],
        ),
      ),
    );
    if (!free) return MergeSemantics(child: row);
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: l10n.recipePlanOn('$name, $date'),
      excludeSemantics: true,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}
