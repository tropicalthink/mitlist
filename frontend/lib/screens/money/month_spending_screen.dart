import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../l10n/app_localizations.dart';
import '../../models/finance_models.dart';
import '../../providers/finance_provider.dart';
import '../../repositories/finance_repository.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../theme/typography.dart';
import '../../utils/expense_categories.dart';
import '../../utils/format_currency.dart';
import '../../moments/moment_director.dart';
import '../../utils/month_spending.dart';
import '../../widgets/app_divider.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../utils/silent_failure.dart';

/// What the household spent in a month, by category, against the month
/// before. A tap on a category shows its expenses in place. Reads the
/// expenses saved on the phone first, then fills in older ones from the
/// server when it answers.
class MonthSpendingScreen extends ConsumerStatefulWidget {
  const MonthSpendingScreen({
    super.key,
    required this.groupId,
    required this.currency,
    this.month,
    this.now,
  });

  final String groupId;
  final String currency;

  /// The month it opens on; this one when null.
  final DateTime? month;

  /// "This month"; the clock unless a test sets it.
  final DateTime? now;

  static Future<void> open(
    BuildContext context, {
    required String groupId,
    required String currency,
    DateTime? month,
  }) =>
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => MonthSpendingScreen(
            groupId: groupId, currency: currency, month: month),
      ));

  @override
  ConsumerState<MonthSpendingScreen> createState() =>
      _MonthSpendingScreenState();
}

/// How many expenses one server read asks for, and how many reads one
/// month may take.
const int _pageSize = 100;
const int _maxPages = 5;

class _MonthSpendingScreenState extends ConsumerState<MonthSpendingScreen> {
  late final DateTime _thisMonth = monthOf(widget.now ?? DateTime.now());
  late DateTime _month = switch (widget.month) {
    // What is dated ahead has no month of its own to show yet.
    final month? when month.isBefore(_thisMonth) => monthOf(month),
    _ => _thisMonth,
  };
  final Map<String, Expense> _expenses = {};
  FinanceRepository? _repo;
  StreamSubscription<List<Expense>>? _savedSub;
  int _remoteOffset = 0;
  bool _remoteDone = false;
  bool _loading = true;

