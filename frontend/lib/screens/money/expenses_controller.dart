import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' hide mergeSort;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:logger/logger.dart';

import '../../l10n/app_localizations.dart';
import '../../models/auth_models.dart';
import '../../models/finance_models.dart';
import '../../models/group_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/finance_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/list_provider.dart' show sseServiceProvider;
import '../../providers/oauth_provider.dart' show serverFeaturesProvider;
import '../../repositories/finance_repository.dart';
import '../../router.dart' show currentGroupIdProvider;
import '../../services/tabs_ahead.dart';
import '../../services/group_id_validator.dart';
import '../../services/response_cache_interceptor.dart';
import '../../services/sse_service.dart';
import '../../utils/active_group_context.dart';
import '../../utils/coalesced_refresh.dart';
import '../../utils/format_currency.dart';
import '../../utils/calendar_days.dart';
import '../../utils/live_events.dart';
import '../../utils/member_names.dart';
import 'settlement_response.dart';
import '../../utils/silent_failure.dart';

// ---------------------------------------------------------------------------
// Display models
// ---------------------------------------------------------------------------

/// An expense mapped for display: amounts in major units, currency
/// conversion info, and the resolved payer label.
class ExpenseDisplay {
  final String id;
  final String description;
  final double amount;
  final double baseAmount;
  final double fxRate;
  final String baseCurrency;
  final String payer;

  /// The payer's user id, for their colour and initials.
  final String payerId;
  final bool payerIsMe;
  final String currency;
  final String category;
  final DateTime date;
  final DateTime createdAt;
  final String notes;

  /// What this expense means for the reader, in the household currency's
  /// minor units: positive they lent it, negative they owe it, 0 or null
  /// (splits not known yet) says nothing. Same math as the balance.
  final int? myNetMinor;

  /// Whether the reader may delete it without an admin (D-82): their money
  /// is in it, or they added it. Null when that is not known.
  final bool? deletableByMe;

  const ExpenseDisplay({
    required this.id,
    required this.description,
    required this.amount,
    required this.baseAmount,
    required this.fxRate,
    required this.baseCurrency,
    required this.payer,
    this.payerId = '',
    this.payerIsMe = false,
    required this.currency,
    required this.category,
    required this.date,
    required this.createdAt,
    this.notes = '',
    this.myNetMinor,
    this.deletableByMe,
  });

  /// True when this expense was recorded in a currency other than the
  /// household base currency and therefore carries a conversion.
  bool get isConverted => fxRate != 1.0 || currency != baseCurrency;
}

/// An expense of the reader's household. What it means for them is worked out
/// when its row shows: Money opens with two years of expenses and a dozen
/// rows.
class _SharedExpense extends ExpenseDisplay {
  _SharedExpense(this._expense, this._reader,
      {required super.payer, required super.baseCurrency})
      : super(
          id: _expense.id,
          description: _expense.description,
          amount: _expense.amount / 100.0,
          baseAmount: _expense.baseAmount / 100.0,
          fxRate: _expense.fxRate,
          payerId: _expense.payerId,
          payerIsMe: _expense.payerId == _reader,
          currency: _expense.currency,
          category: _expense.category,
          date: _expense.date,
          createdAt: _expense.createdAt,
          notes: _expense.notes,
        );

  final Expense _expense;
  final String? _reader;

  @override
  int? get myNetMinor => switch (_reader) {
        final reader? => _expense.netFor(reader),
        null => null,
      };

  @override
  bool? get deletableByMe => switch (_reader) {
        final reader? => _expense.deletableBy(reader),
        null => null,
      };
}

/// The expenses of one month and what they come to.
class ExpenseGroupDisplay {
  final String label;
  final List<ExpenseDisplay> expenses;

  /// The month's first day.
  final DateTime date;

  /// What the household spent, in its own currency.
  final String total;

  const ExpenseGroupDisplay({
    required this.label,
    required this.expenses,
    required this.date,
    this.total = '',
  });
}

/// A month put into words when its header shows.
class _Month implements ExpenseGroupDisplay {
  _Month(this.date, this._currency);

  @override
  final DateTime date;

  final String _currency;

  @override
  final List<ExpenseDisplay> expenses = [];

  @override
  late final String label = toBeginningOfSentenceCase(
      (date.year == DateTime.now().year
              ? DateFormat.MMMM()
              : DateFormat.yMMMM())
          .format(date));

  @override
  late final String total = formatCurrency(
    expenses.fold(0, (sum, e) => sum + (e.baseAmount * 100).round()),
    _currency,
  );
}

class SettlementSuggestionDisplay {
  final String from;
  final String to;
  final String fromLabel;
  final String toLabel;
  final double amount;

