import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../providers/finance_provider.dart';
import '../theme/spacing.dart';
import '../theme/typography.dart';
import '../utils/balance_explanation.dart';
import '../utils/format_currency.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_divider.dart';
import '../widgets/skeleton.dart';

/// "How your balance adds up": every expense and confirmed payment that
/// moved the person's balance, newest first, with what each did to it, and
/// a total that is the balance itself. When the fewest payments send money
/// to someone the person never shared a cost with, it says why.
class BalanceExplainerSheet extends ConsumerStatefulWidget {
  const BalanceExplainerSheet({
    super.key,
    required this.groupId,
    required this.userId,
    required this.currency,
    required this.labels,
    this.payments = const [],
  });

  final String groupId;
  final String userId;
  final String currency;

  /// Short names by user id.
  final Map<String, String> labels;

  /// The suggested payments that settle this person: (other person, amount
  /// in minor units), positive when they pay, negative when they are paid.
  final List<(String, int)> payments;

  static Future<void> show(
    BuildContext context, {
    required String groupId,
    required String userId,
    required String currency,
    required Map<String, String> labels,
    List<(String, int)> payments = const [],
  }) {
    final l10n = AppLocalizations.of(context)!;
    return showAppBottomSheet<void>(
      context: context,
      title: l10n.balanceExplainTitle,
      body: BalanceExplainerSheet(
        groupId: groupId,
        userId: userId,
        currency: currency,
        labels: labels,
        payments: payments,
      ),
    );
  }

  @override
  ConsumerState<BalanceExplainerSheet> createState() =>
      _BalanceExplainerSheetState();
}

class _BalanceExplainerSheetState extends ConsumerState<BalanceExplainerSheet> {
  BalanceExplanation? _explanation;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = await ref.read(financeRepositoryProvider.future);
    final expenses = await repo.getExpensesByGroupOnce(widget.groupId);
    final settlements = await repo.getSettlementsOnce(widget.groupId);
    final summary = await repo.getSummaryOnce(widget.groupId);
    final before = await repo.countedBeforeQueuedChanges(widget.groupId);
    final waiting = <String>{
      for (final e in expenses)
        if (await repo.isPendingExpense(e.id)) e.id,
    };
    final balance = summary?.balances
            .where((b) => b.userId == widget.userId)
            .firstOrNull
            ?.total ??
        0;
    if (!mounted) return;
    setState(() {
      _explanation = explainBalance(
        userId: widget.userId,
        balance: balance,
        expenses: expenses,
        settlements: settlements,
        waitingExpenseIds: waiting,
        countedExpenses: before.expenses,
        countedSettlements: before.settlements,
      );
    });
  }

  String _name(String? id) => id == null ? '' : widget.labels[id] ?? '';

  String _signed(int minor) {
    final text = formatCurrency(minor.abs(), widget.currency);
    return minor > 0
        ? '+$text'
        : minor < 0
            ? '−$text'
            : text;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final explanation = _explanation;
    if (explanation == null) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSkeleton(width: double.infinity, height: MitlistSpacing.xl),
          SizedBox(height: MitlistSpacing.sm),
          AppSkeleton(width: double.infinity, height: MitlistSpacing.xl),
        ],
      );
    }
    final date = DateFormat.MMMd(Localizations.localeOf(context).toString());
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    String title(BalanceLine line) => switch (line.kind) {
          BalanceLineKind.expense => line.title,
          BalanceLineKind.paid =>
            l10n.expenseSettlementYouPaid(_name(line.otherUserId)),
          BalanceLineKind.received =>
            l10n.expenseSettlementPaidYou(_name(line.otherUserId)),
          BalanceLineKind.earlier => l10n.balanceExplainEarlier,
        };

    String? subtitle(BalanceLine line) {
      if (line.waiting) return l10n.balanceExplainWaiting;
      final when = line.date == null ? null : date.format(line.date!.toLocal());
      if (line.kind != BalanceLineKind.expense) return when;
      return line.otherUserId == widget.userId
          ? l10n.balanceExplainYouPaidOn(when ?? '')
          : l10n.balanceExplainPaidOn(_name(line.otherUserId), when ?? '');
    }

    Widget row(BalanceLine line) {
      final sub = subtitle(line);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title(line),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium),
                  if (sub != null)
                    Text(sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: muted),
                ],
              ),
            ),
            const SizedBox(width: MitlistSpacing.sm),
            Text(
              _signed(line.effect),
              style: MitlistTypography.figure(
                weight: FontWeight.w500,
                color: line.waiting
                    ? theme.colorScheme.onSurfaceVariant
                    : line.effect > 0
                        ? theme.colorScheme.tertiary
                        : theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
      );
    }

    final total = explanation.balance;
    // A suggested payment to someone none of these expenses shares with the
    // person: the pooled balance routes it there, which reads as a mistake
    // unless it is said.
    final pooled = widget.payments.any((p) => !explanation.lines.any(
        (l) => l.kind != BalanceLineKind.earlier && l.otherUserId == p.$1));

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (explanation.lines.isEmpty)
          Text(l10n.balanceExplainEmpty, style: theme.textTheme.bodyMedium)
        else
          for (var i = 0; i < explanation.lines.length; i++) ...[
            if (i > 0) const AppDivider(),
            row(explanation.lines[i]),
          ],
        const AppDivider(),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  total > 0
                      ? l10n.expenseYouAreOwed
                      : total < 0
                          ? l10n.expenseYouOwe
                          : l10n.expenseAllSquare,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              Text(
                formatCurrency(total.abs(), widget.currency),
                style: MitlistTypography.figure(
                    color: theme.colorScheme.onSurface),
              ),
            ],
          ),
        ),
        for (final (other, amount) in widget.payments)
          Padding(
            padding: const EdgeInsets.only(top: MitlistSpacing.xs),
            child: Text(
              '${amount > 0 ? l10n.expenseSuggestYouPay(_name(other)) : l10n.expenseSuggestPaysYou(_name(other))}'
              ' · ${formatCurrency(amount.abs(), widget.currency)}',
              style: theme.textTheme.bodyMedium,
            ),
          ),
        if (pooled) ...[
          const SizedBox(height: MitlistSpacing.sm),
          Text(l10n.balanceExplainPooled, style: muted),
        ],
      ],
    );
  }
}