  /// Older expenses are on their way: "nothing spent" is not known yet.
  bool _filling = false;
  String? _open;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final repo = await ref.read(financeRepositoryProvider.future);
      _repo = repo;
      for (final e in await repo.getExpensesByGroupOnce(widget.groupId)) {
        _expenses[e.id] = e;
      }
      // An expense added just before this opened goes out meanwhile and
      // comes back from the server under its own id: the saved row follows.
      _savedSub = repo.watchExpensesByGroup(widget.groupId).listen((rows) {
        if (!mounted) return;
        setState(() {
          for (final e in rows) {
            _expenses[e.id] = e;
          }
        });
      });
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    if (mounted) setState(() => _loading = false);
    await _fillFromServer();
  }

  /// Reads older pages until the month before the one shown is covered.
  Future<void> _fillFromServer() async {
    _filling = !_remoteDone;
    final needFrom = DateTime(_month.year, _month.month - 1);
    try {
      final service = await ref.read(financeServiceProviderAsync.future);
      for (var page = 0; page < _maxPages && !_remoteDone; page++) {
        final oldest = _remoteOffset == 0
            ? null
            : _expenses.values
                .map((e) => e.date.toLocal())
                .reduce((a, b) => a.isBefore(b) ? a : b);
        if (oldest != null && oldest.isBefore(needFrom)) break;
        final rows = await service.listExpenses(
          widget.groupId,
          limit: _pageSize,
          offset: _remoteOffset,
        );
        _remoteOffset += rows.length;
        if (rows.length < _pageSize) _remoteDone = true;
        for (final e in rows) {
          _expenses.putIfAbsent(e.id, () => e);
        }
        if (mounted) setState(() {});
      }
    } catch (_) {
      // Offline: what the phone has saved is what shows.
    }
    if (mounted) setState(() => _filling = false);
  }

  @override
  void dispose() {
    unawaited(_savedSub?.cancel());
    super.dispose();
  }

  /// Each expense once: one saved here under a local id that has since
  /// synced is the same expense as the server's copy under its own id.
  List<Expense> get _counted {
    final byId = <String, Expense>{};
    for (final e in _expenses.values) {
      byId.putIfAbsent(_repo?.resolveId(e.id) ?? e.id, () => e);
    }
    return byId.values.toList();
  }

  void _moveMonth(int by) {
    MomentDirector.of(context).touch();
    setState(() {
      _month = DateTime(_month.year, _month.month + by);
      _open = null;
    });
    unawaited(_fillFromServer());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final spending = monthSpending(_counted, _month);
    final monthLabel = DateFormat.yMMMM(l10n.localeName).format(_month);
    final atThisMonth = !_month.isBefore(_thisMonth);
    final largest = spending.categories.isEmpty
        ? 0
        : spending.categories
            .map((c) => c.cents > c.previousCents ? c.cents : c.previousCents)
            .reduce((a, b) => a > b ? a : b);
    String money(int cents) => formatCurrency(cents, widget.currency);

    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.monthSpendingTitle,
        showStandardActions: false,
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: MitlistSpacing.xl),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.xs),
            child: Row(
              children: [
                IconButton(
                  tooltip: l10n.monthSpendingPrevious,
                  icon: const AppIcon(name: 'chevronLeft'),
                  onPressed: () => _moveMonth(-1),
                ),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      monthLabel,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.monthSpendingNext,
                  icon: AppIcon(
                    name: 'chevronRight',
                    color: atThisMonth ? scheme.outlineVariant : null,
                  ),
                  onPressed: atThisMonth ? null : () => _moveMonth(1),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(MitlistSpacing.md,
                MitlistSpacing.sm, MitlistSpacing.md, MitlistSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Until the saved expenses are read there is no amount to
                // say: the lines keep their room, never a made-up zero.
                Text(
                  _loading ? '' : money(spending.total),
                  key: const ValueKey('month-spending-total'),
                  style: textTheme.headlineMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()]),
                ),
                const SizedBox(height: MitlistSpacing.xs),
                Text(
                  _loading
                      ? ''
                      : l10n.monthSpendingLastMonth(
                          money(spending.previousTotal)),
                  style: textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const AppDivider(),
          if (!_loading && !_filling && spending.total == 0)
            Padding(
              padding: const EdgeInsets.all(MitlistSpacing.md),
              child: Text(
                l10n.monthSpendingNothing(monthLabel),
                style: textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          for (final category in spending.categories) ...[
            _CategoryRow(
              category: category,
              largest: largest,
              money: money,
              open: _open == category.key,
              onTap: () {
                MomentDirector.of(context).touch();
                setState(
                    () => _open = _open == category.key ? null : category.key);
              },
            ),
            const AppDivider(),
          ],
        ],
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.category,
    required this.largest,
    required this.money,
    required this.open,
    required this.onTap,
  });

  final CategorySpending category;
  final int largest;
  final String Function(int cents) money;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final icon = expenseCategoryIcon(category.key);
    final label = expenseCategoryLabel(l10n, category.key);
    final dateFormat = DateFormat.MMMd(l10n.localeName);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTap(
          ink: true,
          expanded: open,
          onTap: category.expenses.isEmpty ? null : onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MitlistSpacing.md,
                vertical: MitlistSpacing.sm,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: MitlistSpacing.lg,
                    child: icon == null
                        ? null
                        : Icon(icon, size: 20, color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: MitlistSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleSmall,
                              ),
                            ),
                            Text(
                              money(category.cents),
                              maxLines: 1,
                              style: MitlistTypography.figure(
                                  color: scheme.onSurface),
                            ),
                          ],
                        ),
                        const SizedBox(height: MitlistSpacing.xs),
                        _Bar(
                          value: largest == 0 ? 0 : category.cents / largest,
                          previous: largest == 0
                              ? 0
                              : category.previousCents / largest,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: MitlistAnimations.resolve(context, MitlistAnimations.fast),
          curve: MitlistAnimations.easeMove,
          alignment: Alignment.topCenter,
          child: !open
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(
                    left: MitlistSpacing.md +
                        MitlistSpacing.lg +
                        MitlistSpacing.sm,
                    right: MitlistSpacing.md,
                    bottom: MitlistSpacing.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        l10n.monthSpendingLastMonth(
                            money(category.previousCents)),
                        style: textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: MitlistSpacing.xs),
                      for (final e in category.expenses)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              vertical: MitlistSpacing.xs),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  e.description,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodyMedium,
                                ),
                              ),
                              const SizedBox(width: MitlistSpacing.sm),
                              Text(
                                dateFormat.format(e.date.toLocal()),
                                style: textTheme.bodySmall
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                              const SizedBox(width: MitlistSpacing.sm),
                              Text(
                                money(householdCents(e)),
                                style: MitlistTypography.figure(
                                    color: scheme.onSurface,
                                    weight: FontWeight.w500),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// This month as a solid bar, last month as a hairline under it, both
/// against the largest category.
class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.previous});

  final double value;
  final double previous;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget bar(double fraction, double height, Color color) => Align(
          alignment: AlignmentDirectional.centerStart,
          child: FractionallySizedBox(
            widthFactor: fraction.clamp(0.0, 1.0),
            child: Container(height: height, color: color),
          ),
        );
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bar(value, MitlistSpacing.xs, scheme.onSurfaceVariant),
          const SizedBox(height: 2),
          bar(previous, 1, scheme.outline),
        ],
      ),
    );
  }
}
