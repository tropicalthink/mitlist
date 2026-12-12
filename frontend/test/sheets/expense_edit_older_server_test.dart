// An expense edit against a server from before the split and rate could be
// edited (v1.0.5, which refuses a body with a field it does not know): the
// sheet offers only what that server saves, so no edit is queued to fail
// for good. A server that reports expense_split_edit takes the whole edit.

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
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/sheets/expense_creation_sheet.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;
import 'package:mitlist/widgets/animated_check_toggle.dart';

import '../support/fakes.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _me = '22222222-2222-2222-2222-222222222222';
const _sam = '33333333-3333-3333-3333-333333333333';

/// What PATCH /expenses/{id} takes on v1.0.5.
const _v105Fields = {
  'payer_id',
  'amount',
  'description',
  'category',
  'currency',
  'notes',
  'date',
  'expected_updated_at',
};

Split _split(String userId, int amount) => Split(
      id: 'split-$userId',
      expenseId: 'exp-1',
      userId: userId,
      amount: amount,
      isSettled: false,
      createdAt: DateTime.utc(2026, 3, 1),
    );

/// The server's copy of one expense. [splitEdit] false is a v1.0.5 server:
/// a body with any other field is refused with a 400 and nothing changes.
class _Server extends FakeFinanceService {
  _Server({required this.splitEdit});

  final bool splitEdit;
  final applied = <Map<String, dynamic>>[];
  var expense = Expense(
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
    updatedAt: DateTime.utc(2026, 3, 1),
    splits: [_split(_me, 1500), _split(_sam, 1500)],
  );

  @override
  Future<List<Expense>> listExpenses(String groupId,
          {int limit = 50, int offset = 0}) async =>
      offset == 0 ? [expense] : const [];

  @override
  Future<FinanceSummary> getFinanceSummary(String groupId) async =>
      const FinanceSummary(balances: [], reimbursements: []);

  @override
  Future<Expense> updateExpense(String id, UpdateExpenseRequest req,
      {String? idempotencyKey}) async {
    final body = req.toJson();
    if (!splitEdit && !_v105Fields.containsAll(body.keys)) {
      throw DioException(
        requestOptions: RequestOptions(path: '/expenses/$id'),
        response: Response(
          requestOptions: RequestOptions(path: '/expenses/$id'),
          statusCode: 400,
          data: {
            'error': 'validation_error',
            'message': 'invalid request body'
          },
        ),
        type: DioExceptionType.badResponse,
      );
    }
    applied.add(body);
    return expense = Expense.fromJson({
      ...expense.toJson(),
      if (req.amount != null) 'amount': req.amount,
      if (req.amount != null) 'base_amount': req.amount,
      if (req.description != null) 'description': req.description,
    });
  }
}

void main() {
  late AppDatabase db;

  setUp(() {
    SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
    db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
  });
  tearDown(() => db.close());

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

  /// The edit sheet on the server's expense; [features] is the server's
  /// answer to /oauth/providers.
  Future<FinanceRepository> pump(
    WidgetTester tester,
    _Server server, {
    required Map<String, dynamic> features,
  }) async {
    final money = FinanceRepository(db: db, remote: server, autoSync: false);
    await tester.runAsync(() => money.refreshGroup(_groupId));
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => true),
        cachedGroupsProvider.overrideWith((ref) async => [group]),
        groupServiceProviderAsync
            .overrideWith((ref) async => _FakeGroups(group, members)),
        authServiceProviderAsync.overrideWith((ref) async => _FakeAuth(user)),
        financeRepositoryProvider.overrideWith((ref) async => money),
        serverProvidersAnswerProvider.overrideWith((ref) async => features),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ExpenseCreationSheet(initialExpense: server.expense),
          ),
        ),
      ),
    ));
    await _settle(tester);
    return money;
  }

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Save'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await _settle(tester);
  }

  /// Sends what is queued, as the sync session would.
  Future<void> sync(WidgetTester tester, FinanceRepository money) =>
      tester.runAsync(money.drainOutboxOnce);

  testWidgets(
      'an older server gets a new amount and name, and nothing waits as failed',
      (tester) async {
    final server = _Server(splitEdit: false);
    final money = await pump(tester, server, features: const {});

    await tester.enterText(find.byType(TextField).at(0), '42.00');
    await tester.enterText(
        find.widgetWithText(TextField, 'Dinner'), 'Dinner out');
    await tester.pump();
    await save(tester);
    await sync(tester, money);

    expect(await tester.runAsync(db.outboxFailedCount), 0,
        reason: 'the older server took the edit');
    expect(server.applied.single['amount'], 4200);
    expect(server.applied.single['description'], 'Dinner out');
    expect(await tester.runAsync(db.outboxCount), 0);
  });

  testWidgets(
      'an older server: the sheet offers no split or currency to change, and '
      'says why', (tester) async {
    await pump(tester, _Server(splitEdit: false), features: const {});

    expect(find.byType(DropdownButton<String>), findsNothing,
        reason: 'the currency stays as saved');
    await tester.tap(find.text('Paid by you · split equally'));
    await _settle(tester);

    expect(find.byType(AnimatedCheckToggle), findsNothing,
        reason: 'who shares it stays as saved');
    expect(
      find.text('The split can be changed once this server is updated.'),
      findsOneWidget,
    );
  });

  testWidgets(
      'a server that reports expense_split_edit gets the new split and amount '
      'in one edit', (tester) async {
    final server = _Server(splitEdit: true);
    final money = await pump(tester, server,
        features: const {'expense_split_edit': true});

    expect(find.byType(DropdownButton<String>), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), '42.00');
    await tester.tap(find.text('Paid by you · split equally'));
    await _settle(tester);
    await tester.tap(find.byType(AnimatedCheckToggle).at(1));
    await tester.pump();
    await save(tester);
    await sync(tester, money);

    expect(await tester.runAsync(db.outboxFailedCount), 0);
    final sent = server.applied.single;
    expect(sent['amount'], 4200);
    expect([for (final s in sent['splits'] as List) s['user_id']], [_me]);
    expect(await tester.runAsync(db.outboxCount), 0);
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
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
