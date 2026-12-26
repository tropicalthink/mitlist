import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../l10n/app_localizations.dart';
import '../../moments/ink.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../moments/ripple_line.dart';
import '../../utils/loaded_prefs.dart';
import '../../utils/ripples.dart';
import '../../utils/thread_ledger.dart';
import '../../theme/animations.dart';
import '../../router.dart' show BottomNavScaffold, currentGroupIdProvider;
import '../../utils/shell_tab_load.dart';
import '../../utils/friendly_error.dart';
import '../../utils/format_currency.dart';
import '../../utils/member_stays.dart';
import '../../utils/on_screen.dart';
import '../../providers/app_link_provider.dart';
import '../../providers/oauth_provider.dart' show serverFeaturesProvider;
import '../../utils/app_link_intent.dart';
import '../../providers/finance_provider.dart'
    show financeRepositoryProvider, financeServiceProviderAsync;
import '../../providers/list_provider.dart' show sseServiceProvider;
import '../../providers/outbox_provider.dart';
import '../../services/tabs_ahead.dart';
import '../../services/finance_service.dart';
import '../../services/sse_service.dart' show SseEvent;
import '../../utils/coalesced_refresh.dart';
import '../../sheets/expense_creation_sheet.dart';
import '../../sheets/balance_explainer_sheet.dart';
import '../../sheets/expense_detail_sheet.dart';
import '../../sheets/settlement_confirmation_dialog.dart';
import '../../theme/spacing.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/tab_intro_line.dart';
import 'expense_format.dart';
import 'expenses_controller.dart';
import 'widgets/expense_balance_card.dart';
import 'month_spending_screen.dart';
import 'receipt_scan.dart';
import 'widgets/expense_chip_bar.dart';
import 'widgets/expense_settlements_body.dart';
import 'widgets/expense_states.dart';
import 'widgets/expense_timeline_body.dart';

import '../../widgets/app_toast.dart';
import '../../moments/re_ink_host.dart';
import '../../widgets/add_button.dart';
import '../../widgets/link_row.dart';
// ---------------------------------------------------------------------------
// Screen
// ---------------------------------------------------------------------------