  const SettlementSuggestionDisplay({
    required this.from,
    required this.to,
    required this.fromLabel,
    required this.toLabel,
    required this.amount,
  });
}

/// A settlement mapped for display: labels resolved, amount in major units.
class SettlementDisplay {
  final String id;
  final String fromLabel;
  final String toLabel;
  final bool fromIsMe;
  final bool toIsMe;
  final double amount;
  final SettlementStatus status;

  /// True when the current user must confirm/decline this settlement.
  final bool needsMyResponse;

  /// True when the current user recorded it and is waiting on the other party.
  final bool isMine;

  final DateTime createdAt;

  /// True while this settlement is only in the local outbox. The server has
  /// never seen it, so any action needing a server id must be withheld — and
  /// the row should say it is waiting rather than look like a normal pending
  /// settlement the counterparty could already act on.
  final bool isPendingSync;

  const SettlementDisplay({
    required this.id,
    required this.fromLabel,
    required this.toLabel,
    this.fromIsMe = false,
    this.toIsMe = false,
    required this.amount,
    required this.status,
    required this.needsMyResponse,
    required this.isMine,
    required this.createdAt,
    this.isPendingSync = false,
  });
}

class BalanceDisplayEntry {
  final String userId;
  final String name;
  final double amount;

  const BalanceDisplayEntry({
    required this.userId,
    required this.name,
    required this.amount,
  });
}

// ---------------------------------------------------------------------------
// Controller
// ---------------------------------------------------------------------------

/// Owns all data + side-effect state for [ExpensesScreen]: the timeline
/// expenses, settlement suggestions, balances, and every mutation (settle,
/// delete). The screen keeps only BuildContext-bound concerns (tab
/// selection/persistence, dialogs, snackbars, scroll) and listens
/// to this controller for rebuilds.
///
/// Mutation methods are intentionally UI-agnostic: they perform the write and
/// **throw** on failure so the screen can show the operation-specific
/// message, mirroring `ListDetailController`.
///
/// Localized labels (date-bucket headers, the "you" label) need an
/// [AppLocalizations] instance, which this BuildContext-free controller
/// cannot look up itself. [load] takes it as a parameter and caches the most
/// recent instance for background provider listeners that fire without a
/// fresh one; those listeners therefore use the last-loaded locale rather
/// than re-resolving it live, a minor divergence from the pre-refactor
/// screen (which always read `AppLocalizations.of(context)` at
/// callback-fire time).
class ExpensesController extends ChangeNotifier {
  ExpensesController({required this.ref});

  final WidgetRef ref;
  static const int pageLimit = 50;

  final Logger _logger = Logger();

  bool _disposed = false;

  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isLoadingMore = false;
  bool _hasMore = true;

  /// The load itself threw.
  bool _failed = false;

  /// The server could not be asked for the expenses.
  bool _refreshFailed = false;
  bool _hasPageError = false;
  bool _hasHousehold = false;
  bool _isSettling = false;

  double _balance = 0;

  /// The balance was read for a known person: until then [_balance] is an
  /// unknown, not a zero.
  bool _balanceKnown = false;

  /// The visit's first server read is still on its way.
  bool _awaitingServer = false;
  int _openBalanceCount = 0;
  String? _groupId;
  String _groupCurrency = 'USD';
  Map<String, String> _userLabels = {};
  Map<String, String> _memberNames = {};
  Map<String, String> _memberFullNames = {};
  List<GroupMemberProfile> _members = const [];
  final List<ExpenseDisplay> _timelineExpenses = [];
  List<ExpenseGroupDisplay> _timelineGroups = [];
  List<SettlementSuggestionDisplay> _suggestions = [];
  List<BalanceDisplayEntry> _balances = [];
  List<Settlement> _settlements = [];
  bool _isRespondingToSettlement = false;

  /// Settlements read since the visit's first network answer: only changes
  /// after it are a housemate's payment arriving (plan 072), never what the
  /// first load brings.
  bool _settlementsLive = false;
  Map<String, String> _arrivals = const {};

  /// The household the cache listeners below are bound to, and their
  /// subscriptions. Rebound on a household switch so a stale group's stream
  /// can never repaint the screen with another household's money.
  String? _listeningGroupId;
  final List<ProviderSubscription<Object?>> _subscriptions = [];
  StreamSubscription<SseEvent>? _liveSub;

  /// What a housemate's change needs refetched. A burst of their events
  /// costs one fetch of each.
  late final CoalescedRefresh<_LiveFeed> _live = CoalescedRefresh(_refreshLive);

