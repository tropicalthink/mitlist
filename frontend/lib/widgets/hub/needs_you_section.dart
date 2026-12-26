import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_localizations.dart';
import '../../models/auth_models.dart';
import '../../models/chore_models.dart';
import '../../models/finance_models.dart';
import '../../models/group_models.dart';
import '../../models/list_models.dart';
import '../../models/pinwall_models.dart';
import '../../moments/line_ink.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../moments/pieces/ink_marker.dart';
import '../../moments/pieces/marked_words.dart';
import '../../providers/app_areas_provider.dart';
import '../../providers/calendar_provider.dart';
import '../../providers/chore_provider.dart';
import '../../providers/finance_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/home_day_provider.dart';
import '../../providers/initial_sync_provider.dart';
import '../../providers/list_provider.dart';
import '../../providers/meal_plan_provider.dart';
import '../../providers/oauth_provider.dart' show serverFeaturesProvider;
import '../../providers/pinwall_provider.dart';
import '../../providers/presence_provider.dart';
import '../../screens/lists/list_detail_screen.dart' show ListDetailRouteArgs;
import '../../screens/money/expense_format.dart';
import '../../screens/money/settlement_response.dart';
import '../../screens/pinwall/pinwall_board_screen.dart';
import '../../services/chore_actions.dart';
import '../../sheets/chore_turn_sheet.dart';
import '../../sheets/settlement_confirmation_dialog.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../utils/chore_day.dart';
import '../../utils/chore_turn.dart';
import '../../utils/chore_words.dart';
import '../../utils/meal_entry_label.dart';
import '../../services/first_home.dart';
import '../../services/product_events.dart';
import '../../utils/home_day.dart';
import '../../utils/home_summary.dart';
import '../../utils/household_seniority.dart';
import '../../utils/meal_home_line.dart';
import '../../utils/meal_servings.dart';
import '../../utils/member_names.dart';
import '../app_button.dart';
import '../app_card.dart';
import '../app_icon.dart';
import '../app_tap.dart';
import '../app_toast.dart';
import '../list/staple_chips.dart';
import '../link_row.dart';
import '../motion_size.dart';
import 'hub_create_actions.dart';
import '../../utils/silent_failure.dart';
import '../whole_words.dart';
import '../app_button_pair.dart';
import '../../moments/pieces/ink_strike_text.dart';
import '../skeleton.dart';
import '../load_error_state.dart';

/// At most this many rows wait in the card; the rest live on their tabs.
@visibleForTesting
const int kNeedsYouMaxRows = 5;

/// Chores take at most this many rows, so a backlog cannot push what the
/// caller owes and today's reminders out of the card.
const int _maxChoreRows = 3;

/// The top of Home (plans/048 stage 4): what waits for the signed-in member,
/// at most [kNeedsYouMaxRows] rows in Home's one highlight card, each with
/// the one button that deals with it. Under it, without a box, what the
/// household is in the middle of: the list in use, tonight's dinner, a bill
/// that is coming. With nothing waiting there is no card, only a line.
///
/// Built from the household's cached data rather than a request of its own,
/// so it paints offline and follows every local write: ticking a chore off
/// here or on the Chores tab removes its row at once.
class NeedsYouSection extends ConsumerStatefulWidget {
  const NeedsYouSection({super.key, required this.groupId, required this.me});

  final String groupId;
  final User? me;

  @override
  ConsumerState<NeedsYouSection> createState() => _NeedsYouSectionState();
}

/// A chore crossed off on this card: where it stood, and whether it was
/// taken back again.
typedef _Pressed = ({
  CurrentChore row,
  int at,
  bool tomorrow,
  bool crossed,
});

class _NeedsYouSectionState extends ConsumerState<NeedsYouSection> {
  /// Rows whose action is running, so a second tap does nothing.
  final Set<String> _busy = {};

  /// Chores pressed here a moment ago, by id.
  final Map<String, _Pressed> _pressed = {};
  Timer? _leaving;

  String get _groupId => widget.groupId;

  /// Redraws the card when its picture of the day changes (evening, after
  /// dinner, midnight) while Home stays open.
  Timer? _dayTimer;

