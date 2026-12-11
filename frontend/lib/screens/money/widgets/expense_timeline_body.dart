import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../providers/outbox_provider.dart';
import '../../../services/background_uploads.dart';
import '../../../theme/spacing.dart';
import '../../../theme/theme.dart' show MitlistTones;
import '../../../theme/typography.dart';
import '../../../utils/expense_categories.dart';
import '../../../widgets/app_divider.dart';
import '../../../widgets/alert.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/empty_state.dart';
import '../../../widgets/list_entrance.dart';
import '../../../widgets/member_badge.dart';
import '../../../utils/hub_helpers.dart' show avatarInitials;
import '../../../widgets/spinner.dart';
import '../expense_format.dart';
import '../expenses_controller.dart';

/// The Timeline tab: a flat list of expense rows under sticky day headers, with
/// pull-to-refresh and infinite scroll (via [controller]).
class ExpenseTimelineBody extends StatelessWidget {
  final List<ExpenseGroupDisplay> groups;
  final ScrollController controller;
  final bool isLoadingMore;
  final bool hasPageError;
  final Future<void> Function() onRefresh;
  final VoidCallback onAddExpense;
  final ValueChanged<ExpenseDisplay> onOpenExpense;

  /// Initials per payer id and the household's member ids, for the payer
  /// badges' colours.
  final Map<String, String> initials;
  final Iterable<String> roster;

  const ExpenseTimelineBody({
    super.key,
    required this.groups,
    required this.controller,
    required this.isLoadingMore,
    required this.hasPageError,
    required this.onRefresh,
    required this.onAddExpense,
    required this.onOpenExpense,
    this.initials = const {},
    this.roster = const [],
    this.header = const [],
  });

  /// Quiet rows above the days ("Spent this month", "Repeating"), each
  /// opening its own page.
  final List<Widget> header;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (groups.isEmpty) {
      return ExpenseNoExpensesBody(
        onRefresh: onRefresh,
        onAddExpense: onAddExpense,
      );
    }

    return RefreshIndicator(
      color: Theme.of(context).colorScheme.primary,
      onRefresh: onRefresh,
      child: CustomScrollView(
        controller: controller,
        slivers: [
          if (header.isNotEmpty)
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [...header, const AppDivider()],
              ),
            ),
          // One group per day: its header pins only while the day's rows are on
          // screen, then scrolls away with them instead of stacking up.
          for (final group in groups)
            SliverMainAxisGroup(
              slivers: [
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _StickyDateHeaderDelegate(
                    // Grows with the text so a large font never clips the date.
                    height: math.max(
                      MitlistSpacing.space10,
                      MediaQuery.textScalerOf(context).scale(20) +
                          MitlistSpacing.md,
                    ),
                    child: Container(
                      color: Theme.of(context).colorScheme.surface,
                      padding: const EdgeInsets.symmetric(
                        horizontal: MitlistSpacing.md,
                      ),
                      alignment: Alignment.centerLeft,
                      child: Text(
                        group.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                    ),
                  ),
                ),
                SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final expense = group.expenses[index];
                    return ListEntrance(
                      index: index,
                      child: _ExpenseRow(
                        expense: expense,
                        initials: initials[expense.payerId] ??
                            avatarInitials(expense.payer),
                        roster: roster,
                        onTap: () => onOpenExpense(expense),
                      ),
                    );
                  }, childCount: group.expenses.length),
                ),
              ],
            ),
          if (isLoadingMore || hasPageError)
            SliverPadding(
              padding: const EdgeInsets.all(MitlistSpacing.md),
              sliver: SliverToBoxAdapter(
                child: hasPageError
                    ? AppAlert(
                        type: AppAlertType.error,
                        message: l10n.expenseLoadMoreError,
                      )
                    : Center(
                        child: AppSpinner(
                          size: AppSpinnerSize.sm,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
              ),
            ),
          const SliverToBoxAdapter(
            child: SizedBox(height: MitlistSpacing.fabClearance),
          ),
        ],
      ),
    );
  }
}

class _StickyDateHeaderDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;
  final double height;

  _StickyDateHeaderDelegate({required this.child, required this.height});

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return child;
  }

  @override
  bool shouldRebuild(covariant _StickyDateHeaderDelegate oldDelegate) => true;
}

/// One expense as a flat row: payer initials, description, who paid and
/// the category, and the amount.
class _ExpenseRow extends ConsumerWidget {
  final ExpenseDisplay expense;
  final String initials;
  final Iterable<String> roster;
  final VoidCallback onTap;

