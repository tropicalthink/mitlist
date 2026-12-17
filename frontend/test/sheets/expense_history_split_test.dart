// A repeat expense takes the household's last split for it: "Rent" split
// 3:2 last month is split 3:2 again, unless the person sets the split.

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
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/sheets/expense_creation_sheet.dart';
import 'package:mitlist/widgets/icons.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _me = '22222222-2222-2222-2222-222222222222';
const _sam = '33333333-3333-3333-3333-333333333333';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
  });

  final group = Group(
    id: _groupId,
    name: 'Home',
    memberCount: 2,
    currency: 'USD',
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );
  final user = User(
    id: _me,
    email: 'me@example.com',
    firstName: 'Mo',
    lastName: 'Me',
    isActive: true,
    isVerified: true,
    isGuest: false,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );
  const members = [
    GroupMemberProfile(userId: _me, displayName: 'Mo', role: 'admin'),
    GroupMemberProfile(userId: _sam, displayName: 'Sam', role: 'member'),
  ];

  final lastRent = Expense(
    id: 'rent-nov',
    groupId: _groupId,
    payerId: _me,
    amount: 100000,
    baseAmount: 100000,
    fxRate: 1,
    description: 'Rent',
    category: 'utilities',
    currency: 'USD',
    notes: '',
    date: DateTime(2026, 11, 1),
    createdAt: DateTime.utc(2026, 11, 1),
    splits: [
      Split(
          id: 'a',
          expenseId: 'rent-nov',
          userId: _me,
          amount: 60000,
          isSettled: true,
          createdAt: DateTime.utc(2026, 11, 1)),
      Split(
          id: 'b',
          expenseId: 'rent-nov',
          userId: _sam,
          amount: 40000,
          isSettled: false,
          createdAt: DateTime.utc(2026, 11, 1)),
    ],
  );

  Future<_FakeFinance> pump(WidgetTester tester) async {
    final finance = _FakeFinance([lastRent]);
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => true),
        cachedGroupsProvider.overrideWith((ref) async => [group]),
        groupServiceProviderAsync
            .overrideWith((ref) async => _FakeGroups(group, members)),
        authServiceProviderAsync.overrideWith((ref) async => _FakeAuth(user)),
        financeRepositoryProvider.overrideWith((ref) async => finance),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(child: ExpenseCreationSheet()),
        ),
      ),
    ));
    await settle(tester);
    return finance;
  }

  Future<void> add(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Add expense'));
    await tester.pump();
    await tester.tap(find.text('Add expense'));
    await settle(tester);
  }

  testWidgets('rent split 3:2 last time is split 3:2 again', (tester) async {
    final finance = await pump(tester);

    await tester.enterText(find.byType(TextField).at(0), '1000.00');
    await tester.enterText(find.byType(TextField).at(1), 'Rent');
    await settle(tester);

    expect(find.text('Split like last time'), findsOneWidget);
    await add(tester);

    final sent = finance.created!;
    expect(sent.category, 'utilities');
    expect(sent.splitMode, 'shares');
    expect(
        {for (final s in sent.splits) s.userId: s.shares}, {_me: 3, _sam: 2});
  });

  testWidgets('the category line shows the guessed category\'s picture',
      (tester) async {
    await pump(tester);
    expect(find.byIcon(AppIcons.categoryUtilities), findsNothing);

    await tester.enterText(find.byType(TextField).at(1), 'Rent');
    await settle(tester);

    expect(find.text('Category · Utilities'), findsOneWidget);
    expect(find.byIcon(AppIcons.categoryUtilities), findsOneWidget);
  });

  testWidgets('"Scan receipt" in the sheet hands over to the scanner',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var scans = 0;
    bool? result;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => true),
        cachedGroupsProvider.overrideWith((ref) async => [group]),
        groupServiceProviderAsync
            .overrideWith((ref) async => _FakeGroups(group, members)),
        authServiceProviderAsync.overrideWith((ref) async => _FakeAuth(user)),
        financeRepositoryProvider
            .overrideWith((ref) async => _FakeFinance(const [])),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await ExpenseCreationSheet.show(
                  context,
                  onScanReceipt: () async {
                    scans++;
                    return true;
                  },
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await settle(tester);

    expect(find.text('Scan receipt'), findsOneWidget);
    // Typing an amount means the person is entering it by hand.
    await tester.enterText(find.byType(TextField).at(0), '5');
    await settle(tester);
    expect(find.text('Scan receipt'), findsNothing);
    await tester.enterText(find.byType(TextField).at(0), '');
    await settle(tester);

    await tester.tap(find.text('Scan receipt'));
    await settle(tester);

    expect(scans, 1);
    expect(result, isTrue);
    expect(find.byType(ExpenseCreationSheet), findsNothing);
  });

  {
    Expense netflix(DateTime date) => Expense(
          id: 'n${date.month}',
          groupId: _groupId,
          payerId: _me,
          amount: 1299,
          baseAmount: 1299,
          fxRate: 1,
          description: 'Netflix',
          category: 'entertainment',
          currency: 'USD',
          notes: '',
          date: date,
          createdAt: date,
          splits: [
            Split(
                id: 's1',
                expenseId: 'n',
                userId: _me,
                amount: 650,
                isSettled: false,
                createdAt: date),
            Split(
                id: 's2',
                expenseId: 'n',
                userId: _sam,
                amount: 649,
                isSettled: false,
                createdAt: date),
          ],
        );

    Future<_FakeFinance> pumpNetflix(WidgetTester tester,
        {List<RecurringExpense> rules = const [],
        List<DateTime>? before,
        DateTime? date,
        Map<String, dynamic>? server}) async {
      final now = DateTime.now();
      final finance = _FakeFinance([
        for (final d in before ??
            [
              DateTime(now.year, now.month - 2, now.day),
              DateTime(now.year, now.month - 1, now.day),
            ])
          netflix(d),
      ], rules: rules);
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          cachedGroupsProvider.overrideWith((ref) async => [group]),
          groupServiceProviderAsync
              .overrideWith((ref) async => _FakeGroups(group, members)),
          authServiceProviderAsync.overrideWith((ref) async => _FakeAuth(user)),
          financeRepositoryProvider.overrideWith((ref) async => finance),
          if (server != null)
            serverProvidersAnswerProvider.overrideWith((ref) async => server),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
                child: ExpenseCreationSheet(initialDate: date)),
          ),
        ),
      ));
      await settle(tester);
      await tester.enterText(find.byType(TextField).at(0), '12.99');
      await tester.enterText(find.byType(TextField).at(1), 'Netflix');
      await settle(tester);
      return finance;
    }

    testWidgets('one tap makes the repeating expense', (tester) async {
      final finance = await pumpNetflix(tester);

      expect(find.text('Added every month lately'), findsOneWidget);
      await tester.tap(find.text('Make it repeat'));
      await settle(tester);

      final rule = finance.createdRule!;
      expect(rule.frequency, 'monthly');
      expect(rule.amount, 1299);
      expect(rule.description, 'Netflix');
      final now = DateTime.now();
      expect(rule.nextDue.month, DateTime(now.year, now.month + 1).month);
      expect(find.text('Added every month lately'), findsNothing);
      // Today's Netflix is still added as usual.
      await add(tester);
      expect(finance.created!.description, 'Netflix');
    });

    testWidgets('a bill paid on the 31st repeats on the 31st, not the 30th',
        (tester) async {
      final finance = await pumpNetflix(tester,
          before: [DateTime(2026, 6, 30), DateTime(2026, 7, 31)],
          date: DateTime(2026, 8, 31),
          server: {'recurring_anchor_day': true});

      await tester.tap(find.text('Make it repeat'));
      await settle(tester);

      final rule = finance.createdRule!;
      expect(rule.nextDue, DateTime(2026, 9, 30));
      expect(rule.toJson()['anchor_day'], 31,
          reason: 'September has 30 days; October has 31 again');
    });

    testWidgets('an older server is not sent the day of the month',
        (tester) async {
      final finance = await pumpNetflix(tester,
          before: [DateTime(2026, 6, 30), DateTime(2026, 7, 31)],
          date: DateTime(2026, 8, 31),
          server: const {});

      await tester.tap(find.text('Make it repeat'));
      await settle(tester);

      expect(finance.createdRule!.toJson().containsKey('anchor_day'), isFalse);
    });

    testWidgets('not offered when the bill already repeats', (tester) async {
      await pumpNetflix(tester, rules: [
        RecurringExpense(
          id: 'rule',
          groupId: _groupId,
          payerId: _me,
          amount: 1299,
          description: 'netflix',
          category: 'entertainment',
          currency: 'USD',
          frequency: 'monthly',
          nextDue: DateTime.now().add(const Duration(days: 20)),
          isActive: true,
          createdAt: DateTime.utc(2026, 1, 1),
        ),
      ]);
      expect(find.text('Added every month lately'), findsNothing);
    });

    testWidgets('dismissed, it is never offered again for that bill',
        (tester) async {
      await pumpNetflix(tester);
      await tester.tap(find.byTooltip("Don't suggest for this"));
      await settle(tester);
      expect(find.text('Added every month lately'), findsNothing);

      // A new sheet, the same bill.
      await tester.pumpWidget(const SizedBox());
      await pumpNetflix(tester);
      expect(find.text('Added every month lately'), findsNothing);
    });
  }

  testWidgets('another description goes back to everyone equally',
      (tester) async {
    final finance = await pump(tester);

    await tester.enterText(find.byType(TextField).at(0), '20.00');
    await tester.enterText(find.byType(TextField).at(1), 'Rent');
    await settle(tester);
    await tester.enterText(find.byType(TextField).at(1), 'Pizza night');
    await settle(tester);

    expect(find.text('Split like last time'), findsNothing);
    expect(find.text('Paid by you · split equally'), findsOneWidget);
    await add(tester);
    expect(finance.created!.splitMode, 'equal');
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _FakeFinance implements FinanceRepository {
  _FakeFinance(this.history, {this.rules = const []});
  final List<Expense> history;
  final List<RecurringExpense> rules;
  CreateExpenseRequest? created;
  CreateRecurringExpenseRequest? createdRule;

  @override
  Future<List<RecurringExpense>?> getRecurringExpensesOnce(
          String groupId) async =>
      rules;

  @override
  Future<RecurringExpense> createRecurringExpenseOfflineFirst(
      CreateRecurringExpenseRequest req) async {
    createdRule = req;
    return RecurringExpense(
      id: 'rule',
      groupId: req.groupId,
      payerId: req.payerId,
      amount: req.amount,
      description: req.description,
      category: req.category,
      currency: req.currency ?? 'USD',
      frequency: req.frequency,
      nextDue: req.nextDue,
      isActive: true,
      createdAt: DateTime.utc(2026, 12, 1),
    );
  }

  @override
  Future<List<Expense>> getExpensesByGroupOnce(String groupId) async => history;

  @override
  Future<Expense> createExpenseOfflineFirst(CreateExpenseRequest req) async {
    created = req;
    return Expense(
      id: 'new',
      groupId: req.groupId,
      payerId: req.payerId,
      amount: req.amount,
      baseAmount: req.baseAmount,
      fxRate: req.fxRate,
      description: req.description,
      category: req.category,
      currency: req.currency,
      date: req.date,
      createdAt: DateTime.utc(2026, 12, 1),
    );
  }

  @override
  Future<FinanceSummary?> getSummaryOnce(String groupId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeGroups implements GroupService {
  _FakeGroups(this.group, this.members);
  final Group group;
  final List<GroupMemberProfile> members;

  @override
  Future<Group> getGroup(String groupId) async => group;

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async => members;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeAuth implements AuthService {
  _FakeAuth(this.user);
  final User user;

  @override
  Future<User> getMe() async => user;

  @override
  User? get cachedMe => user;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