  @override
  void initState() {
    super.initState();
    _loadSettlements();
    _scheduleDayChange();
  }

  @override
  void dispose() {
    _dayTimer?.cancel();
    _leaving?.cancel();
    super.dispose();
  }

  void _scheduleDayChange() {
    final now = clock.now();
    _dayTimer = Timer(nextHomeChange(now).difference(now), () {
      if (!mounted) return;
      setState(() {});
      _scheduleDayChange();
    });
  }

  @override
  void didUpdateWidget(covariant NeedsYouSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.groupId != widget.groupId) _loadSettlements();
  }

  /// Settlements are cached only when someone fetches them, and until now
  /// only the Money tab did: a payment waiting for the caller's confirmation
  /// never reached Home. Best-effort; the cache keeps the last answer offline.
  void _loadSettlements() {
    final groupId = _groupId;
    unawaited(() async {
      try {
        final repo = await ref.read(financeRepositoryProvider.future);
        await repo.loadSettlements(groupId);
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
    }());
  }

  @override
  Widget build(BuildContext context) {
    final card = _buildCard(context);
    if (card == null) return const SizedBox.shrink();
    // The card brings its own gap below, so nothing is left behind when it
    // has nothing to say.
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.lg),
      // The card leaves with its last row; what is under it moves up.
      child: MotionSize(child: card),
    );
  }

  /// A household with nothing in it yet gets [_StartCard]; null only while
  /// that is not known.
  Widget? _buildCard(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final areas = ref.watch(visibleAreasProvider);
    final chores = ref.watch(cachedCurrentChoresByGroupProvider(_groupId));
    final finance = ref.watch(cachedFinanceSummaryByGroupProvider(_groupId));
    final lists = ref.watch(cachedListsByGroupProvider(_groupId));

    // Chores, money and lists decide the card; wait for their caches.
    final core = [chores, finance, lists];
    if (core.any((a) => a.hasError && !a.hasValue)) {
      return ScreenErrorShown(child: _LoadError(onRetry: _retry));
    }
    // Just signed in on this device: with no balance saved yet, "All caught
    // up" would stand over a debt that is still on its way.
    final sync = ref.watch(initialSyncProvider);
    final syncing = sync == InitialSyncStatus.syncing;
    if (core.any((a) => !a.hasValue) || (syncing && finance.value == null)) {
      return const _NeedsYouSkeleton();
    }

    // The rest only add rows; they are shown once they answer, never waited on.
    final counts =
        ref.watch(listItemCountsProvider(_groupId)).valueOrNull ?? const {};
    final settlements =
        ref.watch(cachedSettlementsByGroupProvider(_groupId)).valueOrNull ??
            const <Settlement>[];
    final meals = ref.watch(todayMealPlansProvider(_groupId)).valueOrNull ??
        const <TodayMeal>[];
    final posts =
        ref.watch(pinwallPostsByGroupProvider(_groupId)).valueOrNull ??
            const <PinwallPost>[];
    final currency = ref
            .watch(cachedGroupsProvider)
            .valueOrNull
            ?.firstWhereOrNull((g) => g.id == _groupId)
            ?.currency ??
        'USD';

    final scheme = Theme.of(context).colorScheme;
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final userId = widget.me?.id;
    final waiting = <_RowData>[];
    final around = <Widget>[];
    final roster = ref.watch(boardMembersProvider(_groupId)).valueOrNull ??
        const <GroupMemberProfile>[];
    // Housemates by the name they go by here, as on Money and Chores.
    final names =
        shortMemberNames({for (final m in roster) m.userId: m.displayName});

    final mine = choresOnMe(chores.value!, now);
    final onMe = _asPressed([...mine.overdue, ...mine.dueToday], _maxChoreRows,
        tomorrow: false);
    // In the evening the caller's chores for tomorrow stand under the card
    // (an early tick is fine).
    final ahead = homeLooksAhead(now)
        ? _asPressed(choresOnMeTomorrow(chores.value!, now).toList(),
            _maxChoreRows - onMe.length,
            tomorrow: true)
        : const <CurrentChore>[];
    final people = onMe.isEmpty && ahead.isEmpty
        ? ChorePeople.none
        : ChorePeople.of(roster, me: userId);
    _RowData choreRow(CurrentChore c, int at, {required bool tomorrow}) {
      final last = choreLastDone(c, me: userId ?? '');
      return _RowData(
        id: 'chore:${c.chore.id}',
        title: c.chore.name,
        chore: (
          people: people,
          holder: ChoreTurn.of(c, me: userId, now: now).holder,
          crossed: _pressed[c.chore.id]?.crossed ?? false,
        ),
        // As on the Chores tab: who did it last, not how late it is.
        detail: tomorrow
            ? l10n.needsYouDueTomorrow
            : last == null
                ? l10n.needsYouDueToday
                : choreLastWords(l10n, last, people, now: now),
        action: l10n.commonDone,
        onAction: () => _crossOff(c, people, at: at, tomorrow: tomorrow),
        onTap: () => openChoreTurn(
          context,
          ref,
          groupId: _groupId,
          turn: ChoreTurn.of(c, me: userId, now: clock.now()),
          people: people,
          onDone: ({by}) =>
              _crossOff(c, people, at: at, tomorrow: tomorrow, by: by),
        ),
      );
    }

    for (final (i, c) in onMe.indexed) {
      waiting.add(choreRow(c, i, tomorrow: false));
    }

    final debt = largestDebt(finance.value, settlements, userId);
    if (debt != null) {
      waiting.add(_RowData(
        id: 'money:${debt.toUserId}',
        title: names[debt.toUserId] ?? debt.toDisplayName,
        detail: l10n.hubBalanceYouOwe(
          formatExpenseCurrency(debt.amount / 100, currency: currency),
        ),
        action: l10n.needsYouSettle,
        onAction: () => _settle(debt, currency),
        onTap: () => context.goNamed('money'),
      ));
    }

    // A housemate says they paid the caller (or the caller recorded it and
    // the payer has since left): confirming it here settles the balance
    // without a trip to the Money tab, where Decline also lives.
    final toMe = settlements
        .where(
            (s) => s.toUserId == userId && s.status == SettlementStatus.pending)
        .toList();
    final paidMe = toMe.where((s) => canAnswerSettlement(s, userId, roster,
        seniority: ref.watch(serverFeaturesProvider
                .select((f) => f.valueOrNull?.householdSeniority)) ??
            false));
    for (final s in paidMe.take(2)) {
      final name = names[s.fromUserId] ??
          finance.value!.balances
              .firstWhereOrNull((b) => b.userId == s.fromUserId)
              ?.displayName ??
          l10n.calendarExternalSomeone;
      final amount = formatExpenseCurrency(s.amount / 100, currency: currency);
      waiting.add(_RowData(
        id: 'confirm:${s.id}',
        title: l10n.needsYouPaidYou(name, amount),
        detail: l10n.needsYouPaidYouDetail,
        action: l10n.expenseSettlementConfirmAction,
        onAction: () => _confirmPayment(s, name, amount),
        onTap: () => context.goNamed('money'),
      ));
    }

    final reminder = remindersLaterToday(posts, now).firstOrNull;
    if (reminder != null) {
      void openBoard() {
        _trackAction('reminder_open');
        PinwallBoardScreen.show(
          context,
          groupId: _groupId,
          me: widget.me,
          posts: posts,
        );
      }

      waiting.add(_RowData(
        id: 'reminder:${reminder.id}',
        // A note can be just a photo.
        title: reminder.content.trim().isEmpty
            ? l10n.pinwallPhotoNote
            : reminder.content.trim().split('\n').first,
        detail: l10n.needsYouReminderAt(
          DateFormat.jm(Localizations.localeOf(context).toString())
              .format(reminder.remindAt!.toLocal()),
        ),
        onTap: openBoard,
      ));
    }

    for (final (i, c) in ahead.indexed) {
      final row = choreRow(c, i, tomorrow: true);
      around.add(LinkRow(
        key: ValueKey('needs-you-${row.id}'),
        icon: 'clipboardDocumentList',
        label: row.title,
        name: _ChoreName(
          row.title,
          chore: row.chore!,
          style: Theme.of(context).textTheme.bodyLarge!,
        ),
        subtitle: row.detail,
        button: _RowButton(
          text: l10n.commonDone,
          of: row.title,
          busy: false,
          gone: row.chore!.crossed,
          onPressed: row.onAction,
        ),
        onTap: _opening(row.onTap),
      ));
    }
    final items = openListItems(lists.value!, counts);
    final hasData = chores.value!.isNotEmpty ||
        myBalance(finance.value, userId).hasExpenses ||
        items.total > 0;

    // Someone who joined a household in use has nothing on them yet; the
    // house's open list and tonight's meal follow (plans/048 stage 7).
    // Housemates' chores do not: nothing a newcomer can act on, and an
    // overdue one reads as who is behind. Joining an empty household reads
    // "Not set up yet", as it does for its creator. Someone who joined holds
    // the member role (a household's creator is its admin); until the
    // roster answers they read as its creator.
    final freshJoiner = waiting.isEmpty &&
        hasData &&
        _joined(
          ref.watch(boardMembersProvider(_groupId)).valueOrNull,
          userId,
          seniority: ref.watch(serverFeaturesProvider
                  .select((f) => f.valueOrNull?.householdSeniority)) ??
              false,
        );
    final inUse = areas.contains(AppArea.lists) ? items.inUse : null;
    if (inUse != null) {
      around.add(LinkRow(
        key: ValueKey('needs-you-list:${inUse.id}'),
        icon: 'listBullet',
        label: inUse.name,
        subtitle: l10n.hubStatsItemsLeft(items.inUseOpen),
        onTap: _opening(() {
          _trackAction('list_open');
          context.pushNamed(
            'listDetail',
            pathParameters: {'listId': inUse.id},
            extra: ListDetailRouteArgs(listName: inUse.name),
          );
        }),
      ));
    }

    // After dinner the meal is tomorrow's.
    final mealDay = homeMealDay(now);
    final mealIsTomorrow = mealDay.isAfter(today);
    final dayMeals = mealIsTomorrow
        ? ref
                .watch(mealsOnDayProvider(
                    (groupId: _groupId, day: mealDayKey(mealDay))))
                .valueOrNull ??
            const <TodayMeal>[]
        : meals;
    final tonight =
        areas.contains(AppArea.kitchen) ? _tonightsMeal(dayMeals) : null;
    if (tonight != null) {
      around.add(LinkRow(
        key: ValueKey('needs-you-meal:${tonight.plan.id}'),
        icon: 'restaurant',
        label: mealTitle(tonight.plan.entry, tonight.recipe?.title, l10n) ??
            l10n.tonightRecipe,
        subtitle: [
          mealIsTomorrow ? l10n.needsYouTomorrow : l10n.tonightHeader,
          if (_whoIsHome(mealDay, tonight.plan.slot, l10n) case final home?)
            home,
        ].join(' · '),
        onTap: _opening(() {
          _trackAction('meal_open');
          context.pushNamed('mealPlan');
        }),
      ));
    }

    final bill = areas.contains(AppArea.money)
        ? billDueSoon(
            ref.watch(homeRecurringExpensesProvider(_groupId)).valueOrNull ??
                const <RecurringExpense>[],
            now)
        : null;
    if (bill != null) {
      final amount =
          formatExpenseCurrency(bill.bill.amount / 100, currency: currency);
      final locale = Localizations.localeOf(context).toString();
      around.add(LinkRow(
        key: ValueKey('needs-you-bill:${bill.bill.id}'),
        icon: 'banknotes',
        label: bill.bill.description,
        subtitle: switch (bill.inDays) {
          0 => l10n.needsYouBillDueToday(amount),
          1 => l10n.needsYouBillDueTomorrow(amount),
          _ => l10n.needsYouBillDueOn(
              amount,
              DateFormat.EEEE(locale).format(bill.bill.nextDue.toLocal()),
            ),
        },
        onTap: _opening(() {
          _trackAction('bill_open');
          context.pushNamed('recurringExpenses');
        }),
      ));
    }

    if (waiting.isEmpty && around.isEmpty && !hasData) {
      // Nothing in the household yet: Home would be a blank page (a first
      // visit that left the list without adding anything), so it asks what
      // the list asks. Only once the counts have answered, and never over a
      // list whose items this device has not fetched.
      final counted = ref.watch(listItemCountsProvider(_groupId)).hasValue;
      final open = lists.value!.where((l) => !l.isArchived);
      final unread = open.any((l) => (l.itemCount ?? 0) > 0);
      // Just signed in on this device: what the household has is on its way.
      if ((open.isEmpty || unread) && syncing) {
        return const _NeedsYouSkeleton();
      }
      // Never read here, and it did not come: that is not an empty household.
      if (sync == InitialSyncStatus.failed && finance.value == null) {
        return ScreenErrorShown(child: _LoadError(onRetry: _retry));
      }
      if (!counted || unread) return null;
      // Someone who does not use lists starts in the first tab they do use.
      if (!areas.contains(AppArea.lists)) {
        final (title, route) = areas.contains(AppArea.chores)
            ? (l10n.choreNoChoresTitle, 'chores')
            : areas.contains(AppArea.money)
                ? (l10n.expenseNoExpensesTitle, 'money')
                : (l10n.recipeBuildKitchen, 'recipes');
        return _StartFrame(
          title: title,
          button: l10n.needsYouOpen,
          onPressed: () => context.goNamed(route),
        );
      }
      return _StartCard(
        groupId: _groupId,
        list:
            maxBy(open.where((l) => l.type == 'shopping'), (l) => l.createdAt),
      );
    }

    final line = Divider(height: 1, color: scheme.outlineVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (waiting.isNotEmpty) ...[
          _NeedsYouCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, row)
                    in waiting.take(kNeedsYouMaxRows).indexed) ...[
                  if (i > 0) line,
                  _NeedsYouRow(
                    key: ValueKey('needs-you-${row.id}'),
                    data: row,
                    busy: _busy.contains(row.id),
                  ),
                ],
              ],
            ),
          ),
          if (around.isNotEmpty) const SizedBox(height: MitlistSpacing.sm),
        ] else if (freshJoiner)
          _NothingWaits(
            key: const ValueKey('needs-you-nothing-yet'),
            title: l10n.needsYouNothingYet,
            // Introduces the rows below; with none, it promises nothing.
            description: around.isEmpty ? null : l10n.needsYouNothingYetDesc,
          )
        else
          _NothingWaits(
            key: const ValueKey('needs-you-caught-up'),
            title: l10n.needsYouAllCaughtUp,
          ),
        for (final (i, row) in around.indexed) ...[
          if (i > 0) line,
          row,
        ],
      ],
    );
  }

  /// Opening something ends a moment that is still playing.
  VoidCallback _opening(VoidCallback open) => () {
        MomentDirector.of(context).touch();
        open();
      };

  /// Product events (plans/048 stage 8): which Needs you action was used.
  void _trackAction(String type) => ProductEvents.instance.track(
        ProductEventName.homeNeedsYouAction,
        groupId: _groupId,
        props: {'type': type},
      );

  void _retry() {
    ref.invalidate(cachedCurrentChoresByGroupProvider(_groupId));
    ref.invalidate(cachedFinanceSummaryByGroupProvider(_groupId));
    ref.invalidate(cachedListsByGroupProvider(_groupId));
    unawaited(ref.read(initialSyncProvider.notifier).retry());
  }

  /// Dinner first, then breakfast or lunch: the same pick the old "Tonight"
  /// line made.
  /// Who is home for the meal, as the meal planner says it ("3 of 4 home ·
  /// Jonas away"), from the calendars the household shares; null when
  /// everyone is home or nobody shares a calendar, so a small house that
  /// shares nothing sees the row as before.
  String? _whoIsHome(DateTime day, String slot, AppLocalizations l10n) {
    final members = ref.watch(boardMembersProvider(_groupId)).valueOrNull;
    final events = ref
        .watch(calendarEventsProvider((groupId: _groupId, from: day, to: day)))
        .valueOrNull;
    if (members == null || events == null) return null;
    final home = mealHome(day, slot, events, [
      for (final m in members)
        if (m.isActive) m.userId,
    ]);
    if (home == null || home.away.isEmpty) return null;
    final names = {
      for (final m in members) m.userId: memberFirstName(m.displayName, l10n),
    };
    return mealHomeLine(home, (id) => names[id] ?? '', l10n);
  }

  /// Whether [userId] joined a household someone else started: with
  /// [seniority] (D-82) someone moved in before them; before, they hold the
  /// member role (a household's creator was its admin).
  static bool _joined(
    List<GroupMemberProfile>? roster,
    String? userId, {
    required bool seniority,
  }) {
    if (roster == null) return false;
    if (seniority) return movedInAfterSomeone(roster, userId) ?? false;
    final role = roster.firstWhereOrNull((m) => m.userId == userId)?.role;
    return role != null && role != 'admin' && role != 'owner';
  }

  TodayMeal? _tonightsMeal(List<TodayMeal> meals) {
    for (final slot in const ['dinner', 'breakfast', 'lunch']) {
      final meal = meals.firstWhereOrNull((m) => m.plan.slot == slot);
      if (meal != null) return meal;
    }
    return meals.firstOrNull;
  }

  /// [open] with what was just crossed off here still in its place, so that
  /// the pen can be seen and no other row comes under the finger.
  List<CurrentChore> _asPressed(List<CurrentChore> open, int most,
      {required bool tomorrow}) {
    final rows = [
      for (final c in open)
        if (!_pressed.containsKey(c.chore.id)) c,
    ];
    final here = _pressed.values.where((p) => p.tomorrow == tomorrow).toList()
      ..sort((a, b) => a.at.compareTo(b.at));
    for (final pressed in here) {
      rows.insert(math.min(pressed.at, rows.length), pressed.row);
    }
    return rows.take(math.max(0, most)).toList();
  }

  /// Done, as on the Chores tab: the pen crosses it off where it stands and
  /// the row leaves once nothing has been pressed for a moment. Written on
  /// the device first, so it works offline.
  Future<void> _crossOff(
    CurrentChore chore,
    ChorePeople people, {
    required int at,
    required bool tomorrow,
    String? by,
  }) async {
    final id = chore.chore.id;
    if (_pressed.containsKey(id)) return;
    MomentDirector.of(context).play(
      ChoreDone(id),
      reduceMotion: !MitlistAnimations.enabled(context),
      own: by == null || people.isMe(by),
    );
    _Pressed pressed({required bool crossed}) =>
        (row: chore, at: at, tomorrow: tomorrow, crossed: crossed);
    setState(() => _pressed[id] = pressed(crossed: true));
    _leaveSoon();
    final actions =
        ChoreActions(context, ref, groupId: _groupId, people: people);
    final turn = ChoreTurn.of(chore, me: people.me, now: clock.now());
    final ok = await actions.done(turn, by: by, penned: true, onUndo: () async {
      // The line runs back while it is taken back.
      if (mounted) setState(() => _pressed[id] = pressed(crossed: false));
      await actions.undoLast(turn);
      if (mounted) _leaveSoon();
    });
    if (ok) {
      _trackAction('chore_done');
    } else if (mounted) {
      setState(() => _pressed.remove(id));
    }
  }

  void _leaveSoon() {
    _leaving?.cancel();
    _leaving = Timer(
      MitlistAnimations.enabled(context)
          ? const Duration(milliseconds: 900)
          : const Duration(milliseconds: 250),
      () {
        if (mounted) setState(_pressed.clear);
      },
    );
  }

  /// The Money tab's settle flow: confirm, then queue the settlement offline
  /// first. It waits for the other person's confirmation, and the row leaves
  /// because that pair now has a pending settlement.
  Future<void> _settle(ReimbursementSuggestion debt, String currency) async {
    final me = widget.me;
    final id = 'money:${debt.toUserId}';
    if (me == null || _busy.contains(id)) return;
    final l10n = AppLocalizations.of(context)!;
    MomentDirector.of(context).touch();
    final confirmed = await SettlementConfirmationDialog.show(
      context: context,
      amount: formatExpenseCurrency(debt.amount / 100, currency: currency),
      payer: l10n.activityYou,
      payee: debt.toDisplayName,
      payerIsMe: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy.add(id));
    try {
      final repo = await ref.read(financeRepositoryProvider.future);
      await repo.recordSettlementOfflineFirst(
        groupId: _groupId,
        req: CreateSettlementRequest(
          fromUserId: debt.fromUserId,
          toUserId: debt.toUserId,
          amount: debt.amount,
        ),
        createdBy: me.id,
      );
      _trackAction('money_settle');
      if (!mounted) return;
      AppToast.success(context, l10n.expenseSettlementRecorded);
    } catch (_) {
      if (mounted) AppToast.error(context, l10n.expenseSettlementFailed);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  /// Confirms a payment a housemate recorded to the caller. The row leaves
  /// this card at once and the answer queues; the balances follow once the
  /// server has it, and a refusal brings the row back with the failure in
  /// the sync status.
  Future<void> _confirmPayment(Settlement s, String name, String amount) async {
    final id = 'confirm:${s.id}';
    if (_busy.contains(id)) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() => _busy.add(id));
    try {
      final repo = await ref.read(financeRepositoryProvider.future);
      await repo.respondToSettlementOfflineFirst(_groupId, s.id, approve: true);
      _trackAction('money_confirm');
      if (!mounted) return;
      AppToast.success(context, l10n.needsYouPaidYouConfirmed(name, amount));
    } catch (_) {
      if (mounted) {
        AppToast.error(context, l10n.expenseSettlementResponseFailed);
      }
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }
}

class _RowData {
  const _RowData({
    required this.id,
    required this.title,
    required this.detail,
    this.action,
    this.onAction,
    required this.onTap,
    this.chore,
  });

  final String id;
  final String title;
  final String detail;

  /// Null for a row whose own tap is all there is to do (a note to read).
  final String? action;
  final VoidCallback? onAction;
  final VoidCallback onTap;

  /// Whose chore it is and whether it is crossed off: its name is marked as
  /// on the Chores tab.
  final _ChoreInk? chore;
}

class _NeedsYouCard extends StatelessWidget {
  const _NeedsYouCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // Home leads with what needs you: its one highlight card.
    return AppCard(
      variant: AppCardVariant.outlined,
      highlight: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              l10n.needsYouTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: MitlistSpacing.xs),
          // A row that is done (here, on its tab or by a housemate) leaves
          // and the card folds shut over it rather than jumping.
          MotionSize(child: child),
        ],
      ),
    );
  }
}

