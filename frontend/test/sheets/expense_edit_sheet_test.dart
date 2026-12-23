// Editing a saved expense: the sheet opens filled in, and saving sends one
// edit with only what changed, the split only when it changed.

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
import 'package:mitlist/providers/outbox_provider.dart'
    show outboxCoordinatorProvider;
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/outbox_coordinator.dart';
import 'package:mitlist/sheets/expense_creation_sheet.dart';
import 'package:mitlist/widgets/animated_check_toggle.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _me = '22222222-2222-2222-2222-222222222222';
const _sam = '33333333-3333-3333-3333-333333333333';
const _ana = '44444444-4444-4444-4444-444444444444';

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
  final members = [
    const GroupMemberProfile(userId: _me, displayName: 'Mo', role: 'admin'),
    const GroupMemberProfile(userId: _sam, displayName: 'Sam', role: 'member'),
    // Moved out: in the roster for history, not offered in a split.
    GroupMemberProfile(
        userId: _ana,
        displayName: 'Ana',
        role: 'member',
        leftAt: DateTime.utc(2026, 4, 1)),
  ];

  Split split(String userId, int amount) => Split(
        id: 'split-$userId',
        expenseId: 'exp-1',
        userId: userId,
        amount: amount,
        isSettled: userId == _me,
        createdAt: DateTime.utc(2026, 3, 1),
      );

  Expense dinner({List<Split>? splits}) => Expense(
        id: 'exp-1',
        groupId: _groupId,
        payerId: _me,
        amount: 3000,
        baseAmount: 3000,
        fxRate: 1,
        description: 'Dinner',
        category: 'dining',
        currency: 'USD',
        notes: '',
        date: DateTime(2026, 3, 1),
        createdAt: DateTime.utc(2026, 3, 1),
        splits: splits ?? [split(_me, 1500), split(_sam, 1500)],
      );

  late _Sync sync;

  Future<_FakeFinance> pump(WidgetTester tester, Expense expense) async {
    final finance = _FakeFinance();
    sync = _Sync();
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
        outboxCoordinatorProvider.overrideWith((ref) async => sync),
        // A server that takes a changed split (expense_edit_older_server_test
        // covers one that does not).
        serverProvidersAnswerProvider
            .overrideWith((ref) async => {'expense_split_edit': true}),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ExpenseCreationSheet(initialExpense: expense),
          ),
        ),
      ),
    ));
    await settle(tester);
    return finance;
  }

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Save'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await settle(tester);
  }

  testWidgets('opens on the saved expense', (tester) async {
    await pump(tester, dinner());

    expect(find.text('Dinner'), findsOneWidget);
    expect(find.text('30.00'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Add expense'), findsNothing);
    expect(find.textContaining('Repeat'), findsNothing,
        reason: 'a saved expense does not turn into a schedule');
  });

  testWidgets('a new amount alone is sent alone', (tester) async {
    final finance = await pump(tester, dinner());

    await tester.enterText(find.byType(TextField).at(0), '42.00');
    await tester.pump();
    await save(tester);

    final sent = finance.updates.single;
    expect(sent.id, 'exp-1');
    expect(sent.req.amount, 4200);
    expect(sent.req.description, isNull);
    expect(sent.req.category, isNull);
    expect(sent.req.splits, isNull,
        reason: 'an equal split stays equal on the server');
    expect(sync.flushes, hasLength(1),
        reason: 'sent at once: the balance waits for the server');
  });

  testWidgets('leaving someone out sends the new split', (tester) async {
    final finance = await pump(tester, dinner());

    await tester.tap(find.text('Paid by you · split equally'));
    await settle(tester);
    await tester.tap(find.byType(AnimatedCheckToggle).at(1));
    await tester.pump();
    await save(tester);

    final sent = finance.updates.single.req;
    expect(sent.splitMode, 'equal');
    expect(sent.splits?.map((s) => s.userId), [_me]);
    expect(sent.amount, isNull);
  });

  testWidgets('an uneven split opens as exact amounts', (tester) async {
    await pump(tester, dinner(splits: [split(_me, 1000), split(_sam, 2000)]));

    expect(find.text('10.00'), findsOneWidget);
    expect(find.text('20.00'), findsOneWidget);
  });

  testWidgets(
      'fixing the name of an expense shared with someone who left keeps their share',
      (tester) async {
    final finance = await pump(
        tester,
        dinner(
            splits: [split(_me, 1000), split(_sam, 1000), split(_ana, 1000)]));

    await tester.enterText(find.byType(TextField).at(1), 'Dinner out');
    await tester.pump();
    await save(tester);

    final sent = finance.updates.single.req;
    expect(sent.description, 'Dinner out');
    expect(sent.splits, isNull,
        reason: 'Ana still owes her third; the split was not touched');
    expect(sent.splitMode, isNull);
  });

  testWidgets('an uneven split with someone who left can still be renamed',
      (tester) async {
    final finance = await pump(
        tester,
        dinner(
            splits: [split(_me, 500), split(_sam, 1000), split(_ana, 1500)]));

    await tester.enterText(find.byType(TextField).at(1), 'Dinner out');
    await tester.pump();
    await save(tester);

    final sent = finance.updates.single.req;
    expect(sent.description, 'Dinner out');
    expect(sent.splits, isNull);
  });

  testWidgets('fixing the name when the split is not known sends no split',
      (tester) async {
    final finance = await pump(tester, dinner(splits: const []));

    await tester.enterText(find.byType(TextField).at(1), 'Dinner out');
    await tester.pump();
    await save(tester);

    final sent = finance.updates.single.req;
    expect(sent.description, 'Dinner out');
    expect(sent.splits, isNull,
        reason: 'an unknown split is not "everyone equally"');
  });

  testWidgets(
      'fixing the name of an expense paid by someone who left keeps them the payer',
      (tester) async {
    final rent = Expense(
      id: 'exp-1',
      groupId: _groupId,
      payerId: _ana,
      amount: 3000,
      baseAmount: 3000,
      fxRate: 1,
      description: 'Rent',
      category: 'rent',
      currency: 'USD',
      notes: '',
      date: DateTime(2026, 3, 1),
      createdAt: DateTime.utc(2026, 3, 1),
      splits: [split(_me, 1000), split(_sam, 1000), split(_ana, 1000)],
    );
    final finance = await pump(tester, rent);

    await tester.enterText(find.byType(TextField).at(1), 'Rent March');
    await tester.pump();
    await save(tester);

    final sent = finance.updates.single.req;
    expect(sent.description, 'Rent March');
    expect(sent.payerId, isNull,
        reason: 'Ana paid the rent; renaming it must not credit me with it');
  });

  testWidgets('the form names a payer who left, not "you"', (tester) async {
    await pump(
        tester,
        Expense(
          id: 'exp-1',
          groupId: _groupId,
          payerId: _ana,
          amount: 3000,
          baseAmount: 3000,
          description: 'Rent',
          category: 'rent',
          currency: 'USD',
          date: DateTime(2026, 3, 1),
          createdAt: DateTime.utc(2026, 3, 1),
          splits: [split(_me, 1500), split(_ana, 1500)],
        ));

    expect(find.textContaining('Paid by Ana'), findsOneWidget);
  });

  testWidgets('saving with nothing changed sends nothing', (tester) async {
    final finance = await pump(tester, dinner());

    await save(tester);

    expect(finance.updates, isEmpty);
    expect(sync.flushes, isEmpty);
  });
}

/// Counts what is sent without waiting for the sync session.
class _Sync implements OutboxCoordinator {
  final flushes = <String?>[];
  @override
  Future<void> flushSession({String? reason}) async => flushes.add(reason);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _Update {
  _Update(this.id, this.req);
  final String id;
  final UpdateExpenseRequest req;
}

class _FakeFinance implements FinanceRepository {
  final updates = <_Update>[];

  @override
  Future<Expense> updateExpenseOfflineFirst(
      String id, UpdateExpenseRequest req) async {
    updates.add(_Update(id, req));
    return Expense(
      id: id,
      groupId: _groupId,
      payerId: _me,
      amount: req.amount ?? 0,
      baseAmount: req.baseAmount ?? 0,
      fxRate: 1,
      description: req.description ?? '',
      category: req.category ?? 'other',
      currency: 'USD',
      notes: '',
      date: DateTime(2026, 3, 1),
      createdAt: DateTime.utc(2026, 3, 1),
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
