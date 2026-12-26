// Safety net for the ExpensesScreen decomposition (plan 037). Mounts the
// screen with Riverpod overrides (modeled on `frontend_flows_test.dart`'s
// harness) and asserts the two key states the plan calls out: the rendered
// expense list and the create action. Must pass before and after the
// controller extraction to prove behavior parity.

import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' hide Split;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, sseServiceProvider;
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart'
    show connectivityServiceProvider;
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/router.dart' show currentGroupIdProvider;
import 'package:mitlist/screens/money/expenses_controller.dart';
import 'package:mitlist/screens/money/expenses_screen.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/finance_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/response_cache_interceptor.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/member_badge.dart';
import 'package:mitlist/widgets/tab_intro_line.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;
import 'package:mitlist/theme/theme.dart';

import '../../support/fakes.dart' as fakes;

/// The app's own faces, so rows measure and wrap as on a phone (the test
/// font draws every glyph a full em wide).
Future<void> _loadFonts() async {
  for (final (family, path) in [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
  ]) {
    final loader = FontLoader(family)
      ..addFont(File(path)
          .readAsBytes()
          .then((bytes) => ByteData.view(bytes.buffer)));
    await loader.load();
  }
}

void main() {
  setUpAll(_loadFonts);

  // connectivity_plus has no platform side in tests. The tests here that do
  // not override connectivityServiceProvider build a real ConnectivityService,
  // whose status-stream MissingPluginException lands asynchronously in a later
  // test (it failed the live-update test in CI). Give the stream a silent
  // handler.
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (arguments, events) {}),
    );
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  const groupId = '11111111-1111-1111-1111-111111111111';
  const userId = '22222222-2222-2222-2222-222222222222';

  setUp(() {
    SharedPreferences.setMockInitialValues({'current_group_id': groupId});
  });

  final group = Group(
    id: groupId,
    name: 'Test Household',
    description: 'Home base',
    memberCount: 2,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );

  final user = User(
    id: userId,
    email: 'user@example.com',
    firstName: 'Test',
    lastName: 'User',
    isActive: true,
    isVerified: true,
    isGuest: false,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );

  final expense = Expense(
    id: '66666666-6666-6666-6666-666666666666',
    groupId: groupId,
    payerId: userId,
    amount: 1234,
    baseAmount: 1234,
    fxRate: 1.0,
    description: 'Groceries',
    // Distinct from the description so 'Groceries' stays the unique row
    // identifier now that the category renders its own localized label.
    category: 'dining',
    currency: 'USD',
    notes: '',
    date: DateTime.utc(2026, 1, 15),
    createdAt: DateTime.utc(2026, 1, 15),
  );

  testWidgets('renders the expense timeline and the create action',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());

    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final authService = FakeAuthService(currentUser: user);
    final financeService = FakeFinanceService(expenses: [expense]);
    final financeRepo = FakeFinanceRepository(financeService);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async => groupService),
          authServiceProviderAsync.overrideWith((ref) async => authService),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          financeRepositoryProvider.overrideWith((ref) async => financeRepo),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExpensesScreen(),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    // Key state 1: the expense timeline renders the fetched expense.
    expect(find.text('Groceries'), findsOneWidget);
    // A household with money in it has nothing to teach: no first-visit
    // line, now or after it empties.
    expect(find.byKey(const ValueKey('money-tab-intro')), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getBool(TabIntroStore.key(TabIntro.money, userId, groupId)),
      isTrue,
    );

    // Key state 2: the create action is present. AppButton's solid variant
    // (the FAB's default) uppercases its label — see AppButton._displayText.
    expect(find.text('Add expense'), findsOneWidget);

    // Key state 3: the camera reads a receipt into an expense; it used to
    // open the grocery-list scanner.
    await tester.tap(find.byTooltip('Scan receipt'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Photograph the receipt'), findsOneWidget);
    expect(find.text('Take a photo'), findsOneWidget);
  });

  // Money's rows were drawn with one letter and a colour of nobody's, and
  // turned into the person's own once the server had named the household.
  for (final known in [true, false]) {
    testWidgets(
        known
            ? 'the badges are right in the first frame that has rows'
            : 'on a first opening the badges wait for the names',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
          closeStreamsSynchronously: true));
      addTearDown(db.close);
      final live = Completer<void>();
      final groupService = _SlowMembers(
        groups: [group],
        groupDetail: group,
        members: [
          for (final (id, name) in [
            ('00000000-0000-0000-0000-000000000001', 'Aylin Kaya'),
            ('00000000-0000-0000-0000-000000000002', 'Jonas Weber'),
            (userId, 'Test User'),
          ])
            GroupMemberProfile(userId: id, displayName: name, role: 'member'),
        ],
        saved: known,
        live: live.future,
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async => groupService),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync.overrideWith(
              (ref) async => FakeFinanceService(expenses: [expense])),
          financeRepositoryProvider.overrideWith((ref) async =>
              FakeFinanceRepository(FakeFinanceService(expenses: [expense]))),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExpensesScreen(),
        ),
      ));
      List<(String, int)> badges() => [
            for (final badge
                in tester.widgetList<MemberBadge>(find.byType(MemberBadge)))
              (badge.initials, badge.roster.length),
          ];
      for (var i = 0;
          i < 40 && find.text('Groceries').evaluate().isEmpty;
          i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Groceries'), findsOneWidget);
      expect(badges(), known ? [('TU', 3)] : isEmpty);

      live.complete();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(badges(), [('TU', 3)]);
      expect(tester.takeException(), isNull);
    });
  }

  // Without an admin (D-82) whoever added an expense someone else paid may
  // delete it, as may anyone whose money is in it; nobody else is offered it.
  testWidgets('Delete is offered to whoever added an expense, not to others',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(() => db.close());
    const samId = '44444444-4444-4444-4444-444444444444';
    Expense samPaid(String id, String description, {String? createdBy}) =>
        Expense(
          id: id,
          groupId: groupId,
          payerId: samId,
          amount: 2000,
          baseAmount: 2000,
          description: description,
          category: 'dining',
          currency: 'USD',
          date: DateTime.utc(2026, 1, 15),
          createdAt: DateTime.utc(2026, 1, 15),
          splits: [
            Split(
              id: 's-$id',
              expenseId: id,
              userId: samId,
              amount: 2000,
              isSettled: true,
              createdAt: DateTime.utc(2026, 1, 15),
            ),
          ],
          createdBy: createdBy,
        );
    final financeService = FakeFinanceService(expenses: [
      samPaid('a1111111-1111-1111-1111-111111111111', 'Added for Sam',
          createdBy: userId),
      samPaid('b2222222-2222-2222-2222-222222222222', 'Sam on his own'),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          financeRepositoryProvider.overrideWith(
              (ref) async => FakeFinanceRepository(financeService)),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
          serverFeaturesProvider.overrideWith((ref) async => (
                email: true,
                pinwallReminderEdit: true,
                memberStay: true,
                mealPlanEntries: true,
                sections: false,
                expenseSplitEdit: true,
                recipeContentEdit: true,
                recurringAnchorDay: false,
                guestStart: false,
                spokenInvites: false,
                householdSeniority: true,
                memberMerge: false,
              )),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExpensesScreen(),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    Future<bool> offersDelete(String description) async {
      await tester.tap(find.text(description));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.text('Edit'), findsOneWidget, reason: description);
      final offered = find.text('Delete expense').evaluate().isNotEmpty;
      Navigator.of(tester.element(find.text('Edit'))).pop();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      return offered;
    }

    expect(await offersDelete('Added for Sam'), isTrue);
    expect(await offersDelete('Sam on his own'), isFalse);

    // It asked twice: once on the expense, once more on Money.
    await tester.tap(find.text('Added for Sam'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.text('Delete expense'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.text('Delete'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Delete'), findsNothing);
    expect(find.text('Delete expense'), findsNothing);
  });

  testWidgets(
      'the add button never covers the last expense '
      '(German, 360 wide, scrolled to the end)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());

    final expenses = [
      for (var i = 0; i < 12; i++)
        Expense(
          id: 'expense-$i',
          groupId: groupId,
          payerId: userId,
          amount: 1000 + i,
          baseAmount: 1000 + i,
          fxRate: 1.0,
          description: 'Ausgabe $i',
          category: 'dining',
          currency: 'EUR',
          notes: '',
          date: DateTime.utc(2026, 1, 28 - i),
          createdAt: DateTime.utc(2026, 1, 28 - i),
        ),
    ];
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final authService = FakeAuthService(currentUser: user);
    final financeService = FakeFinanceService(expenses: expenses);
    final financeRepo = FakeFinanceRepository(financeService);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async => groupService),
          authServiceProviderAsync.overrideWith((ref) async => authService),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          financeRepositoryProvider.overrideWith((ref) async => financeRepo),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
        ],
        child: MaterialApp(
          locale: const Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExpensesScreen(),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    final timeline = tester.state<ScrollableState>(
      find
          .ancestor(
            of: find.text('Ausgabe 0'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    timeline.position.jumpTo(timeline.position.maxScrollExtent);
    for (var j = 0; j < 4; j++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    final l10n = await AppLocalizations.delegate.load(const Locale('de'));
    final fab = tester.getRect(find.byTooltip(l10n.expenseAddExpense));
    // The whole last card, edge to edge: its amount sits on the right, under
    // the button's usual spot, and its payer line below the description.
    final last = tester.getRect(find
        .ancestor(of: find.text('Ausgabe 11'), matching: find.byType(InkWell))
        .first);
    final row = Rect.fromLTRB(0, last.top, 360, last.bottom);
    expect(row.overlaps(fab), isFalse,
        reason: 'last row $row is under the add button $fab');
  });

  testWidgets('offline: the cached timeline renders when /auth/me fails',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());

    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    // The profile fetch dies the way it does with no network; the saved copy
    // still identifies the user, so balances and payer labels resolve.
    final authService = FakeAuthService(currentUser: user, getMeFails: true);
    final financeService = FakeFinanceService(expenses: [expense]);
    final financeRepo = FakeFinanceRepository(financeService);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async => groupService),
          authServiceProviderAsync.overrideWith((ref) async => authService),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          financeRepositoryProvider.overrideWith((ref) async => financeRepo),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExpensesScreen(),
        ),
      ),
    );

    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('Add expense'), findsOneWidget);
  });

  testWidgets(
      'load more asks for the server rows after the ones it has, '
      'not counting an expense still queued on the device', (tester) async {
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());

    final server = _PagedFinanceService([
      for (var i = 0; i < 60; i++)
        Expense(
          id: 'server-$i',
          groupId: groupId,
          payerId: userId,
          amount: 1000,
          baseAmount: 1000,
          description: 'Server $i',
          category: 'dining',
          currency: 'USD',
          date: DateTime.utc(2026, 3, 1).subtract(Duration(days: i)),
          createdAt: DateTime.utc(2026, 3, 1),
        ),
    ]);
    final repo = FinanceRepository(db: db, remote: server, autoSync: false);
    // Recorded offline: its create is still queued.
    await tester.runAsync(() => repo.createExpenseOfflineFirst(
          CreateExpenseRequest(
            groupId: groupId,
            payerId: userId,
            amount: 3000,
            baseAmount: 3000,
            description: 'Offline dinner',
            date: DateTime.utc(2026, 3, 2),
          ),
        ));

    ExpensesController? controller;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync.overrideWith((ref) async => server),
          financeRepositoryProvider.overrideWith((ref) async => repo),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(builder: (context, ref, _) {
            controller ??= ExpensesController(ref: ref);
            return const SizedBox();
          }),
        ),
      ),
    );
    addTearDown(() => controller?.dispose());

    final l10n = lookupAppLocalizations(const Locale('en'));
    await tester.runAsync(() async {
      await controller!.load(l10n);
      // Let the background first-page refresh land.
      while (server.offsets.isEmpty || controller!.isRefreshing) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await controller!.loadMoreExpenses();
    });

    expect(server.offsets, [0, 50]);
    final shown = await tester
        .runAsync(() => repo.getExpensesByGroupOnce(groupId))
        .then((rows) => rows!.map((e) => e.id).toSet());
    expect(
      [
        for (var i = 0; i < 60; i++)
          if (!shown.contains('server-$i')) 'server-$i'
      ],
      isEmpty,
      reason: 'no server expense may be skipped',
    );
  });

  Future<void> pumpNoExpenses(WidgetTester tester) async {
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());
    final financeService = FakeFinanceService(expenses: []);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          financeRepositoryProvider.overrideWith(
              (ref) async => FakeFinanceRepository(financeService)),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExpensesScreen(),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets(
      'first visit with no expenses: one line and Add expense take the empty '
      "state's place; Not now puts it away for good", (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpNoExpenses(tester);

    const intro = ValueKey('money-tab-intro');
    expect(find.byKey(intro), findsOneWidget);
    expect(
      find.text(
          'Paid for something for the house? Add it and it splits itself.'),
      findsOneWidget,
    );
    expect(find.text('No expenses yet'), findsNothing);
    expect(
      find.descendant(
          of: find.byKey(intro), matching: find.text('Add expense')),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Not now'));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byKey(intro), findsNothing);
    expect(find.text('No expenses yet'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getBool(TabIntroStore.key(TabIntro.money, userId, groupId)),
      isTrue,
    );
  });

  testWidgets(
      'no expenses: no balance card or Settlements tab, '
      'and the empty state is the only add action', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // The first-visit line was put away; the empty state is the screen.
    SharedPreferences.setMockInitialValues({
      'current_group_id': groupId,
      TabIntroStore.key(TabIntro.money, userId, groupId): true,
    });

    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());

    final financeService = FakeFinanceService(expenses: []);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          financeRepositoryProvider.overrideWith(
              (ref) async => FakeFinanceRepository(financeService)),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExpensesScreen(),
        ),
      ),
    );

    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.text('No expenses yet'), findsOneWidget);
    expect(find.text('Add first expense'), findsOneWidget);
    expect(find.text('Add expense'), findsNothing);
    // Nothing to settle and nothing to balance yet: neither is offered, so
    // "All settled up" can't greet a household that never spent anything.
    expect(find.text('Settlements'), findsNothing);
    expect(find.text('All square'), findsNothing);
    expect(find.text('All settled up'), findsNothing);
  });

  testWidgets(
      'opening Money drops an older expense a housemate deleted meanwhile',
      (tester) async {
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());
    final server = _PagedFinanceService([
      for (var i = 0; i < 60; i++)
        Expense(
          id: 'server-$i',
          groupId: groupId,
          payerId: userId,
          amount: 1000,
          baseAmount: 1000,
          description: 'Server $i',
          category: 'dining',
          currency: 'USD',
          date: DateTime.utc(2026, 3, 1).subtract(Duration(days: i)),
          createdAt: DateTime.utc(2026, 3, 1),
        ),
    ]);
    final repo = FinanceRepository(db: db, remote: server, autoSync: false);
    // This device scrolled down to all sixty earlier.
    await tester.runAsync(() => repo.refreshGroup(groupId, limit: 60));
    // Away from Money, a housemate deleted an old one.
    server.rows.removeWhere((e) => e.id == 'server-55');

    ExpensesController? controller;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync.overrideWith((ref) async => server),
          financeRepositoryProvider.overrideWith((ref) async => repo),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(builder: (context, ref, _) {
            controller ??= ExpensesController(ref: ref);
            return const SizedBox();
          }),
        ),
      ),
    );
    addTearDown(() => controller?.dispose());

    final before = server.offsets.length;
    final l10n = lookupAppLocalizations(const Locale('en'));
    await tester.runAsync(() async {
      await controller!.load(l10n);
      while (server.offsets.length == before || controller!.isRefreshing) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });

    final cached = await tester
        .runAsync(() => repo.getExpensesByGroupOnce(groupId))
        .then((rows) => rows!.map((e) => e.id).toSet());
    expect(cached, isNot(contains('server-55')));
    expect(cached, hasLength(59));
  });

  testWidgets(
      "a housemate's expense shows up while the screen is open, "
      'one fetch for a burst of their events', (tester) async {
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());
    Expense row(String id, String description) => Expense(
          id: id,
          groupId: groupId,
          payerId: userId,
          amount: 1000,
          baseAmount: 1000,
          description: description,
          category: 'dining',
          currency: 'USD',
          date: DateTime.utc(2026, 3, 1),
          createdAt: DateTime.utc(2026, 3, 1),
        );
    final server = _PagedFinanceService([row('server-0', 'Groceries')]);
    final repo = FinanceRepository(db: db, remote: server, autoSync: false);
    final sse = _FakeSse();

    ExpensesController? controller;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync.overrideWith((ref) async => server),
          financeRepositoryProvider.overrideWith((ref) async => repo),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(sse),
          connectivityServiceProvider
              .overrideWithValue(fakes.FakeConnectivityService()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(builder: (context, ref, _) {
            controller ??= ExpensesController(ref: ref);
            return const SizedBox();
          }),
        ),
      ),
    );
    addTearDown(() => controller?.dispose());

    List<String> shown() => [
          for (final g in controller!.timelineGroups)
            for (final e in g.expenses) e.description
        ];
    final l10n = lookupAppLocalizations(const Locale('en'));
    await tester.runAsync(() async {
      await controller!.load(l10n);
      for (var i = 0; i < 300 && shown().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(shown(), ['Groceries']);
    final before = server.offsets.length;

    server.rows.insert(0, row('server-1', 'Housemate pizza'));
    await tester.runAsync(() async {
      for (var i = 0; i < 10; i++) {
        sse.emit(const SseEvent(
          type: 'expense:created',
          groupId: groupId,
          payload: {'expense_id': 'server-1'},
        ));
      }
      for (var i = 0; i < 100 && !shown().contains('Housemate pizza'); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      // Room for a second fetch, were the burst to cost one.
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });

    expect(shown(), containsAll(['Groceries', 'Housemate pizza']));
    expect(server.offsets.length - before, 1);
  });

  testWidgets(
      'reloading with expenses on screen keeps them there, '
      'no skeleton in between', (tester) async {
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());
    final financeService = FakeFinanceService(expenses: [expense]);

    ExpensesController? controller;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          financeRepositoryProvider.overrideWith(
              (ref) async => FakeFinanceRepository(financeService)),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(builder: (context, ref, _) {
            controller ??= ExpensesController(ref: ref);
            return const SizedBox();
          }),
        ),
      ),
    );
    addTearDown(() => controller?.dispose());

    final l10n = lookupAppLocalizations(const Locale('en'));
    await tester.runAsync(() => controller!.load(l10n));
    expect(controller!.isLoading, isFalse);
    expect(controller!.timelineGroups, isNotEmpty);

    // What the screen does after an expense is added or a settlement is
    // answered.
    var skeleton = false;
    controller!.addListener(() => skeleton |= controller!.isLoading);
    await tester.runAsync(() => controller!.load(l10n));

    expect(skeleton, isFalse,
        reason: 'the page flashed to its skeleton while showing expenses');
    expect(controller!.timelineGroups, isNotEmpty);
  });

  // plans/051 finding 7: the balance header settles up in one tap, with the
  // suggested housemate and amount already filled in.
  testWidgets('before the first expense the screen offers one thing to do',
      (tester) async {
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());
    final financeService = FakeFinanceService(expenses: []);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          financeRepositoryProvider.overrideWith(
              (ref) async => FakeFinanceRepository(financeService)),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExpensesScreen(),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    // The first-visit line's Add expense is the one thing (D-79).
    expect(find.byKey(const ValueKey('money-tab-intro')), findsOneWidget);
    // The receipt camera, recurring expenses and the floating add button
    // come with the first expense.
    expect(find.byTooltip('Scan receipt'), findsNothing);
    expect(find.byTooltip('Repeating'), findsNothing);
    expect(find.text('Add expense'), findsOneWidget);
    expect(find.byType(AppButton), findsOneWidget);
  });

  testWidgets('repeating expenses and this month\'s spending are labelled rows',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());
    final financeService = FakeFinanceService(expenses: [expense]);
    RecurringExpense rule(String id) => RecurringExpense(
          id: id,
          groupId: groupId,
          payerId: userId,
          amount: 1000,
          description: 'Rent',
          category: 'utilities',
          currency: 'USD',
          frequency: 'monthly',
          nextDue: DateTime.utc(2027, 1, 1),
          isActive: true,
          createdAt: DateTime.utc(2026, 1, 1),
        );
    final rules = [rule('r1'), rule('r2')];
    final sse = _FakeSse();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          financeRepositoryProvider.overrideWith((ref) async =>
              FakeFinanceRepository(financeService, recurring: rules)),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(sse),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExpensesScreen(),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.text('2 bills'), findsOneWidget);
    // The unlabelled icon is gone.
    expect(find.byTooltip('Repeating'), findsNothing);

    // A housemate adds one while the screen is open.
    rules.add(rule('r3'));
    sse.emit(const SseEvent(
        type: 'recurring_expense:created', groupId: groupId, payload: {}));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('3 bills'), findsOneWidget);
  });

  testWidgets('Settle up records the suggested payment to the housemate',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());
    const jonas = '44444444-4444-4444-4444-444444444444';
    final financeService = FakeFinanceService(expenses: [expense]);
    final financeRepo = FakeFinanceRepository(
      financeService,
      summary: const FinanceSummary(
        balances: [
          BalanceEntry(
              userId: userId,
              displayName: 'Test User',
              paid: 0,
              owed: 1609,
              total: -1609),
          BalanceEntry(
              userId: jonas,
              displayName: 'Jonas Becker',
              paid: 1609,
              owed: 0,
              total: 1609),
        ],
        reimbursements: [
          ReimbursementSuggestion(
            fromUserId: userId,
            fromDisplayName: 'Test User',
            toUserId: jonas,
            toDisplayName: 'Jonas Becker',
            amount: 1609,
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          financeRepositoryProvider.overrideWith((ref) async => financeRepo),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExpensesScreen(),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    // One solid button on the screen: Add expense. Settle up sits beside the
    // balance in outline, and says what the count line under the balance
    // used to repeat.
    final solid = tester
        .widgetList<AppButton>(find.byType(AppButton))
        .where((b) => b.variant == AppButtonVariant.solid)
        .map((b) => b.text)
        .toList();
    expect(solid, ['Add expense']);
    expect(find.text('1 suggested payment to settle up'), findsNothing);

    await tester.tap(
        find.byWidgetPredicate((w) => w is AppButton && w.text == 'Settle up'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text(r'$16.09'), findsWidgets);
    expect(find.text('You pay Jonas'), findsWidgets);

    await tester.tap(
        find.byWidgetPredicate((w) => w is AppButton && w.text == 'Confirm'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(financeRepo.settlements, hasLength(1));
    final recorded = financeRepo.settlements.single;
    expect(recorded.fromUserId, userId);
    expect(recorded.toUserId, jonas);
    expect(recorded.amount, 1609);
  });

  // plans/051 finding 7: one boxed card per expense fit about 3.5 on a
  // phone; a flat day list fits most of a busy day.
  testWidgets('a phone screen shows at least eight expenses of one day',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());
    final financeService = FakeFinanceService(expenses: [
      for (var i = 0; i < 12; i++)
        Expense(
          id: 'day-$i',
          groupId: groupId,
          payerId: userId,
          amount: 1000 + i,
          baseAmount: 1000 + i,
          description: 'Shop $i',
          category: 'dining',
          currency: 'USD',
          date: DateTime.utc(2026, 1, 15),
          createdAt: DateTime.utc(2026, 1, 15),
        ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          financeRepositoryProvider.overrideWith(
              (ref) async => FakeFinanceRepository(financeService)),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
        ],
        child: MaterialApp(
          // The app's theme and faces: rows measure as on a phone.
          theme: MitlistTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExpensesScreen(),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    final visible = find
        .textContaining(RegExp(r'^Shop \d+$'))
        .evaluate()
        .where((e) => tester.getRect(find.byWidget(e.widget)).bottom <= 844)
        .length;
    expect(visible, greaterThanOrEqualTo(8));
  });

  testWidgets(
      'a hidden Money tab reloads after a household switch only when shown',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());
    final other = Group(
      id: '33333333-3333-3333-3333-333333333333',
      name: 'Cabin',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    final financeService = FakeFinanceService(expenses: [expense]);
    final financeRepo = FakeFinanceRepository(financeService);
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group, other], groupDetail: group)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          financeRepositoryProvider.overrideWith((ref) async => financeRepo),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ValueListenableBuilder<bool>(
            valueListenable: shown,
            builder: (_, on, child) => TickerMode(enabled: on, child: child!),
            child: const ExpensesScreen(),
          ),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    final container =
        ProviderScope.containerOf(tester.element(find.byType(ExpensesScreen)));
    final reads = financeRepo.cacheReads;

    shown.value = false;
    await tester.pump(const Duration(milliseconds: 200));
    await container.read(currentGroupIdProvider.notifier).set(other.id);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(financeRepo.cacheReads, reads,
        reason: 'the hidden tab reloaded for a household nobody is looking at');

    shown.value = true;
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(financeRepo.cacheReads, greaterThan(reads),
        reason: 'shown again, the tab loads the household now chosen');
  });

  Future<void> pumpMoney(WidgetTester tester, ExpensesScreen screen) async {
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());
    final financeService = FakeFinanceService(expenses: [expense]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          financeRepositoryProvider.overrideWith(
              (ref) async => FakeFinanceRepository(financeService)),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: screen,
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  // A "Settlement to confirm" notification opens Money on Settlements, not on
  // whichever tab the person last left it on.
  testWidgets('a settlement notification opens the Settlements tab',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'current_group_id': groupId, 'expenses_selected_tab': 0});
    await pumpMoney(
        tester, const ExpensesScreen(tab: 'settlements', tabItem: 's-1'));

    expect(find.text('All settled up'), findsOneWidget);
  });

  testWidgets(
      'a settlement notification switches Money already open on Timeline',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'current_group_id': groupId, 'expenses_selected_tab': 0});
    await pumpMoney(tester, const ExpensesScreen());
    expect(find.text('All settled up'), findsNothing);

    await pumpMoney(
        tester, const ExpensesScreen(tab: 'settlements', tabItem: 's-1'));

    expect(find.text('All settled up'), findsOneWidget);
  });

  // A pending settlement whose counterparty has left can still be answered:
  // the server lets the receiver or an admin confirm it in their place
  // (FinanceService.confirmsForFormerMember), so the app offers it to them.
  Future<void> pumpSettlementsTab(
    WidgetTester tester, {
    required List<GroupMemberProfile> members,
    required Settlement settlement,
  }) async {
    SharedPreferences.setMockInitialValues(
        {'current_group_id': groupId, 'expenses_selected_tab': 1});
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());
    final financeService = FakeFinanceService(expenses: [expense]);
    final financeRepo = FakeFinanceRepository(financeService)
      ..settlements.add(settlement);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(
                  groups: [group], groupDetail: group, members: members)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          financeRepositoryProvider.overrideWith((ref) async => financeRepo),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_FakeSse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExpensesScreen(),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  const theo = '55555555-5555-5555-5555-555555555555';
  const aylin = '66666666-6666-6666-6666-666666666661';
  final left = DateTime.utc(2026, 2, 1);

  testWidgets(
      'an admin is asked to confirm a payment to a housemate who has left',
      (tester) async {
    await pumpSettlementsTab(
      tester,
      members: [
        const GroupMemberProfile(
            userId: userId, displayName: 'Test User', role: 'admin'),
        const GroupMemberProfile(
            userId: theo, displayName: 'Theo Kraus', role: 'member'),
        GroupMemberProfile(
            userId: aylin,
            displayName: 'Aylin Demir',
            role: 'member',
            leftAt: left),
      ],
      settlement: Settlement(
        id: 'settlement-1',
        groupId: groupId,
        fromUserId: theo,
        toUserId: aylin,
        amount: 3000,
        status: SettlementStatus.pending,
        createdBy: theo,
        createdAt: DateTime.utc(2026, 1, 20),
      ),
    );

    // Once, above the payment itself.
    expect(find.text('Needs your confirmation'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is AppButton && w.text == 'Confirm'),
        findsOneWidget);
  });

  testWidgets(
      'whoever was paid confirms their own record once the payer has left',
      (tester) async {
    await pumpSettlementsTab(
      tester,
      members: [
        const GroupMemberProfile(
            userId: userId, displayName: 'Test User', role: 'member'),
        GroupMemberProfile(
            userId: theo,
            displayName: 'Theo Kraus',
            role: 'member',
            leftAt: left),
      ],
      settlement: Settlement(
        id: 'settlement-2',
        groupId: groupId,
        fromUserId: theo,
        toUserId: userId,
        amount: 3000,
        status: SettlementStatus.pending,
        createdBy: userId,
        createdAt: DateTime.utc(2026, 1, 20),
      ),
    );

    expect(find.byWidgetPredicate((w) => w is AppButton && w.text == 'Confirm'),
        findsOneWidget);
  });

  testWidgets(
      'a member who is neither paid nor an admin is not asked to confirm',
      (tester) async {
    await pumpSettlementsTab(
      tester,
      members: [
        const GroupMemberProfile(
            userId: userId, displayName: 'Test User', role: 'member'),
        const GroupMemberProfile(
            userId: theo, displayName: 'Theo Kraus', role: 'member'),
        GroupMemberProfile(
            userId: aylin,
            displayName: 'Aylin Demir',
            role: 'member',
            leftAt: left),
      ],
      settlement: Settlement(
        id: 'settlement-3',
        groupId: groupId,
        fromUserId: theo,
        toUserId: aylin,
        amount: 3000,
        status: SettlementStatus.pending,
        createdBy: theo,
        createdAt: DateTime.utc(2026, 1, 20),
      ),
    );

    expect(find.text('Needs your confirmation'), findsNothing);
  });
}

