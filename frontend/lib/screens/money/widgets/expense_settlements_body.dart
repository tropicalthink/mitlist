import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../models/finance_models.dart';
import '../../../theme/spacing.dart';
import '../../../theme/typography.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_card.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/empty_state.dart';
import '../expense_format.dart';
import '../expenses_controller.dart';
import 'expense_timeline_body.dart';

/// The Settlements tab: settlements awaiting the user's confirmation,
/// suggested payments to close open balances, the user's own pending
/// settlements, recent history, and the full per-member balance breakdown.
class ExpenseSettlementsBody extends StatelessWidget {
  final List<SettlementSuggestionDisplay> suggestions;
  final List<SettlementDisplay> needsMyResponse;
  final List<SettlementDisplay> awaitingOthers;
  final List<SettlementDisplay> recentSettlements;
  final List<BalanceDisplayEntry> balances;
  final String currency;

  /// False while the household has recorded no expense or settlement; the
  /// tab then shows "No expenses yet" instead of "All settled up!".
  final bool hasMoneyActivity;
  final bool isSettling;
  final bool isResponding;
  final ConfettiController confettiController;
  final Future<void> Function() onRefresh;
  final VoidCallback onAddExpense;
  final ValueChanged<SettlementSuggestionDisplay> onRecordSettlement;
  final void Function(SettlementDisplay settlement, bool approve)
      onRespondSettlement;
  final ValueChanged<SettlementDisplay> onCancelSettlement;

  const ExpenseSettlementsBody({
    super.key,
    required this.suggestions,
    required this.needsMyResponse,
    required this.awaitingOthers,
    required this.recentSettlements,
    required this.balances,
    required this.currency,
    required this.hasMoneyActivity,
    required this.isSettling,
    required this.isResponding,
    required this.confettiController,
    required this.onRefresh,
    required this.onAddExpense,
    required this.onRecordSettlement,
    required this.onRespondSettlement,
    required this.onCancelSettlement,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (!hasMoneyActivity) {
      return ExpenseNoExpensesBody(
        onRefresh: onRefresh,
        onAddExpense: onAddExpense,
      );
    }
    return RefreshIndicator(
      color: Theme.of(context).colorScheme.primary,
      onRefresh: onRefresh,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          MitlistSpacing.md,
          MitlistSpacing.md,
          MitlistSpacing.md,
          MitlistSpacing.fabClearance,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (needsMyResponse.isNotEmpty) ...[
              Text(
                l10n.expenseSettlementNeedsYou,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: MitlistSpacing.sm),
              ...needsMyResponse.map(
                (s) => Padding(
                  padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
                  child: _PendingApprovalCard(
                    settlement: s,
                    currency: currency,
                    isResponding: isResponding,
                    onConfirm: () => onRespondSettlement(s, true),
                    onDecline: () => onRespondSettlement(s, false),
                  ),
                ),
              ),
              const SizedBox(height: MitlistSpacing.md),
            ],
            Text(
              l10n.expenseSuggestedPaymentsTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: MitlistSpacing.xs),
            Text(
              l10n.expenseSuggestedPaymentsDesc,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: MitlistSpacing.md),
            if (suggestions.isNotEmpty)
              ...suggestions.map(
                (s) => Padding(
                  padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
                  child: _SuggestionCard(
                    suggestion: s,
                    currency: currency,
                    isSettling: isSettling,
                    onRecord: () => onRecordSettlement(s),
                  ),
                ),
              )
            else
              Stack(
                alignment: Alignment.center,
                children: [
                  AppEmptyState(
                    lottieAsset: 'assets/animations/lottie/Checkmark.lottie',
                    icon: const AppIcon(name: 'checkCircle', size: 56),
                    title: l10n.expenseAllSettled,
                    description: l10n.expenseNoOneOwesRight,
                  ),
                  ConfettiWidget(
                    confettiController: confettiController,
                    blastDirectionality: BlastDirectionality.explosive,
                    numberOfParticles: 20,
                    maxBlastForce: 20,
                    minBlastForce: 10,
                    gravity: 0.3,
                  ),
                ],
              ),
            if (awaitingOthers.isNotEmpty) ...[
              const SizedBox(height: MitlistSpacing.md),
              Text(
                l10n.expenseSettlementWaiting,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: MitlistSpacing.sm),
              ...awaitingOthers.map(
                (s) => Padding(
                  padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
                  child: _WaitingSettlementRow(
                    settlement: s,
                    currency: currency,
                    onCancel: () => onCancelSettlement(s),
                  ),
                ),
              ),
            ],
            if (recentSettlements.isNotEmpty) ...[
              const SizedBox(height: MitlistSpacing.md),
              Text(
                l10n.expenseSettlementHistory,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: MitlistSpacing.sm),
              AppCard(
                variant: AppCardVariant.outlined,
                child: Column(
                  children: [
                    for (final s in recentSettlements)
                      _ResolvedSettlementRow(settlement: s, currency: currency),
                  ],
                ),
              ),
            ],
            const SizedBox(height: MitlistSpacing.md),
            _BalancesSection(balances: balances, currency: currency),
            const SizedBox(height: MitlistSpacing.space12),
          ],
        ),
      ),
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  final SettlementSuggestionDisplay suggestion;
  final String currency;
  final bool isSettling;
  final VoidCallback onRecord;