  /// Says this screen fetches its household's live changes itself.
  Set<String>? _liveScreens;
  String? _currentUserId;
  AppLocalizations? _l10n;

  // ---- Reactive getters -----------------------------------------------------

  bool get isLoading => _isLoading;
  bool get isRefreshing => _isRefreshing;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasMore => _hasMore;

  /// Nothing to show, and it did not come: neither here nor "no expenses
  /// yet", which would be a guess about a household this device never read.
  bool get loadFailed =>
      _failed || _refreshFailed && _timelineExpenses.isEmpty && !_balanceKnown;
  bool get hasPageError => _hasPageError;
  bool get hasHousehold => _hasHousehold;
  bool get isSettling => _isSettling;
  double get balance => _balance;

  /// Whether [balance] is what the person owes or is owed, rather than not
  /// read yet (the expenses land before the summary; a first load failed).
  bool get balanceKnown => _balanceKnown;

  /// The balance is not known, and the server may still say it.
  bool get balancePending => !_balanceKnown && _awaitingServer;
  int get openBalanceCount => _openBalanceCount;
  String? get groupId => _groupId;
  String? get currentUserId => _currentUserId;

  /// The household's members as last read, former ones included.
  List<GroupMemberProfile> get members => _members;

  /// Whether this server runs households without an admin (D-82).
  bool get _seniority =>
      ref.read(serverFeaturesProvider).valueOrNull?.householdSeniority ?? false;

  /// False until the household records its first expense or settlement (the
  /// summary only has entries for members with money activity). "Nothing to
  /// settle" and "nothing recorded yet" are different empty states.
  bool get hasMoneyActivity =>
      _balances.isNotEmpty || _timelineGroups.isNotEmpty;
  String get groupCurrency => _groupCurrency;
  Map<String, String> get userLabels => _userLabels;

  /// Initials per user id, from the full name ("AD" for Aylin Demir).
  Map<String, String> get initialsByMember => {
        for (final e in _memberFullNames.entries)
          e.key: memberInitials(e.value),
      };

  /// Member ids, the stable order [MemberColors] numbers colours by.
  Iterable<String> get roster => _memberFullNames.keys;

  /// The members are being read for the first time on this device: a badge
  /// drawn now would change its colour and letters a moment later.
  bool get membersPending => _membersPending;
  bool _membersPending = false;
  List<ExpenseGroupDisplay> get timelineGroups => _timelineGroups;
  List<BalanceDisplayEntry> get balances => _balances;
  bool get isRespondingToSettlement => _isRespondingToSettlement;

  /// Payments to the reader that arrived from a housemate during this visit
  /// (they recorded it, or confirmed the one the reader recorded), by
  /// settlement id, with the payer's id. The screen takes them once
  /// ([takeArrivals]).
  Map<String, String> get arrivals => _arrivals;

  Map<String, String> takeArrivals() {
    final taken = _arrivals;
    _arrivals = const {};
    return taken;
  }

  /// Who the reader's balance is with: the other side of every suggested
  /// payment they are in, those already recorded and waiting included.
  Set<String> counterparts() {
    final me = _currentUserId;
    if (me == null) return const {};
    return {
      for (final s in _suggestions)
        if (s.from == me) s.to else if (s.to == me) s.from,
    };
  }

  void _setSettlements(List<Settlement> next) {
    final me = _currentUserId;
    if (_settlementsLive && me != null) {
      final before = {for (final s in _settlements) s.id: s.status};
      final arrived = <String, String>{};
      for (final s in next) {
        if (s.toUserId != me || s.fromUserId == me || s.isLocal) continue;
        final was = before[s.id];
        final confirmedByThem = was == SettlementStatus.pending &&
            s.status == SettlementStatus.confirmed &&
            s.createdBy == me;
        final sentByThem = !before.containsKey(s.id) &&
            s.status == SettlementStatus.pending &&
            s.createdBy != me;
        if (confirmedByThem || sentByThem) arrived[s.id] = s.fromUserId;
      }
      if (arrived.isNotEmpty) _arrivals = {..._arrivals, ...arrived};
    }
    _settlements = next;
  }

  /// Suggestions, minus pairs that already have a pending settlement recorded
  /// in the same direction — prevents double-settling while one awaits
  /// confirmation.
  List<SettlementSuggestionDisplay> get suggestions {
    final pendingPairs = {
      for (final s in _settlements)
        if (s.coversDebt) '${s.fromUserId}>${s.toUserId}',
    };
    return _suggestions
        .where((sug) => !pendingPairs.contains('${sug.from}>${sug.to}'))
        .toList();
  }

