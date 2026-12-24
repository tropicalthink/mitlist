// Home in a household with nothing in it (a first visit that left the list
// without adding anything): never a blank page, and one tap from a list with
// something on it.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/services/first_home.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/hub/needs_you_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';

ItemList _list(String id, String type, {int day = 1, int? items}) => ItemList(
      id: id,
      groupId: _groupId,
      name: id,
      type: type,
      itemCount: items,
      createdAt: DateTime.utc(2026, 1, day),
      updatedAt: DateTime.utc(2026, 1, day),
    );

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required List<ItemList> lists,
  Map<String, ({int open, int total})>? counts = const {},
  Locale locale = const Locale('en'),
  ThemeMode mode = ThemeMode.light,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(360, 700));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final router = GoRouter(routes: [
    GoRoute(
      path: '/',
      builder: (c, s) => Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: const [NeedsYouSection(groupId: _groupId, me: null)],
        ),
      ),
    ),
    GoRoute(
      path: '/lists/:listId',
      name: 'listDetail',
      builder: (c, s) =>
          Scaffold(body: Text('LIST ${s.pathParameters['listId']}')),
    ),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      cachedCurrentChoresByGroupProvider(_groupId)
          .overrideWith((ref) => Stream.value(const [])),
      cachedFinanceSummaryByGroupProvider(_groupId).overrideWith((ref) =>
          Stream.value(const FinanceSummary(balances: [], reimbursements: []))),
      cachedListsByGroupProvider(_groupId)
          .overrideWith((ref) => Stream.value(lists)),
      listItemCountsProvider(_groupId).overrideWith((ref) =>
          counts == null ? const Stream.empty() : Stream.value(counts)),
      cachedSettlementsByGroupProvider(_groupId)
          .overrideWith((ref) => Stream.value(const <Settlement>[])),
      todayMealPlansProvider(_groupId)
          .overrideWith((ref) async => const <TodayMeal>[]),
      pinwallPostsByGroupProvider(_groupId)
          .overrideWith((ref) => Stream.value(const <PinwallPost>[])),
      financeRepositoryProvider
          .overrideWith((ref) async => throw StateError('offline')),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      locale: locale,
      theme: MitlistTheme.light,
      darkTheme: MitlistTheme.dark,
      themeMode: mode,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return ProviderScope.containerOf(
      tester.element(find.byType(NeedsYouSection, skipOffstage: false)));
}

void main() {
  testWidgets('a staple opens the newest shopping list with it to add',
      (tester) async {
    final container = await _pump(tester, lists: [
      _list('old', 'shopping'),
      _list('new', 'shopping', day: 3),
      _list('todo', 'todo', day: 5),
    ]);
    await tester.tap(find.text('Milk'));
    await tester.pumpAndSettle();
    expect(find.text('LIST new'), findsOneWidget);
    final handoff = container.read(coldStartHandoffProvider);
    expect(handoff?.listId, 'new');
    expect(handoff?.lines, ['Milk']);
  });

  testWidgets('the button opens the list with nothing added', (tester) async {
    final container = await _pump(tester, lists: [_list('new', 'shopping')]);
    await tester.tap(find.text('Add to a list'));
    await tester.pumpAndSettle();
    expect(find.text('LIST new'), findsOneWidget);
    expect(container.read(coldStartHandoffProvider)?.lines, isEmpty);
  });

  testWidgets('says nothing while the counts are not known', (tester) async {
    await _pump(tester, lists: [_list('new', 'shopping')], counts: null);
    expect(find.text('What do you need?'), findsNothing);
  });

  testWidgets('a list whose items are not on this device is not empty',
      (tester) async {
    await _pump(tester, lists: [_list('new', 'shopping', items: 4)]);
    expect(find.text('What do you need?'), findsNothing);
  });

  for (final lang in const ['en', 'de', 'es', 'fr', 'nl']) {
    for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('fits a small phone ($lang, ${mode.name})', (tester) async {
        await _pump(tester,
            lists: [_list('new', 'shopping')],
            locale: Locale(lang),
            mode: mode);
        expect(find.byKey(const ValueKey('home-start')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
