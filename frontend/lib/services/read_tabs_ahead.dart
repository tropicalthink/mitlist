import 'dart:async';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../pages/page_area.dart';
import '../providers/app_areas_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/calendar_provider.dart';
import '../providers/external_calendar_provider.dart';
import '../providers/finance_provider.dart';
import '../providers/group_provider.dart';
import '../providers/initial_sync_provider.dart';
import '../providers/list_provider.dart'
    show appDatabaseProvider, sseServiceProvider;
import '../providers/meal_plan_provider.dart';
import '../providers/outbox_provider.dart' show connectivityServiceProvider;
import '../providers/presence_provider.dart';
import '../providers/recipe_provider.dart';
import '../repositories/meal_plan_repository.dart';
import '../router.dart' show currentGroupIdProvider;
import '../utils/active_group_context.dart';
import '../utils/app_update.dart' show savesData;
import '../utils/calendar_window.dart';
import '../utils/shell_tab_load.dart';
import 'gathered_reads.dart';
import 'group_id_validator.dart';
import 'response_cache_interceptor.dart';
import 'tabs_ahead.dart';

/// Makes ready what the other tabs open with ([TabsAhead]), for the tab bar
/// to run once the first screen is done and quiet ([read]).
///
/// The server is asked only for what this device never had (a new phone or
/// browser, a new week), and for all of it at once. Everything else is read
/// from the device alone.
class TabsAheadReader implements AheadReader {
  TabsAheadReader(this._app, {required this.onStale}) {
    final db = _app.read(appDatabaseProvider);
    void drop(void Function(TabsAhead) forget) {
      if (_reading) return;
      forget(_ahead);
      onStale();
    }

    _subscriptions = [
      // What a housemate just changed is asked anew.
      _app
          .read(sseServiceProvider)
          .events
          .listen((_) => GatheredReads.forgetAhead()),
      db
          .tableUpdates(TableUpdateQuery.onTable(db.recipesTable))
          .where((_) => _ahead.hasKitchen)
          .listen((_) => drop((a) => a.kitchen = null)),
      db
          .tableUpdates(TableUpdateQuery.onAllTables(
              [db.expensesTable, db.financeSummaries, db.settlementsCaches]))
          .where((_) => _ahead.hasMoney)
          .listen((_) => drop((a) => a.money = null)),
      db
          .tableUpdates(TableUpdateQuery.onAllTables(
              [db.calendarCaches, db.currentChoresCaches]))
          .where((_) => _ahead.hasCalendar)
          .listen((_) => drop((a) => a.calendar = null)),
      MealPlanRepository.localChanges
          .where((_) => _ahead.hasCalendar)
          .listen((_) => drop((a) => a.calendar = null)),
    ];
  }

  final ProviderContainer _app;

  /// Something held was dropped: worth reading again in a quiet moment.
  final void Function() onStale;

  late final TabsAhead _ahead = _app.read(tabsAheadProvider);
  late final List<StreamSubscription<Object?>> _subscriptions;
  bool _reading = false;
  bool _closed = false;

  @override
  void close() {
    _closed = true;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _ahead.forget();
  }

  @override
  Future<void> read({required int firstWeekday}) async {
    if (_reading || _closed) return;
    _reading = true;
    try {
      final groupId = resolveActiveGroupId(
          await _app.read(cachedGroupsProvider.future),
          _app.read(currentGroupIdProvider));
      if (groupId == null || !isValidGroupId(groupId)) return;
      final prefs = await SharedPreferences.getInstance();
      final view = calendarViewNamed(prefs.getString(calendarViewPref));
      final days = calendarWindow(view, DateTime.now(), firstWeekday);
      final window = (groupId: groupId, from: days.from, to: days.to);

      if (_mayAsk) await _askMissing(groupId, window, prefs);
      bool over() =>
          _closed || (_app.read(currentGroupIdProvider) ?? groupId) != groupId;
      // Each in a turn of its own: a tap in between is answered first.
      if (!over() && _opens(kitchenShellTabIndex)) {
        _ahead.kitchen = await _kitchen(groupId, prefs);
      }
      await Future<void>(() {});
      if (!over() && _opens(moneyShellTabIndex)) {
        _ahead.money = await _money(groupId);
      }
      await Future<void>(() {});
      if (!over()) {
        final events =
            await (await _app.read(calendarRepositoryProvider.future))
                .getCached(groupId, days.from, days.to);
        _ahead.calendar = events == null
            ? null
            : (groupId: groupId, from: days.from, to: days.to, events: events);
      }
      if (over()) _ahead.forget();
    } catch (_) {
      // Nothing waits for this: the tab reads for itself.
    } finally {
      _reading = false;
    }
  }

  /// The person has this tab and has not opened it yet.
  bool _opens(int tab) =>
      !_app.read(shellVisitedTabsProvider).contains(tab) &&
      _app.read(visibleAreasProvider).contains(switch (tab) {
            kitchenShellTabIndex => AppArea.kitchen,
            _ => AppArea.money,
          });