  /// Pending settlements the current user must confirm or decline.
  List<SettlementDisplay> get settlementsNeedingMyResponse =>
      _settlementDisplays()
          .where(
              (s) => s.status == SettlementStatus.pending && s.needsMyResponse)
          .toList();

  /// Pending settlements the current user recorded, awaiting the other party.
  List<SettlementDisplay> get settlementsAwaitingOthers => _settlementDisplays()
      .where((s) =>
          s.status == SettlementStatus.pending &&
          s.isMine &&
          !s.needsMyResponse)
      .toList();

  /// Recently resolved settlements (confirmed or declined), newest first.
  List<SettlementDisplay> get recentSettlements => _settlementDisplays()
      .where((s) => s.status != SettlementStatus.pending)
      .take(10)
      .toList();

  List<SettlementDisplay> _settlementDisplays() {
    final me = _currentUserId;
    return _settlements
        .map(
          (s) => SettlementDisplay(
            id: s.id,
            fromLabel: _userLabels[s.fromUserId] ?? s.fromUserId,
            toLabel: _userLabels[s.toUserId] ?? s.toUserId,
            fromIsMe: me != null && s.fromUserId == me,
            toIsMe: me != null && s.toUserId == me,
            amount: s.amount / 100.0,
            status: s.status,
            needsMyResponse:
                canAnswerSettlement(s, me, _members, seniority: _seniority),
            isMine: me != null && s.createdBy == me,
            createdAt: s.createdAt,
            isPendingSync: s.isLocal,
          ),
        )
        .toList();
  }

  @override
  void dispose() {
    _disposed = true;
    _closeSubscriptions();
    super.dispose();
  }

  void _closeSubscriptions() {
    for (final sub in _subscriptions) {
      sub.close();
    }
    _subscriptions.clear();
    unawaited(_liveSub?.cancel());
    _liveSub = null;
    _live.cancel();
    _liveScreens?.remove(_listeningGroupId);
    _liveScreens = null;
    _listeningGroupId = null;
  }

  /// Housemates' expenses and settlements reach the open screen as SSE
  /// events that carry only ids, so each one means a refetch.
  void _listenLive(String groupId) {
    final sse = ref.read(sseServiceProvider);
    unawaited(sse.connect(groupId));
    _liveSub = sse.events.listen((event) {
      if (event.groupId != groupId) return;
      final type = event.type;
      if (type.startsWith('expense:')) {
        _live.schedule(_LiveFeed.expenses);
      } else if (type.startsWith('settlement:') || event.isResync) {
        _live.schedule(_LiveFeed.settlements);
      }
      if (event.changesMembers) _live.schedule(_LiveFeed.expenses);
      if (event.changesMembers || type == 'group:updated') {
        _live.schedule(_LiveFeed.household);
      }
    });
    final liveScreens = ref.read(liveMoneyScreensProvider);
    liveScreens.add(groupId);
    _liveScreens = liveScreens;
  }

