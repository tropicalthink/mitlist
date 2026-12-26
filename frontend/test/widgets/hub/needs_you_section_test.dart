// Home's "Needs you" card (plans/048 stage 4): what is on the caller, the two
// zero states, and the inline actions going through the offline-first
// repositories; plus what a member who just joined sees (stage 7).

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:flutter_test/flutter_test.dart' as ft show testWidgets;
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/l10n/app_localizations_en.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/moments/pieces/marked_words.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/sheets/chore_turn_sheet.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/services/finance_service.dart';
import 'package:mitlist/widgets/app_card.dart';
import 'package:mitlist/widgets/hub/needs_you_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/frame_clock.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _meId = 'user-1';
final _created = DateTime.utc(2026, 1, 1);

final _me = User(
  id: _meId,
  email: 'me@example.com',
  firstName: 'Me',
  lastName: 'Test',
  isActive: true,
  isVerified: true,
  isGuest: false,
  createdAt: _created,
  updatedAt: _created,
);

DateTime _today(int hour) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day, hour);
}

CurrentChore _chore(String id, String name,
    {int daysLate = 0, bool mine = true, String status = 'pending'}) {
  final due = _today(9).subtract(Duration(days: daysLate));
  return CurrentChore(
    chore: Chore(
      id: id,
      groupId: _groupId,
      name: name,
      description: null,
      rotationType: 'round_robin',
      frequency: 'weekly',
      isActive: true,
      createdAt: _created,
      updatedAt: _created,
    ),
    pendingAssignment: ChoreAssignment(
      id: 'a-$id',
      choreId: id,
      userId: mine ? _meId : 'user-2',
      dueDate: due,
      status: status,
      assignedAt: _created,
      completedAt: null,
    ),
    dueStatus: daysLate > 0 ? 'overdue' : 'due',
    assignedToMe: mine,
  );
}

/// The caller owes Sam half of a 25.00 expense Sam paid.
const _iOweSam = FinanceSummary(
  balances: [
    BalanceEntry(
        userId: _meId, displayName: 'Me', paid: 0, owed: 1250, total: -1250),
    BalanceEntry(
        userId: 'user-2',
        displayName: 'Sam',
        paid: 2500,
        owed: 1250,
        total: 1250),
  ],
  reimbursements: [
    ReimbursementSuggestion(
      fromUserId: _meId,
      fromDisplayName: 'Me',
      toUserId: 'user-2',
      toDisplayName: 'Sam',
      amount: 1250,
    ),
  ],
);

final _groceries = ItemList(
  id: 'list-1',
  groupId: _groupId,
  name: 'Groceries',
  type: 'shopping',
  createdAt: _created,
  updatedAt: _created,
);

class _FakeChoreRepository implements ChoreRepository {
  final completed = <String>[];
  Stream<List<CurrentChore>> Function() rows = () => const Stream.empty();

  @override
  Stream<List<CurrentChore>> watchCurrentChores(String groupId) => rows();

  @override
  String resolveId(String id) => id;

  @override
  Future<void> readSubtasks(Chore chore) async {}

  final undone = <String>[];

  @override
  Future<void> completeOfflineFirst(String choreId,
      {String? groupId, String? doneBy}) async {
    completed.add(choreId);
  }