  const _SuggestionCard({
    required this.suggestion,
    required this.currency,
    required this.isSettling,
    required this.onRecord,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AppCard(
      variant: AppCardVariant.elevated,
      animated: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Spacer(),
              Text(
                formatExpenseCurrency(suggestion.amount, currency: currency),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MitlistTypography.money(
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: MitlistSpacing.md),
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 360;
              final from = _SettlementParty(
                label: suggestion.fromLabel,
                helper: suggestion.from == suggestion.to
                    ? l10n.expenseSameAccount
                    : l10n.expenseFrom,
                tone: Theme.of(context).colorScheme.error,
              );
              final to = _SettlementParty(
                label: suggestion.toLabel,
                helper: l10n.expenseTo,
                tone: Theme.of(context).colorScheme.tertiary,
              );

              if (compact) {
                return Column(
                  children: [
                    from,
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: MitlistSpacing.sm),
                      child: AppIcon(name: 'arrowDown', size: 20),
                    ),
                    to,
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: from),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: MitlistSpacing.sm),
                    child: AppIcon(name: 'arrowRight', size: 20),
                  ),
                  Expanded(child: to),
                ],
              );
            },
          ),
          const SizedBox(height: MitlistSpacing.md),
          Text(
            l10n.expenseRecordHelper,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: MitlistSpacing.md),
          SizedBox(
            width: double.infinity,
            child: AppButton(
              variant: AppButtonVariant.solid,
              color: AppButtonColor.success,
              text: isSettling
                  ? l10n.expenseRecording
                  : l10n.expenseRecordSettlement,
              isLoading: isSettling,
              onPressed: isSettling ? null : onRecord,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettlementParty extends StatelessWidget {
  final String label;
  final String helper;
  final Color tone;

  const _SettlementParty({
    required this.label,
    required this.helper,
    required this.tone,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(minHeight: MitlistSpacing.space14),
      padding: const EdgeInsets.all(MitlistSpacing.sm),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            helper,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: tone,
                ),
          ),
          const SizedBox(height: MitlistSpacing.xs),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ],
      ),
    );
  }
}

/// A pending settlement the current user must confirm or decline.
class _PendingApprovalCard extends StatelessWidget {
  final SettlementDisplay settlement;
  final String currency;
  final bool isResponding;
  final VoidCallback onConfirm;
  final VoidCallback onDecline;