  Future<void> _refreshLive(_LiveFeed feed) async {
    final groupId = _groupId;
    if (_disposed || groupId == null) return;
    final repo = await ref.read(financeRepositoryProvider.future);
    if (_disposed || _groupId != groupId) return;
    switch (feed) {
      case _LiveFeed.expenses:
        await _refreshExpensesPage(repo, groupId);
      case _LiveFeed.settlements:
        // A confirmed settlement moves the balances, which come with the
        // expenses page: read first, or the debt it paid would be suggested
        // again until they land.
        await _refreshExpensesPage(repo, groupId);
        await _refreshSettlements(repo, groupId);
      case _LiveFeed.household:
        // Someone's new name, a newcomer, or the household's own currency.
        final l10n = _l10n;
        if (l10n != null) await _loadHouseholdContext(repo, groupId, l10n);
    }
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  // ---- Load & live data -----------------------------------------------------

  /// Loads the household's money from the device, then refreshes it from the
  /// server. Expenses already on screen stay there while it runs (after an
  /// expense is added or a settlement answered, say); the skeleton is only
  /// for a screen with nothing to show yet.
  Future<void> load(AppLocalizations l10n) async {
    _l10n = l10n;
    _isLoading =
        _groupId == null || _timelineExpenses.isEmpty && !_balanceKnown;
    _isRefreshing = false;
    _failed = false;
    _refreshFailed = false;
    _hasPageError = false;
    _hasMore = true;
    _isLoadingMore = false;
    _notify();

    try {
      await ref.read(currentGroupIdProvider.notifier).ensureLoaded();
      final authService = await ref.read(authServiceProviderAsync.future);
      final groups = await ref.read(cachedGroupsProvider.future);
      final groupId =
          resolveActiveGroupId(groups, ref.read(currentGroupIdProvider));
      final validGroupId = isValidGroupId(groupId) ? groupId : null;
      final changesHousehold = validGroupId != _groupId;

      // Offline-first: everything the first paint needs comes from local
      // state. The signed-in user is the copy saved at sign-in, the currency
      // comes from the cached household, and member names arrive from the
      // server afterwards (the cached summary already carries display names
      // for everyone with a balance). Awaiting `/auth/me` here used to turn
      // an offline launch into the error state; awaiting the member lookup
      // held the cached list behind a full connect timeout.
      final me = validGroupId == null ? null : authService.cachedMe;
      // Who lives here, as this device saw it last: the badges have their
      // colours and letters from the first frame, not once the server says.
      if (validGroupId != null && (_members.isEmpty || changesHousehold)) {
        List<GroupMemberProfile> saved = const [];
        try {
          saved = await _savedMembers(validGroupId)
              // The rows are not held up for a badge.
              .timeout(const Duration(milliseconds: 300));
        } catch (_) {
          // Never read here: they come from the server below.
        }
        if (_disposed) return;
        _setMembers(saved, me?.id, l10n);
        _membersPending = saved.isEmpty;
      }
      if (validGroupId != null) {
        final cachedGroup =
            groups.where((g) => g.id == validGroupId).firstOrNull;
        if (cachedGroup != null) _groupCurrency = cachedGroup.currency;
      }

      if (_disposed) return;

      final repo = await ref.read(financeRepositoryProvider.future);
      final expenses = validGroupId == null
          ? <Expense>[]
          : await repo.getExpensesByGroupOnce(validGroupId);
      final summary =
          validGroupId == null ? null : await repo.getSummaryOnce(validGroupId);

      // Cache first (queued local settlements included); the network
      // refresh runs below with the other background work, so an offline
      // launch never waits on it.
      _settlementsLive = false;
      _arrivals = const {};
      _settlements = validGroupId == null
          ? []
          : await repo.getSettlementsOnce(validGroupId);

      if (_disposed) return;

      _groupId = validGroupId;
      _currentUserId = me?.id;
      _showSaved(expenses, summary, l10n);
      _notify();

      // Background refresh; keep cached UI if this fails.
      if (validGroupId != null) {
        unawaited(_loadHouseholdContext(repo, validGroupId, l10n));
        unawaited(_refreshExpensesPage(repo, validGroupId));
        unawaited(_refreshSettlements(repo, validGroupId)
            .whenComplete(() => _settlementsLive = true));
        if (_listeningGroupId != validGroupId) {
          _closeSubscriptions();
          _listeningGroupId = validGroupId;
          _listenLive(validGroupId);
          _subscriptions.add(ref.listenManual<AsyncValue<List<Expense>>>(
              cachedExpensesByGroupProvider(validGroupId), (prev, next) {
            next.whenData((data) {
              if (_disposed || _groupId != validGroupId) return;
              // refreshGroup clears local rows before upserting; ignore the
              // transient empty emission so the empty state does not flash.
              if (data.isEmpty && _isRefreshing) return;
              _applyTimelineExpenses(data);
            });
          }));
          _subscriptions.add(ref.listenManual<AsyncValue<FinanceSummary?>>(
              cachedFinanceSummaryByGroupProvider(validGroupId), (prev, next) {
            next.whenData((s) {
              if (_disposed || _groupId != validGroupId) return;
              final currentL10n = _l10n;
              if (currentL10n == null) return;
              _applyFinanceSummary(s, _currentUserId, currentL10n);
              _notify();
            });
          }));
          // A queued settlement draining (local row → server row) or a
          // refresh rewriting the blob repaints the Settlements tab.
          _subscriptions.add(ref.listenManual<AsyncValue<List<Settlement>>>(
              cachedSettlementsByGroupProvider(validGroupId), (prev, next) {
            next.whenData((data) {
              if (_disposed || _groupId != validGroupId) return;
              _setSettlements(data);
              _notify();
            });
          }));
        }
      } else {
        if (_disposed) return;
        _isLoading = false;
        _notify();
      }
    } catch (e) {
      if (_disposed) return;
      _failed = true;
      _isLoading = false;
      _notify();
    }
  }

  /// Shows Money as the device has it before the screen's first frame
  /// ([TabsAhead]); [load] goes on from there.
  void openWith(MoneyCopy copy, AppLocalizations l10n) {
    _l10n = l10n;
    _groupId = copy.groupId;
    _currentUserId = copy.me;
    _groupCurrency = copy.currency;
    _setMembers(copy.members, copy.me, l10n);
    _membersPending = copy.members.isEmpty;
    _settlements = copy.settlements;
    _showSaved(copy.expenses, copy.summary, l10n);
  }

  void _showSaved(
      List<Expense> expenses, FinanceSummary? summary, AppLocalizations l10n) {
    final here = _groupId != null;
    _applyFinanceSummary(summary, _currentUserId, l10n);
    _timelineExpenses
      ..clear()
      ..addAll(expenses.map(_mapExpense));
    _rebuildTimelineGroups();
    _hasHousehold = here;
    _hasMore = expenses.length == pageLimit;
    // The skeleton is for a household whose expenses were never read here:
    // they are kept before its balance is, so with one there are none.
    _isLoading = here && expenses.isEmpty && summary == null;
    _isRefreshing = here;
    _awaitingServer = here;
  }

  Future<List<GroupMemberProfile>> _savedMembers(String groupId) async {
    final groupService = await ref.read(groupServiceProviderAsync.future);
    return ResponseCacheInterceptor.savedOnly(
        () => groupService.listMembers(groupId));
  }

  void _setMembers(
    List<GroupMemberProfile> members,
    String? me,
    AppLocalizations l10n,
  ) {
    _members = members;
    _memberFullNames = {for (final m in members) m.userId: m.displayName};
    final short = shortMemberNames(_memberFullNames);
    _memberNames = {
      for (final m in members)
        m.userId: m.userId == me ? l10n.activityYou : short[m.userId]!,
    };
  }

  /// Names and currency for the household, fetched after the cached timeline
  /// is already on screen. Every lookup is best-effort: offline, the cached
  /// user and summary display names carry the labels until the next load.
  Future<void> _loadHouseholdContext(
    FinanceRepository repo,
    String groupId,
    AppLocalizations l10n,
  ) async {
    final authService = await ref.read(authServiceProviderAsync.future);
    final groupService = await ref.read(groupServiceProviderAsync.future);
    User? me;
    List<GroupMemberProfile>? members;
    await Future.wait<void>([
      authService.getMe().then<void>((u) {
        me = u;
      }).then<void>((_) {},
          onError: (Object e, StackTrace st) => reportSilentFailure(e, st)),
      groupService.listMembers(groupId).then<void>((m) {
        members = m;
      }).then<void>((_) {},
          onError: (Object e, StackTrace st) => reportSilentFailure(e, st)),
      groupService.getGroup(groupId).then<void>((g) {
        _groupCurrency = g.currency;
      }).then<void>((_) {},
          onError: (Object e, StackTrace st) => reportSilentFailure(e, st)),
    ]);
    if (_disposed || _groupId != groupId) return;

    final resolvedMe = me ?? authService.cachedMe;
    if (resolvedMe != null) _currentUserId = resolvedMe.id;
    final fetched = members;
    if (fetched != null) _setMembers(fetched, _currentUserId, l10n);
    _membersPending = false;
    if (resolvedMe == null && fetched == null) {
      _notify();
      return;
    }

    // Re-label what is already painted from the local cache.
    final expenses = await repo.getExpensesByGroupOnce(groupId);
    final summary = await repo.getSummaryOnce(groupId);
    if (_disposed || _groupId != groupId) return;
    _applyFinanceSummary(summary, _currentUserId, l10n);
    // refreshGroup clears local rows before upserting; skip the transient
    // empty snapshot so the timeline does not flash to nothing.
    if (expenses.isNotEmpty || !_isRefreshing) {
      _timelineExpenses
        ..clear()
        ..addAll(expenses.map(_mapExpense));
      _rebuildTimelineGroups();
    }
    _notify();
  }

  /// Refetches every expense this device holds (up to 500), not only the
  /// first page: the older ones are kept through a first-page refresh (Home
  /// does one), so this is where they learn of a housemate's edit or delete.
  Future<void> _refreshExpensesPage(
      FinanceRepository repo, String groupId) async {
    try {
      final held = await repo.serverExpenseCount(groupId);
      final limit = math.min(math.max(held, pageLimit), 500);
      final fetchedCount = await repo.refreshGroup(
        groupId,
        limit: limit,
        offset: 0,
      );
      if (_disposed) return;
      _isRefreshing = false;
      _refreshFailed = false;
      _awaitingServer = false;
      _isLoading = false;
      _hasMore = fetchedCount == limit;
      _notify();
    } catch (e) {
      _logger.w('Background expenses refresh failed', error: e);
      if (_disposed) return;
      _isRefreshing = false;
      _refreshFailed = true;
      _awaitingServer = false;
      _isLoading = false;
      _notify();
    }
  }

  /// Network refresh of the settlements blob. Offline the repository answers
  /// with the cache, so this never surfaces an error.
  Future<void> _refreshSettlements(
      FinanceRepository repo, String groupId) async {
    try {
      final fresh = await repo.loadSettlements(groupId);
      if (_disposed || _groupId != groupId) return;
      _setSettlements(fresh);
      _notify();
    } catch (e) {
      _logger.w('Background settlements refresh failed', error: e);
    }
  }

  /// Repaints the settlements from the local cache after a local write.
  Future<void> _reloadSettlementsFromCache(
      FinanceRepository repo, String groupId) async {
    final cached = await repo.getSettlementsOnce(groupId);
    if (_disposed || _groupId != groupId) return;
    _setSettlements(cached);
    _notify();
  }

  void _applyTimelineExpenses(List<Expense> expenses) {
    _timelineExpenses
      ..clear()
      ..addAll(expenses.map(_mapExpense));
    _rebuildTimelineGroups();
    _isLoading = false;
    _isRefreshing = false;
    _notify();
  }

  void _applyFinanceSummary(
    FinanceSummary? summary,
    String? currentUserId,
    AppLocalizations l10n,
  ) {
    _balanceKnown = summary != null && currentUserId != null;
    if (summary == null) {
      _balance = 0;
      _openBalanceCount = 0;
      _suggestions = [];
      _balances = [];
      _userLabels = {..._memberNames};
      return;
    }

    // Housemates by first name; the summary may know people the member list
    // no longer has (someone who left), so both feed one set of short names.
    final shortNames = shortMemberNames({
      for (final b in summary.balances) b.userId: b.displayName,
      ..._memberFullNames,
    });
    String short(String userId, String displayName) =>
        shortNames[userId] ?? displayName;

    final currentUserBalance = summary.balances
        .where((balance) => balance.userId == currentUserId)
        .toList();
    _balance =
        currentUserBalance.isEmpty ? 0 : currentUserBalance.first.total / 100.0;
    _openBalanceCount =
        summary.balances.where((balance) => balance.total != 0).length;
    _suggestions = summary.reimbursements
        .map(
          (suggestion) => SettlementSuggestionDisplay(
            from: suggestion.fromUserId,
            to: suggestion.toUserId,
            fromLabel: suggestion.fromUserId == currentUserId
                ? l10n.activityYou
                : short(suggestion.fromUserId, suggestion.fromDisplayName),
            toLabel: suggestion.toUserId == currentUserId
                ? l10n.activityYou
                : short(suggestion.toUserId, suggestion.toDisplayName),
            amount: suggestion.amount / 100.0,
          ),
        )
        .toList();
    _balances = summary.balances
        .map(
          (balance) => BalanceDisplayEntry(
            userId: balance.userId,
            name: balance.userId == currentUserId
                ? l10n.activityYou
                : short(balance.userId, balance.displayName),
            amount: balance.total / 100.0,
          ),
        )
        .toList();

    _userLabels = {
      // Member names are the base layer; summary display names take precedence.
      ..._memberNames,
      for (final b in summary.balances)
        b.userId: b.userId == currentUserId
            ? l10n.activityYou
            : short(b.userId, b.displayName),
    };
  }

  Future<void> loadMoreExpenses() async {
    final groupId = _groupId;
    if (_isLoading || _isLoadingMore || !_hasMore || groupId == null) {
      return;
    }

    _isLoadingMore = true;
    _hasPageError = false;
    _notify();

    try {
      final repo = await ref.read(financeRepositoryProvider.future);
      final fetchedCount = await repo.refreshGroup(
        groupId,
        limit: pageLimit,
        offset: await repo.serverExpenseCount(groupId),
      );

      if (_disposed) return;

      final allCached = await repo.getExpensesByGroupOnce(groupId);
      _timelineExpenses
        ..clear()
        ..addAll(allCached.map(_mapExpense));
      _rebuildTimelineGroups();
      _hasMore = fetchedCount == pageLimit;
      _isLoadingMore = false;
      _hasPageError = false;
      _notify();
    } catch (e) {
      if (_disposed) return;
      _hasPageError = true;
      _isLoadingMore = false;
      _notify();
    }
  }

  ExpenseDisplay _mapExpense(Expense exp) => _SharedExpense(
        exp,
        _currentUserId,
        payer: _userLabels[exp.payerId] ?? exp.payerId,
        baseCurrency: _groupCurrency,
      );

  void _rebuildTimelineGroups() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = addDays(today, -1);
    // Today and yesterday stand first, over what is dated ahead.
    int rank(DateTime date) => switch (date) {
          _ when _isOn(today, date) => 0,
          _ when _isOn(yesterday, date) => 1,
          _ => 2,
        };
    final months = <(int, int), _Month>{};
    for (final exp in _timelineExpenses) {
      final date = exp.date;
      (months[(date.year, date.month)] ??=
              _Month(DateTime(date.year, date.month), _groupCurrency))
          .expenses
          .add(exp);
    }
    for (final month in months.values) {
      // Two of one moment keep their order.
      mergeSort(month.expenses, compare: (a, b) {
        final first = rank(a.date).compareTo(rank(b.date));
        return first != 0 ? first : b.date.compareTo(a.date);
      });
    }
    // This month first, over what is dated ahead.
    bool isNow(_Month m) =>
        m.date.year == now.year && m.date.month == now.month;
    _timelineGroups = months.values.toList()
      ..sort((a, b) => isNow(a) != isNow(b)
          ? (isNow(a) ? -1 : 1)
          : b.date.compareTo(a.date));
  }

