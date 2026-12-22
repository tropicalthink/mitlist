import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../models/finance_models.dart';
import '../../../moments/pieces/ink_arrival.dart';
import '../../../theme/animations.dart';
import '../../../theme/spacing.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_button_pair.dart';
import '../../../widgets/app_card.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/empty_state.dart';
import '../../../widgets/member_badge.dart';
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

  /// The signed-in user, so a suggestion reads "You pay Aylin".
  final String? currentUserId;

  /// Initials per user id and the household's member ids, for the badges.
  final Map<String, String> initials;
  final Iterable<String> roster;

  /// False while the household has recorded no expense or settlement; the
  /// tab then shows "No expenses yet" instead of "All settled up!".
  final bool hasMoneyActivity;
  final bool isSettling;
  final bool isResponding;
  final Future<void> Function() onRefresh;
  final VoidCallback onAddExpense;
  final ValueChanged<SettlementSuggestionDisplay> onRecordSettlement;
  final void Function(SettlementDisplay settlement, bool approve)
      onRespondSettlement;
  final ValueChanged<SettlementDisplay> onCancelSettlement;

  /// Who leaves the household soon and should settle first (D-62), as one
  /// quiet line above the suggested payments; null for none.
  final String? stayLine;

  /// Payments to the reader arriving from a housemate now (plan 072, tier
  /// 3), by settlement id: the payer's first name shows on the row in
  /// their ink for a moment.
  final Map<String, PaymentArrival> arrivals;

  const ExpenseSettlementsBody({
    super.key,
    required this.suggestions,
    required this.needsMyResponse,
    required this.awaitingOthers,
    required this.recentSettlements,
    required this.balances,
    required this.currency,
    this.currentUserId,
    this.initials = const {},
    this.roster = const [],
    required this.hasMoneyActivity,
    required this.isSettling,
    required this.isResponding,
    required this.onRefresh,
    required this.onAddExpense,
    required this.onRecordSettlement,
    required this.onRespondSettlement,
    required this.onCancelSettlement,
    this.stayLine,
    this.arrivals = const {},
  });

  Widget _arriving(SettlementDisplay s, Widget row) {
    final arrival = arrivals[s.id];
    if (arrival == null) return row;
    return InkArrival(
      key: ValueKey('payment-arrival-${s.id}'),
      name: arrival.name,
      ink: arrival.ink,
      show: true,
      announcement: arrival.announcement,
      child: row,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (!hasMoneyActivity) {
      return ExpenseNoExpensesBody(
        onRefresh: onRefresh,
        onAddExpense: onAddExpense,
      );
    }
    final settled = balances.every((b) => b.amount == 0);
    return RefreshIndicator(
      color: Theme.of(context).colorScheme.primary,
      onRefresh: onRefresh,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          MitlistSpacing.md,
          MitlistSpacing.sm,
          MitlistSpacing.md,
          MitlistSpacing.fabClearanceOf(context),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (needsMyResponse.isNotEmpty) ...[
              _SectionTitle(l10n.expenseSettlementNeedsYou),
              for (final s in needsMyResponse)
                Padding(
                  padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
                  child: _arriving(
                    s,
                    _PendingApprovalCard(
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
            if (stayLine case final line?) _StayLine(text: line),
            // With nothing to suggest while a balance is open, a payment is
            // on its way: neither a heading over nothing nor "All settled".
            if (suggestions.isNotEmpty || settled)
              _SectionTitle(
                l10n.expenseSuggestedPaymentsTitle,
                detail: suggestions.isEmpty
                    ? null
                    : l10n.expenseSuggestedPaymentsDesc,
              ),
            if (suggestions.isNotEmpty)
              _Rows(
                children: [
                  for (final s in suggestions)
                    _SuggestionRow(
                      suggestion: s,
                      currency: currency,
                      currentUserId: currentUserId,
                      initials: initials[s.from] ?? '',
                      roster: roster,
                      isSettling: isSettling,
                      onRecord: () => onRecordSettlement(s),
                    ),
                ],
              )
            else if (settled)
              AppEmptyState(
                title: l10n.expenseAllSettled,
                description: l10n.expenseNoOneOwesRight,
              ),
            if (awaitingOthers.isNotEmpty) ...[
              if (suggestions.isNotEmpty || settled)
                const SizedBox(height: MitlistSpacing.lg),
              _SectionTitle(l10n.expenseSettlementWaiting),
              _Rows(
                children: [
                  for (final s in awaitingOthers)
                    _WaitingSettlementRow(
                      settlement: s,
                      currency: currency,
                      onCancel: () => onCancelSettlement(s),
                    ),
                ],
              ),
            ],
            if (recentSettlements.isNotEmpty) ...[
              const SizedBox(height: MitlistSpacing.lg),
              _SectionTitle(l10n.expenseSettlementHistory),
              _Rows(
                children: [
                  for (final s in recentSettlements)
                    _arriving(
                      s,
                      _ResolvedSettlementRow(settlement: s, currency: currency),
                    ),
                ],
              ),
            ],
            const SizedBox(height: MitlistSpacing.lg),
            _BalancesSection(balances: balances, currency: currency),
          ],
        ),
      ),
    );
  }
}

/// A housemate's payment arriving on its row: their first name, their ink,
/// and what a screen reader hears.
@immutable
class PaymentArrival {
  const PaymentArrival({
    required this.name,
    required this.ink,
    required this.announcement,
  });

  final String name;
  final Color ink;
  final String announcement;
}

/// "Jonas paid you", "You paid Aylin", "Theo paid Aylin".
String settlementSentence(AppLocalizations l10n, SettlementDisplay s) {
  if (s.toIsMe) return l10n.expenseSettlementPaidYou(s.fromLabel);
  if (s.fromIsMe) return l10n.expenseSettlementYouPaid(s.toLabel);
  return l10n.expenseSettlementRow(s.fromLabel, s.toLabel);
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.detail});

  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: textTheme.titleMedium),
          if (detail != null) ...[
            const SizedBox(height: MitlistSpacing.space1),
            Text(
              detail!,
              style: textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Rows on one plain surface, divided by hairlines.
class _Rows extends StatelessWidget {
  const _Rows({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final divider = Theme.of(context).colorScheme.outlineVariant;
    return AppCard(
      variant: AppCardVariant.outlined,
      padding: AppCardPadding.none,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: divider),
            children[i],
          ],
        ],
      ),
    );
  }
}