  const _PendingApprovalCard({
    required this.settlement,
    required this.currency,
    required this.isResponding,
    required this.onConfirm,
    required this.onDecline,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AppCard(
      variant: AppCardVariant.elevated,
      animated: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.expenseSettlementRow(
                      settlement.fromLabel, settlement.toLabel),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              const SizedBox(width: MitlistSpacing.sm),
              Text(
                formatExpenseCurrency(settlement.amount, currency: currency),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MitlistTypography.money(
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: MitlistSpacing.md),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  variant: AppButtonVariant.outline,
                  color: AppButtonColor.error,
                  text: l10n.expenseSettlementDeclineAction,
                  onPressed: isResponding ? null : onDecline,
                ),
              ),
              const SizedBox(width: MitlistSpacing.sm),
              Expanded(
                child: AppButton(
                  variant: AppButtonVariant.solid,
                  color: AppButtonColor.success,
                  text: l10n.expenseSettlementConfirmAction,
                  isLoading: isResponding,
                  onPressed: isResponding ? null : onConfirm,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The current user's own pending settlement, cancellable while unanswered.
class _WaitingSettlementRow extends StatelessWidget {
  final SettlementDisplay settlement;
  final String currency;
  final VoidCallback onCancel;

  const _WaitingSettlementRow({
    required this.settlement,
    required this.currency,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AppCard(
      variant: AppCardVariant.outlined,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.expenseSettlementRow(
                      settlement.fromLabel, settlement.toLabel),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: MitlistSpacing.xs),
                Text(
                  formatExpenseCurrency(settlement.amount, currency: currency),
                  style: MitlistTypography.money(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                // Distinguish "the other person hasn't answered yet" from
                // "this hasn't left your device yet" — otherwise an unsynced
                // settlement looks like it is already awaiting a reply.
                if (settlement.isPendingSync) ...[
                  const SizedBox(height: MitlistSpacing.xs),
                  Text(
                    l10n.offlineBannerStatusPending,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: MitlistSpacing.sm),
          AppButton(
            variant: AppButtonVariant.ghost,
            color: AppButtonColor.error,
            text: l10n.expenseSettlementCancelAction,
            onPressed: onCancel,
          ),
        ],
      ),
    );
  }
}

/// A resolved settlement (confirmed or declined) in the history list.
class _ResolvedSettlementRow extends StatelessWidget {
  final SettlementDisplay settlement;
  final String currency;

  const _ResolvedSettlementRow({
    required this.settlement,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = settlement.status == SettlementStatus.confirmed;
    final statusColor = confirmed
        ? Theme.of(context).colorScheme.tertiary
        : Theme.of(context).colorScheme.error;
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.expenseSettlementRow(
                      settlement.fromLabel, settlement.toLabel),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                Text(
                  confirmed
                      ? l10n.expenseSettlementStatusConfirmed
                      : l10n.expenseSettlementStatusDeclined,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: statusColor,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: MitlistSpacing.md),
          Text(
            formatExpenseCurrency(settlement.amount, currency: currency),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: MitlistTypography.money(
              color: confirmed
                  ? Theme.of(context).colorScheme.onSurface
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _BalancesSection extends StatelessWidget {
  final List<BalanceDisplayEntry> balances;
  final String currency;

  const _BalancesSection({required this.balances, required this.currency});

  Color _balanceColor(BuildContext context, double amount) {
    if (amount > 0) return Theme.of(context).colorScheme.tertiary;
    if (amount < 0) return Theme.of(context).colorScheme.error;
    return Theme.of(context).colorScheme.onSurface;
  }

  @override
  Widget build(BuildContext context) {
    final sortedBalances = [...balances]
      ..sort((a, b) => b.amount.abs().compareTo(a.amount.abs()));

    return AppCard(
      variant: AppCardVariant.outlined,
      padding: AppCardPadding.none,
      child: _BalancesExpandableBody(
        sortedBalances: sortedBalances,
        openCount: balances.where((b) => b.amount != 0).length,
        balanceColor: _balanceColor,
        currency: currency,
      ),
    );
  }
}

class _BalancesExpandableBody extends StatefulWidget {
  final List<BalanceDisplayEntry> sortedBalances;
  final int openCount;
  final Color Function(BuildContext, double) balanceColor;
  final String currency;

  const _BalancesExpandableBody({
    required this.sortedBalances,
    required this.openCount,
    required this.balanceColor,
    required this.currency,
  });

  @override
  State<_BalancesExpandableBody> createState() =>
      _BalancesExpandableBodyState();
}

class _BalancesExpandableBodyState extends State<_BalancesExpandableBody> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final disableAnimations = MediaQuery.of(context).disableAnimations;

    return Column(
      children: [
        Semantics(
          button: true,
          label: _expanded
              ? l10n.expenseCollapseBalances
              : l10n.expenseExpandBalances,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MitlistSpacing.md,
                vertical: MitlistSpacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.expenseBalances,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                  Text(
                    l10n.expenseBalancesOpen(widget.openCount),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(width: MitlistSpacing.sm),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: AppIcon(name: 'chevronDown', size: 18),
                  ),
                ],
              ),
            ),
          ),
        ),
        Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant),
        AnimatedCrossFade(
          firstChild: const SizedBox.shrink(),
          secondChild: Padding(
            padding: const EdgeInsets.fromLTRB(
              MitlistSpacing.md,
              MitlistSpacing.sm,
              MitlistSpacing.md,
              MitlistSpacing.sm,
            ),
            child: widget.sortedBalances.isEmpty
                ? Text(
                    l10n.expenseNoBalances,
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                : Column(
                    children: [
                      for (final b in widget.sortedBalances)
                        Padding(
                          padding:
                              const EdgeInsets.only(bottom: MitlistSpacing.sm),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      b.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium,
                                    ),
                                    Text(
                                      b.amount > 0
                                          ? l10n.expenseIsOwed
                                          : b.amount < 0
                                              ? l10n.expenseOwes
                                              : l10n.expenseSettled,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: MitlistSpacing.md),
                              Text(
                                formatExpenseCurrency(b.amount.abs(),
                                    currency: widget.currency),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: MitlistTypography.money(
                                  color: widget.balanceColor(context, b.amount),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          crossFadeState:
              _expanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
          duration: disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 180),
          firstCurve: Curves.easeOutCubic,
          secondCurve: Curves.easeOutCubic,
          sizeCurve: Curves.easeOutCubic,
        ),
      ],
    );
  }
}