  static bool _isOn(DateTime day, DateTime date) =>
      date.day == day.day && date.month == day.month && date.year == day.year;

  // ---- Mutations (throw on failure) -----------------------------------------

  Future<void> recordSettlement(
    SettlementSuggestionDisplay suggestion,
    AppLocalizations l10n,
  ) async {
    final groupId = _groupId;
    if (groupId == null || _isSettling) return;

    _isSettling = true;
    _notify();
    try {
      // Offline-first: recording asserts something that already happened, so
      // it queues and shows as pending immediately. Pending settlements do not
      // move the balance either way, so nothing is misreported while it syncs.
      final repo = await ref.read(financeRepositoryProvider.future);
      await repo.recordSettlementOfflineFirst(
        groupId: groupId,
        req: CreateSettlementRequest(
          fromUserId: suggestion.from,
          toUserId: suggestion.to,
          amount: (suggestion.amount * 100).round(),
        ),
        createdBy: _currentUserId ?? '',
      );
      await _reloadSettlementsFromCache(repo, groupId);
    } finally {
      if (!_disposed) {
        _isSettling = false;
        _notify();
      }
    }
  }

  /// Offline-first: the row leaves the timeline now and the `DELETE` queues
  /// (or, for an expense that never synced, its queued create is dropped).
  Future<void> deleteExpense(String expenseId, AppLocalizations l10n) async {
    final groupId = _groupId;
    final repo = await ref.read(financeRepositoryProvider.future);
    await repo.deleteExpenseOfflineFirst(expenseId);
    if (_disposed || groupId == null || _groupId != groupId) return;
    _l10n = l10n;
    _applyTimelineExpenses(await repo.getExpensesByGroupOnce(groupId));
  }

