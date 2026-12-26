import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import '../app_tap.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../moments/moment_director.dart';
import '../../l10n/app_localizations.dart';
import '../../models/chore_models.dart';
import '../../models/list_models.dart';
import '../../providers/chore_provider.dart';
import '../../providers/finance_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/list_provider.dart';
import '../../screens/money/expense_format.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../utils/home_summary.dart';

/// One household stat on the board's manila index card: icon, label with an
/// accent line under it, the value at the right, a ruled line below. What it
/// counts is worked out in the `Pinwall*StatRow` widgets below (through
/// `utils/home_summary.dart`).
class PinwallStatRow extends StatelessWidget {
  const PinwallStatRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.accent,
    required this.ink,
    this.subtitle,
    this.rule,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color accent;
  final Color ink;
  final String? subtitle;
  final Color? rule;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    void handleTap() {
      MomentDirector.of(context).touch();
      onTap!();
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: rule ?? Colors.transparent, width: 1),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: AppTap(
          ink: true,
          onTap: onTap == null ? null : handleTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              64,
              MitlistSpacing.sm + 2,
              MitlistSpacing.md,
              MitlistSpacing.sm + 2,
            ),
            child: Row(
              children: [
                Icon(icon, size: 18, color: accent),
                const SizedBox(width: MitlistSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: textTheme.bodyMedium?.copyWith(
                          color: ink,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: textTheme.labelSmall?.copyWith(color: accent),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: MitlistSpacing.sm),
                Text(
                  value,
                  style: textTheme.titleLarge?.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The caller's chores due today + overdue. Chores on someone else's turn
/// are not counted: this answers "what is on me".
class PinwallChoresStatRow extends ConsumerWidget {
  const PinwallChoresStatRow({
    super.key,
    required this.groupId,
    required this.ink,
    this.rule,
  });

  final String groupId;
  final Color ink;
  final Color? rule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final chores = ref.watch(cachedCurrentChoresByGroupProvider(groupId));
    final mine = choresOnMe(
      chores.valueOrNull ?? const <CurrentChore>[],
      DateTime.now(),
    );
    final due = mine.overdue.length + mine.dueToday.length;

    final theme = Theme.of(context).colorScheme;
    final accent = due > 0 ? theme.secondary : theme.tertiary;

    return PinwallStatRow(
      icon: Icons.cleaning_services_outlined,
      label: l10n.hubStatsChores,
      value: '$due',
      subtitle: due > 0 ? l10n.hubStatsDue : l10n.hubStatsNothingOnYou,
      accent: accent,
      ink: ink,
      rule: rule,
      onTap: () => context.goNamed('chores'),
    );
  }
}

/// The caller's net position in the household currency.
class PinwallFinanceStatRow extends ConsumerWidget {
  const PinwallFinanceStatRow({
    super.key,
    required this.groupId,
    required this.currentUserId,
    required this.ink,
    required this.muted,
    this.rule,
  });

  final String groupId;
  final String? currentUserId;
  final Color ink;
  final Color muted;
  final Color? rule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final summary =
        ref.watch(cachedFinanceSummaryByGroupProvider(groupId)).valueOrNull;
    final currency = ref
            .watch(cachedGroupsProvider)
            .valueOrNull
            ?.firstWhereOrNull((g) => g.id == groupId)
            ?.currency ??
        'USD';
    final balance = myBalance(summary, currentUserId);
    final cents = balance.cents;

    final theme = Theme.of(context).colorScheme;
    return PinwallStatRow(
      icon: Icons.receipt_outlined,
      label: l10n.hubStatsBalance,
      value: formatExpenseCurrency(cents.abs() / 100, currency: currency),
      subtitle: cents < 0
          ? l10n.hubBalanceYouOweLabel
          : cents > 0
              ? l10n.hubBalanceOwedToYouLabel
              : (balance.hasExpenses
                  ? l10n.hubBalanceSettledUp
                  : l10n.hubBalanceNoExpenses),
      accent: cents > 0 ? theme.tertiary : (cents < 0 ? theme.error : muted),
      ink: ink,
      rule: rule,
      onTap: () => context.goNamed('money'),
    );
  }
}

/// Unchecked items across the household's active lists. Counts come from
/// the local item cache (the same source as the Lists tab's "N left"); Home
/// fetches the items of lists this device has not synced yet
/// (`ListRepository.fetchUnsyncedItems`) so the total is not limited to
/// their preview lines.
class PinwallListsStatRow extends ConsumerWidget {
  const PinwallListsStatRow({
    super.key,
    required this.groupId,
    required this.ink,
    this.rule,
  });

  final String groupId;
  final Color ink;
  final Color? rule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final items = openListItems(
      ref.watch(cachedListsByGroupProvider(groupId)).valueOrNull ??
          const <ItemList>[],
      ref.watch(listItemCountsProvider(groupId)).valueOrNull ?? const {},
    );

    final theme = Theme.of(context).colorScheme;
    return PinwallStatRow(
      icon: Icons.shopping_cart_outlined,
      label: l10n.hubStatsLists,
      value: '${items.open}',
      // Ticked-off lists read "All done"; lists with nothing on them say so.
      subtitle: items.open > 0
          ? l10n.hubStatsItemsLeftLabel(items.open)
          : (items.total > 0 ? l10n.listOpenCount(0) : l10n.hubStatsListsEmpty),
      accent: items.open > 0
          ? MitlistTones.of(context).primaryText
          : theme.tertiary,
      ink: ink,
      rule: rule,
      onTap: () => context.goNamed('lists'),
    );
  }
}
