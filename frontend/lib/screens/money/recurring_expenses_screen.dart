import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_localizations.dart';
import '../../models/finance_models.dart';
import '../../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../../providers/finance_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/list_provider.dart' show sseServiceProvider;
import '../../providers/oauth_provider.dart' show serverFeaturesProvider;
import '../../router.dart' show currentGroupIdProvider;
import '../../services/group_id_validator.dart';
import '../../services/sse_service.dart';
import '../../sheets/expense_creation_sheet.dart';
import '../../theme/spacing.dart';
import '../../theme/typography.dart';
import '../../utils/active_group_context.dart';
import '../../utils/calendar_days.dart';
import '../../utils/coalesced_refresh.dart';
import '../../utils/format_currency.dart';
import '../../utils/friendly_error.dart';
import '../../utils/latest_request_guard.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/load_error_state.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/money_text.dart';
import '../../utils/silent_failure.dart';

class RecurringExpensesScreen extends ConsumerStatefulWidget {
  const RecurringExpensesScreen({super.key});

  @override
  ConsumerState<RecurringExpensesScreen> createState() =>
      _RecurringExpensesScreenState();
}

class _RecurringExpensesScreenState
    extends ConsumerState<RecurringExpensesScreen> {
  bool _isLoading = true;
  String? _error;
  bool _hasHousehold = true;
  final List<RecurringExpense> _items = [];
  Map<String, String> _userLabels = {};

  /// Ids of the household's current members; null until the roster answers
  /// (offline it may never), and then nothing is held back.
  Set<String>? _memberIds;

  /// The household's currency; null until the households are read.
  String? _householdCurrency;
  String? _submittingId;
  String? _groupId;
  final LatestRequestGuard _loadGuard = LatestRequestGuard();

  /// Housemates' rules and the job's runs arrive as SSE events carrying only
  /// ids; a burst of them reads the list once.
  late final CoalescedRefresh<String> _live = CoalescedRefresh((_) => _load());
  StreamSubscription<SseEvent>? _liveSub;
  String? _liveGroupId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _liveSub?.cancel();
    _live.cancel();
    _loadGuard.dispose();
    super.dispose();
  }

  void _listenLive(String groupId) {
    if (_liveGroupId == groupId) return;
    _liveGroupId = groupId;
    _liveSub?.cancel();
    final sse = ref.read(sseServiceProvider);
    unawaited(sse.connect(groupId));
    _liveSub = sse.events.listen((event) {
      if (event.groupId != groupId) return;
      if (event.type.startsWith('recurring_expense:') || event.isResync) {
        _live.schedule(groupId);
      }
    });
  }

  /// Offline-first: the stored list (with queued local changes laid over
  /// it) paints at once, then the network refresh replaces it. Offline the
  /// repository answers from that same cache, so the only error page left is
  /// "never loaded and nothing to show".
  Future<void> _load() async {
    final request = _loadGuard.begin();
    final hadContent = _items.isNotEmpty;
    setState(() {
      _isLoading = !hadContent;
      _error = null;
    });
    try {
      final groups = await ref.read(cachedGroupsProvider.future);
      final groupId = resolveActiveGroupId(
        groups,
        ref.read(currentGroupIdProvider),
      );
      if (!isValidGroupId(groupId)) {
        if (!mounted || !_loadGuard.isCurrent(request)) return;
        setState(() {
          _items.clear();
          _hasHousehold = false;
          _isLoading = false;
        });
        return;
      }
      _groupId = groupId;
      _householdCurrency =
          groups.where((g) => g.id == groupId).firstOrNull?.currency;
      final repo = await ref.read(financeRepositoryProvider.future);
      final labels = await _payerLabels(groupId!);
      _listenLive(groupId);
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      setState(() => _userLabels = labels);
      unawaited(_loadMembers(groupId, request));

      final cached = await repo.getRecurringExpensesOnce(groupId);
      if (cached != null && mounted && _loadGuard.isCurrent(request)) {
        _show(cached);
      }

      final items = await repo.loadRecurringExpenses(groupId);
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      _show(items);
    } catch (e) {
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      if (_items.isNotEmpty) {
        // Something is on screen already; a failed refresh keeps it quietly.
        setState(() => _isLoading = false);
        return;
      }
      setState(() {
        _error = friendlyErrorMessage(e, AppLocalizations.of(context)!);
        _isLoading = false;
      });
    }
  }

  void _show(List<RecurringExpense> items) {
    setState(() {
      _items
        ..clear()
        ..addAll(items);
      _hasHousehold = true;
      _isLoading = false;
      _error = null;
    });
  }

  /// Display names from the cached balances (the money screen keeps them
  /// fresh); only when nothing is cached yet does it ask the server, and a
  /// failure there just leaves ids unresolved.
  Future<Map<String, String>> _payerLabels(String groupId) async {
    FinanceSummary? summary;
    try {
      final repo = await ref.read(financeRepositoryProvider.future);
      summary = await repo.getSummaryOnce(groupId);
      if (summary == null) {
        final service = await ref.read(financeServiceProviderAsync.future);
        summary = await service.getFinanceSummary(groupId);
      }
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    return {
      for (final e in summary?.balances ?? const <BalanceEntry>[])
        e.userId: e.displayName,
    };
  }

  Future<void> _loadMembers(String groupId, int request) async {
    try {
      final service = await ref.read(groupServiceProviderAsync.future);
      final members = await service.listMembers(groupId);
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      _memberIds = {
        for (final m in members)
          if (m.isActive) m.userId,
      };
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  /// Repaints from the local cache after a queued write, without waiting on
  /// the network.
  Future<void> _reloadFromCache() async {
    final groupId = _groupId;
    if (groupId == null) return;
    final repo = await ref.read(financeRepositoryProvider.future);
    final items = await repo.getRecurringExpensesOnce(groupId);
    if (!mounted || items == null) return;
    _show(items);
  }

  Future<void> _toggleActive(RecurringExpense item) async {
    final l10n = AppLocalizations.of(context)!;
    final groupId = _groupId;
    if (groupId == null) return;
    // The job paused a rule whose payer left, and the server refuses to
    // resume it until someone living here pays it. Someone in the split
    // moving out does not stop it: the job leaves them out (D-62).
    final members = _memberIds;
    if (!item.isActive && members != null && !members.contains(item.payerId)) {
      AppToast.error(context,
          l10n.notificationRecurringExpensePausedMemberLeft(item.description));
      return;
    }
    // Likewise one kept in another currency than the household's: the
    // server refuses to resume it until it is moved to that currency.
    final currency = _householdCurrency;
    if (!item.isActive &&
        currency != null &&
        item.currency.isNotEmpty &&
        item.currency != currency) {
      AppToast.error(context,
          l10n.notificationRecurringExpensePausedCurrency(item.description));
      return;
    }
    setState(() => _submittingId = item.id);
    try {
      final repo = await ref.read(financeRepositoryProvider.future);
      await repo.updateRecurringExpenseOfflineFirst(
        groupId,
        item.id,
        UpdateRecurringExpenseRequest(isActive: !item.isActive),
      );
      await _reloadFromCache();
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, l10n.recurringCouldNotUpdate);
    } finally {
      if (mounted) setState(() => _submittingId = null);
    }
  }

  Future<void> _deleteItem(String id) async {
    final l10n = AppLocalizations.of(context)!;
    final groupId = _groupId;
    if (groupId == null) return;
    setState(() => _submittingId = id);
    try {
      final repo = await ref.read(financeRepositoryProvider.future);
      await repo.deleteRecurringExpenseOfflineFirst(groupId, id);
      await _reloadFromCache();
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, l10n.recurringCouldNotDelete);
    } finally {
      if (mounted) setState(() => _submittingId = null);
    }
  }

  String _formatFrequency(String frequency) {
    final l10n = AppLocalizations.of(context)!;
    return switch (frequency) {
      'daily' => l10n.recurringFrequencyDaily,
      'weekly' => l10n.recurringFrequencyWeekly,
      'biweekly' => l10n.recurringFrequencyBiweekly,
      'monthly' => l10n.recurringFrequencyMonthly,
      'quarterly' => l10n.recurringFrequencyQuarterly,
      'yearly' => l10n.recurringFrequencyYearly,
      _ => frequency,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: MitlistAppBar(title: Text(l10n.recurringAppBarTitle)),
      body: _buildBody(),
      // The empty state carries its own add button; one is enough.
      floatingActionButton:
          !_hasHousehold || _isLoading || _error != null || _items.isEmpty
              ? null
              : AppButton(
                  size: AppButtonSize.lg,
                  onPressed: () => _openSheet(),
                  text: l10n.recurringAddRecurring,
                  icon: const AppIcon(name: 'plus'),
                  tooltip: l10n.recurringAddRecurringTooltip,
                ),
    );
  }

  Widget _buildBody() {
    return RefreshIndicator(
      color: Theme.of(context).colorScheme.primary,
      onRefresh: _load,
      child: _buildBodyContent(),
    );
  }

  Widget _wrapForRefresh(Widget child) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: child,
          ),
        );
      },
    );
  }

  Widget _buildBodyContent() {
    final l10n = AppLocalizations.of(context)!;
    if (_isLoading) {
      return ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(MitlistSpacing.md),
        itemCount: 6,
        itemBuilder: (_, __) => const Padding(
          padding: EdgeInsets.only(bottom: MitlistSpacing.sm),
          child: AppSkeleton(width: double.infinity, height: 72),
        ),
      );
    }
    if (_error != null) {
      return _wrapForRefresh(
        LoadErrorState(
          title: l10n.loadErrorRecurring,
          message: _error,
          onRetry: _load,
        ),
      );
    }
    if (!_hasHousehold) {
      return _wrapForRefresh(
        Center(
          child: AppEmptyState(
            title: l10n.commonNoHousehold,
            description: l10n.recurringNoHouseholdDesc,
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return _wrapForRefresh(
        Center(
          child: AppEmptyState(
            title: l10n.recurringNoRecurringTitle,
            description: l10n.recurringNoRecurringDesc,
            action: AppButton(
              text: l10n.recurringAddRecurring,
              icon: const AppIcon(name: 'plus'),
              onPressed: () => _openSheet(),
            ),
          ),
        ),
      );
    }
    final divider = Theme.of(context).colorScheme.outlineVariant;
    // Without an admin (D-82) only someone in a repeating expense deletes
    // it; a person who cannot is not offered it.
    final seniority =
        ref.watch(serverFeaturesProvider).valueOrNull?.householdSeniority ??
            false;
    final me = ref.watch(currentUserIdProvider).valueOrNull;
    bool mayDelete(RecurringExpense item) =>
        !seniority || me == null || item.deletableBy(me) != false;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        MitlistSpacing.md,
        MitlistSpacing.md,
        MitlistSpacing.md,
        MitlistSpacing.fabClearanceOf(context),
      ),
      children: [
        AppCard(
          variant: AppCardVariant.outlined,
          padding: AppCardPadding.none,
          child: Column(
            children: [
              for (var i = 0; i < _items.length; i++) ...[
                if (i > 0) Divider(height: 1, thickness: 1, color: divider),
                _RecurringRow(
                  item: _items[i],
                  payerName: _userLabels[_items[i].payerId] ?? '',
                  formatFrequency: _formatFrequency,
                  onEdit: () => _openSheet(existing: _items[i]),
                  onToggle: () => _toggleActive(_items[i]),
                  onDelete: mayDelete(_items[i])
                      ? () => _deleteItem(_items[i].id)
                      : null,
                  isSubmitting: _submittingId == _items[i].id,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Both create and edit route through the one expense editor, so a recurring
  /// rule gets the same payer, split, category and currency handling as a
  /// one-off expense instead of a parallel, thinner form.
  Future<void> _openSheet({RecurringExpense? existing}) async {
    final saved = await ExpenseCreationSheet.showRecurring(
      context,
      existing: existing,
    );
    if (saved != true || !mounted) return;
    // The sheet queued the change; show it now, then refresh when reachable.
    await _reloadFromCache();
    if (mounted) await _load();
  }
}

enum _RecurringAction { toggle, delete }

/// One rule as a row: what it is and how much on the first line, how often
/// and when next on the second. Pausing and deleting sit behind one menu so
/// the row has a single tap target besides itself.
class _RecurringRow extends StatelessWidget {
  final RecurringExpense item;
  final String payerName;
  final String Function(String frequency) formatFrequency;
  final VoidCallback onEdit;
  final VoidCallback onToggle;

  /// Null when the reader may not delete the rule: the menu leaves it out.
  final VoidCallback? onDelete;
  final bool isSubmitting;

  const _RecurringRow({
    required this.item,
    required this.payerName,
    required this.formatFrequency,
    required this.onEdit,
    required this.onToggle,
    this.onDelete,
    required this.isSubmitting,
  });

  Future<void> _confirmDelete(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: l10n.recurringDeleteTitle,
      body: Text(l10n.recurringDeleteBody),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          color: AppButtonColor.neutral,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        const SizedBox(width: MitlistSpacing.sm),
        AppButton(
          text: l10n.commonDelete,
          color: AppButtonColor.error,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (confirmed == true) onDelete?.call();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final isActive = item.isActive;
    final muted = scheme.onSurfaceVariant;
    final meta = [
      formatFrequency(item.frequency),
      isActive
          ? l10n.recurringNextDate(_formatDate(item.nextDue, l10n))
          : l10n.recurringPaused,
      if (payerName.isNotEmpty) payerName,
    ].join(' · ');

    return InkWell(
      onTap: isSubmitting ? null : onEdit,
      child: Semantics(
        button: true,
        hint: l10n.recurringEditTooltip,
        child: Padding(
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
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Expanded(
                          child: Text(
                            item.description,
                            style: textTheme.bodyLarge?.copyWith(
                              color: isActive ? scheme.onSurface : muted,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: MitlistSpacing.sm),
                        MoneyText(
                          formatCurrency(item.amount, item.currency),
                          maxLines: 1,
                          style: MitlistTypography.money(
                            color: isActive ? scheme.onSurface : muted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: MitlistSpacing.space0_5),
                    Text(
                      meta,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(color: muted),
                    ),
                    if (item.splitEveryone == true)
                      Text(
                        l10n.recurringSplitEveryone,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(color: muted),
                      ),
                  ],
                ),
              ),
              if (isSubmitting)
                const SizedBox(
                  width: MitlistSpacing.space11,
                  height: MitlistSpacing.space11,
                  child: Center(
                    child: SizedBox(
                      width: MitlistSpacing.space5,
                      height: MitlistSpacing.space5,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else
                PopupMenuButton<_RecurringAction>(
                  icon: AppIcon(name: 'ellipsisVertical', color: muted),
                  tooltip: l10n.commonOptions,
                  onSelected: (action) {
                    switch (action) {
                      case _RecurringAction.toggle:
                        onToggle();
                      case _RecurringAction.delete:
                        _confirmDelete(context);
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: _RecurringAction.toggle,
                      child: Text(
                        isActive
                            ? l10n.recurringPauseTooltip
                            : l10n.recurringResumeTooltip,
                      ),
                    ),
                    if (onDelete != null)
                      PopupMenuItem(
                        value: _RecurringAction.delete,
                        child: Text(
                          l10n.recurringDeleteTooltip,
                          style: TextStyle(color: scheme.error),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime date, AppLocalizations l10n) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(date.year, date.month, date.day);
    final diff = daysBetween(today, d);
    if (diff == 0) return l10n.expenseToday;
    if (diff == 1) return l10n.recurringTomorrow;
    if (diff == -1) return l10n.expenseYesterday;
    return d.year == today.year
        ? DateFormat.MMMd().format(date)
        : DateFormat.yMMMd().format(date);
  }
}