/// Home while the household has nothing in it: the list's own question and
/// its staples, one tap from a list with something on it. A staple goes in
/// through the list's add path (the cold start's hand-over), so it is
/// recognised like a typed one.
class _StartCard extends ConsumerWidget {
  const _StartCard({required this.groupId, required this.list});

  final String groupId;

  /// The household's newest open shopping list; null when it has none.
  final ItemList? list;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final list = this.list;

    void open([List<String> lines = const []]) {
      ref.read(coldStartHandoffProvider.notifier).state =
          ColdStartHandoff(listId: list!.id, list: list, lines: lines);
      unawaited(openListComposer(context, list));
    }

    return _StartFrame(
      title: l10n.coldStartComposerHint,
      button: l10n.hubQuickAddToList,
      onPressed: () {
        if (list != null) return open();
        unawaited(addToAList(context, ref, groupId: groupId));
      },
      child: list == null
          ? null
          : StapleChips(
              padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
              onAdd: (word) => open([word]),
            ),
    );
  }
}

/// Home's one highlight card with one question and one button.
class _StartFrame extends StatelessWidget {
  const _StartFrame({
    required this.title,
    required this.button,
    required this.onPressed,
    this.child,
  });

  final String title;
  final String button;
  final VoidCallback onPressed;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const ValueKey('home-start'),
      variant: AppCardVariant.outlined,
      highlight: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          const SizedBox(height: MitlistSpacing.sm),
          if (child case final child?) child,
          AppButton(
            text: button,
            size: AppButtonSize.sm,
            variant: AppButtonVariant.outline,
            onPressed: () {
              MomentDirector.of(context).touch();
              onPressed();
            },
          ),
        ],
      ),
    );
  }
}