  bool get _mayAsk =>
      _app.read(initialSyncProvider) == InitialSyncStatus.done &&
      !_app.read(connectivityServiceProvider).isKnownOffline &&
      !savesData();

  /// Asks the server for what each screen opens with, where nothing of it is
  /// on this device: the screens' own reads, so each answer is kept where its
  /// screen looks.
  Future<void> _askMissing(
      String groupId, CalendarRange window, SharedPreferences prefs) async {
    final (recipes, recipeService, money, group, calendar) = await (
      _app.read(recipeRepositoryProvider.future),
      _app.read(recipeServiceProviderAsync.future),
      _app.read(financeRepositoryProvider.future),
      _app.read(groupServiceProviderAsync.future),
      _app.read(calendarRepositoryProvider.future),
    ).wait;
    final db = _app.read(appDatabaseProvider);
    final asks = <Future<Object?> Function()>[
      if (_opens(kitchenShellTabIndex) &&
          await _saved(() => recipeService.listRecipeTags(groupId: groupId)) ==
              null) ...[
        () async {
          final page = await recipes.loadRecipesPage(
              limit: kitchenPage, offset: 0, groupId: groupId, tags: const []);
          if (!page.fromCache) {
            await prefs.setBool(
                kitchenEmptyPref(groupId), page.recipes.isEmpty);
          }
          return null;
        },
        () => recipeService.listRecipeTags(groupId: groupId),
        () => recipes.loadCollections(limit: kitchenPage, groupId: groupId),
        () => _app.read(weekMealPlansSummaryProvider(groupId).future),
        () => _hold(PageArea.kitchen, householdCooksProvider(groupId),
            householdCooksProvider(groupId).future),
      ],
      // The rest of Money comes with every launch.
      if (_opens(moneyShellTabIndex)) ...[
        if (await money.getRecurringExpensesOnce(groupId) == null)
          () => money.loadRecurringExpenses(groupId),
        if (await db.getSettlementsOnce(groupId) == null)
          () => money.loadSettlements(groupId),
        if (await _saved(() => group.getGroup(groupId)) == null)
          () => group.getGroup(groupId),
        if (await _saved(() => group.listMembers(groupId)) == null)
          () => group.listMembers(groupId),
      ],
      if (await calendar.getCached(groupId, window.from, window.to) ==
          null) ...[
        () => calendar.load(groupId, window.from, window.to),
        () => _app.read(boardMembersProvider(groupId).future),
        () => _hold(PageArea.calendar, calendarConnectionsProvider,
            calendarConnectionsProvider.future),
      ],
    ];
    if (asks.isEmpty || _closed) return;
    await GatheredReads.ahead(() => Future.wait([
          for (final ask in asks)
            ask().then<Object?>((_) => null, onError: (Object _) => null),
        ]));
  }

  /// Reads [provider], which would not stay without somebody watching, and
  /// keeps it until its screen does.
  Future<T> _hold<T>(
      PageArea screen,
      ProviderListenable<AsyncValue<T>> provider,
      ProviderListenable<Future<T>> answer) {
    _ahead.hold(screen, _app.listen(provider, (_, __) {}));
    return _app.read(answer);
  }

  Future<KitchenCopy?> _kitchen(String groupId, SharedPreferences prefs) async {
    final repo = await _app.read(recipeRepositoryProvider.future);
    final page = await repo.cachedRecipesPage(groupId: groupId);
    final empty = page == null || page.recipes.isEmpty;
    if (empty && !(prefs.getBool(kitchenEmptyPref(groupId)) ?? false)) {
      return null;
    }
    final service = await _app.read(recipeServiceProviderAsync.future);
    return (
      groupId: groupId,
      recipes: page?.recipes ?? const [],
      collections: await repo.loadSavedCollections(
              limit: kitchenPage, groupId: groupId) ??
          const [],
      tags: await _saved(() => service.listRecipeTags(groupId: groupId)) ??
          const [],
    );
  }

  Future<MoneyCopy?> _money(String groupId) async {
    final repo = await _app.read(financeRepositoryProvider.future);
    final summary = await repo.getSummaryOnce(groupId);
    // Never read here: what Money shows meanwhile is the screen's to say.
    if (summary == null) return null;
    final expenses = await repo.getExpensesByGroupOnce(groupId);
    final auth = await _app.read(authServiceProviderAsync.future);
    final groups = await _app.read(cachedGroupsProvider.future);
    final service = await _app.read(groupServiceProviderAsync.future);
    return (
      groupId: groupId,
      me: auth.cachedMe?.id,
      currency: groups.firstWhere((g) => g.id == groupId).currency,
      members: await _saved(() => service.listMembers(groupId)) ?? const [],
      expenses: expenses,
      summary: summary,
      settlements: await repo.getSettlementsOnce(groupId),
      recurring: (await repo.getRecurringExpensesOnce(groupId))?.length ?? 0,
    );
  }

  static Future<T?> _saved<T>(Future<T> Function() read) =>
      ResponseCacheInterceptor.savedOnly(read)
          .then<T?>((value) => value)
          .catchError((Object _) => null);
}
