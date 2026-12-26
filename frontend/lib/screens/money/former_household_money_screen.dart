import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_localizations.dart';
import '../../models/finance_models.dart';
import '../../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../../providers/finance_provider.dart';
import '../../services/finance_service.dart';
import '../../sheets/settlement_confirmation_dialog.dart';
import '../../theme/spacing.dart';
import '../../theme/typography.dart';
import '../../utils/format_currency.dart';
import '../../utils/friendly_error.dart';
import '../../widgets/alert.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_divider.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/former_households_card.dart'
    show formerHouseholdsProvider;
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/spinner.dart';
import '../../widgets/app_refresh.dart';

/// What a former member still has of a household (D-82): their money. The
/// expenses and payments they are in, what they owe or are owed and to
/// whom, and Settle up; no lists, chores, feed or other members. The server
/// answers a former member with their own money only.
class FormerHouseholdMoneyScreen extends ConsumerStatefulWidget {
  const FormerHouseholdMoneyScreen({
    super.key,
    required this.groupId,
    required this.householdName,
    this.currency = 'USD',
  });

  final String groupId;
  final String householdName;
  final String currency;

  @override
  ConsumerState<FormerHouseholdMoneyScreen> createState() =>
      _FormerHouseholdMoneyScreenState();
}

class _FormerMoney {
  const _FormerMoney({
    required this.me,
    required this.summary,
    required this.expenses,
    required this.settlements,
  });

  final String me;
  final FinanceSummary summary;
  final List<Expense> expenses;
  final List<Settlement> settlements;

  /// The payments suggested to or from the reader.
  List<ReimbursementSuggestion> get suggested => [
        for (final r in summary.reimbursements)
          if (r.fromUserId == me || r.toUserId == me) r,
      ];

  /// [suggested] without those already recorded and waiting for an answer:
  /// the balance counts a payment only once it is confirmed, so the server
  /// goes on suggesting it (as the Money tab does, `suggestions` in
  /// expenses_controller.dart).
  List<ReimbursementSuggestion> get toSettle => [
        for (final r in suggested)
          if (!settlements.any((s) =>
              s.status == SettlementStatus.pending &&
              s.fromUserId == r.fromUserId &&
              s.toUserId == r.toUserId))
            r,
      ];

  Map<String, String> get names => {
        for (final b in summary.balances) b.userId: b.displayName,
        for (final r in summary.reimbursements) ...{
          r.fromUserId: r.fromDisplayName,
          r.toUserId: r.toDisplayName,
        },
      };
}