class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key, this.tab, this.tabItem});

  /// The tab a link asked for ('timeline' or 'settlements', from a
  /// notification), over the one last left open.
  final String? tab;

  /// What the link is about; a new one opens [tab] again while the screen
  /// stays alive in the shell.
  final String? tabItem;

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> with OnScreen {
  late ExpensesController _controller;

  int _selectedTab = 0; // 0 = Timeline, 1 = Settlements

  final ScrollController _timelineScrollController = ScrollController();

  bool _tabLoadStarted = false;
  bool _householdChangedWhileHidden = false;

  // Set once an expense is added from this screen so leaving it can release
  // the household's batched notification. The service and group are
  // remembered because providers must not be read once the widget is disposed.
  FinanceService? _addedWith;
  String? _addedInGroup;

  // ---- Moments (plan 072) ---------------------------------------------------

  /// The balance as last seen on this visit, in minor units, and whom it was
  /// with while it was not zero.
  String? _balanceGroup;
  int? _lastBalanceCents;
  Set<String> _owedWith = const {};

  /// The balance reached zero; the moment plays when the figure locks.
  bool _evenOwed = false;

  /// The balance reached zero during this visit: with whom (null: several),
  /// the words when the director let it speak, and whether the inks flow
  /// now or have met.
  ({String? withId, String? words, bool play})? _even;

  /// The person saved an expense: the roll's lock is its Done haptic, or
  /// [_ownSaveHaptic] plays it when the balance does not move soon.
  bool _ownSavePending = false;
  Timer? _ownSaveHaptic;

  /// Payments arriving now, shown on their rows for a moment.
  Map<String, PaymentArrival> _arrivalRows = const {};

  // ---- Threads (plan 072, law 8) --------------------------------------------

  /// A thread's words under the balance this visit: the shop that moved it,
  /// what a receipt did.
  String? _threadNote;

  /// The balance the figure rolls from (a shop's expense since the last
  /// visit); let go once it has rolled.
  double? _rollFrom;

  /// The shop note was looked for on this visit.
  bool _shopLooked = false;

  /// The shop's expense is still on its way to the server: the balance does
  /// not count it, so it is told once the balance moves.
  bool _shopWaits = false;

  /// When the person last did something here that can move the balance (an
  /// expense saved or deleted, a payment confirmed): only then does the
  /// balance reaching zero buzz (D-84).
  DateTime? _ownHandAt;

  bool get _ownHand {
    final at = _ownHandAt;
    return at != null &&
        DateTime.now().difference(at) < const Duration(seconds: 30);
  }

  /// What the receipt just saved ticked, told once its expense lands.
  ReceiptOutcome? _receiptApplied;
  Timer? _arrivalsClear;

  @override
  void initState() {
    super.initState();
    _controller = ExpensesController(ref: ref)
      ..addListener(_onControllerChanged);
    _timelineScrollController.addListener(_onTimelineScroll);
    final requested = _requestedTab(widget.tab);
    if (requested != null) {
      _selectedTab = requested;
    } else {
      withPrefs((prefs) {
        final saved = prefs.getInt('expenses_selected_tab');
        if (mounted && (saved == 0 || saved == 1)) {
          setState(() => _selectedTab = saved!);
        }
      });
    }
    _ahead =
        ref.read(tabsAheadProvider).takeMoney(ref.read(currentGroupIdProvider));
    _recurringCount = _ahead?.recurring ?? 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _activateTabIfNeeded();
      _openLinkedDraft(ref.read(pendingExpenseDraftProvider));
    });
  }

  /// What the device had ready, shown in the first frame.
  MoneyCopy? _ahead;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ahead case final copy?) {
      _ahead = null;
      _controller.openWith(copy, AppLocalizations.of(context)!);
    }
  }

  @override
  void didUpdateWidget(ExpensesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final requested = _requestedTab(widget.tab);
    if (requested != null &&
        (widget.tab != oldWidget.tab || widget.tabItem != oldWidget.tabItem)) {
      setState(() => _selectedTab = requested);
    }
  }

  static int? _requestedTab(String? tab) => switch (tab) {
        'timeline' => 0,
        'settlements' => 1,
        _ => null,
      };

  /// Opens the expense sheet a link asked for (`/money?add=1`, e.g. the
  /// shopping-trip Live Activity's "Add expense").
  void _openLinkedDraft(PendingExpenseDraft? draft) {
    if (draft == null || !mounted) return;
    ref.read(pendingExpenseDraftProvider.notifier).state = null;
    unawaited(_openCreateExpense(initialAmount: draft.initialAmount));
  }

  void _onControllerChanged() {
    if (!mounted) return;
    _noticeBalance();
    _noticeArrivals();
    setState(() {});
    final groupId = _controller.groupId;
    if (groupId != null && groupId != _recurringCountGroup) {
      _recurringCountGroup = groupId;
      unawaited(_loadRecurringCount());
      // A housemate's new repeating bill, or one that ended, shows here too.
      unawaited(_recurringLive?.cancel());
      _recurringLive = ref.read(sseServiceProvider).events.listen((event) {
        if (event.groupId == groupId &&
            (event.isResync || event.type.startsWith('recurring_expense:'))) {
          _recurringRefresh.schedule(groupId);
        }
      });
    }
  }

  StreamSubscription<SseEvent>? _recurringLive;
  late final _recurringRefresh =
      CoalescedRefresh<String>((_) => _loadRecurringCount());

  /// Notices the person's balance reaching zero during this visit (plan 072,
  /// Closed): never on the first read, only a change seen here.
  void _noticeBalance() {
    final c = _controller;
    final gid = c.groupId;
    if (c.isLoading || gid == null || c.errorMessage != null) return;
    // Not read yet is not zero: nothing to compare, nothing to remember.
    if (!c.balanceKnown) return;
    final cents = (c.balance * 100).round();
    if (gid != _balanceGroup) {
      if (_balanceGroup != null) {
        // The threads told so far are the other household's.
        _threadNote = null;
        _rollFrom = null;
        _shopLooked = false;
        _shopWaits = false;
        _ownHandAt = null;
      }
      _balanceGroup = gid;
      _lastBalanceCents = cents;
      _owedWith = c.counterparts();
      _even = null;
      _evenOwed = false;
      unawaited(_recallBalance(gid, cents));
      return;
    }
    final last = _lastBalanceCents;
    _lastBalanceCents = cents;
    if (last != cents) {
      unawaited(_rememberBalance(gid, cents));
      if (_shopWaits) _shopLooked = false;
    }
    if (cents != 0) {
      _owedWith = c.counterparts();
      _even = null;
      _evenOwed = false;
      return;
    }
    if (last != null && last != 0 && _even == null) _evenOwed = true;
  }

  /// Thread 4: the balance reached zero while Money was closed (the other
  /// side confirmed a payment on their phone): the two inks meet now, the
  /// first time Money shows it, on each phone. Then this visit's balance is
  /// the one remembered.
  Future<void> _recallBalance(String gid, int cents) async {
    final me = _controller.currentUserId;
    if (me == null) return;
    final prefs = await SharedPreferences.getInstance();
    final before = BalanceSeen.read(prefs, me, gid);
    // What this visit shows now (a live change may have come meanwhile).
    await _rememberBalance(gid, _lastBalanceCents ?? cents);
    final evenWith = BalanceSeen.evenSince(before, cents);
    if (evenWith == null || !mounted || gid != _controller.groupId) return;
    if (_lastBalanceCents != 0 || _even != null) return;
    _owedWith = evenWith;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _even != null || _lastBalanceCents != 0) return;
      _playEven(MomentDirector.of(context), own: false);
    });
  }

  Future<void> _rememberBalance(String gid, int cents) async {
    final me = _controller.currentUserId;
    if (me == null) return;
    final prefs = await SharedPreferences.getInstance();
    await BalanceSeen.write(prefs, me, gid,
        BalanceSeen(cents: cents, withIds: _controller.counterparts()));
  }

  /// Thread 2: the list's "Split this shop" made an expense since Money was
  /// last open. The balance rolls from where it was before it to where it
  /// is, and the shop is named under it, once. Nothing when the expense
  /// did not move the person's balance or is not loaded here.
  @override
  void cameOnScreen() {
    if (_householdChangedWhileHidden) {
      _householdChangedWhileHidden = false;
      _controller.load(AppLocalizations.of(context)!);
    }
    _lookForShopOnce();
  }

  @override
  void leftScreen() {
    _shopLooked = false;
    if (_threadNote != null) setState(() => _threadNote = null);
  }

  /// Threads (plan 072): a shop's expense is looked for once a visit, once
  /// the balance is read; leaving the tab puts the thread's words away
  /// ([leftScreen]).
  void _lookForShopOnce() {
    if (!onScreen ||
        _shopLooked ||
        _controller.isLoading ||
        !_controller.balanceKnown ||
        _controller.errorMessage != null ||
        _controller.groupId == null) {
      return;
    }
    _shopLooked = true;
    WidgetsBinding.instance
        .addPostFrameCallback((_) => unawaited(_lookForShop()));
  }

  Future<void> _lookForShop() async {
    final gid = _controller.groupId;
    final me = _controller.currentUserId;
    if (gid == null || me == null) return;
    final prefs = await SharedPreferences.getInstance();
    final note = ShopThreadNote.read(prefs,
        userId: me, groupId: gid, now: DateTime.now());
    if (note == null || !mounted) return;
    // A trip's expense saved offline (plans/072) was noted under the id it
    // had on the device.
    final (:synced, :queued) = await ref
        .read(financeRepositoryProvider.future)
        .then((repo) async => (
              synced: repo.resolveId(note.expenseId),
              queued: await repo.isPendingExpense(note.expenseId),
            ))
        .catchError((Object _) => (synced: note.expenseId, queued: false));
    if (!mounted || gid != _controller.groupId) return;
    // The balance counts it once the server has it: the note waits for that.
    final waited = _shopWaits;
    _shopWaits = queued;
    if (queued) return;
    ExpenseDisplay? shop;
    for (final group in _controller.timelineGroups) {
      for (final e in group.expenses) {
        if (e.id == note.expenseId || e.id == synced) shop = e;
      }
    }
    // Not in the loaded page yet: the note waits for a later visit.
    if (shop == null) return;
    await ShopThreadNote.clear(prefs, me, gid);
    final net = shop.myNetMinor;
    if (net == null || net == 0 || !mounted) return;
    final play = MomentDirector.of(context).play(ShopInBalance(note.expenseId),
        reduceMotion: !MitlistAnimations.enabled(context));
    final locale = Localizations.localeOf(context).toLanguageTag();
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      // Waited for, it has just rolled in on its own.
      if (play.motion && !waited) {
        _rollFrom = _controller.balance - net / 100;
      }
      if (play.words) {
        _threadNote = l10n.momentShopInBalance(
            note.listName, DateFormat.EEEE(locale).format(note.at));
      }
    });
  }

  /// Thread 3: the receipt's expense is in; one line says what it ticked
  /// and what it split.
  void _tellReceipt() {
    final applied = _receiptApplied;
    _receiptApplied = null;
    if (applied == null || !mounted) return;
    final play = MomentDirector.of(context).play(const ReceiptApplied(),
        reduceMotion: !MitlistAnimations.enabled(context));
    if (!play.words) return;
    final l10n = AppLocalizations.of(context)!;
    final amount =
        formatCurrency(applied.expense.amount, applied.expense.currency);
    final list = applied.listName;
    setState(() => _threadNote = list == null
        ? l10n.momentReceiptTickedLists(applied.ticked, amount)
        : l10n.momentReceiptTicked(applied.ticked, list, amount));
  }

  /// A household change Money's way (law 9): repeating bills split between
  /// everyone follow who lives here.
  RippleWords? _rippleWords(Ripple ripple) {
    // A merge is told by its re-ink (ReInkHost), never in words here.
    if (ripple.kind == RippleKind.merge) return null;
    if (!_recurringLoaded) return null;
    final name = _firstName(ripple.personName) ??
        _firstName(_controller.userLabels[ripple.personId ?? '']);
    if (name == null) return RippleWords.drop;
    final l10n = AppLocalizations.of(context)!;
    return switch (ripple.kind) {
      RippleKind.join when _recurringEveryone =>
        RippleWords(l10n.momentRippleBillsJoin(name)),
      RippleKind.leave when _recurringCount > 0 =>
        RippleWords(l10n.momentRippleBillsLeave(name)),
      RippleKind.join || RippleKind.leave => RippleWords.drop,
      _ => null,
    };
  }

  /// The balance figure locked on a new value: the contact frame.
  void _onBalanceRolled() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_rollFrom != null) setState(() => _rollFrom = null);
      final director = MomentDirector.of(context);
      final own = _ownSavePending;
      _ownSavePending = false;
      _ownSaveHaptic?.cancel();
      if (_evenOwed) {
        _evenOwed = false;
        _playEven(director, own: _ownHand);
      } else if (own) {
        director.contact();
      }
    });
  }

  void _playEven(MomentDirector director, {required bool own}) {
    final c = _controller;
    final gid = c.groupId;
    if (gid == null || c.currentUserId == null) return;
    final withId = _owedWith.length == 1 ? _owedWith.single : null;
    final play = director.play(
      BalanceEven(gid, withId),
      reduceMotion: !MitlistAnimations.enabled(context),
      own: own,
    );
    String? words;
    if (play.words) {
      final l10n = AppLocalizations.of(context)!;
      final name = withId == null ? null : _firstName(c.userLabels[withId]);
      words = name == null
          ? l10n.momentBalanceEvenAll
          : l10n.momentBalanceEven(name);
    }
    setState(() => _even = (withId: withId, words: words, play: play.motion));
  }

  /// Money changes that wait on this device, while nothing sends them: the
  /// server's balance does not have them. While they are just going out the
  /// figure follows in a moment, so nothing is said.
  bool _uncounted() {
    final outbox = ref.watch(outboxStateProvider).valueOrNull;
    if (outbox == null || !(outbox.isOffline || outbox.hasErrors)) return false;
    final waiting = ref.watch(pendingOutboxOpsProvider).valueOrNull ?? const [];
    return waiting.any((op) => const {
          'createExpense',
          'updateExpense',
          'deleteExpense',
        }.contains(op.type));
  }

  BalanceEvenLine? _evenLine() {
    final even = _even;
    final me = _controller.currentUserId;
    if (even == null || me == null) return null;
    final theme = Theme.of(context);
    Color ink(String id) => InkColor.of(
          id,
          theme.brightness,
          roster: _controller.roster,
          surface: theme.colorScheme.surface,
        );
    return BalanceEvenLine(
      inkA: ink(me),
      inkB: even.withId == null ? null : ink(even.withId!),
      words: even.words,
      play: even.play,
    );
  }

  /// A housemate's payment to the person arrived (plan 072, Together): their
  /// first name on its row in their ink for a moment. No haptic.
  void _noticeArrivals() {
    if (_controller.arrivals.isEmpty) return;
    final taken = _controller.takeArrivals();
    final director = MomentDirector.of(context);
    for (final e in taken.entries) {
      director.play(PaymentArrived(e.key, e.value));
    }
    if (!director.arrivalsMove(taken.length)) return;
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final rows = [
      ..._controller.settlementsNeedingMyResponse,
      ..._controller.recentSettlements,
    ];
    final shown = <String, PaymentArrival>{};
    for (final e in taken.entries) {
      final row = rows.firstWhereOrNull((s) => s.id == e.key);
      final name = _firstName(_controller.userLabels[e.value]);
      if (row == null || name == null) continue;
      shown[e.key] = PaymentArrival(
        name: name,
        ink: InkColor.of(
          e.value,
          theme.brightness,
          roster: _controller.roster,
          surface: theme.colorScheme.surface,
        ),
        announcement: l10n.momentPaidYou(
          name,
          formatExpenseCurrency(row.amount,
              currency: _controller.groupCurrency),
        ),
      );
    }
    if (shown.isEmpty) return;
    _arrivalRows = {..._arrivalRows, ...shown};
    _arrivalsClear?.cancel();
    _arrivalsClear = Timer(
      MitlistAnimations.inkArrivalName + MitlistAnimations.medium,
      () {
        if (mounted) setState(() => _arrivalRows = const {});
      },
    );
  }

  static String? _firstName(String? name) {
    final trimmed = name?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    return trimmed.split(RegExp(r'\s+')).first;
  }

  /// How many repeating expenses the household has; the "Repeating" row
  /// shows while there are any.
  int _recurringCount = 0;
  String? _recurringCountGroup;

  /// Some repeating bill splits between everyone living here, and the rules
  /// were read (for Money's ripples).
  bool _recurringEveryone = false;
  bool _recurringLoaded = false;

  Future<void> _loadRecurringCount() async {
    final groupId = _controller.groupId;
    if (groupId == null) return;
    try {
      final repo = await ref.read(financeRepositoryProvider.future);
      final cached = await repo.getRecurringExpensesOnce(groupId);
      if (cached != null && mounted && groupId == _controller.groupId) {
        setState(() => _recurringCount = cached.length);
      }
      final fresh = await repo.loadRecurringExpenses(groupId);
      if (mounted && groupId == _controller.groupId) {
        setState(() {
          _recurringCount = fresh.length;
          _recurringEveryone = fresh.any((r) => r.splitEveryone == true);
          _recurringLoaded = true;
        });
      }
    } catch (_) {
      // Unknown: the row waits for the next visit.
    }
  }

  Future<void> _openRecurring() async {
    MomentDirector.of(context).touch();
    await context.pushNamed('recurringExpenses');
    if (mounted) unawaited(_loadRecurringCount());
  }

  /// This month's spending from the loaded rows; null while the loaded rows
  /// may not reach back to the month's start.
  int? _thisMonthCents() {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month);
    var cents = 0;
    DateTime? oldest;
    for (final group in _controller.timelineGroups) {
      for (final e in group.expenses) {
        final date = e.date.toLocal();
        if (oldest == null || date.isBefore(oldest)) oldest = date;
        if (!date.isBefore(start)) cents += (e.baseAmount * 100).round();
      }
    }
    if (_controller.hasMore && (oldest == null || !oldest.isBefore(start))) {
      return null;
    }
    return cents;
  }

  List<Widget> _timelineHeader(AppLocalizations l10n) {
    final groupId = _controller.groupId;
    if (groupId == null) return const [];
    final month = _thisMonthCents();
    return [
      RippleLine(
        groupId: groupId,
        feature: RippleFeature.money,
        ready: _recurringLoaded,
        icon: 'repeat',
        wordsFor: _rippleWords,
      ),
      LinkRow(
        key: const ValueKey('money-month-row'),
        icon: 'chartBar',
        padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
        title: month == null
            ? l10n.monthSpendingLinkPlain
            : l10n.monthSpendingLink(
                formatCurrency(month, _controller.groupCurrency)),
        onTap: () {
          MomentDirector.of(context).touch();
          MonthSpendingScreen.open(context,
              groupId: groupId, currency: _controller.groupCurrency);
        },
      ),
      if (_recurringCount > 0)
        LinkRow(
          key: const ValueKey('money-repeating-row'),
          icon: 'repeat',
          padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
          title: l10n.repeatingRow(_recurringCount),
          onTap: _openRecurring,
        ),
    ];
  }

  void _activateTabIfNeeded() {
    if (_tabLoadStarted || !mounted) return;
    final insideShell =
        context.findAncestorWidgetOfExactType<BottomNavScaffold>() != null;
    if (insideShell && !shouldActivateShellTab(ref, moneyShellTabIndex)) {
      return;
    }
    _tabLoadStarted = true;
    unawaited(_controller.load(AppLocalizations.of(context)!));
  }

  @override
  void dispose() {
    final addedWith = _addedWith;
    final addedInGroup = _addedInGroup;
    if (addedWith != null && addedInGroup != null) {
      // Leaving the expenses screen ends the entry session: release the
      // notification digest now. Best-effort; the server's fallback window
      // still delivers if this never arrives.
      unawaited(addedWith.flushExpenseNotifications(addedInGroup));
    }
    _ownSaveHaptic?.cancel();
    _arrivalsClear?.cancel();
    unawaited(_recurringLive?.cancel());
    _recurringRefresh.cancel();
    _timelineScrollController.removeListener(_onTimelineScroll);
    _timelineScrollController.dispose();
    _controller
      ..removeListener(_onControllerChanged)
      ..dispose();
    super.dispose();
  }

  void _onTimelineScroll() {
    if (_selectedTab != 0 ||
        !_timelineScrollController.hasClients ||
        _controller.isLoadingMore ||
        !_controller.hasMore) {
      return;
    }

    if (_timelineScrollController.position.extentAfter < 400) {
      _controller.loadMoreExpenses();
    }
  }

  Future<void> _openExpenseDetail(ExpenseDisplay expense) async {
    final groupId = _controller.groupId;
    if (groupId == null) return;
    MomentDirector.of(context).touch();
    await ExpenseDetailSheet.show(
      context,
      groupId: groupId,
      expenseId: expense.id,
      description: expense.description,
      amountLabel:
          formatExpenseCurrency(expense.amount, currency: expense.currency),
      convertedLabel: expense.isConverted
          ? formatExpenseCurrency(expense.baseAmount,
              currency: expense.baseCurrency)
          : null,
      payer: expense.payer,
      payerIsMe: expense.payerIsMe,
      date: expense.date,
      notes: expense.notes,
      // Without an admin (D-82) someone whose money is in it, or whoever
      // added it, deletes it; when that is not known the server decides.
      onDelete:
          (ref.read(serverFeaturesProvider).valueOrNull?.householdSeniority ??
                      false) &&
                  expense.deletableByMe == false
              ? null
              : () => _confirmDeleteExpense(expense),
      onEdit: () => _editExpense(expense),
      currency: expense.currency,
      baseCurrency: expense.baseCurrency,
      userLabels: _controller.userLabels,
    );
  }

  /// Every expense and payment behind the reader's balance.
  void _explainBalance() {
    final groupId = _controller.groupId;
    final me = _controller.currentUserId;
    if (groupId == null || me == null) return;
    MomentDirector.of(context).touch();
    unawaited(BalanceExplainerSheet.show(
      context,
      groupId: groupId,
      userId: me,
      currency: _controller.groupCurrency,
      labels: _controller.userLabels,
      payments: [
        for (final s in _controller.suggestions)
          if (s.from == me)
            (s.to, (s.amount * 100).round())
          else if (s.to == me)
            (s.from, -(s.amount * 100).round()),
      ],
    ));
  }

  /// Closes the details and opens the expense in the edit form.
  Future<void> _editExpense(ExpenseDisplay expense) async {
    final repo = await ref.read(financeRepositoryProvider.future);
    final saved = await repo.cachedExpense(expense.id);
    if (!mounted || saved == null) return;
    Navigator.of(context).pop();
    await _afterExpenseSheet(
        await ExpenseCreationSheet.showEdit(context, saved, quiet: true));
  }

  Future<void> _confirmDeleteExpense(ExpenseDisplay expense) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: l10n.expenseDeleteTitle,
      body: Text(l10n.expenseDeleteBody),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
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
    if (confirmed != true || !mounted) return;
    Navigator.of(context).pop();
    _ownHandAt = DateTime.now();
    try {
      await _controller.deleteExpense(
          expense.id, AppLocalizations.of(context)!);
      // The row leaves the timeline; the feed keeps the line.
      if (!mounted) return;
      MomentDirector.of(context).contact();
      // The balance counts it once the server does: no wait for the session.
      sendQueuedChangesNow(ref, reason: 'expense deleted');
    } catch (e) {
      if (!mounted) return;
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    }
  }

  Color get _balanceColor {
    final balance = _controller.balance;
    if (balance > 0) return Theme.of(context).colorScheme.tertiary;
    if (balance < 0) return Theme.of(context).colorScheme.error;
    return Theme.of(context).colorScheme.onSurface;
  }

  void _onTabChanged(int tab) {
    if (tab != _selectedTab) MomentDirector.of(context).touch();
    setState(() => _selectedTab = tab);
    SharedPreferences.getInstance()
        .then((p) => p.setInt('expenses_selected_tab', tab));
  }

  Future<void> _openCreateExpense({String? initialAmount}) async {
    MomentDirector.of(context).touch();
    await _afterExpenseSheet(
      await ExpenseCreationSheet.show(
        context,
        quiet: true,
        initialAmount: initialAmount,
        onScanReceipt: () => scanReceiptToExpense(context, ref,
            quiet: true, onApplied: (applied) => _receiptApplied = applied),
      ),
    );
  }

  /// The receipt flow ends in the same sheet as "Add expense", so a saved
  /// receipt lands like any other new expense.
  Future<void> _scanReceipt() async {
    MomentDirector.of(context).touch();
    await _afterExpenseSheet(await scanReceiptToExpense(context, ref,
        quiet: true, onApplied: (applied) => _receiptApplied = applied));
  }

  Future<void> _afterExpenseSheet(bool? created) async {
    if (created == true && mounted) {
      // What was added may be a repeating bill, whose row is not among the
      // timeline's own.
      unawaited(_loadRecurringCount());
      // Saved (plan 072, Done): the row lands in the timeline and the
      // amount rolls into the balance. The roll's lock is the haptic; while
      // the server has not counted it yet, the landing is.
      MomentDirector.of(context).play(const ExpenseSaved());
      _tellReceipt();
      _ownHandAt = DateTime.now();
      _ownSavePending = true;
      _ownSaveHaptic?.cancel();
      _ownSaveHaptic = Timer(MitlistAnimations.slow * 3, () {
        if (!mounted || !_ownSavePending) return;
        _ownSavePending = false;
        MomentDirector.of(context).contact();
      });
      final groupId = _controller.groupId;
      if (groupId != null) {
        _addedInGroup = groupId;
        _addedWith ??= await ref.read(financeServiceProviderAsync.future);
      }
      if (!mounted) return;
      await _controller.load(AppLocalizations.of(context)!);
    }
  }

  Future<void> _recordSettlement(SettlementSuggestionDisplay suggestion) async {
    final groupId = _controller.groupId;
    if (groupId == null || _controller.isSettling) return;

    final confirmed = await SettlementConfirmationDialog.show(
      context: context,
      amount: formatExpenseCurrency(suggestion.amount,
          currency: _controller.groupCurrency),
      payer: suggestion.fromLabel,
      payee: suggestion.toLabel,
      payerIsMe: suggestion.from == _controller.currentUserId,
      payeeIsMe: suggestion.to == _controller.currentUserId,
    );
    if (confirmed != true || !mounted) return;

    try {
      await _controller.recordSettlement(
          suggestion, AppLocalizations.of(context)!);
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      // On the Settlements tab the payment moves to "Waiting" where the
      // person is looking; elsewhere the toast says where it went.
      if (_selectedTab == 1) {
        MomentDirector.of(context).contact();
      } else {
        AppToast.success(context, l10n.expenseSettlementRecorded);
      }
    } catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      AppToast.error(context, l10n.expenseSettlementFailed);
    }
  }

  Future<void> _respondToSettlement(
      SettlementDisplay settlement, bool approve) async {
    if (_controller.isRespondingToSettlement) return;
    if (approve) _ownHandAt = DateTime.now();
    try {
      await _controller.respondToSettlement(settlement.id, approve);
    } catch (_) {
      if (!mounted) return;
      AppToast.error(context,
          AppLocalizations.of(context)!.expenseSettlementResponseFailed);
      return;
    }
    // One haptic for one answer (plan 072): the row moves on as it lands.
    if (!mounted) return;
    final director = MomentDirector.of(context);
    approve ? director.contact() : director.touch();
  }

  Future<void> _cancelSettlement(SettlementDisplay settlement) async {
    MomentDirector.of(context).touch();
    try {
      await _controller.cancelSettlement(
          settlement.id, AppLocalizations.of(context)!);
    } catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      AppToast.error(context, l10n.expenseSettlementCancelFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(shellVisitedTabsProvider, (previous, next) {
      _activateTabIfNeeded();
    });
    ref.listen<PendingExpenseDraft?>(pendingExpenseDraftProvider,
        (previous, next) => _openLinkedDraft(next));
    // A household switch reloads this tab now only while it is the one on
    // screen; a hidden tab reloads when it is shown again ([cameOnScreen]).
    ref.listen<String?>(currentGroupIdProvider, (previous, next) {
      if (previous == next) return;
      if (onScreen) {
        _controller.load(AppLocalizations.of(context)!);
      } else {
        _householdChangedWhileHidden = true;
      }
    });
    _lookForShopOnce();

    final l10n = AppLocalizations.of(context)!;

    final canSettle = _controller.hasHousehold &&
        !_controller.isLoading &&
        _controller.errorMessage == null;
    final needsMyAnswer = _controller.settlementsNeedingMyResponse.isNotEmpty;
    final awaitingAnswer = _controller.settlementsAwaitingOthers.isNotEmpty;
    final showSettlementsNudge = canSettle &&
        (_controller.suggestions.isNotEmpty || needsMyAnswer || awaitingAnswer);
    // Before the first expense, a $0.00 balance and a Settlements tab only
    // add things to read around the one thing to do: add an expense. A
    // failed load has no balance to show: the error and Retry are the
    // screen, never a made-up "All square" (plans/051).
    // Nor without a household: someone who left with money open owes it there.
    final showBalance = _controller.errorMessage == null &&
        (_controller.isLoading || _controller.hasHousehold) &&
        (!canSettle || _controller.hasMoneyActivity);
    final selectedTab = showBalance ? _selectedTab : 0;
    // "Settle up" records the largest suggested payment the current user is
    // part of; payments between housemates stay on the Settlements tab.
    final me = _controller.currentUserId;
    final mySuggestion = !canSettle || me == null
        ? null
        : _controller.suggestions
            .where((s) => s.from == me || s.to == me)
            .sortedBy<num>((s) => -s.amount)
            .firstOrNull;

    // Before the household's first expense (or without a household) the
    // screen offers one thing, the add button in its empty state: the receipt
    // camera, recurring expenses and the floating add button arrive with the
    // first expense.
    final beforeFirstExpense = !_controller.hasHousehold ||
        (!_controller.isLoading &&
            _controller.errorMessage == null &&
            !_controller.hasMoneyActivity);

    // The first-visit line (D-79) while the household has no money yet.
    final introGroupId = _controller.groupId;
    final introScope = introGroupId == null
        ? null
        : (tab: TabIntro.money, groupId: introGroupId);
    final showIntro = watchTabIntro(
      ref,
      introScope,
      areaEmpty: !_controller.hasHousehold ||
              _controller.isLoading ||
              _controller.errorMessage != null
          ? null
          : !_controller.hasMoneyActivity,
    );

    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.expenseAppBarTitle,
        showHousehold: true,
        actions: [
          if (!beforeFirstExpense)
            IconButton(
              icon: const AppIcon(name: 'camera'),
              tooltip: l10n.expenseScanReceiptTooltip,
              onPressed: _scanReceipt,
            ),
        ],
      ),
      // Stretch: the Scaffold hands its body a loose width, and an empty
      // state alone would otherwise shrink the whole column to its own width.
      body: ReInkHost(
        groupId: _controller.groupId,
        feature: RippleFeature.money,
        ready: !_controller.isLoading,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Sticky top section
            if (showBalance) ...[
              // A balance that could not be read shows none, never a made-up
              // "All square".
              if (!canSettle ||
                  _controller.balanceKnown ||
                  _controller.balancePending)
                ExpenseBalanceCard(
                  balance: _controller.balance,
                  currency: _controller.groupCurrency,
                  balanceColor: _balanceColor,
                  isLoading:
                      _controller.isLoading || _controller.balancePending,
                  openBalanceCount: _controller.openBalanceCount,
                  suggestionCount: _controller.suggestions.length,
                  needsMyAnswer: needsMyAnswer,
                  awaitingAnswer: awaitingAnswer,
                  onTap: showSettlementsNudge ? () => _onTabChanged(1) : null,
                  onSettleUp: mySuggestion == null
                      ? null
                      : () => _recordSettlement(mySuggestion),
                  onExplain:
                      _controller.hasMoneyActivity ? _explainBalance : null,
                  onRolled: _onBalanceRolled,
                  even: _evenLine(),
                  rollFrom: _rollFrom,
                  note: _threadNote,
                  uncounted: _uncounted(),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  MitlistSpacing.md,
                  0,
                  MitlistSpacing.md,
                  MitlistSpacing.sm,
                ),
                child: ExpenseChipBar(
                  selectedTab: _selectedTab,
                  onTabChanged: _onTabChanged,
                ),
              ),
            ],
            // Body
            Expanded(
              child: _controller.isLoading
                  ? const ExpenseLoadingBody()
                  : _controller.errorMessage != null
                      ? ExpenseErrorBody(
                          message: _controller.errorMessage,
                          onRetry: () =>
                              _controller.load(AppLocalizations.of(context)!),
                        )
                      : !_controller.hasHousehold
                          ? ExpenseNoHouseholdBody(
                              onOpenHouseholds: () =>
                                  context.goNamed('groupsList'),
                            )
                          : selectedTab == 0
                              ? ExpenseTimelineBody(
                                  groups: _controller.timelineGroups,
                                  controller: _timelineScrollController,
                                  isLoadingMore: _controller.isLoadingMore,
                                  hasPageError: _controller.hasPageError,
                                  onRefresh: () => _controller
                                      .load(AppLocalizations.of(context)!),
                                  onAddExpense: _openCreateExpense,
                                  onOpenExpense: _openExpenseDetail,
                                  initials: _controller.initialsByMember,
                                  roster: _controller.roster,
                                  badgesPending: _controller.membersPending,
                                  former: {
                                    for (final m in _controller.members)
                                      if (!m.isActive) m.userId,
                                  },
                                  header: _timelineHeader(l10n),
                                  intro: !showIntro
                                      ? null
                                      : TabIntroLine(
                                          key:
                                              const ValueKey('money-tab-intro'),
                                          text: l10n.tabIntroMoney,
                                          onDismiss: () => unawaited(
                                              markTabIntroDone(
                                                  ref, introScope!)),
                                          action: AppButton(
                                            text: l10n.expenseAddExpense,
                                            variant: AppButtonVariant.outline,
                                            size: AppButtonSize.sm,
                                            icon: AppIcon(
                                              name: 'plus',
                                              size: 16,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurface,
                                            ),
                                            onPressed: _openCreateExpense,
                                          ),
                                        ),
                                )
                              : ExpenseSettlementsBody(
                                  suggestions: _controller.suggestions,
                                  needsMyResponse:
                                      _controller.settlementsNeedingMyResponse,
                                  awaitingOthers:
                                      _controller.settlementsAwaitingOthers,
                                  recentSettlements:
                                      _controller.recentSettlements,
                                  balances: _controller.balances,
                                  currency: _controller.groupCurrency,
                                  currentUserId: _controller.currentUserId,
                                  initials: _controller.initialsByMember,
                                  roster: _controller.roster,
                                  hasMoneyActivity:
                                      _controller.hasMoneyActivity,
                                  isSettling: _controller.isSettling,
                                  isResponding:
                                      _controller.isRespondingToSettlement,
                                  onRefresh: () => _controller
                                      .load(AppLocalizations.of(context)!),
                                  onAddExpense: _openCreateExpense,
                                  onRecordSettlement: _recordSettlement,
                                  onRespondSettlement: _respondToSettlement,
                                  onCancelSettlement: _cancelSettlement,
                                  arrivals: _arrivalRows,
                                  stayLine: stayLine(
                                    l10n: AppLocalizations.of(context)!,
                                    members: _controller.members,
                                    myUserId: _controller.currentUserId,
                                    settleUp: true,
                                    only: {
                                      for (final s
                                          in _controller.suggestions) ...[
                                        s.from,
                                        s.to,
                                      ],
                                    },
                                  ),
                                ),
            ),
          ],
        ),
      ),
      // The "No expenses yet" state carries its own add button; one primary
      // action per screen, so the FAB waits for the first expense.
      floatingActionButton: beforeFirstExpense
          ? null
          : AddButton(
              label: l10n.expenseAddExpense,
              onPressed: _openCreateExpense,
            ),
    );
  }
}