  const _ExpenseRow({
    required this.expense,
    required this.initials,
    required this.roster,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final uploads = ref.watch(backgroundUploadsProvider);
    final receipt = uploads.of(expense.id).firstOrNull;
    // A change the server refused stays here until it is retried or
    // discarded; the row says so, as a list item does.
    final failedToSave = ref.watch(
        failedEntityIdsProvider.select((ids) => ids.contains(expense.id)));
    const amountFigures = [FontFeature.tabularFigures()];
    final share = _ShareLine.of(context, expense);
    final categoryIcon = expenseCategoryIcon(expense.category);
    return Semantics(
      button: true,
      label: [
        expense.description,
        formatExpenseCurrency(expense.amount, currency: expense.currency),
        if (share != null) share.text,
        if (failedToSave) l10n.listItemFailedSave,
      ].join(', '),
      excludeSemantics: receipt == null || !receipt.failed,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MitlistSpacing.md,
            vertical: MitlistSpacing.sm,
          ),
          child: Row(
            children: [
              MemberBadge(
                userId: expense.payerId,
                initials: initials,
                roster: roster,
                size: MitlistSpacing.space10,
              ),
              const SizedBox(width: MitlistSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      expense.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall,
                    ),
                    Row(
                      children: [
                        if (!failedToSave && categoryIcon != null) ...[
                          Icon(
                            categoryIcon,
                            key: const ValueKey('expense-row-category-icon'),
                            size: MitlistSpacing.space4,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: MitlistSpacing.xs),
                        ],
                        Flexible(
                          child: Text(
                            failedToSave
                                ? l10n.listItemFailedSave
                                : [
                                    expense.payerIsMe
                                        ? l10n.expenseRowYouPaid
                                        : l10n.expensePaidBy(expense.payer),
                                    if (isNamedExpenseCategory(
                                        expense.category))
                                      expenseCategoryLabel(
                                          l10n, expense.category),
                                  ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.copyWith(
                                color: failedToSave
                                    ? scheme.error
                                    : scheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                    if (receipt != null)
                      _ReceiptUploadLine(
                        failed: receipt.failed,
                        onRetry: () => uploads.retry(receipt),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: MitlistSpacing.sm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatExpenseCurrency(expense.amount,
                        currency: expense.currency),
                    maxLines: 1,
                    style: textTheme.titleSmall
                        ?.copyWith(fontFeatures: amountFigures),
                  ),
                  if (expense.isConverted)
                    Text(
                      l10n.expenseConvertedAmount(formatExpenseCurrency(
                          expense.baseAmount,
                          currency: expense.baseCurrency)),
                      maxLines: 1,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontFeatures: amountFigures,
                      ),
                    ),
                  if (share != null) share,
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "You owe €12" / "You lent €30" under a row's amount: the reader's side of
/// the expense, from the same split math as the balance. Nothing when they
/// are not involved, come out even, or the splits are not known yet.
class _ShareLine extends StatelessWidget {
  const _ShareLine._(this.text, this.amount, this.owes);

  final String text;
  final String amount;
  final bool owes;

  static _ShareLine? of(BuildContext context, ExpenseDisplay expense) {
    final net = expense.myNetMinor;
    if (net == null || net == 0) return null;
    final l10n = AppLocalizations.of(context)!;
    final amount = formatExpenseCurrency(net.abs() / 100.0,
        currency: expense.baseCurrency);
    final owes = net < 0;
    return _ShareLine._(
      owes ? l10n.expenseRowYouOwe(amount) : l10n.expenseRowYouLent(amount),
      amount,
      owes,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = owes
        ? MitlistTones.of(context).primaryText
        : theme.colorScheme.tertiary;
    final style = theme.textTheme.bodySmall?.copyWith(color: color);
    final at = text.indexOf(amount);
    return Text.rich(
      key: const ValueKey('expense-row-share'),
      at < 0
          ? TextSpan(text: text)
          : TextSpan(children: [
              TextSpan(text: text.substring(0, at)),
              TextSpan(
                text: amount,
                style: MitlistTypography.money(
                  color: color,
                  weight: FontWeight.w500,
                ).copyWith(fontSize: style?.fontSize),
              ),
              TextSpan(text: text.substring(at + amount.length)),
            ]),
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// A receipt still on its way to the server: uploading, or failed with a
/// retry.
class _ReceiptUploadLine extends StatelessWidget {
  const _ReceiptUploadLine({required this.failed, required this.onRetry});

  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: failed ? scheme.error : scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(top: MitlistSpacing.space1),
      child: Row(
        children: [
          if (failed)
            Icon(Icons.error_outline, size: 16, color: scheme.error)
          else
            AppSpinner(size: AppSpinnerSize.sm, color: scheme.primary),
          const SizedBox(width: MitlistSpacing.xs),
          Flexible(
            child: Text(
              failed
                  ? l10n.expenseReceiptUploadFailed
                  : l10n.expenseReceiptUploading,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          if (failed) ...[
            const SizedBox(width: MitlistSpacing.xs),
            AppButton(
              text: l10n.commonRetry,
              variant: AppButtonVariant.ghost,
              size: AppButtonSize.sm,
              onPressed: onRetry,
            ),
          ],
        ],
      ),
    );
  }
}

/// "No expenses yet" with the single add-expense action. Shared by both Money
/// tabs: a household that has recorded nothing has nothing to settle either,
/// and should not be congratulated for being settled up.
class ExpenseNoExpensesBody extends StatelessWidget {
  const ExpenseNoExpensesBody({
    super.key,
    required this.onRefresh,
    required this.onAddExpense,
  });

  final Future<void> Function() onRefresh;
  final VoidCallback onAddExpense;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return RefreshIndicator(
      color: Theme.of(context).colorScheme.primary,
      onRefresh: onRefresh,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              // Both: a scroll view leaves width loose, and without a minimum
              // the empty state shrank to its text and sat against the left.
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight,
                minWidth: constraints.maxWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.all(MitlistSpacing.md),
                child: AppEmptyState(
                  title: l10n.expenseNoExpensesTitle,
                  description: l10n.expenseNoExpensesDesc,
                  action: AppButton(
                    text: l10n.expenseAddFirstExpense,
                    onPressed: onAddExpense,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