class _FormerHouseholdMoneyScreenState
    extends ConsumerState<FormerHouseholdMoneyScreen> {
  _FormerMoney? _money;
  Object? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<FinanceService> get _service =>
      ref.read(financeServiceProviderAsync.future);

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final svc = await _service;
      final (me, summary, expenses, settlements) = await (
        ref.read(currentUserIdProvider.future),
        svc.getFinanceSummary(widget.groupId),
        svc.listExpenses(widget.groupId, limit: 200),
        svc.listSettlements(widget.groupId),
      ).wait;
      if (!mounted) return;
      if (me == null) throw StateError('signed out');
      setState(() => _money = _FormerMoney(
            me: me,
            summary: summary,
            // Only theirs, whatever the server sends.
            expenses: [
              for (final e in expenses)
                if (e.involves(me) != false) e,
            ],
            settlements: [
              for (final s in settlements)
                if (s.fromUserId == me || s.toUserId == me) s,
            ],
          ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is ParallelWaitError ? e.errors : e);
    }
  }

  String _amount(int minor) => formatCurrency(minor, widget.currency,
      locale: AppLocalizations.of(context)!.localeName);

  Future<void> _settle(ReimbursementSuggestion r, _FormerMoney money) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await SettlementConfirmationDialog.show(
      context: context,
      amount: _amount(r.amount),
      payer: r.fromDisplayName,
      payee: r.toDisplayName,
      payerIsMe: r.fromUserId == money.me,
      payeeIsMe: r.toUserId == money.me,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final svc = await _service;
      await svc.createGroupSettlement(
        widget.groupId,
        CreateSettlementRequest(
          groupId: widget.groupId,
          fromUserId: r.fromUserId,
          toUserId: r.toUserId,
          amount: r.amount,
        ),
      );
      if (!mounted) return;
      AppToast.success(context, l10n.expenseSettlementRecorded);
      await _load();
    } catch (e) {
      if (mounted) AppToast.error(context, l10n.expenseSettlementFailed);
      // It may have been recorded with only the answer lost: then it shows as
      // waiting and is not offered a second time.
      if (mounted) await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _answer(Settlement s, {required bool confirm}) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() => _busy = true);
    try {
      final svc = await _service;
      if (confirm) {
        await svc.confirmSettlement(s.id);
      } else {
        await svc.declineSettlement(s.id);
      }
      await _load();
    } catch (_) {
      if (mounted) {
        AppToast.error(context, l10n.expenseSettlementResponseFailed);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final money = _money;
    return Scaffold(
      // The household's name; the line under it says whose money this is.
      appBar: MitlistAppBar.titleText(
        widget.householdName,
        showStandardActions: false,
      ),
      body: AppRefresh(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(MitlistSpacing.md),
          children: [
            Text(
              l10n.formerMoneyIntro,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: MitlistSpacing.md),
            if (_error != null && money == null) ...[
              AppAlert(
                type: AppAlertType.error,
                message: friendlyErrorMessage(_error!, l10n),
              ),
              const SizedBox(height: MitlistSpacing.md),
              AppButton(
                text: l10n.commonRetry,
                variant: AppButtonVariant.outline,
                onPressed: _load,
              ),
            ] else if (money == null)
              const Padding(
                padding: EdgeInsets.all(MitlistSpacing.xl),
                child: Center(child: AppSpinner.page()),
              )
            else
              ..._body(money, l10n),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(_FormerMoney money, AppLocalizations l10n) {
    final theme = Theme.of(context);
    // The summary names only the people it pairs the reader with; the list
    // of households they left names everyone they have money with there.
    final household = ref
        .watch(formerHouseholdsProvider)
        .valueOrNull
        ?.where((h) => h.id == widget.groupId)
        .firstOrNull;
    final names = {...?household?.people, ...money.names};
    String name(String id) => names[id] ?? '';
    final mine = money.toSettle;
    final toAnswer = [
      for (final s in money.settlements)
        if (s.status == SettlementStatus.pending &&
            !s.isLocal &&
            s.counterpartyId == money.me)
          s,
    ];
    final waiting = [
      for (final s in money.settlements)
        if (s.status == SettlementStatus.pending && s.createdBy == money.me) s,
    ];
    final dayFormat =
        DateFormat.MMMd(Localizations.localeOf(context).toLanguageTag());
    Widget label(String text) => Padding(
          padding: const EdgeInsets.only(
            left: MitlistSpacing.xs,
            top: MitlistSpacing.md,
            bottom: MitlistSpacing.sm,
          ),
          child: Semantics(
            header: true,
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        );
    Widget row({
      required String title,
      String? detail,
      String? amount,
      List<Widget> actions = const [],
    }) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge),
                        if (detail != null)
                          Text(detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  if (amount != null) ...[
                    const SizedBox(width: MitlistSpacing.sm),
                    Text(amount,
                        style: MitlistTypography.figure(
                            color: theme.colorScheme.onSurface)),
                  ],
                ],
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: MitlistSpacing.sm),
                Wrap(
                  spacing: MitlistSpacing.sm,
                  runSpacing: MitlistSpacing.sm,
                  children: actions,
                ),
              ],
            ],
          ),
        );
    List<Widget> rows(List<Widget> items) => [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const AppDivider(),
            items[i],
          ],
        ];

    return [
      // Nothing to settle but a payment waiting: not settled yet, and the
      // payments below say so.
      if (mine.isNotEmpty || money.suggested.isEmpty)
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: mine.isEmpty
                ? [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: MitlistSpacing.sm),
                      child: Text(l10n.expenseAllSettled,
                          style: theme.textTheme.bodyLarge),
                    ),
                  ]
                : rows([
                    for (final r in mine)
                      row(
                        title: r.fromUserId == money.me
                            ? l10n.expenseSuggestYouPay(r.toDisplayName)
                            : l10n.expenseSuggestPaysYou(r.fromDisplayName),
                        amount: _amount(r.amount),
                        actions: [
                          AppButton(
                            key: ValueKey(
                                'former-settle-${r.fromUserId}-${r.toUserId}'),
                            text: l10n.expenseSettleUp,
                            size: AppButtonSize.sm,
                            variant: AppButtonVariant.outline,
                            onPressed: _busy ? null : () => _settle(r, money),
                          ),
                        ],
                      ),
                  ]),
          ),
        ),
      if (toAnswer.isNotEmpty || waiting.isNotEmpty) ...[
        label(l10n.formerMoneyPayments),
        AppCard(
          variant: AppCardVariant.outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows([
              for (final s in toAnswer)
                row(
                  title: s.fromUserId == money.me
                      ? l10n.expenseSettlementYouPaid(name(s.toUserId))
                      : l10n.expenseSettlementPaidYou(name(s.fromUserId)),
                  detail: l10n.expenseSettlementNeedsYou,
                  amount: _amount(s.amount),
                  actions: [
                    AppButton(
                      text: l10n.expenseSettlementConfirmAction,
                      size: AppButtonSize.sm,
                      variant: AppButtonVariant.outline,
                      onPressed: _busy ? null : () => _answer(s, confirm: true),
                    ),
                    AppButton(
                      text: l10n.expenseSettlementDeclineAction,
                      size: AppButtonSize.sm,
                      variant: AppButtonVariant.ghost,
                      onPressed:
                          _busy ? null : () => _answer(s, confirm: false),
                    ),
                  ],
                ),
              for (final s in waiting)
                row(
                  title: s.fromUserId == money.me
                      ? l10n.expenseSettlementYouPaid(name(s.toUserId))
                      : l10n.expenseSettlementPaidYou(name(s.fromUserId)),
                  detail: l10n.expenseSettlementWaiting,
                  amount: _amount(s.amount),
                ),
            ]),
          ),
        ),
      ],
      if (money.expenses.isNotEmpty) ...[
        label(l10n.formerMoneyExpenses),
        AppCard(
          variant: AppCardVariant.outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows([
              for (final e in money.expenses)
                row(
                  title: e.description,
                  detail: [
                    dayFormat.format(e.date.toLocal()),
                    if (e.netFor(money.me) case final net? when net < 0)
                      l10n.expenseRowYouOwe(_amount(-net))
                    else if (e.netFor(money.me) case final net? when net > 0)
                      l10n.expenseRowYouLent(_amount(net)),
                  ].join(' · '),
                  amount: formatCurrency(e.amount, e.currency,
                      locale: l10n.localeName),
                ),
            ]),
          ),
        ),
      ],
      const SizedBox(height: MitlistSpacing.xl),
    ];
  }
}