// ---------------------------------------------------------------------------
// Fakes (mirroring the pattern in frontend_flows_test.dart)
// ---------------------------------------------------------------------------

/// No connection; the test pushes events by hand.
class _FakeSse extends SseService {
  _FakeSse() : super(fakes.FakeTokenStore());

  final _events = StreamController<SseEvent>.broadcast();

  @override
  Stream<SseEvent> get events => _events.stream;

  @override
  Future<void> connect(String groupId) async {}

  void emit(SseEvent event) => _events.add(event);

  @override
  void dispose() {
    _events.close();
  }
}

class FakeGroupService implements GroupService {
  FakeGroupService(
      {required this.groups, this.groupDetail, this.members = const []});

  final List<Group> groups;
  final Group? groupDetail;
  final List<GroupMemberProfile> members;

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      groups.take(limit).toList();

  @override
  Future<Group> getGroup(String groupId) async => groupDetail ?? groups.first;

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async => members;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Names the household from the saved copy when there is one ([saved]), and
/// from the server only once [live] is done.
class _SlowMembers extends FakeGroupService {
  _SlowMembers({
    required super.groups,
    required super.groupDetail,
    required super.members,
    required this.saved,
    required this.live,
  });

  final bool saved;
  final Future<void> live;

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async {
    if (ResponseCacheInterceptor.inSavedOnly) {
      if (saved) return members;
      throw Exception('never read');
    }
    await live;
    return members;
  }
}

/// Serves [rows] a page at a time and records each page's offset.
class _PagedFinanceService extends fakes.FakeFinanceService {
  _PagedFinanceService(this.rows);

