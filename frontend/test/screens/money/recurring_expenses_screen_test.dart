// The recurring list no longer owns a creation form: it opens the shared
// ExpenseCreationSheet locked to a repeat schedule. These tests cover what that
// fold is worth — a rule now carries the split config the job needs, instead of
// silently landing entirely on the payer.

import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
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
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/list_provider.dart'
    show grocerySeedProvider, sseServiceProvider;
import 'package:mitlist/providers/oauth_provider.dart'
    show serverFeaturesProvider;
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/screens/money/recurring_expenses_screen.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/finance_service.dart';
import 'package:mitlist/services/grocery_expense_category_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;
import 'package:mitlist/widgets/chip.dart';

import '../../support/fakes.dart' show FakeTokenStore;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const groupId = '11111111-1111-1111-1111-111111111111';
  const userId = '22222222-2222-2222-2222-222222222222';
  const otherId = '44444444-4444-4444-4444-444444444444';

  setUp(() {
    SharedPreferences.setMockInitialValues({'current_group_id': groupId});
  });

  final group = Group(
    id: groupId,
    name: 'Test Household',
    description: '',
    memberCount: 2,
    currency: 'EUR',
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

  const members = [
    GroupMemberProfile(userId: userId, displayName: 'Test User', role: 'owner'),
    GroupMemberProfile(userId: otherId, displayName: 'Sam', role: 'member'),
  ];

  Future<void> pumpScreen(
    WidgetTester tester,
    _FakeRecurringFinanceService finance, {
    Future<String?> Function(String, String)? resolver,
    List<GroupMemberProfile> roster = members,
    _FakeSse? sse,
    bool? seniority,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // The real offline-first repository over an in-memory database: writes
    // queue and (with no sync scheduler) drain straight into the fake service.
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          cachedGroupsProvider.overrideWith((ref) async => [group]),
          groupServiceProviderAsync.overrideWith(
            (ref) async => FakeGroupService(groups: [group], members: roster),
          ),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync.overrideWith((ref) async => finance),
          financeRepositoryProvider.overrideWith(
              (ref) async => FinanceRepository(db: db, remote: finance)),
          grocerySeedProvider.overrideWith((ref) async {}),
          sseServiceProvider.overrideWithValue(sse ?? _FakeSse()),
          if (seniority != null)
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
                  householdSeniority: seniority,
                  memberMerge: false,
                )),
          groceryExpenseCategoryServiceProvider.overrideWithValue(
            GroceryExpenseCategoryService.withResolver(
              resolver ?? (text, groupId) async => 'canonical-milk',
            ),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RecurringExpensesScreen(),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a new rule carries its split config and household currency',
      (tester) async {
    final finance = _FakeRecurringFinanceService(groupId, userId);
    await pumpScreen(tester, finance);

    await tester.tap(find.text('Add repeating expense'));
    await tester.pumpAndSettle();

    // The shared editor opened locked to a schedule.
    expect(find.text('Repeats monthly'), findsOneWidget);
    expect(find.text("Doesn't repeat"), findsNothing);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '25.00'); // amount is the hero field
    await tester.enterText(fields.at(1), 'Rent');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Save'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final created = finance.lastCreate;
    expect(created, isNotNull);
    expect(created!.amount, 2500);
    expect(created.description, 'Rent');
    expect(created.frequency, 'monthly');
    expect(created.currency, 'EUR');
    // The whole point of the fold: the rule charges the household, not just
    // the payer, because the job now has a split config to rebuild from.
    expect(created.splitMode, 'equal');
    expect(
      created.splitInputs.map((s) => s.userId).toSet(),
      {userId, otherId},
    );
  });

  testWidgets('suggests groceries but respects a manual recurring category',
      (tester) async {
    final finance = _FakeRecurringFinanceService(groupId, userId);
    var resolverCalls = 0;
    await pumpScreen(
      tester,
      finance,
      resolver: (text, groupId) async {
        resolverCalls++;
        return 'canonical-milk';
      },
    );

    await tester.tap(find.text('Add repeating expense'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '12.50');
    await tester.enterText(fields.at(1), 'Milk delivery');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 100));
    expect(resolverCalls, greaterThan(0));

    AppChip chip(String label) => tester.widget<AppChip>(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(AppChip),
          ),
        );
    // The category folds to a summary line; the suggestion has to read there.
    expect(find.text('Category · Groceries'), findsOneWidget);

    // Unfold it to override the suggestion by hand.
    await tester.ensureVisible(find.text('Category · Groceries'));
    await tester.tap(find.text('Category · Groceries'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(chip('Groceries').selected, isTrue);

    await tester.ensureVisible(find.text('Transport'));
    await tester.tap(find.text('Transport'));
    await tester.pump();
    expect(chip('Transport').selected, isTrue);

    await tester.tap(find.text('Save'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(finance.lastCreate?.category, 'transport');
  });

  testWidgets('editing an existing rule prefills it and PATCHes',
      (tester) async {
    final finance = _FakeRecurringFinanceService(groupId, userId)
      ..items = [
        RecurringExpense(
          id: '33333333-3333-3333-3333-333333333333',
          groupId: groupId,
          payerId: userId,
          amount: 4000,
          description: 'Internet',
          category: 'utilities',
          currency: 'EUR',
          frequency: 'quarterly',
          nextDue: DateTime.now().add(const Duration(days: 10)),
          isActive: true,
          createdAt: DateTime.utc(2026, 1, 1),
          splitMode: 'equal',
          splitInputs: const [RecurringSplitInput(userId: userId)],
        ),
      ];
    await pumpScreen(tester, finance);

    await tester.tap(find.text('Internet'));
    await tester.pumpAndSettle();

    // Prefilled from the rule, not from defaults.
    expect(find.text('Repeats quarterly'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Internet'), findsOneWidget);
    expect(find.widgetWithText(TextField, '40.00'), findsOneWidget);
    // The rule leaves Sam out, so the split editor is unfolded rather than
    // hiding that behind "split equally" — which pushes the button down.
    expect(find.text('Sam'), findsWidgets);

    await tester.ensureVisible(find.text('Save'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(finance.lastUpdateId, '33333333-3333-3333-3333-333333333333');
    expect(finance.lastUpdate?.frequency, 'quarterly');
    expect(finance.lastUpdate?.amount, 4000);
    // The rule's own participant list survives the round-trip rather than
    // being reset to "everyone".
    expect(finance.lastUpdate?.splitInputs?.map((s) => s.userId).toList(),
        [userId]);
  });

  RecurringExpense internet({
    String payerId = userId,
    bool isActive = true,
    bool? splitEveryone,
    List<RecurringSplitInput> splitInputs = const [
      RecurringSplitInput(userId: userId),
      RecurringSplitInput(userId: otherId),
    ],
  }) =>
      RecurringExpense(
        id: '33333333-3333-3333-3333-333333333333',
        groupId: groupId,
        payerId: payerId,
        amount: 4000,
        description: 'Internet',
        category: 'utilities',
        currency: 'EUR',
        frequency: 'monthly',
        nextDue: DateTime.now().add(const Duration(days: 10)),
        isActive: isActive,
        createdAt: DateTime.utc(2026, 1, 1),
        splitMode: 'equal',
        splitInputs: splitInputs,
        splitEveryone: splitEveryone,
      );
  final samLeft = [
    members.first,
    GroupMemberProfile(
      userId: otherId,
      displayName: 'Sam',
      role: 'member',
      leftAt: DateTime.utc(2026, 2, 1),
    ),
  ];

  Future<void> resume(WidgetTester tester) async {
    final l10n = lookupAppLocalizations(const Locale('en'));
    await tester.tap(find.byTooltip(l10n.commonOptions));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.recurringResumeTooltip));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  // D-62: someone in the split moving out no longer stops a rule; the job
  // leaves them out. A rule they paid is still refused, and says why.
  testWidgets('a rule whose split names someone who left resumes',
      (tester) async {
    final finance = _FakeRecurringFinanceService(groupId, userId)
      ..items = [internet(isActive: false)];
    await pumpScreen(tester, finance, roster: samLeft);

    await resume(tester);

    expect(finance.lastUpdate?.isActive, isTrue);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('resuming a rule paid by someone who left explains why not',
      (tester) async {
    final finance = _FakeRecurringFinanceService(groupId, userId)
      ..items = [internet(isActive: false, payerId: otherId)];
    await pumpScreen(tester, finance, roster: samLeft);
    final l10n = lookupAppLocalizations(const Locale('en'));

    await resume(tester);

    expect(finance.lastUpdate, isNull);
    expect(
        find.text(
            l10n.notificationRecurringExpensePausedMemberLeft('Internet')),
        findsOneWidget);
    expect(find.textContaining(l10n.recurringPaused), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  // A rule split between everyone says so, and an edit keeps it that way:
  // Sam moved in after it was made and is in the split the edit saves.
  testWidgets('a rule split between everyone says so and keeps a newcomer in',
      (tester) async {
    final finance = _FakeRecurringFinanceService(groupId, userId)
      ..items = [
        internet(
          splitEveryone: true,
          splitInputs: const [RecurringSplitInput(userId: userId)],
        ),
      ];
    await pumpScreen(tester, finance);

    expect(find.text('Split among everyone living here'), findsOneWidget);

    await tester.tap(find.text('Internet'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(finance.lastUpdate?.splitInputs?.map((s) => s.userId).toSet(),
        {userId, otherId});
  });

  // Without an admin (D-82) only someone in a repeating expense may delete
  // it: the menu offers Delete to them and leaves it out for anyone else.
  for (final (name, rule, seniority, offered) in [
    (
      'not in it',
      internet(
          payerId: otherId,
          splitEveryone: false,
          splitInputs: const [RecurringSplitInput(userId: otherId)]),
      true,
      false,
    ),
    (
      'named in it',
      internet(payerId: otherId, splitEveryone: false),
      true,
      true,
    ),
    (
      'split among everyone',
      internet(
          payerId: otherId,
          splitEveryone: true,
          splitInputs: const [RecurringSplitInput(userId: otherId)]),
      true,
      true,
    ),
    (
      'not in it, on a server with an admin',
      internet(
          payerId: otherId,
          splitEveryone: false,
          splitInputs: const [RecurringSplitInput(userId: otherId)]),
      false,
      true,
    ),
  ]) {
    testWidgets('Delete in the menu of a rule: $name', (tester) async {
      final finance = _FakeRecurringFinanceService(groupId, userId)
        ..items = [rule];
      await pumpScreen(tester, finance, seniority: seniority);
      final l10n = lookupAppLocalizations(const Locale('en'));

      await tester.tap(find.byTooltip(l10n.commonOptions));
      await tester.pumpAndSettle();

      expect(find.text(l10n.recurringPauseTooltip), findsOneWidget);
      expect(find.text(l10n.recurringDeleteTooltip),
          offered ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('a rule between chosen people does not claim everyone',
      (tester) async {
    final finance = _FakeRecurringFinanceService(groupId, userId)
      ..items = [internet(splitEveryone: false)];
    await pumpScreen(tester, finance);

    expect(find.text('Internet'), findsOneWidget);
    expect(find.text('Split among everyone living here'), findsNothing);
  });

  // A housemate's new rule, or the job advancing one, reaches the open screen
  // as an SSE event carrying only ids: the list reads again, once per burst,
  // and only for this household's events.
  for (final resync in [false, true]) {
    testWidgets(
        resync
            ? 'a resync reads the rules again'
            : "a housemate's new rule shows up while the screen is open, "
                'one read for a burst of events', (tester) async {
      final finance = _FakeRecurringFinanceService(groupId, userId);
      final sse = _FakeSse();
      await pumpScreen(tester, finance, sse: sse);
      expect(find.text('Rent'), findsNothing);
      final before = finance.listCalls;

      finance.items = [
        RecurringExpense(
          id: '55555555-5555-5555-5555-555555555555',
          groupId: groupId,
          payerId: otherId,
          amount: 90000,
          description: 'Rent',
          category: 'housing',
          currency: 'EUR',
          frequency: 'monthly',
          nextDue: DateTime.now().add(const Duration(days: 10)),
          isActive: true,
          createdAt: DateTime.utc(2026, 1, 1),
          splitMode: 'equal',
          splitInputs: const [
            RecurringSplitInput(userId: userId),
            RecurringSplitInput(userId: otherId),
          ],
        ),
      ];
      sse.emit(const SseEvent(
        type: 'recurring_expense:created',
        groupId: '99999999-9999-9999-9999-999999999999',
        payload: {},
      ));
      if (resync) {
        sse.emit(const SseEvent(
            type: SseEvent.resyncType, groupId: groupId, payload: {}));
      } else {
        for (var i = 0; i < 5; i++) {
          sse.emit(SseEvent(
            type: i.isEven
                ? 'recurring_expense:created'
                : 'recurring_expense:updated',
            groupId: groupId,
            payload: const {},
          ));
        }
      }
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('Rent'), findsOneWidget);
      expect(finance.listCalls - before, 1);
    });
  }

  // The job pauses a rule kept in another currency than the household's
  // (left from before such rules were refused), and the server refuses to
  // resume it until it is moved to the household currency. Resume says so
  // instead of showing the rule active and failing to sync.
  testWidgets('resuming a rule in another currency explains why not',
      (tester) async {
    final finance = _FakeRecurringFinanceService(groupId, userId)
      ..items = [
        RecurringExpense(
          id: '33333333-3333-3333-3333-333333333333',
          groupId: groupId,
          payerId: userId,
          amount: 4000,
          description: 'Internet',
          category: 'utilities',
          currency: 'USD',
          frequency: 'monthly',
          nextDue: DateTime.now().add(const Duration(days: 10)),
          isActive: false,
          createdAt: DateTime.utc(2026, 1, 1),
          splitMode: 'payer_only',
          splitInputs: const [],
        ),
      ];
    await pumpScreen(tester, finance);
    final l10n = lookupAppLocalizations(const Locale('en'));

    await tester.tap(find.byTooltip(l10n.commonOptions));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.recurringResumeTooltip));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(finance.lastUpdate, isNull);
    expect(
        find.text(l10n.notificationRecurringExpensePausedCurrency('Internet')),
        findsOneWidget);
    expect(find.textContaining(l10n.recurringPaused), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

class _FakeRecurringFinanceService implements FinanceService {
  _FakeRecurringFinanceService(this.groupId, this.userId);

  final String groupId;
  final String userId;
  List<RecurringExpense> items = const [];
  int listCalls = 0;
  CreateRecurringExpenseRequest? lastCreate;
  UpdateRecurringExpenseRequest? lastUpdate;
  String? lastUpdateId;

  @override
  Future<List<RecurringExpense>> listRecurringExpenses(
    String groupId, {
    int limit = 50,
    int offset = 0,
  }) async {
    listCalls++;
    return items;
  }

  @override
  Future<FinanceSummary> getFinanceSummary(String groupId) async =>
      FinanceSummary(
        balances: [
          BalanceEntry(
            userId: userId,
            displayName: 'Test User',
            paid: 0,
            owed: 0,
            total: 0,
          ),
        ],
        reimbursements: const [],
      );

  @override
  Future<RecurringExpense> createRecurringExpense(
    CreateRecurringExpenseRequest req, {
    String? idempotencyKey,
  }) async {
    lastCreate = req;
    return RecurringExpense(
      id: '33333333-3333-3333-3333-333333333333',
      groupId: groupId,
      payerId: req.payerId,
      amount: req.amount,
      description: req.description,
      category: req.category,
      currency: req.currency ?? 'EUR',
      frequency: req.frequency,
      nextDue: req.nextDue,
      isActive: true,
      createdAt: DateTime.utc(2026, 1, 1),
      splitMode: req.splitMode,
      splitInputs: req.splitInputs,
    );
  }

  @override
  Future<RecurringExpense> updateRecurringExpense(
    String id,
    UpdateRecurringExpenseRequest req, {
    String? idempotencyKey,
  }) async {
    lastUpdateId = id;
    lastUpdate = req;
    return items.first;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// No connection; the test pushes events by hand.
class _FakeSse extends SseService {
  _FakeSse() : super(FakeTokenStore());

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
  FakeGroupService({required this.groups, required this.members});

  final List<Group> groups;
  final List<GroupMemberProfile> members;

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      groups.take(limit).toList();

  @override
  Future<Group> getGroup(String groupId) async => groups.first;

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async => members;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class FakeAuthService implements AuthService {
  FakeAuthService({required this.currentUser});

  final User currentUser;

  @override
  Future<User> getMe() async => currentUser;

  @override
  User? get cachedMe => currentUser;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