TextStyle? _amountStyle(BuildContext context, {Color? color}) =>
    Theme.of(context).textTheme.titleSmall?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
      color: color,
    );

class _SuggestionRow extends StatelessWidget {
  final SettlementSuggestionDisplay suggestion;
  final String currency;
  final String? currentUserId;
  final String initials;
  final Iterable<String> roster;
  final bool isSettling;
  final VoidCallback onRecord;

  const _SuggestionRow({
    required this.suggestion,
    required this.currency,
    required this.currentUserId,
    required this.initials,
    required this.roster,
    required this.isSettling,
    required this.onRecord,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final me = currentUserId;
    final sentence = me != null && suggestion.from == me
        ? l10n.expenseSuggestYouPay(suggestion.toLabel)
        : me != null && suggestion.to == me
            ? l10n.expenseSuggestPaysYou(suggestion.fromLabel)
            : l10n.expenseSuggestPays(suggestion.fromLabel, suggestion.toLabel);
    final amount = formatExpenseCurrency(suggestion.amount, currency: currency);
    return Semantics(
      container: true,
      label: '$sentence, $amount',
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.md,
          vertical: MitlistSpacing.sm,
        ),
        child: Row(
          children: [
            MemberBadge(
              userId: suggestion.from,
              initials: initials.isEmpty ? '?' : initials,
              roster: roster,
              size: MitlistSpacing.space8,
            ),
            const SizedBox(width: MitlistSpacing.sm),
            Expanded(
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sentence,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    Text(amount, maxLines: 1, style: _amountStyle(context)),
                  ],
                ),
              ),
            ),
            // The server takes a settlement only from the payer or receiver.
            if (me != null &&
                (suggestion.from == me || suggestion.to == me)) ...[
              const SizedBox(width: MitlistSpacing.sm),
              AppButton(
                variant: AppButtonVariant.outline,
                size: AppButtonSize.sm,
                text: l10n.expenseRecordShort,
                tooltip: l10n.expenseRecordSettlement,
                isLoading: isSettling,
                onPressed: isSettling ? null : onRecord,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A pending settlement the current user must confirm or decline: the one
/// highlighted card of the tab.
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
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      variant: AppCardVariant.elevated,
      animated: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  settlementSentence(l10n, settlement),
                  style: textTheme.titleSmall,
                ),
              ),
              const SizedBox(width: MitlistSpacing.sm),
              Text(
                formatExpenseCurrency(settlement.amount, currency: currency),
                maxLines: 1,
                style: _amountStyle(context),
              ),
            ],
          ),
          if (settlement.toIsMe) ...[
            const SizedBox(height: MitlistSpacing.space1),
            Text(
              l10n.needsYouPaidYouDetail,
              style: textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: MitlistSpacing.md),
          AppButtonPair(
            secondary: AppButton(
              variant: AppButtonVariant.outline,
              color: AppButtonColor.error,
              text: l10n.expenseSettlementDeclineAction,
              onPressed: isResponding ? null : onDecline,
            ),
            primary: AppButton(
              variant: AppButtonVariant.solid,
              color: AppButtonColor.success,
              text: l10n.expenseSettlementConfirmAction,
              isLoading: isResponding,
              onPressed: isResponding ? null : onConfirm,
            ),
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
    final textTheme = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MitlistSpacing.md,
        MitlistSpacing.sm,
        MitlistSpacing.xs,
        MitlistSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  settlementSentence(l10n, settlement),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium,
                ),
                Text(
                  // Distinguish "the other person hasn't answered yet" from
                  // "this hasn't left your device yet".
                  settlement.isPendingSync
                      ? '${formatExpenseCurrency(settlement.amount, currency: currency)} · ${l10n.offlineBannerStatusPending}'
                      : formatExpenseCurrency(
                          settlement.amount,
                          currency: currency,
                        ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: MitlistSpacing.sm),
          AppButton(
            variant: AppButtonVariant.ghost,
            color: AppButtonColor.error,
            size: AppButtonSize.sm,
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
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final confirmed = settlement.status == SettlementStatus.confirmed;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: MitlistSpacing.md,
        vertical: MitlistSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  settlementSentence(l10n, settlement),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium,
                ),
                Text(
                  confirmed
                      ? l10n.expenseSettlementStatusConfirmed
                      : l10n.expenseSettlementStatusDeclined,
                  style: textTheme.bodySmall?.copyWith(
                    color: confirmed ? scheme.onSurfaceVariant : scheme.error,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: MitlistSpacing.md),
          Text(
            formatExpenseCurrency(settlement.amount, currency: currency),
            maxLines: 1,
            style: _amountStyle(
              context,
              color: confirmed ? scheme.onSurface : scheme.onSurfaceVariant,
            )?.copyWith(
              decoration: confirmed ? null : TextDecoration.lineThrough,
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
                        : MitlistAnimations.fast,
                    curve: MitlistAnimations.easeMove,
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
                                style: _amountStyle(
                                  context,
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
          duration: disableAnimations ? Duration.zero : MitlistAnimations.fast,
          firstCurve: MitlistAnimations.easeMove,
          secondCurve: MitlistAnimations.easeMove,
          sizeCurve: MitlistAnimations.easeMove,
        ),
      ],
    );
  }
}

class _StayLine extends StatelessWidget {
  const _StayLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(
            name: 'calendarDays',
            size: 18,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: MitlistSpacing.sm),
          Expanded(
            child: Text(
              text,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