  final List<Expense> rows;
  final List<int> offsets = [];

  @override
  Future<List<Expense>> listExpenses(String groupId,
      {int limit = 50, int offset = 0}) async {
    offsets.add(offset);
    return rows.skip(offset).take(limit).toList();
  }

  @override
  Future<FinanceSummary> getFinanceSummary(String groupId) async =>
      const FinanceSummary(balances: [], reimbursements: []);
}

class FakeAuthService implements AuthService {
  FakeAuthService({required this.currentUser, this.getMeFails = false});

  final User currentUser;
  final bool getMeFails;

  @override
  Future<User> getMe() async {
    if (getMeFails) {
      throw apiException(DioException(
        requestOptions: RequestOptions(path: '/auth/me'),
        type: DioExceptionType.connectionError,
      ));
    }
    return currentUser;
  }

  @override
  User? get cachedMe => currentUser;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class FakeFinanceService implements FinanceService {
  FakeFinanceService({List<Expense>? expenses, this.shouldThrow = false})
      : _expenses = expenses ?? [];

  final List<Expense> _expenses;
  final bool shouldThrow;
  CreateExpenseRequest? lastCreateRequest;

  @override
  Future<List<Expense>> listExpenses(String groupId,
      {int limit = 50, int offset = 0}) async {
    if (shouldThrow) throw Exception('API error');
    return _expenses.skip(offset).take(limit).toList();
  }

  @override
  Future<Expense> createExpense(CreateExpenseRequest req,
      {String? idempotencyKey}) async {
    lastCreateRequest = req;
    final created = Expense(
      id: '77777777-7777-7777-7777-777777777777',
      groupId: req.groupId,
      payerId: req.payerId,
      amount: req.amount,
      baseAmount: req.baseAmount,
      fxRate: req.fxRate,
      description: req.description,
      category: req.category,
      currency: req.currency,
      notes: req.notes,
      date: req.date,
      createdAt: DateTime.utc(2026, 1, 1),
    );
    _expenses.add(created);
    return created;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class FakeFinanceRepository implements FinanceRepository {
  FakeFinanceRepository(this._service, {this.summary, this.recurring});

  /// The household's repeating expenses; unknown unless a test gives some.
  final List<RecurringExpense>? recurring;

  @override
  Future<List<RecurringExpense>?> getRecurringExpensesOnce(
          String groupId) async =>
      recurring;

  @override
  Future<List<RecurringExpense>> loadRecurringExpenses(String groupId) async =>
      recurring ?? (throw Exception('offline'));

  final FinanceService _service;

  /// The household's balances; none unless a test gives some.
  final FinanceSummary? summary;

  @override
  Stream<List<Expense>> watchExpensesByGroup(String groupId) async* {
    yield await _service.listExpenses(groupId);
  }

  /// How many times a screen read the household's saved expenses.
  int cacheReads = 0;

  @override
  Future<List<Expense>> getExpensesByGroupOnce(String groupId) async {
    cacheReads++;
    return _service.listExpenses(groupId);
  }

  @override
  Stream<FinanceSummary?> watchSummaryByGroup(String groupId) => Stream.value(
        summary ?? const FinanceSummary(balances: [], reimbursements: []),
      ).asBroadcastStream();

  @override
  Future<FinanceSummary?> getSummaryOnce(String groupId) async =>
      summary ?? const FinanceSummary(balances: [], reimbursements: []);

  // Settlements are cache-backed; this fake just proxies the service so the
  // screen tests keep exercising whatever the fake service returns.
  final List<Settlement> settlements = [];

  @override
  Stream<List<Settlement>> watchSettlements(String groupId) =>
      Stream.value(settlements);

  @override
  Future<List<Settlement>> getSettlementsOnce(String groupId) async =>
      settlements;

  @override
  Future<List<Settlement>> loadSettlements(String groupId) async {
    try {
      final fresh = await _service.listSettlements(groupId);
      settlements
        ..clear()
        ..addAll(fresh);
    } catch (_) {
      // Offline: keep whatever we have, same as the real repository.
    }
    return settlements;
  }

  @override
  Future<Settlement> recordSettlementOfflineFirst({
    required String groupId,
    required CreateSettlementRequest req,
    required String createdBy,
  }) async {
    final local = Settlement(
      id: 'local-test-${settlements.length}',
      groupId: groupId,
      fromUserId: req.fromUserId,
      toUserId: req.toUserId,
      amount: req.amount,
      status: SettlementStatus.pending,
      createdBy: createdBy,
      createdAt: DateTime.now(),
    );
    settlements.add(local);
    return local;
  }

  @override
  Future<void> cancelLocalSettlement(
      String groupId, String settlementId) async {
    settlements.removeWhere((s) => s.id == settlementId);
  }

  // Conflict resolution is exercised in finance_repository_test; these screen
  // flows never reach it.
  @override
  Future<void> resolveConflictAcceptServer(Conflict conflict) async {}

  @override
  Future<void> resolveConflictKeepLocal(Conflict conflict) async {}

  @override
  Future<int> refreshGroup(String groupId,
      {int limit = 50, int offset = 0}) async {
    final expenses = await _service.listExpenses(
      groupId,
      limit: limit,
      offset: offset,
    );
    return expenses.length;
  }

  @override
  Future<Expense> createExpenseOfflineFirst(CreateExpenseRequest req) async {
    return _service.createExpense(req);
  }

  @override
  Future<Expense> updateExpenseOfflineFirst(
      String expenseId, UpdateExpenseRequest req) async {
    throw UnimplementedError();
  }

  @override
  Future<void> deleteExpenseOfflineFirst(String expenseId) async {}

  @override
  Future<void> drainOutboxOnce() async {}

  // Offline-first paths these flows don't reach (recurring rules, cancels,
  // splits of unsynced expenses) are covered in finance_repository_test.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
