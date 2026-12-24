// Verifies the Splitwise/Tricount-style folding of the expense creation sheet:
// the payer + split editor is collapsed to a one-line summary by default and
// only unfolds the full split grid when the summary is tapped.

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/section_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart'
    show outboxCoordinatorProvider;
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/list_provider.dart'
    show grocerySeedProvider, listRepositoryProvider;
import 'package:mitlist/providers/oauth_provider.dart'
    show serverProvidersAnswerProvider;
import 'package:mitlist/providers/section_provider.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/sheets/expense_creation_sheet.dart';
import 'package:mitlist/widgets/app_switch.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/finance_service.dart';
import 'package:mitlist/services/grocery_expense_category_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/outbox_coordinator.dart';
import 'package:mitlist/widgets/animated_check_toggle.dart';
import 'package:mitlist/widgets/chip.dart';
import 'package:mitlist/widgets/member_search.dart';

import '../support/frame_clock.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const groupId = '11111111-1111-1111-1111-111111111111';
  const userId = '22222222-2222-2222-2222-222222222222';
  const otherId = '33333333-3333-3333-3333-333333333333';

  setUp(() {
    SharedPreferences.setMockInitialValues({'current_group_id': groupId});
  });

  final group = Group(
    id: groupId,
    name: 'Test Household',
    description: 'Home base',
    memberCount: 2,
    currency: 'USD',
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

  Future<void> pumpSheet(
    WidgetTester tester, {
    String? initialDescription,
    DateTime? initialDate,
    String? initialNotes,
    int receiptPurchaseCount = 0,
    List<String> listItemIds = const [],
    ValueNotifier<bool>? rememberReceiptPurchases,
    List<String> receiptListItemNames = const [],
    ValueNotifier<bool>? tickReceiptListItems,
    List<Override> extraOverrides = const [],
    GroupService? groupService,
    AuthService? authService,
    RecurringExpense? initialRecurring,
    bool recurringOnly = false,
    Locale? locale,
    Group? household,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          // Serve the group list directly so the sheet's group/member load
          // doesn't hang on the Drift-backed groupRepositoryProvider.
          cachedGroupsProvider
              .overrideWith((ref) async => [household ?? group]),
          groupServiceProviderAsync.overrideWith(
            (ref) async =>
                groupService ??
                FakeGroupService(
                    groups: [household ?? group], members: members),
          ),
          authServiceProviderAsync.overrideWith(
              (ref) async => authService ?? FakeAuthService(currentUser: user)),
          ...extraOverrides,
        ],
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: ExpenseCreationSheet(
                initialRecurring: initialRecurring,
                recurringOnly: recurringOnly,
                initialDescription: initialDescription,
                initialDate: initialDate,
                initialNotes: initialNotes,
                receiptPurchaseCount: receiptPurchaseCount,
                listItemIds: listItemIds,
                rememberReceiptPurchases: rememberReceiptPurchases,
                receiptListItemNames: receiptListItemNames,
                tickReceiptListItems: tickReceiptListItems,
              ),
            ),
          ),
        ),
      ),
    );

    // Let the async group/member load settle.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('folds payer + split into one summary line by default',
      (tester) async {
    await pumpSheet(tester);

    // The calm default: a single sentence, no split grid.
    expect(find.text('Paid by you · split equally'), findsOneWidget);
    // The split-mode chips (the "wall") are hidden while folded.
    expect(find.text('Exact'), findsNothing);
    expect(find.text('Shares'), findsNothing);
    // The per-member "Paid by" picker is also folded away.
    expect(find.text('Sam'), findsNothing);
  });

  testWidgets('a new expense is not split with someone who has left',
      (tester) async {
    final withFormer = [
      ...members,
      GroupMemberProfile(
        userId: '44444444-4444-4444-4444-444444444444',
        displayName: 'Pat Left',
        role: 'member',
        leftAt: DateTime.utc(2026, 3, 1),
      ),
    ];
    final finance = FakeFinanceRepository();
    await pumpSheet(
      tester,
      groupService: FakeGroupService(groups: [group], members: withFormer),
      extraOverrides: [
        financeRepositoryProvider.overrideWith((ref) async => finance),
      ],
    );
    // Folded: still the plain sentence, so the split is everyone here.
    expect(find.text('Paid by you · split equally'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '30.00');
    await tester.enterText(fields.at(1), 'Pizza');
    await tester.pump();
    await tester.ensureVisible(find.text('Add expense'));
    await tester.pump();
    await tester.tap(find.text('Add expense'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finance.lastCreate, isNotNull);
    expect(finance.lastCreate!.splitUserIds.toSet(), {userId, otherId});
  });

  // The currency button sits between the two and took the focus, which closed
  // the keyboard.
  testWidgets('Next on the amount goes on to what it was for', (tester) async {
    await pumpSheet(tester);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '30');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    final focused = tester.widget<TextField>(fields.at(1)).focusNode;
    expect(focused?.hasFocus, isTrue);
  });

  testWidgets('a car in forints is an amount like any other', (tester) async {
    final finance = FakeFinanceRepository();
    final sync = _Sync();
    await pumpSheet(tester, extraOverrides: [
      financeRepositoryProvider.overrideWith((ref) async => finance),
      outboxCoordinatorProvider.overrideWith((ref) async => sync),
    ]);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '15000000');
    await tester.enterText(fields.at(1), 'Car');
    await tester.pump();
    await tester.ensureVisible(find.text('Add expense'));
    await tester.pump();
    await tester.tap(find.text('Add expense'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finance.lastCreate?.amount, 1500000000);
    expect(sync.flushes, hasLength(1),
        reason: 'sent at once: the balance waits for the server');
  });
  testWidgets('a trip expense names its lines as the server knows them now',
      (tester) async {
    final finance = FakeFinanceRepository();
    await pumpSheet(
      tester,
      initialDescription: 'Groceries',
      listItemIds: const ['made-here', 'known'],
      extraOverrides: [
        financeRepositoryProvider.overrideWith((ref) async => finance),
        serverProvidersAnswerProvider
            .overrideWith((ref) async => {'trip_expense_lists': true}),
        listRepositoryProvider.overrideWith((ref) async => _SyncedLines()),
      ],
    );
    await tester.enterText(find.byType(TextField).at(0), '30.00');
    await tester.pump();
    await tester.ensureVisible(find.text('Add expense'));
    await tester.pump();
    await tester.tap(find.text('Add expense'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finance.lastCreate!.listItemIds, ['synced', 'known']);
  });

  testWidgets('a big household splits with a search and everyone or no one',
      (tester) async {
    const names = ['Ines', 'Jonas', 'Kaito', 'Lea', 'Mira', 'Nils'];
    final hall = [
      ...members,
      for (var i = 0; i < 28; i++)
        GroupMemberProfile(
          userId: '00000000-0000-4000-8000-${i.toString().padLeft(12, '0')}',
          displayName: '${names[i % names.length]} ${i ~/ names.length + 1}',
          role: 'member',
        ),
    ];
    final finance = FakeFinanceRepository();
    await pumpSheet(
      tester,
      groupService: FakeGroupService(groups: [group], members: hall),
      extraOverrides: [
        financeRepositoryProvider.overrideWith((ref) async => finance),
      ],
    );
    await tester.tap(find.text('Paid by you · split equally'));
    await tester.pumpAndSettle();

    // Paid by and the split each show a few people and a search, not 30.
    expect(find.byType(MemberSearchField), findsNWidgets(2));
    expect(find.text('Show all 30'), findsNWidgets(2));
    expect(find.text('Lea 4'), findsNothing);

    // Three people out of thirty: no one, then find and tick each.
    await tester.tap(find.text('No one'));
    await tester.pumpAndSettle();
    final splitSearch = find.byType(MemberSearchField).last;
    for (final name in ['Lea 4', 'Mira 2', 'Test User']) {
      await tester.enterText(splitSearch, name.split(' ').first);
      await tester.pumpAndSettle();
      final row = find
          .ancestor(
            of: find.descendant(
              of: find.byType(HouseholdPeopleList).last,
              matching: find.text(name),
            ),
            matching: find.byType(Row),
          )
          .first;
      final toggle =
          find.descendant(of: row, matching: find.byType(AnimatedCheckToggle));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
    }

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '30.00');
    await tester.enterText(fields.at(1), 'Pizza');
    await tester.pump();
    await tester.ensureVisible(find.text('Add expense'));
    await tester.pump();
    await tester.tap(find.text('Add expense'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finance.lastCreate, isNotNull);
    expect(finance.lastCreate!.splitUserIds.length, 3,
        reason: 'only the three people picked share it');
  });

  testWidgets('in a hall with kitchens, one tap splits with my kitchen',
      (tester) async {
    final hall = [
      ...members,
      for (var i = 0; i < 28; i++)
        GroupMemberProfile(
          userId: '00000000-0000-4000-8000-${i.toString().padLeft(12, '0')}',
          displayName: 'Resident ${i + 1}',
          role: 'member',
        ),
    ];
    final kitchen = {userId, otherId, hall[5].userId, hall[9].userId};
    final finance = FakeFinanceRepository();
    await pumpSheet(
      tester,
      groupService: FakeGroupService(groups: [group], members: hall),
      extraOverrides: [
        financeRepositoryProvider.overrideWith((ref) async => finance),
        householdSectionsProvider.overrideWith((ref, _) async => [
              HouseholdSection(
                  id: 's1',
                  name: 'Kitchen 2',
                  memberIds: kitchen.toList(),
                  listIds: const []),
              const HouseholdSection(
                  id: 's2', name: 'Kitchen 3', memberIds: [], listIds: []),
            ]),
      ],
    );
    await tester.tap(find.text('Paid by you · split equally'));
    await tester.pumpAndSettle();

    expect(find.text('Kitchen 3'), findsNothing,
        reason: 'only the sections the person is in');
    await tester.tap(find.text('Kitchen 2'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '12.00');
    await tester.enterText(fields.at(1), 'Milk');
    await tester.pump();
    await tester.ensureVisible(find.text('Add expense'));
    await tester.pump();
    await tester.tap(find.text('Add expense'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finance.lastCreate!.splitUserIds.toSet(), kitchen);
  });

  testWidgets('a small household lists everyone with no search',
      (tester) async {
    await pumpSheet(tester);
    await tester.tap(find.text('Paid by you · split equally'));
    await tester.pumpAndSettle();
    expect(find.byType(MemberSearchField), findsNothing);
    expect(find.text('Everyone'), findsNothing);
    expect(find.text('Sam'), findsWidgets);
  });

  testWidgets('fills from the cached household before the server answers',
      (tester) async {
    final finance = FakeFinanceRepository();
    await pumpSheet(
      tester,
      groupService: _SlowGroupService(members),
      extraOverrides: [
        financeRepositoryProvider.overrideWith((ref) async => finance),
      ],
    );

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '12.00');
    await tester.enterText(fields.at(1), 'Bread');
    await tester.pump();
    await tester.ensureVisible(find.text('Add expense'));
    await tester.pump();
    await tester.tap(find.text('Add expense'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(finance.lastCreate, isNotNull,
        reason: 'Save works with the cached household');
  });

  testWidgets('a scanned receipt fills in its date and lines', (tester) async {
    await pumpSheet(
      tester,
      initialDescription: 'Lidl',
      initialDate: DateTime(2026, 10, 3),
      initialNotes: 'Gemüsemais 0.98\nMilchbrötchen 0.99',
    );

    expect(find.textContaining('Oct 3'), findsOneWidget);
    expect(find.text('Gemüsemais 0.98\nMilchbrötchen 0.99'), findsOneWidget);
  });

  testWidgets('a receipt with household items offers to remember them',
      (tester) async {
    final remember = ValueNotifier(true);
    addTearDown(remember.dispose);
    await pumpSheet(
      tester,
      receiptPurchaseCount: 9,
      rememberReceiptPurchases: remember,
    );

    expect(find.text('Remember what was bought'), findsOneWidget);
    expect(find.textContaining('9 items you usually buy'), findsOneWidget);

    final toggle = find.byType(AppSwitch);
    await tester.ensureVisible(toggle);
    await tester.pump();
    await tester.tap(toggle);
    await tester.pump();
    expect(remember.value, isFalse);
  });

  testWidgets('no household items on the receipt, no switch', (tester) async {
    final remember = ValueNotifier(true);
    addTearDown(remember.dispose);
    await pumpSheet(tester, rememberReceiptPurchases: remember);

    expect(find.text('Remember what was bought'), findsNothing);
  });

  testWidgets('a receipt offers to tick off what it covers on the lists',
      (tester) async {
    final remember = ValueNotifier(true);
    final tick = ValueNotifier(true);
    addTearDown(remember.dispose);
    addTearDown(tick.dispose);
    await pumpSheet(
      tester,
      receiptPurchaseCount: 2,
      rememberReceiptPurchases: remember,
      receiptListItemNames: const ['Apples', 'Bananas'],
      tickReceiptListItems: tick,
    );

    expect(find.text('Tick off 2 items on your lists'), findsOneWidget);
    expect(find.text('Apples, Bananas'), findsOneWidget);

    final toggle = find.byType(AppSwitch).last;
    await tester.ensureVisible(toggle);
    await tester.pump();
    await tester.tap(toggle);
    await tester.pump();
    expect(tick.value, isFalse);
    expect(remember.value, isTrue);
  });

  testWidgets('nothing open on the lists, no tick-off switch', (tester) async {
    final tick = ValueNotifier(true);
    addTearDown(tick.dispose);
    await pumpSheet(tester, tickReceiptListItems: tick);

    expect(find.textContaining('on your lists'), findsNothing);
  });

  testWidgets('tapping the summary unfolds the full split editor',
      (tester) async {
    await pumpSheet(tester);

    final summary = find.text('Paid by you · split equally');
    await tester.ensureVisible(summary);
    await tester.pump();
    await tester.tap(summary);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Now the full editor is revealed: split modes + members.
    expect(find.text('Exact'), findsOneWidget);
    expect(find.text('Shares'), findsOneWidget);
    // Both members appear (payer picker + split checklist).
    expect(find.text('Sam'), findsWidgets);
  });

  testWidgets('suggests groceries from a grocery expense description',
      (tester) async {
    await pumpSheet(
      tester,
      initialDescription: 'milk',
      extraOverrides: [
        grocerySeedProvider.overrideWith((ref) async {}),
        groceryExpenseCategoryServiceProvider.overrideWithValue(
          GroceryExpenseCategoryService.withResolver(
            (text, groupId) async => 'canonical-milk',
          ),
        ),
      ],
    );

    // The category is folded to its summary line, so the suggestion has to be
    // legible there without unfolding anything.
    expect(find.text('Category · Groceries'), findsOneWidget);
  });

  testWidgets('a typed description is categorised within 100 ms',
      (tester) async {
    await pumpSheet(
      tester,
      initialDescription: 'm',
      extraOverrides: [
        grocerySeedProvider.overrideWith((ref) async {}),
        groceryExpenseCategoryServiceProvider.overrideWithValue(
          GroceryExpenseCategoryService.withResolver(
            (text, groupId) async => text == 'milk' ? 'canonical-milk' : null,
          ),
        ),
      ],
    );
    expect(find.text('Category · Groceries'), findsNothing);

    await tester.enterText(
      find.byWidgetPredicate(
          (w) => w is TextField && w.controller?.text == 'm'),
      'milk',
    );
    final ms = await pumpUntil(
      tester,
      () => find.text('Category · Groceries').evaluate().isNotEmpty,
    );
    // ignore: avoid_print
    print('B5 expense description to category suggestion: $ms ms');
    expect(ms, lessThanOrEqualTo(116));
  });

  testWidgets('never replaces a category explicitly chosen by the user',
      (tester) async {
    final pendingSuggestion = Completer<String?>();
    await pumpSheet(
      tester,
      initialDescription: 'milk',
      extraOverrides: [
        grocerySeedProvider.overrideWith((ref) async {}),
        groceryExpenseCategoryServiceProvider.overrideWithValue(
          GroceryExpenseCategoryService.withResolver(
            (text, groupId) => pendingSuggestion.future,
          ),
        ),
      ],
    );

    // Unfold the category row before disagreeing with the suggestion.
    final categoryLine = find.textContaining('Category · ');
    await tester.ensureVisible(categoryLine);
    await tester.tap(categoryLine);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.ensureVisible(find.text('Transport'));
    await tester.tap(find.text('Transport'));
    pendingSuggestion.complete('groceries');
    await tester.pump();

    final transportChip = tester.widget<AppChip>(
      find.ancestor(
        of: find.text('Transport'),
        matching: find.byType(AppChip),
      ),
    );
    final groceriesChip = tester.widget<AppChip>(
      find.ancestor(
        of: find.text('Groceries'),
        matching: find.byType(AppChip),
      ),
    );
    expect(transportChip.selected, isTrue);
    expect(groceriesChip.selected, isFalse);
  });

  testWidgets('percent shares that cannot be written exactly still total 100%',
      (tester) async {
    final finance = FakeFinanceRepository();
    await pumpSheet(
      tester,
      extraOverrides: [
        financeRepositoryProvider.overrideWith((ref) async => finance),
      ],
    );

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '100.00');
    await tester.enterText(fields.at(1), 'Dinner');
    await tester.pump();

    // Unfold the split editor and switch to percentage.
    await tester.tap(find.text('Paid by you · split equally'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.ensureVisible(find.text('Percent'));
    await tester.tap(find.text('Percent'));
    await tester.pump();

    // A two-way split of a third / two-thirds: 33.33 + 66.66 rounds to 9999
    // basis points, which the server rejects as "must total 100%".
    final percentFields = find.byType(TextField);
    await tester.enterText(percentFields.at(2), '33.33');
    await tester.enterText(percentFields.at(3), '66.66');
    await tester.pump();

    await tester.ensureVisible(find.text('Add expense'));
    await tester.pump();
    await tester.tap(find.text('Add expense'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final request = finance.lastCreate;
    expect(request, isNotNull,
        reason: 'the submit should not have been blocked');
    final points = request!.splits.map((s) => s.percentage ?? 0).toList();
    expect(points.reduce((a, b) => a + b), 10000);
    // The stray basis point lands on the larger share, and nobody drops to zero.
    expect(points..sort(), [3333, 6667]);
  });

  /// Types an amount and a description, opens the split editor in [modeChip]
  /// mode and gives the two members [mine] and [theirs].
  Future<void> enterCustomSplit(
    WidgetTester tester, {
    required String modeChip,
    required String mine,
    required String theirs,
  }) async {
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '30.00');
    await tester.enterText(fields.at(1), 'Dinner');
    await tester.pump();
    await tester.tap(find.text('Paid by you · split equally'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.ensureVisible(find.text(modeChip));
    await tester.tap(find.text(modeChip));
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(2), mine);
    await tester.enterText(find.byType(TextField).at(3), theirs);
    await tester.pump();
  }

  Future<void> tapSubmit(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pump();
    await tester.tap(find.text(label));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  // The server refuses a split weight of 0, so a member left at 0 must never
  // be sent: 0 reads as "pays nothing", which is the same as not taking part.
  for (final (modeChip, mine, theirs) in [
    ('Exact', '30.00', '0'),
    ('Shares', '1', '0'),
    ('Percent', '100', '0'),
  ]) {
    testWidgets('$modeChip split: a member left at 0 is not sent as a 0 weight',
        (tester) async {
      final finance = FakeFinanceRepository();
      await pumpSheet(tester, extraOverrides: [
        financeRepositoryProvider.overrideWith((ref) async => finance),
      ]);
      await enterCustomSplit(tester,
          modeChip: modeChip, mine: mine, theirs: theirs);
      await tapSubmit(tester, 'Add expense');

      final request = finance.lastCreate;
      expect(request, isNotNull, reason: 'a balanced split saves');
      expect(request!.splits.map((s) => s.userId), [userId]);
      for (final split in request.splits) {
        expect(
            (split.amount ?? 0) + (split.shares ?? 0) + (split.percentage ?? 0),
            greaterThan(0));
      }
    });
  }

  testWidgets('recurring Exact split: a member left at 0 is not sent',
      (tester) async {
    final finance = FakeFinanceRepository();
    await pumpSheet(tester, recurringOnly: true, extraOverrides: [
      financeRepositoryProvider.overrideWith((ref) async => finance),
    ]);
    await enterCustomSplit(tester,
        modeChip: 'Exact', mine: '30.00', theirs: '0');
    await tapSubmit(tester, 'Save');

    final request = finance.lastRecurringCreate;
    expect(request, isNotNull, reason: 'a balanced split saves');
    expect(request!.splitInputs.map((s) => s.userId), [userId]);
  });

  // A grouping separator is never read as a decimal point, and a number that
  // reads both ways is questioned rather than guessed.
  for (final (device, typed, cents) in [
    (const Locale('en', 'US'), '1,200', 120000),
    (const Locale('en', 'US'), '12,50', 1250),
    (const Locale('de', 'DE'), '1.200,50', 120050),
    (const Locale('de', 'DE'), '1.200', 120000),
    (const Locale('de', 'DE'), '12,5', 1250),
  ]) {
    testWidgets('"$typed" typed on a $device device saves $cents cents',
        (tester) async {
      tester.platformDispatcher.localeTestValue = device;
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      final finance = FakeFinanceRepository();
      await pumpSheet(tester, locale: const Locale('en'), extraOverrides: [
        financeRepositoryProvider.overrideWith((ref) async => finance),
      ]);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), typed);
      await tester.enterText(fields.at(1), 'Rent');
      await tester.pump();
      await tapSubmit(tester, 'Add expense');

      expect(finance.lastCreate?.amount, cents);
    });
  }

  for (final (device, typed) in [
    (const Locale('en', 'US'), '1.200'),
    (const Locale('de', 'DE'), '1,200'),
  ]) {
    testWidgets('"$typed" on a $device device is questioned, not guessed',
        (tester) async {
      tester.platformDispatcher.localeTestValue = device;
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      final finance = FakeFinanceRepository();
      await pumpSheet(tester, locale: const Locale('en'), extraOverrides: [
        financeRepositoryProvider.overrideWith((ref) async => finance),
      ]);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), typed);
      await tester.enterText(fields.at(1), 'Rent');
      await tester.pump();
      await tapSubmit(tester, 'Add expense');

      expect(finance.lastCreate, isNull);
      expect(find.text('Did you mean 1200? Leave out the thousands separator.'),
          findsOneWidget);
    });
  }

  /// Picks [code] in the currency dropdown next to the amount.
  Future<void> pickCurrency(WidgetTester tester, String code) async {
    final l10n = lookupAppLocalizations(const Locale('en'));
    final label = switch (code) {
      'EUR' => l10n.currencyEur,
      'GBP' => l10n.currencyGbp,
      _ => l10n.currencyUsd,
    };
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  /// The conversion-rate field's text (the field under the amount row).
  String rateText(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text;

  // A slow rate lookup lands after the user moved on: it may only fill the
  // rate for the currency it was asked about, and never over a typed rate.
  testWidgets('a late rate lookup for a currency left behind is ignored',
      (tester) async {
    final fx = _FxService();
    await pumpSheet(tester, extraOverrides: [
      financeServiceProviderAsync.overrideWith((ref) async => fx),
    ]);
    await pickCurrency(tester, 'EUR');
    await pickCurrency(tester, 'GBP');
    fx.answer('GBP', 0.8);
    await tester.pump();
    fx.answer('EUR', 1.1);
    await tester.pump();

    expect(rateText(tester), '0.8');
  });

  testWidgets('a late rate lookup never replaces a rate the user typed',
      (tester) async {
    final fx = _FxService();
    final finance = FakeFinanceRepository();
    await pumpSheet(tester, extraOverrides: [
      financeServiceProviderAsync.overrideWith((ref) async => fx),
      financeRepositoryProvider.overrideWith((ref) async => finance),
    ]);
    await pickCurrency(tester, 'EUR');
    await tester.enterText(find.byType(TextField).at(1), '1.5');
    await tester.pump();
    fx.answer('EUR', 1.1);
    await tester.pump();

    expect(rateText(tester), '1.5');
    await tester.enterText(find.byType(TextField).at(0), '10.00');
    await tester.enterText(find.byType(TextField).at(2), 'Museum');
    await tester.pump();
    await tapSubmit(tester, 'Add expense');
    expect(finance.lastCreate?.fxRate, 1.5);
  });

  // The server moves next_due when an occurrence posts; an edit that resends
  // the date the sheet opened with would undo that move.
  RecurringExpense rule(DateTime nextDue) => RecurringExpense(
        id: 'rule-1',
        groupId: groupId,
        payerId: userId,
        amount: 5000,
        description: 'Internet',
        category: 'utilities',
        currency: 'USD',
        frequency: 'monthly',
        nextDue: nextDue,
        isActive: true,
        createdAt: DateTime.utc(2026, 1, 1),
        splitMode: 'equal',
      );

  // Yen have no cents: a yen rule opened as "500.00", its exact split as
  // "300.00" and "200.00".
  testWidgets('a yen rule opens without decimals, its exact split too',
      (tester) async {
    final yen = Group(
      id: groupId,
      name: 'Test Household',
      description: 'Home base',
      memberCount: 2,
      currency: 'JPY',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    final base = rule(DateTime.now().add(const Duration(days: 40)));
    await pumpSheet(tester,
        household: yen,
        recurringOnly: true,
        initialRecurring: RecurringExpense(
          id: base.id,
          groupId: groupId,
          payerId: userId,
          amount: 50000,
          description: 'Internet',
          category: 'utilities',
          currency: 'JPY',
          frequency: 'monthly',
          nextDue: base.nextDue,
          isActive: true,
          createdAt: base.createdAt,
          splitMode: 'amount',
          splitInputs: const [
            RecurringSplitInput(userId: userId, amount: 30000),
            RecurringSplitInput(userId: otherId, amount: 20000),
          ],
        ));

    final texts = [
      for (final field in tester.widgetList<TextField>(find.byType(TextField)))
        field.controller?.text,
    ];
    expect(texts, containsAll(['500', '300', '200']));
    expect(texts.where((t) => t != null && t.contains('.00')), isEmpty);
  });

  testWidgets('editing a rule without touching its date sends no next_due',
      (tester) async {
    final finance = FakeFinanceRepository();
    await pumpSheet(tester,
        initialRecurring: rule(DateTime.now().add(const Duration(days: 40))),
        recurringOnly: true,
        extraOverrides: [
          financeRepositoryProvider.overrideWith((ref) async => finance),
        ]);
    await tester.enterText(find.byType(TextField).at(1), 'Fibre');
    await tester.pump();
    await tapSubmit(tester, 'Save');

    final update = finance.lastRecurringUpdate;
    expect(update, isNotNull);
    expect(update!.description, 'Fibre');
    expect(update.toJson().containsKey('next_due'), isFalse);
  });

  testWidgets('a start date the user picks is sent', (tester) async {
    final finance = FakeFinanceRepository();
    final opened = DateTime.now().add(const Duration(days: 40));
    await pumpSheet(tester,
        initialRecurring: rule(opened),
        recurringOnly: true,
        extraOverrides: [
          financeRepositoryProvider.overrideWith((ref) async => finance),
        ]);
    final startsOn = find.textContaining('Starts');
    await tester.ensureVisible(startsOn);
    await tester.tap(startsOn);
    await tester.pumpAndSettle();
    final day = opened.day == 1 ? 2 : 1;
    await tester.tap(find.text('$day').last);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tapSubmit(tester, 'Save');

    expect(finance.lastRecurringUpdate?.nextDue,
        DateTime(opened.year, opened.month, day));
  });

  // A backdated expense converts at that day's rate.
  testWidgets('the rate lookup asks for the expense date', (tester) async {
    final fx = _FxService();
    final day = DateTime.now().subtract(const Duration(days: 40));
    await pumpSheet(tester,
        initialDate: DateTime(day.year, day.month, day.day),
        extraOverrides: [
          financeServiceProviderAsync.overrideWith((ref) async => fx),
        ]);
    await pickCurrency(tester, 'EUR');

    // The rate is the day's; the time is midday, so the day stays the same
    // for a housemate a few hours further west (it was the day's midnight).
    expect(fx.dates, [DateTime(day.year, day.month, day.day, 12)]);
  });

  testWidgets('moving the date asks again for the new day\'s rate',
      (tester) async {
    final fx = _FxService();
    final day = DateTime.now().subtract(const Duration(days: 40));
    await pumpSheet(tester,
        initialDate: DateTime(day.year, day.month, day.day),
        extraOverrides: [
          financeServiceProviderAsync.overrideWith((ref) async => fx),
        ]);
    await pickCurrency(tester, 'EUR');
    fx.answer('EUR', 1.1);
    await tester.pump();

    final dateLine = find.textContaining('Date ·');
    await tester.ensureVisible(dateLine);
    await tester.tap(dateLine);
    await tester.pumpAndSettle();
    final other = day.day == 1 ? 2 : 1;
    await tester.tap(find.text('$other').last);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(fx.dates.last, DateTime(day.year, day.month, other, 12));
    fx.answer('EUR', 1.2);
    await tester.pump();

    expect(rateText(tester), '1.2');
  });

  testWidgets(
      'offline: opens from cached state and saves through the outbox repo',
      (tester) async {
    // Every network lookup fails the way it does with no connection. The
    // sheet must still open (saved user, cached household, members from the
    // cached balances) and hand the expense to the offline-first repository.
    final finance = FakeFinanceRepository(
      summary: const FinanceSummary(
        balances: [
          BalanceEntry(
              userId: userId,
              displayName: 'Test User',
              paid: 0,
              owed: 0,
              total: 0),
          BalanceEntry(
              userId: otherId, displayName: 'Sam', paid: 0, owed: 0, total: 0),
        ],
        reimbursements: [],
      ),
    );
    await pumpSheet(
      tester,
      groupService: _OfflineGroupService(),
      authService: FakeAuthService(currentUser: user, offline: true),
      extraOverrides: [
        financeRepositoryProvider.overrideWith((ref) async => finance),
      ],
    );

    expect(find.text('Retry'), findsNothing,
        reason: 'no "could not load members" state while offline');

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '30.00');
    await tester.enterText(fields.at(1), 'Pizza');
    await tester.pump();

    await tester.ensureVisible(find.text('Add expense'));
    await tester.pump();
    await tester.tap(find.text('Add expense'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final request = finance.lastCreate;
    expect(request, isNotNull);
    expect(request!.payerId, userId, reason: 'payer from the saved user');
    expect(request.currency, 'USD', reason: 'currency from the cached group');
    expect(request.splitUserIds.toSet(), {userId},
        reason: 'the cached balances do not say who still lives there');
  });

  // Someone who left stays in the roster for history, but a new split only
  // goes between people still in the household: the server refuses a split
  // that names a former member, so the expense or rule would never save.
  const formerId = '44444444-4444-4444-4444-444444444444';
  final rosterWithFormer = [
    ...members,
    GroupMemberProfile(
      userId: formerId,
      displayName: 'Alex',
      role: 'member',
      leftAt: DateTime.utc(2026, 2, 1),
    ),
  ];

  Future<void> fillAmountAndName(WidgetTester tester) async {
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '30.00');
    await tester.enterText(fields.at(1), 'Pizza');
    await tester.pump();
  }

  testWidgets('an equal split leaves out someone who left the household',
      (tester) async {
    final finance = FakeFinanceRepository();
    await pumpSheet(tester,
        groupService:
            FakeGroupService(groups: [group], members: rosterWithFormer),
        extraOverrides: [
          financeRepositoryProvider.overrideWith((ref) async => finance),
        ]);
    await fillAmountAndName(tester);
    await tapSubmit(tester, 'Add expense');

    expect(finance.lastCreate, isNotNull);
    expect(finance.lastCreate!.splitUserIds.toSet(), {userId, otherId});
  });

  // A new rule's first day is a day, not this moment tomorrow: a rule set
  // up in the evening must not run in the evening every month.
  testWidgets('a new rule starts at the beginning of tomorrow', (tester) async {
    final finance = FakeFinanceRepository();
    await pumpSheet(tester, recurringOnly: true, extraOverrides: [
      financeRepositoryProvider.overrideWith((ref) async => finance),
    ]);
    await fillAmountAndName(tester);
    await tapSubmit(tester, 'Save');

    final now = DateTime.now();
    expect(finance.lastRecurringCreate?.nextDue,
        DateTime(now.year, now.month, now.day + 1));
  });

  testWidgets('a new rule\'s split leaves out someone who left the household',
      (tester) async {
    final finance = FakeFinanceRepository();
    await pumpSheet(tester,
        recurringOnly: true,
        groupService:
            FakeGroupService(groups: [group], members: rosterWithFormer),
        extraOverrides: [
          financeRepositoryProvider.overrideWith((ref) async => finance),
        ]);
    await fillAmountAndName(tester);
    await tapSubmit(tester, 'Save');

    expect(finance.lastRecurringCreate, isNotNull);
    expect(
        finance.lastRecurringCreate!.splitInputs.map((s) => s.userId).toSet(),
        {userId, otherId});
  });

  // The job pauses a rule whose payer left, and the server will not resume
  // it while it names them. Opening it must show who pays now, not "you"
  // over a payer that is still the former member.
  testWidgets('a rule paused because its payer left reopens paid by you',
      (tester) async {
    final finance = FakeFinanceRepository();
    await pumpSheet(tester,
        initialRecurring: RecurringExpense(
          id: 'rule-1',
          groupId: groupId,
          payerId: formerId,
          amount: 5000,
          description: 'Internet',
          category: 'utilities',
          currency: 'USD',
          frequency: 'monthly',
          nextDue: DateTime.now().add(const Duration(days: 40)),
          isActive: false,
          createdAt: DateTime.utc(2026, 1, 1),
          splitMode: 'equal',
        ),
        recurringOnly: true,
        groupService:
            FakeGroupService(groups: [group], members: rosterWithFormer),
        extraOverrides: [
          financeRepositoryProvider.overrideWith((ref) async => finance),
        ]);

    final mine = find.byWidgetPredicate(
        (w) => w is AppChip && w.label == 'Test User',
        description: 'the "Test User" payer chip');
    expect(mine, findsWidgets, reason: 'the new payer is shown, not folded');
    expect(tester.widget<AppChip>(mine.first).selected, isTrue);
    await tapSubmit(tester, 'Save');
    expect(finance.lastRecurringUpdate?.payerId, userId);
  });

  // The job keeps a percentage rule's proportions between the people still
  // living there when someone leaves. Reopened, the form shows the same: the
  // leaver's 20% shared out in proportion, not 50% + 30% that cannot save.
  testWidgets(
      'a percentage rule reopens with the remaining people scaled to 100%',
      (tester) async {
    final finance = FakeFinanceRepository();
    await pumpSheet(tester,
        initialRecurring: RecurringExpense(
          id: 'rule-1',
          groupId: groupId,
          payerId: userId,
          amount: 5000,
          description: 'Internet',
          category: 'utilities',
          currency: 'USD',
          frequency: 'monthly',
          nextDue: DateTime.now().add(const Duration(days: 40)),
          isActive: false,
          createdAt: DateTime.utc(2026, 1, 1),
          splitMode: 'percentage',
          splitInputs: const [
            RecurringSplitInput(userId: userId, percentage: 5000),
            RecurringSplitInput(userId: otherId, percentage: 3000),
            RecurringSplitInput(userId: formerId, percentage: 2000),
          ],
        ),
        recurringOnly: true,
        groupService:
            FakeGroupService(groups: [group], members: rosterWithFormer),
        extraOverrides: [
          financeRepositoryProvider.overrideWith((ref) async => finance),
        ]);

    await tapSubmit(tester, 'Save');
    final sent = finance.lastRecurringUpdate?.splitInputs;
    expect(sent, isNotNull, reason: 'the rule saves as it opened');
    expect({for (final s in sent!) s.userId: s.percentage},
        {userId: 6250, otherId: 3750});
  });

  testWidgets(
      'an exact-amount rule reopens with the remaining people at its amount',
      (tester) async {
    final finance = FakeFinanceRepository();
    await pumpSheet(tester,
        initialRecurring: RecurringExpense(
          id: 'rule-1',
          groupId: groupId,
          payerId: userId,
          amount: 6000,
          description: 'Internet',
          category: 'utilities',
          currency: 'USD',
          frequency: 'monthly',
          nextDue: DateTime.now().add(const Duration(days: 40)),
          isActive: false,
          createdAt: DateTime.utc(2026, 1, 1),
          splitMode: 'amount',
          splitInputs: const [
            RecurringSplitInput(userId: userId, amount: 3000),
            RecurringSplitInput(userId: otherId, amount: 1000),
            RecurringSplitInput(userId: formerId, amount: 2000),
          ],
        ),
        recurringOnly: true,
        groupService:
            FakeGroupService(groups: [group], members: rosterWithFormer),
        extraOverrides: [
          financeRepositoryProvider.overrideWith((ref) async => finance),
        ]);

    await tapSubmit(tester, 'Save');
    final sent = finance.lastRecurringUpdate?.splitInputs;
    expect(sent, isNotNull, reason: 'the rule saves as it opened');
    expect({for (final s in sent!) s.userId: s.amount},
        {userId: 4500, otherId: 1500});
  });

  // Cached balances also name people who left (they may still owe), and
  // nothing on the device says who did. Only the person adding is known to
  // be in the household.
  testWidgets(
      'offline first open: the split starts with you, not everyone the '
      'cached balances name', (tester) async {
    final finance = FakeFinanceRepository(
      summary: const FinanceSummary(
        balances: [
          BalanceEntry(
              userId: userId,
              displayName: 'Test User',
              paid: 0,
              owed: 0,
              total: 0),
          BalanceEntry(
              userId: formerId,
              displayName: 'Alex',
              paid: 0,
              owed: 1200,
              total: -1200),
        ],
        reimbursements: [],
      ),
    );
    await pumpSheet(
      tester,
      groupService: _OfflineGroupService(),
      authService: FakeAuthService(currentUser: user, offline: true),
      extraOverrides: [
        financeRepositoryProvider.overrideWith((ref) async => finance),
      ],
    );
    await fillAmountAndName(tester);
    await tapSubmit(tester, 'Add expense');

    expect(finance.lastCreate?.splitUserIds.toSet(), {userId});
  });

  testWidgets('a rule opened on a German device shows a decimal comma',
      (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('de', 'DE');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pumpSheet(tester,
        initialRecurring: rule(DateTime.now().add(const Duration(days: 40))),
        recurringOnly: true);

    expect(
      tester.widget<TextField>(find.byType(TextField).at(0)).controller!.text,
      '50,00',
    );
  });

  _splitTooSmallTests();
  _fractionalSharesTests();
}

DioException _connectionError(String path) => DioException(
      requestOptions: RequestOptions(path: path),
      type: DioExceptionType.connectionError,
    );

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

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

/// The device has the member list from an earlier visit (the first call,
/// made for the cache, answers) while the network never answers.
class _SlowGroupService implements GroupService {
  _SlowGroupService(this.members);

  final List<GroupMemberProfile> members;
  int _memberCalls = 0;

  @override
  Future<Group> getGroup(String groupId) => Completer<Group>().future;

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async {
    if (_memberCalls++ == 0) return members;
    return Completer<List<GroupMemberProfile>>().future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _OfflineGroupService implements GroupService {
  @override
  Future<Group> getGroup(String groupId) async =>
      throw apiException(_connectionError('/groups/$groupId'));

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async =>
      throw apiException(_connectionError('/groups/$groupId/members'));

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class FakeAuthService implements AuthService {
  FakeAuthService({required this.currentUser, this.offline = false});

  final User currentUser;
  final bool offline;

  @override
  Future<User> getMe() async {
    if (offline) throw apiException(_connectionError('/auth/me'));
    return currentUser;
  }

  @override
  User? get cachedMe => currentUser;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Answers each live-rate lookup only when the test says so, so a lookup can
/// be held in flight while the user keeps editing.
class _FxService implements FinanceService {
  final Map<String, Completer<double?>> _pending = {};
  final List<DateTime?> dates = [];

  @override
  Future<double?> fetchAdvisoryFxRate(String from, String to,
      {DateTime? date}) {
    dates.add(date);
    return (_pending[from] = Completer<double?>()).future;
  }

  void answer(String from, double rate) =>
      _pending.remove(from)!.complete(rate);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Stands in for the offline-first repository: the sheet only queues.
class FakeFinanceRepository implements FinanceRepository {
  FakeFinanceRepository({this.summary});

  final FinanceSummary? summary;
  CreateExpenseRequest? lastCreate;
  CreateRecurringExpenseRequest? lastRecurringCreate;
  UpdateRecurringExpenseRequest? lastRecurringUpdate;

  @override
  Future<RecurringExpense> createRecurringExpenseOfflineFirst(
      CreateRecurringExpenseRequest req) async {
    lastRecurringCreate = req;
    return RecurringExpense(
      id: 'local-recurring',
      groupId: req.groupId,
      payerId: req.payerId,
      amount: req.amount,
      description: req.description,
      category: req.category,
      currency: req.currency ?? 'USD',
      frequency: req.frequency,
      nextDue: req.nextDue,
      isActive: req.isActive,
      createdAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  Future<void> updateRecurringExpenseOfflineFirst(String groupId,
      String recurringId, UpdateRecurringExpenseRequest req) async {
    lastRecurringUpdate = req;
  }

  @override
  Future<FinanceSummary?> getSummaryOnce(String groupId) async => summary;

  @override
  Future<Expense> createExpenseOfflineFirst(CreateExpenseRequest req) async {
    lastCreate = req;
    return Expense(
      id: '55555555-5555-5555-5555-555555555555',
      groupId: req.groupId,
      payerId: req.payerId,
      amount: req.amount,
      baseAmount: req.baseAmount,
      fxRate: req.fxRate,
      description: req.description,
      category: req.category,
      currency: req.currency,
      date: req.date,
      createdAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// 'made-here' has synced since the trip ended.
class _SyncedLines implements ListRepository {
  @override
  String resolveItemId(String itemId) =>
      itemId == 'made-here' ? 'synced' : itemId;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Lives outside [main], whose local `group` hides the test function.
void _splitTooSmallTests() {
  group('a split too small to give everyone a share is refused', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    SplitSummary summary(String mode, int cents, Map<String, String> typed) =>
        computeSplitSummary(
          l10n: l10n,
          mode: mode,
          selectedIds: typed.keys.toSet(),
          controllers: {
            for (final e in typed.entries)
              e.key: TextEditingController(text: e.value)
          },
          totalCents: cents,
          currency: 'EUR',
        );

    test('equal: 2 cents between three people', () {
      final s = summary('equal', 2, {'a': '', 'b': '', 'c': ''});
      expect(s.isValid, isFalse);
      expect(s.text, l10n.expenseCreationSplitTooSmall);
      expect(summary('equal', 3, {'a': '', 'b': '', 'c': ''}).isValid, isTrue);
    });

    test('shares: 1 cent over shares 1 and 1', () {
      expect(summary('shares', 1, {'a': '1', 'b': '1'}).text,
          l10n.expenseCreationSplitTooSmall);
      expect(summary('shares', 2, {'a': '1', 'b': '1'}).isValid, isTrue);
    });

    test('percentage: 99% and 1% of 50 cents', () {
      expect(summary('percentage', 50, {'a': '99', 'b': '1'}).text,
          l10n.expenseCreationSplitTooSmall);
      expect(summary('percentage', 100, {'a': '99', 'b': '1'}).isValid, isTrue);
    });
  });
}

/// Shares are whole numbers on the server; a typed "0.5" must not pass as 0
/// and leave that member paying nothing under a green tick.
void _fractionalSharesTests() {
  group('a share that is not a whole number is refused', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    SplitSummary summary(Map<String, String> typed) => computeSplitSummary(
          l10n: l10n,
          mode: 'shares',
          selectedIds: typed.keys.toSet(),
          controllers: {
            for (final e in typed.entries)
              e.key: TextEditingController(text: e.value)
          },
          totalCents: 3000,
          currency: 'EUR',
        );

    test('0.5 and 1,5 are refused, whole shares pass', () {
      expect(summary({'a': '0.5', 'b': '1'}).isValid, isFalse);
      expect(summary({'a': '0.5', 'b': '1'}).text,
          l10n.expenseCreationSharesWhole);
      expect(summary({'a': '1,5', 'b': '1'}).isValid, isFalse);
      expect(summary({'a': '2', 'b': '1'}).isValid, isTrue);
    });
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