  /// Confirms or declines a settlement awaiting the current user's response.
  Future<void> respondToSettlement(String settlementId, bool approve) async {
    if (_isRespondingToSettlement) return;
    // A `local-` id does not exist on the server yet, so there is nothing
    // to respond to.
    if (isLocalSettlement(settlementId)) return;
    _isRespondingToSettlement = true;
    _notify();
    try {
      final groupId = _groupId;
      if (groupId == null) return;
      // The answer shows at once and queues; the server can still refuse
      // it (see FinanceRepository.respondToSettlementOfflineFirst), and the
      // balances refresh once it has it.
      final repo = await ref.read(financeRepositoryProvider.future);
      await repo.respondToSettlementOfflineFirst(groupId, settlementId,
          approve: approve);
      await _reloadSettlementsFromCache(repo, groupId);
    } finally {
      if (!_disposed) {
        _isRespondingToSettlement = false;
        _notify();
      }
    }
  }

  /// Cancels the current user's own pending settlement. Offline-first: the
  /// row disappears now and the `DELETE` queues. Cancelling one that never
  /// synced just drops its queued create — there is nothing on the server to
  /// delete, and sending a local id would 404.
  Future<void> cancelSettlement(
      String settlementId, AppLocalizations l10n) async {
    final groupId = _groupId;
    if (groupId == null) return;
    final repo = await ref.read(financeRepositoryProvider.future);
    if (isLocalSettlement(settlementId)) {
      await repo.cancelLocalSettlement(groupId, settlementId);
    } else {
      await repo.cancelSettlementOfflineFirst(groupId, settlementId);
    }
    await _reloadSettlementsFromCache(repo, groupId);
  }

  /// Whether [settlementId] exists only in the local outbox. Actions that need
  /// a server id must be withheld for these.
  static bool isLocalSettlement(String settlementId) =>
      settlementId.startsWith('local-');
}

/// What a live event asks the open Money screen to refetch.
enum _LiveFeed { expenses, settlements, household }