  @override
  Future<void> undoOfflineFirst(String choreId,
      {String? groupId, String? turnId, String? me}) async {
    undone.add(choreId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// How far away the server is for the fakes below; zero unless a test
/// measures waiting.
var _latency = Duration.zero;

Future<void> _roundTrip() async {
  if (_latency > Duration.zero) await Future<void>.delayed(_latency);
}

class _FakeFinanceRepository implements FinanceRepository {
  _FakeFinanceRepository({this.service});

  final _FakeFinanceService? service;
  final recorded = <CreateSettlementRequest>[];

  @override
  Future<Settlement> recordSettlementOfflineFirst({
    required String groupId,
    required CreateSettlementRequest req,
    required String createdBy,
  }) async {
    recorded.add(req);
    return Settlement(
      id: 'local-1',
      groupId: groupId,
      fromUserId: req.fromUserId,
      toUserId: req.toUserId,
      amount: req.amount,
      status: SettlementStatus.pending,
      createdBy: createdBy,
      createdAt: DateTime.now(),
    );
  }

  final refreshed = <String>[];

  @override
  Future<int> refreshGroup(String groupId,
      {int limit = 50, int offset = 0}) async {
    await _roundTrip();
    refreshed.add(groupId);
    return 0;
  }

  /// The real one writes the answer to the device and queues it; the server
  /// ([service]) hears of it on the next drain, which this fake starts
  /// without waiting for it.
  @override
  Future<Settlement> respondToSettlementOfflineFirst(
    String groupId,
    String settlementId, {
    required bool approve,
  }) async {
    unawaited(service!.confirmSettlement(settlementId));
    return _samPaidMe;
  }

  final loadedSettlements = <String>[];

  @override
  Future<List<Settlement>> loadSettlements(String groupId) async {
    await _roundTrip();
    loadedSettlements.add(groupId);
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFinanceService implements FinanceService {
  final confirmed = <String>[];

  @override
  Future<Settlement> confirmSettlement(String settlementId,
      {String? idempotencyKey}) async {
    await _roundTrip();
    confirmed.add(settlementId);
    return _samPaidMe;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Sam says they paid the caller 20.00; the caller has to confirm it.
final _samPaidMe = Settlement(
  id: 's-2',
  groupId: _groupId,
  fromUserId: 'user-2',
  toUserId: _meId,
  amount: 2000,
  status: SettlementStatus.pending,
  createdBy: 'user-2',
  createdAt: _created,
);

Future<void> _pump(
  WidgetTester tester, {
  List<CurrentChore> chores = const [],
  FinanceSummary finance =
      const FinanceSummary(balances: [], reimbursements: []),
  List<ItemList> lists = const [],
  Map<String, ListCounts> counts = const {},
  List<Settlement> settlements = const [],
  List<TodayMeal> meals = const [],
  _FakeChoreRepository? choreRepo,
  _FakeFinanceRepository? financeRepo,
  _FakeFinanceService? financeService,
  List<GroupMemberProfile>? roster,
  Size surface = const Size(800, 1400),
  Stream<List<CurrentChore>>? choreStream,
  bool reduceMotion = false,
}) async {
  await tester.binding.setSurfaceSize(surface);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        cachedCurrentChoresByGroupProvider(_groupId)
            .overrideWith((ref) => choreStream ?? Stream.value(chores)),
        cachedFinanceSummaryByGroupProvider(_groupId)
            .overrideWith((ref) => Stream.value(finance)),
        cachedListsByGroupProvider(_groupId)
            .overrideWith((ref) => Stream.value(lists)),
        listItemCountsProvider(_groupId)
            .overrideWith((ref) => Stream.value(counts)),
        cachedSettlementsByGroupProvider(_groupId)
            .overrideWith((ref) => Stream.value(settlements)),
        todayMealPlansProvider(_groupId).overrideWith((ref) async => meals),
        pinwallPostsByGroupProvider(_groupId)
            .overrideWith((ref) => Stream.value(const <PinwallPost>[])),
        cachedGroupsProvider.overrideWith(
          (ref) async => [
            Group(
              id: _groupId,
              name: 'Flat 3B',
              currency: 'EUR',
              createdAt: _created,
              updatedAt: _created,
            ),
          ],
        ),
        choreRepositoryProvider
            .overrideWith((ref) async => choreRepo ?? _FakeChoreRepository()),
        financeRepositoryProvider.overrideWith(
            (ref) async => financeRepo ?? _FakeFinanceRepository()),
        financeServiceProviderAsync.overrideWith(
            (ref) async => financeService ?? _FakeFinanceService()),
        if (roster != null)
          boardMembersProvider(_groupId).overrideWith((ref) async => roster),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data:
              MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: Scaffold(
          // Home's layout: a toolbar, then the card first in a padded list.
          appBar: const PreferredSize(
            preferredSize: Size.fromHeight(kToolbarHeight),
            child: SizedBox(height: kToolbarHeight),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [NeedsYouSection(groupId: _groupId, me: _me)],
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Needs you follows the time of day (plans/067); these tests read it at
/// midday, where it shows tonight's meal and today's chores only.
void testWidgets(String description, WidgetTesterCallback callback) {
  ft.testWidgets(description, (tester) {
    final now = DateTime.now();
    return withClock(
      Clock(() => DateTime(now.year, now.month, now.day, 12)),
      () => callback(tester),
    );
  });
}

final _marked = find.byType(MarkedWords);

final _two = [
  GroupMemberProfile(
    userId: _meId,
    displayName: 'Me',
    role: 'member',
  ),
  GroupMemberProfile(
    userId: 'user-2',
    displayName: 'Sam',
    role: 'member',
  ),
];

Finder _rows(String kind) => find.byWidgetPredicate((w) {
      final key = w.key;
      return key is ValueKey<String> &&
          key.value.startsWith('needs-you-$kind:');
    });

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  // Skipped offline (or within the sync session): the turn is no longer the
  // caller's, so Needs you drops it like the Chores badge does, and offers
  // no Done that would complete the next person's turn.
  testWidgets('a chore the caller just skipped is not on them', (tester) async {
    await _pump(tester, chores: [
      _chore('c1', 'Take out bins', daysLate: 1, status: 'skipped'),
      _chore('c2', 'Vacuum'),
    ]);

    expect(find.text('Take out bins'), findsNothing);
    expect(find.text('Vacuum'), findsOneWidget);
  });

  testWidgets('shows what is on the caller, then what the house has open',
      (tester) async {
    await _pump(
      tester,
      chores: [
        _chore('c1', 'Take out bins', daysLate: 2),
        _chore('c2', 'Vacuum'),
        _chore('c3', 'Clean bathroom', mine: false, daysLate: 1),
      ],
      finance: _iOweSam,
      lists: [_groceries],
      counts: {'list-1': (open: 3, total: 5, touched: null)},
      meals: [
        (
          plan: MealPlan(
            id: 'meal-1',
            groupId: _groupId,
            date: _today(0),
            slot: 'dinner',
            entry: RecipeMeal('recipe-1'),
            servings: 2,
            createdAt: _created,
            updatedAt: _created,
          ),
          recipe: null,
        ),
      ],
    );

    expect(find.text('Needs you'), findsOneWidget);
    expect(find.text('Take out bins'), findsOneWidget);
    expect(find.text('Vacuum'), findsOneWidget);
    // Neither has been done before; how late one is stays unsaid.
    expect(find.text('Due today'), findsNWidgets(2));
    expect(find.textContaining('overdue'), findsNothing);
    // A flatmate's turn is not on the caller.
    expect(find.text('Clean bathroom'), findsNothing);
    expect(find.text('Sam'), findsOneWidget);
    expect(find.text('You owe €12.50'), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('3 items left'), findsOneWidget);
    expect(find.text('Tonight'), findsOneWidget);
    expect(find.text('All caught up'), findsNothing);
    expect(find.text('Not set up yet'), findsNothing);
    // With things on the caller the count tiles would only repeat the rows.
    expect(find.text('You owe'), findsNothing);
    expect(find.text('items left'), findsNothing);
  });

  testWidgets('caps the card at five rows and chores at three', (tester) async {
    await _pump(
      tester,
      chores: [
        for (var i = 0; i < 6; i++) _chore('c$i', 'Chore $i', daysLate: i + 1),
      ],
      finance: _iOweSam,
      lists: [_groceries],
      counts: {'list-1': (open: 3, total: 5, touched: null)},
    );

    expect(_rows('chore'), findsNWidgets(3));
    expect(_rows('money'), findsOneWidget);
    expect(_rows('list'), findsOneWidget);
    // Oldest first.
    expect(find.text('Chore 5'), findsOneWidget);
    expect(find.text('Chore 0'), findsNothing);
  });

  testWidgets('"All caught up" when the house is in use but nothing is on you',
      (tester) async {
    await _pump(
      tester,
      chores: [_chore('c1', 'Clean bathroom', mine: false, daysLate: 1)],
      lists: [_groceries],
      counts: {'list-1': (open: 3, total: 5, touched: null)},
    );

    expect(find.text('All caught up'), findsOneWidget);
    expect(find.text('Not set up yet'), findsNothing);
    // The house's open list still shows under it.
    expect(find.text('Groceries'), findsOneWidget);
  });

  testWidgets('a household with nothing in it is asked what it needs',
      (tester) async {
    await _pump(tester, lists: [_groceries]);

    // Never a blank Home, nor a card of zeros.
    expect(find.text('What do you need?'), findsOneWidget);
    expect(find.text('Milk'), findsOneWidget);
    expect(find.text('Add to a list'), findsOneWidget);
    expect(find.text('Needs you'), findsNothing);
    expect(find.text('Not set up yet'), findsNothing);
    expect(find.text('All caught up'), findsNothing);
    expect(find.text('Lists are empty'), findsNothing);
  });

  testWidgets('a payment already waiting for confirmation is not asked again',
      (tester) async {
    await _pump(
      tester,
      finance: _iOweSam,
      settlements: [
        Settlement(
          id: 's-1',
          groupId: _groupId,
          fromUserId: _meId,
          toUserId: 'user-2',
          amount: 1250,
          status: SettlementStatus.pending,
          createdBy: _meId,
          createdAt: _created,
        ),
      ],
    );

    expect(_rows('money'), findsNothing);
    expect(find.text('All caught up'), findsOneWidget);
  });

  testWidgets(
      'Home asks the server for settlements, so a payment to confirm '
      'shows without a visit to Money', (tester) async {
    final repo = _FakeFinanceRepository();
    await _pump(tester, financeRepo: repo);

    expect(repo.loadedSettlements, [_groupId]);
  });

  testWidgets('a payment someone says they made asks the caller to confirm it',
      (tester) async {
    final service = _FakeFinanceService();
    final repo = _FakeFinanceRepository(service: service);
    await _pump(
      tester,
      finance: _iOweSam,
      settlements: [_samPaidMe],
      financeService: service,
      financeRepo: repo,
    );

    expect(_rows('confirm'), findsOneWidget);
    expect(find.text('Sam paid you €20.00'), findsOneWidget);

    await tester.tap(find.text('Confirm'));
    await _settle(tester);

    expect(service.confirmed, ['s-2']);
    expect(find.text('Confirmed: Sam paid you €20.00'), findsOneWidget);
  });

  // Sam left before confirming a payment the caller recorded as received.
  // The server lets the receiver confirm it in Sam's place, so Home asks.
  testWidgets(
      'a payment the caller recorded from someone who has since left asks '
      'the caller to confirm it', (tester) async {
    final service = _FakeFinanceService();
    final repo = _FakeFinanceRepository(service: service);
    await _pump(
      tester,
      finance: _iOweSam,
      settlements: [
        Settlement(
          id: 's-3',
          groupId: _groupId,
          fromUserId: 'user-2',
          toUserId: _meId,
          amount: 2000,
          status: SettlementStatus.pending,
          createdBy: _meId,
          createdAt: _created,
        ),
      ],
      roster: [
        const GroupMemberProfile(
            userId: _meId, displayName: 'Me', role: 'member'),
        GroupMemberProfile(
            userId: 'user-2',
            displayName: 'Sam',
            role: 'member',
            leftAt: _created),
      ],
      financeService: service,
      financeRepo: repo,
    );

    expect(_rows('confirm'), findsOneWidget);
    expect(find.text('Sam paid you €20.00'), findsOneWidget);
  });

  testWidgets(
      'confirming a payment says so at once, with the server a second away',
      (tester) async {
    final service = _FakeFinanceService();
    final repo = _FakeFinanceRepository(service: service);
    await _pump(
      tester,
      finance: _iOweSam,
      settlements: [_samPaidMe],
      financeService: service,
      financeRepo: repo,
    );
    _latency = const Duration(milliseconds: 1008);
    addTearDown(() => _latency = Duration.zero);

    await tester.tap(find.text('Confirm'));
    final toastMs = await pumpUntil(
        tester,
        () =>
            find.text('Confirmed: Sam paid you €20.00').evaluate().isNotEmpty);
    // ignore: avoid_print
    print('P1 confirm payment: confirmation $toastMs ms');

    expect(service.confirmed, isEmpty);
    expect(toastMs, lessThanOrEqualTo(16));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Done completes the chore through the offline-first repository',
      (tester) async {
    final repo = _FakeChoreRepository();
    await _pump(
      tester,
      chores: [_chore('c1', 'Take out bins', daysLate: 1)],
      choreRepo: repo,
    );

    await tester.tap(find.text('Done'));
    await _settle(tester);

    expect(repo.completed, ['c1']);
    expect(find.text('Take out bins done'), findsOneWidget);
  });

  /// Two of the reader's chores on the card, in a household of two; the
  /// device's own copy says a chore is done only when [done] is asked to.
  Future<({_FakeChoreRepository repo, void Function(String id) done})>
      twoChores(WidgetTester tester, {bool reduceMotion = false}) async {
    final repo = _FakeChoreRepository();
    final rows = StreamController<List<CurrentChore>>.broadcast();
    addTearDown(rows.close);
    final two = [
      _chore('c1', 'Take out bins', daysLate: 2),
      _chore('c2', 'Vacuum', daysLate: 1),
    ];
    repo.rows = () => Stream.value(two);
    await _pump(tester, chores: two, choreStream: Stream.multi((to) {
      to.add(two);
      to.addStream(rows.stream);
    }), choreRepo: repo, roster: _two, reduceMotion: reduceMotion);
    return (
      repo: repo,
      done: (String id) => rows.add([
            for (final c in two)
              if (c.chore.id != id) c,
          ]),
    );
  }

  testWidgets(
      'a chore done here is crossed off where it stands and leaves once '
      'nothing has been pressed for a moment', (tester) async {
    final (:repo, :done) = await twoChores(tester);
    final before = tester.getTopLeft(find.text('Vacuum'));

    await tester.tap(find.text('Done').first);
    done('c1');
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(find.text('Vacuum')), before,
          reason: 'nothing slides under the finger after ${i + 1}00 ms');
    }
    final name = tester.widget<MarkedWords>(
        find.ancestor(of: find.text('Take out bins'), matching: _marked));
    expect(name.crossed, isTrue);
    // A second press where the button was is not a second time.
    expect(find.text('Done').hitTestable(), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 200));
    await _settle(tester);
    expect(_rows('chore'), findsOneWidget);
    expect(repo.completed, ['c1']);
  });

  testWidgets('taken back, the same row stands there as before',
      (tester) async {
    final (:repo, :done) = await twoChores(tester);
    await tester.tap(find.text('Done').first);
    await _settle(tester);
    await _settle(tester);
    await tester.tap(find.text('Undo'));
    await _settle(tester);
    expect(repo.undone, ['c1']);
    final name = tester.widget<MarkedWords>(
        find.ancestor(of: find.text('Take out bins'), matching: _marked));
    expect(name.crossed, isFalse);
    await tester.pump(const Duration(seconds: 1));
    await _settle(tester);
    expect(_rows('chore'), findsNWidgets(2));
  });

  testWidgets('a chore opens its turn, and Done there crosses it off here',
      (tester) async {
    final (:repo, done: _) = await twoChores(tester);
    await tester.tap(find.text('Take out bins'));
    await _settle(tester);
    expect(find.byType(ChoreTurnSheet), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(ChoreTurnSheet),
        matching: find.text(AppLocalizationsEn().choreDetailMarkDone)));
    await _settle(tester);
    expect(find.byType(ChoreTurnSheet), findsNothing);
    expect(repo.completed, ['c1']);
    expect(
        tester
            .widget<MarkedWords>(find.ancestor(
                of: find.text('Take out bins'), matching: _marked))
            .crossed,
        isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Settle confirms, then queues the settlement', (tester) async {
    final repo = _FakeFinanceRepository();
    await _pump(tester, finance: _iOweSam, financeRepo: repo);

    await tester.tap(find.text('Settle'));
    await _settle(tester);
    expect(find.text('You pay Sam'), findsOneWidget);
    expect(find.text('€12.50'), findsWidgets);

    await tester.tap(find.text('Confirm'));
    await _settle(tester);

    expect(repo.recorded, hasLength(1));
    expect(repo.recorded.single.fromUserId, _meId);
    expect(repo.recorded.single.toUserId, 'user-2');
    expect(repo.recorded.single.amount, 1250);
  });

  testWidgets(
      'on a 360x800 phone the caller\'s chore, balance and lists are '
      'above the fold', (tester) async {
    await _pump(
      tester,
      surface: const Size(360, 800),
      chores: [_chore('c1', 'Take out bins', daysLate: 1)],
      finance: _iOweSam,
      lists: [_groceries],
      counts: {'list-1': (open: 14, total: 20, touched: null)},
    );

    // Leave room for the bottom navigation bar.
    const fold = 800 - 80;
    for (final text in ['Take out bins', 'You owe €12.50', '14 items left']) {
      expect(tester.getBottomLeft(find.text(text)).dy, lessThan(fold),
          reason: '"$text" should be visible without scrolling');
    }
  });

  group('someone who just joined', () {
    // A joiner holds the member role; the household's creator is its admin.
    const joiner = [
      GroupMemberProfile(userId: _meId, displayName: 'Me', role: 'member'),
      GroupMemberProfile(userId: 'creator', displayName: 'Sam', role: 'admin'),
    ];

    testWidgets(
        '"Nothing on you yet", then what the house has open; never a '
        "housemate's chore", (tester) async {
      await _pump(
        tester,
        roster: joiner,
        chores: [
          _chore('c1', 'Clean bathroom', mine: false, daysLate: 1),
          _chore('c2', 'Water plants', mine: false),
          _chore('c3', 'Vacuum', mine: false, daysLate: 2),
          // Not due yet: not something the house is behind on.
          _chore('c4', 'Defrost freezer', mine: false, daysLate: -3),
        ],
        lists: [_groceries],
        counts: {'list-1': (open: 3, total: 5, touched: null)},
      );

      expect(find.text('Nothing on you yet'), findsOneWidget);
      expect(find.text("Here's what the house is working on."), findsOneWidget);
      expect(find.text('All caught up'), findsNothing);
      // Someone else's turn is nothing a newcomer can act on, and an
      // overdue one reads as who is behind: those stay on the Chores tab.
      expect(_rows('house-chore'), findsNothing);
      expect(find.text('Vacuum'), findsNothing);
      expect(find.text('Clean bathroom'), findsNothing);
      expect(find.textContaining('Not your turn'), findsNothing);
      expect(find.text('Done'), findsNothing);
      // The house's open list still shows.
      expect(find.text('Groceries'), findsOneWidget);
      // No count tiles of zeros under them.
      expect(find.text('items left'), findsNothing);
    });

    testWidgets('with nothing open in the house, no line promising more',
        (tester) async {
      await _pump(
        tester,
        roster: joiner,
        chores: [_chore('c1', 'Clean bathroom', mine: false, daysLate: 1)],
      );

      expect(find.text('Nothing on you yet'), findsOneWidget);
      expect(find.text("Here's what the house is working on."), findsNothing);
      expect(find.text('Clean bathroom'), findsNothing);
    });

    testWidgets('once something is on them, the usual rows', (tester) async {
      await _pump(
        tester,
        roster: joiner,
        chores: [
          _chore('c1', 'Take out bins'),
          _chore('c2', 'Clean bathroom', mine: false, daysLate: 1),
        ],
      );

      expect(find.text('Nothing on you yet'), findsNothing);
      expect(find.text('Take out bins'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(_rows('house-chore'), findsNothing);
    });

    testWidgets("the household's creator with nothing on them is caught up",
        (tester) async {
      await _pump(
        tester,
        roster: const [
          GroupMemberProfile(userId: _meId, displayName: 'Me', role: 'admin'),
        ],
        chores: [_chore('c1', 'Clean bathroom', mine: false, daysLate: 1)],
      );

      expect(find.text('Nothing on you yet'), findsNothing);
      expect(find.text('All caught up'), findsOneWidget);
    });

    testWidgets('a household with nothing in it asks them the same',
        (tester) async {
      await _pump(tester, roster: joiner);

      expect(find.text('What do you need?'), findsOneWidget);
      // No shopping list yet: nothing for a staple to go on.
      expect(find.text('Milk'), findsNothing);
      expect(find.text('Needs you'), findsNothing);
      expect(find.text('Nothing on you yet'), findsNothing);
    });
  });

  group('a row that is dealt with', () {
    double cardHeight(WidgetTester tester) =>
        tester.getSize(find.byType(AppCard)).height;

    Future<(double, double, double)> heights(WidgetTester tester,
        {required bool reduceMotion}) async {
      final chores = StreamController<List<CurrentChore>>();
      addTearDown(chores.close);
      final two = [
        _chore('c1', 'Take out bins', daysLate: 1),
        _chore('c2', 'Vacuum', daysLate: 1),
      ];
      chores.add(two);
      await _pump(tester,
          chores: two, choreStream: chores.stream, reduceMotion: reduceMotion);
      final before = cardHeight(tester);

      chores.add([two.last]);
      // One frame delivers the new list, the next builds it and starts the fold.
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final during = cardHeight(tester);
      await _settle(tester);
      return (before, during, cardHeight(tester));
    }

    testWidgets('folds the card shut instead of jumping', (tester) async {
      final (before, during, after) =
          await heights(tester, reduceMotion: false);
      expect(after, lessThan(before));
      expect(during, lessThan(before));
      expect(during, greaterThan(after));
    });

    testWidgets('with reduced motion the card is its new size at once',
        (tester) async {
      final (before, during, after) = await heights(tester, reduceMotion: true);
      expect(after, lessThan(before));
      expect(during, after);
    });
  });
}