/// The one button of a row, which deals with it on the spot.
class _RowButton extends StatelessWidget {
  const _RowButton({
    required this.text,
    required this.of,
    required this.busy,
    this.gone = false,
    required this.onPressed,
  });

  final String text;

  /// The row's words, so a screen reader hears what is done.
  final String of;
  final bool busy;

  /// Pressed, with nothing left to press: its room stays until the row goes.
  final bool gone;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Visibility(
        visible: !gone,
        maintainSize: true,
        maintainAnimation: true,
        maintainState: true,
        child: AppButton(
          text: text,
          semanticLabel: '$text, $of',
          size: AppButtonSize.sm,
          variant: AppButtonVariant.outline,
          isLoading: busy,
          onPressed: busy ? null : onPressed,
        ),
      );
}

/// Whose chore it is, and whether it was crossed off here.
typedef _ChoreInk = ({ChorePeople people, String? holder, bool crossed});

/// A chore's name as on the Chores tab: marked in the colour of whoever has
/// it, crossed off with the reader's pen.
class _ChoreName extends StatelessWidget {
  const _ChoreName(this.name, {required this.chore, required this.style});

  final String name;
  final _ChoreInk chore;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (:people, :holder, :crossed) = chore;
    final lines = InkStrikeText.linesFor(context);
    // Until the household is read, nobody's colour is known.
    if (people.names.isEmpty) {
      return WholeWords(name, style: style, maxLines: lines);
    }
    return MarkedName(
      name: name,
      style: style,
      maxLines: lines,
      marker: MarkerInk.of(
        holder,
        theme: theme,
        roster: people.names.keys,
        former: people.former,
      ),
      crossed: crossed,
      pen: LineInk.of(
        makerId: people.me,
        meId: people.me,
        roster: people.names.keys,
        theme: theme,
      ),
    );
  }
}

