// Splitting a receipt by item: the lines in the notes, who each is for, and
// the split the expense is saved with (exact amounts, which any server
// takes).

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
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/sheets/expense_creation_sheet.dart';
import 'package:mitlist/widgets/chip.dart';
import 'package:mitlist/services/line_split_source.dart';
import 'package:mitlist/utils/line_split.dart';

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

  const notes = 'Milk 2.00\nOat milk 3.00\nBeer 5.00';

  Future<(_FakeFinance, _FakeLines)> pump(WidgetTester tester, _FakeLines lines,
      {String? amount = '10.00'}) async {
    final finance = _FakeFinance();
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
        lineSplitSourceProvider.overrideWithValue(lines),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ExpenseCreationSheet(
              initialDescription: 'Lidl',
              initialAmount: amount,
              initialNotes: notes,
            ),
          ),
        ),
      ),
    ));
    await settle(tester);
    return (finance, lines);
  }

  Future<void> add(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Add expense'));
    await tester.pump();
    await tester.tap(find.text('Add expense'));
    await settle(tester);
  }

  Map<String, int> sentAmounts(_FakeFinance finance) => {
        for (final s in finance.created!.splits) s.userId: s.amount!,
      };

  testWidgets('lines split by item before are split the same way unasked',
      (tester) async {
    final (finance, lines) = await pump(
      tester,
      _FakeLines(chosen: {
        'oat milk': {_sam},
        'beer': {_me},
      }),
    );

    // Milk shared (1 + 1), oat milk Sam's, beer mine.
    expect(find.text('Split by item · Mo \$6.00, Sam \$4.00'), findsOneWidget);
    await add(tester);

    expect(finance.created!.splitMode, 'amount');
    expect(sentAmounts(finance), {_me: 600, _sam: 400});
    expect(lines.remembered, [
      {_me, _sam},
      {_sam},
      {_me},
    ]);
  });

  testWidgets('with no amount typed, the lines give it', (tester) async {
    await pump(tester, _FakeLines(), amount: null);
    await tester.tap(find.text('Split by item · 3 items'));
    await settle(tester);
    expect(find.text('Oat milk'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(find.text('10.00'), findsOneWidget);
  });

  testWidgets('new lines start shared; a tap gives the beer to me',
      (tester) async {
    final (finance, lines) = await pump(tester, _FakeLines());

    expect(find.text('Split by item · 3 items'), findsOneWidget);
    await tester.tap(find.text('Split by item · 3 items'));
    await settle(tester);

    expect(find.text('Oat milk'), findsOneWidget);
    // Beer is the third line; Sam is the second name on it.
    await tester.tap(find.widgetWithText(AppChip, 'Sam').at(2));
    await tester.pump();
    // Taking the last name off a line does nothing: a line is someone's.
    await tester.tap(find.widgetWithText(AppChip, 'Mo').at(2));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await settle(tester);

    expect(find.text('Split by item · Mo \$7.50, Sam \$2.50'), findsOneWidget);
    await add(tester);
    expect(sentAmounts(finance), {_me: 750, _sam: 250});
    expect(lines.remembered!.last, {_me});
  });

  testWidgets('a split by item follows a corrected amount', (tester) async {
    final (finance, _) = await pump(
      tester,
      _FakeLines(chosen: {
        'beer': {_me},
      }),
    );

    await tester.enterText(find.byType(TextField).at(0), '20.00');
    await settle(tester);
    await add(tester);
    // Scaled to the new amount: me 1 + 1.5 + 5 = 7.5 of 10, so 15 of 20.
    expect(sentAmounts(finance), {_me: 1500, _sam: 500});
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _FakeLines implements LineSplitSource {
  _FakeLines({this.chosen = const {}});
  final Map<String, Set<String>> chosen;
  List<Set<String>>? remembered;

  @override
  Future<LineSplitDefaults> load(
          String groupId, List<ExpenseLine> lines) async =>
      LineSplitDefaults(
        [
          for (final line in lines) [lineKey(line.name)],
        ],
        LineEvidence(chosen: chosen),
      );

  @override
  Future<void> remember(
      String groupId, List<List<String>> keys, List<Set<String>> people) async {
    remembered = people;
  }
}

class _FakeFinance implements FinanceRepository {
  CreateExpenseRequest? created;

  @override
  Future<List<Expense>> getExpensesByGroupOnce(String groupId) async => [];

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
