import 'dart:async';

import 'package:flutter/material.dart';
import '../widgets/app_tap.dart';
import 'package:intl/intl.dart';

import '../moments/moment_director.dart';
import '../l10n/app_localizations.dart';
import '../theme/spacing.dart';
import '../utils/grocery_merge.dart';
import '../utils/recipe_ingredient_sections.dart';
import '../widgets/animated_check_toggle.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/item_icon.dart';

/// The short review before a week's ingredients go on a list: how many go
/// into which list, how many are already on it, the "Probably have" lines
/// each with a toggle to add it anyway (staples the household buys after
/// all start ticked), and the recipes that could not be read. Pops with the
/// indexes of the "Probably have" lines to add.
class ListPlanReviewSheet extends StatefulWidget {
  const ListPlanReviewSheet({
    super.key,
    required this.plan,
    required this.listName,
    required this.now,
  });

  final ListPlan plan;
  final String listName;
  final DateTime now;

  /// The indexes into [ListPlan.probablyHave] to add anyway, or null when
  /// the person closes the sheet.
  static Future<Set<int>?> show(
    BuildContext context, {
    required ListPlan plan,
    required String listName,
    required DateTime now,
  }) =>
      showAppBottomSheet<Set<int>>(
        context: context,
        title: AppLocalizations.of(context)!.mealPlanShopForWeek,
        body: ListPlanReviewSheet(plan: plan, listName: listName, now: now),
      );

  @override
  State<ListPlanReviewSheet> createState() => _ListPlanReviewSheetState();
}

class _ListPlanReviewSheetState extends State<ListPlanReviewSheet> {
  late final _addAnyway = widget.plan.learned;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final muted = textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final plan = widget.plan;
    final count = plan.toAdd.length + _addAnyway.length;
    String names(Iterable<String> names) =>
        names.map(displayIngredientName).join(', ');

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.listPlanItemsInto(count, widget.listName),
          style: textTheme.titleSmall,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (plan.toAdd.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.xs),
          Text(
            names(plan.toAdd.map((l) => l.name)),
            style: muted,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        if (plan.alreadyOnList.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.md),
          Text(l10n.listPlanAlreadyOn(plan.alreadyOnList.length),
              style: textTheme.bodyMedium),
          const SizedBox(height: MitlistSpacing.xs),
          Text(
            names(plan.alreadyOnList),
            style: muted,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        if (plan.probablyHave.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.md),
          Semantics(
            header: true,
            child: Text(l10n.listPlanProbablyHave, style: textTheme.titleSmall),
          ),
          for (final (i, p) in plan.probablyHave.indexed)
            _ProbablyHaveRow(
              name: displayIngredientName(p.line.name),
              canonicalItemId: p.line.canonicalItemId,
              reason: probablyHaveReasonText(l10n, p.reason,
                  now: widget.now, locale: locale),
              value: _addAnyway.contains(i),
              onChanged: (add) {
                MomentDirector.of(context).touch();
                setState(() {
                  if (add) {
                    _addAnyway.add(i);
                  } else {
                    _addAnyway.remove(i);
                  }
                });
              },
            ),
        ],
        if (plan.skippedRecipes.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.md),
          Text(
            l10n.listPlanSkipped(plan.skippedRecipes.join(', ')),
            style: muted,
          ),
        ],
        const SizedBox(height: MitlistSpacing.lg),
        SizedBox(
          width: double.infinity,
          child: AppButton(
            variant: AppButtonVariant.solid,
            text: l10n.listPlanAddButton(count),
            onPressed: count > 0
                ? () => Navigator.of(context).pop(Set.of(_addAnyway))
                : null,
          ),
        ),
      ],
    );
  }
}

class _ProbablyHaveRow extends StatelessWidget {
  const _ProbablyHaveRow({
    required this.name,
    this.canonicalItemId,
    required this.reason,
    required this.value,
    required this.onChanged,
  });

  final String name;
  final String? canonicalItemId;
  final String reason;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AppTap(
      button: false,
      ink: true,
      checked: value,
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.xs),
        child: Row(
          children: [
            ExcludeFocus(
              child: ExcludeSemantics(
                child: AnimatedCheckToggle(
                  value: value,
                  onChanged: onChanged,
                ),
              ),
            ),
            const SizedBox(width: MitlistSpacing.sm),
            ItemIcon(canonicalItemId: canonicalItemId, name: name),
            const SizedBox(width: MitlistSpacing.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      style: textTheme.bodyMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  Text(
                    reason,
                    style: textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Why a line is "Probably have", as the person reads it: "Bought
/// yesterday", "Bought Tuesday", "Usually in the cupboard".
String probablyHaveReasonText(
  AppLocalizations l10n,
  ProbablyHaveReason reason, {
  required DateTime now,
  required String locale,
}) {
  switch (reason) {
    case PantryStaple():
      return l10n.listPlanStaple;
    case BoughtRecently(:final on):
      final local = on.toLocal();
      final days = DateTime(now.year, now.month, now.day)
          .difference(DateTime(local.year, local.month, local.day))
          .inDays;
      return switch (days) {
        <= 0 => l10n.listPlanBoughtToday,
        1 => l10n.listPlanBoughtYesterday,
        _ => l10n.listPlanBoughtOn(DateFormat.EEEE(locale).format(local)),
      };
  }
}