/// One thing that waits for the caller, and the button that deals with it.
/// Tapping the row itself opens the feature it belongs to.
class _NeedsYouRow extends StatelessWidget {
  const _NeedsYouRow({super.key, required this.data, required this.busy});

  final _RowData data;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final lines = InkStrikeText.linesFor(context);
    final words = TapWords(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (data.chore case final chore?)
            _ChoreName(data.title, chore: chore, style: textTheme.titleSmall!)
          else
            WholeWords(data.title,
                style: textTheme.titleSmall, maxLines: lines),
          Text(
            data.detail,
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
            maxLines: lines + 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
    return AppTapAround(
      ink: true,
      onTap: () {
        MomentDirector.of(context).touch();
        data.onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
        child: switch (data.action) {
          final action? => WordsWithButton(
              words: words,
              button: _RowButton(
                text: action,
                of: data.title,
                busy: busy,
                gone: data.chore?.crossed ?? false,
                onPressed: data.onAction,
              ),
            ),
          null => Row(
              children: [
                Expanded(child: words),
                const SizedBox(width: MitlistSpacing.sm),
                AppIcon(
                  name: 'chevronRight',
                  size: MitlistSpacing.space5,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
        },
      ),
    );
  }
}

/// "All caught up", or "Nothing on you yet" for someone who has just moved
/// in: a line, not a box, since there is nothing to do about it.
class _NothingWaits extends StatelessWidget {
  const _NothingWaits({super.key, required this.title, this.description});

  final String title;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
      child: Row(
        children: [
          AppIcon(
            name: 'check',
            size: MitlistSpacing.space5,
            color: scheme.tertiary,
          ),
          const SizedBox(width: MitlistSpacing.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: textTheme.bodyLarge),
                if (description != null)
                  Text(
                    description!,
                    style: textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return WordsWithButton(
      words: Text(
        l10n.needsYouLoadError,
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      button: AppButton(
        text: l10n.commonRetry,
        variant: AppButtonVariant.outline,
        color: AppButtonColor.neutral,
        size: AppButtonSize.sm,
        onPressed: onRetry,
      ),
    );
  }
}

/// Plain rows, which is what Home shows on most days: a card that is not
/// there in the end would leave a hole.
class _NeedsYouSkeleton extends StatelessWidget {
  const _NeedsYouSkeleton();

  @override
  Widget build(BuildContext context) => const Column(
        children: [RowSkeleton(), RowSkeleton(), RowSkeleton()],
      );
}
