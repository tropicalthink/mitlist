// Home follows the day (plans/067 H1, H2): in the evening Needs you also
// shows the reader's chores due tomorrow, after dinner tomorrow's meal, and
// any day a repeating bill due within three days.

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/calendar_models.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/calendar_provider.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/home_day_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/widgets/hub/needs_you_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _meId = 'user-1';
final _created = DateTime.utc(2026, 1, 1);

/// A Wednesday.
final _day = DateTime(2027, 3, 3);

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

CurrentChore _chore(String id, String name, DateTime due) => CurrentChore(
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
        userId: _meId,
        dueDate: due,
        status: 'pending',
        assignedAt: _created,
        completedAt: null,
      ),
      dueStatus: 'due',
      assignedToMe: true,
    );

TodayMeal _meal(String id, DateTime day, String title) => (
      plan: MealPlan(
        id: id,
        groupId: _groupId,
        date: day,
        slot: 'dinner',
        entry: RecipeMeal('recipe-$id'),
        servings: 2,
        createdAt: _created,
        updatedAt: _created,
      ),
      recipe: Recipe.fromJson({
        'id': 'recipe-$id',
        'title': title,
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      }),
    );

RecurringExpense _bill(String id, String name, DateTime due) =>
    RecurringExpense.fromJson({
      'id': id,
      'group_id': _groupId,
      'payer_id': 'user-2',
      'amount': 120000,
      'description': name,
      'category': 'rent',
      'currency': 'EUR',
      'frequency': 'monthly',
      'next_due': due.toUtc().toIso8601String(),
      'is_active': true,
      'created_at': _created.toIso8601String(),
    });

class _NoFinanceRepository implements FinanceRepository {
  @override
  Future<List<Settlement>> loadSettlements(String groupId) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The time the card sees; tests move it.
late DateTime _now;

Future<void> _pump(
  WidgetTester tester, {
  List<CurrentChore> chores = const [],
  List<TodayMeal> today = const [],
  List<TodayMeal> tomorrow = const [],
  List<RecurringExpense> bills = const [],
  List<GroupMemberProfile> members = const [],
  List<CalendarEvent> calendar = const [],
  Locale? locale,
  double width = 800,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final tomorrowKey = DateFormat('yyyy-MM-dd')
      .format(DateTime(_day.year, _day.month, _day.day + 1));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        cachedCurrentChoresByGroupProvider(_groupId)
            .overrideWith((ref) => Stream.value(chores)),
        cachedFinanceSummaryByGroupProvider(_groupId).overrideWith((ref) =>
            Stream.value(
                const FinanceSummary(balances: [], reimbursements: []))),
        cachedListsByGroupProvider(_groupId)
            .overrideWith((ref) => Stream.value(const <ItemList>[])),
        listItemCountsProvider(_groupId).overrideWith(
            (ref) => Stream.value(const <String, ({int open, int total})>{})),
        cachedSettlementsByGroupProvider(_groupId)
            .overrideWith((ref) => Stream.value(const <Settlement>[])),
        todayMealPlansProvider(_groupId).overrideWith((ref) async => today),
        mealsOnDayProvider((groupId: _groupId, day: tomorrowKey))
            .overrideWith((ref) async => tomorrow),
        homeRecurringExpensesProvider(_groupId)
            .overrideWith((ref) async => bills),
        boardMembersProvider(_groupId).overrideWith((ref) async => members),
        calendarEventsProvider.overrideWith((ref, range) async => calendar),
        pinwallPostsByGroupProvider(_groupId)
            .overrideWith((ref) => Stream.value(const <PinwallPost>[])),
        cachedGroupsProvider.overrideWith((ref) async => [
              Group(
                id: _groupId,
                name: 'Flat 3B',
                currency: 'EUR',
                createdAt: _created,
                updatedAt: _created,
              ),
            ]),
        financeRepositoryProvider
            .overrideWith((ref) async => _NoFinanceRepository()),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [NeedsYouSection(groupId: _groupId, me: _me)],
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void _at(String description, int hour, int minute,
    Future<void> Function(WidgetTester tester) body) {
  testWidgets(description, (tester) async {
    _now = DateTime(_day.year, _day.month, _day.day, hour, minute);
    await withClock(Clock(() => _now), () => body(tester));
  });
}

GroupMemberProfile _member(String id, String name) =>
    GroupMemberProfile(userId: id, displayName: name, role: 'member');

/// [userId] busy in their shared calendar from [from] to [until] today.
CalendarEvent _busy(String userId, int from, int until) => CalendarEvent(
      id: 'busy-$userId',
      type: CalendarEventType.externalEvent,
      title: '',
      date: _day,
      groupId: _groupId,
      external: CalendarExternalEvent(
        userId: userId,
        startsAt: DateTime(_day.year, _day.month, _day.day, from).toUtc(),
        endsAt: DateTime(_day.year, _day.month, _day.day, until).toUtc(),
        allDay: false,
        busyOnly: true,
        free: false,
      ),
    );

DateTime _plusDays(int days) =>
    DateTime(_day.year, _day.month, _day.day + days);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final bins = _chore('c1', 'Bins', _plusDays(1));

  _at('in the evening my chore due tomorrow is on Home', 19, 0, (t) async {
    await _pump(t, chores: [bins]);
    expect(find.text('Bins'), findsOneWidget);
    expect(find.text('Due tomorrow'), findsOneWidget);
    // Nothing is on me today, and the evening still says so.
    expect(find.text('All caught up'), findsOneWidget);
  });

  _at('in the morning tomorrow\'s chore waits', 10, 0, (t) async {
    await _pump(t, chores: [bins]);
    expect(find.text('Bins'), findsNothing);
  });

  _at('Home that stays open turns to tomorrow at six', 17, 59, (t) async {
    await _pump(t, chores: [bins]);
    expect(find.text('Bins'), findsNothing);
    _now = DateTime(_day.year, _day.month, _day.day, 18, 0, 1);
    await t.pump(const Duration(minutes: 1));
    expect(find.text('Bins'), findsOneWidget);
  });

  final pasta = _meal('m1', _day, 'Pasta');
  final lasagne = _meal('m2', _plusDays(1), 'Lasagne');

  _at('before dinner the meal row is tonight\'s', 18, 30, (t) async {
    await _pump(t, today: [pasta], tomorrow: [lasagne]);
    expect(find.text('Pasta'), findsOneWidget);
    expect(find.text('Tonight'), findsOneWidget);
    expect(find.text('Lasagne'), findsNothing);
  });

  _at('after dinner the meal row is tomorrow\'s', 20, 30, (t) async {
    await _pump(t, today: [pasta], tomorrow: [lasagne]);
    expect(find.text('Lasagne'), findsOneWidget);
    expect(find.text('Tomorrow'), findsOneWidget);
    expect(find.text('Pasta'), findsNothing);
  });

  final house = [
    _member(_meId, 'Me Test'),
    _member('jonas', 'Jonas Weber'),
    _member('lea', 'Lea'),
    _member('tom', 'Tom'),
  ];

  _at('the meal row says who is home tonight, as the planner does', 17, 0,
      (t) async {
    await _pump(t,
        today: [pasta],
        members: house,
        calendar: [_busy('jonas', 17, 23), _busy('lea', 7, 9)]);
    expect(find.text('Tonight · 3 of 4 home · Jonas away'), findsOneWidget);
  });

  // The test font is about twice as wide as Inter: this is a 200 % text
  // check as much as a German one.
  _at('in German on a 360 phone the away names are not cut off', 17, 0,
      (t) async {
    await _pump(t,
        today: [pasta],
        members: house,
        calendar: [_busy('jonas', 17, 23)],
        locale: const Locale('de'),
        width: 360);
    final line = find.textContaining('Jonas');
    expect(line, findsOneWidget);
    expect(t.renderObject<RenderParagraph>(line).didExceedMaxLines, isFalse);
  });

  _at('a house where everyone is home, or nobody shares, says only tonight', 17,
      0, (t) async {
    await _pump(t,
        today: [pasta], members: house, calendar: [_busy('lea', 7, 9)]);
    expect(find.text('Tonight'), findsOneWidget);
  });

  _at('a house of 40 says how many are home, not who', 17, 0, (t) async {
    await _pump(t, today: [
      pasta
    ], members: [
      for (var i = 0; i < 40; i++) _member('m$i', 'Member $i'),
    ], calendar: [
      _busy('m1', 17, 23),
      _busy('m2', 17, 23),
      _busy('m3', 16, 22),
    ]);
    expect(find.text('Tonight · 37 of 40 home'), findsOneWidget);
  });

  _at('a repeating bill due within three days is on Home', 9, 0, (t) async {
    await _pump(t, bills: [
      _bill('r1', 'Rent', _plusDays(2)),
      _bill('r2', 'Internet', _plusDays(6)),
    ]);
    expect(find.text('Rent'), findsOneWidget);
    expect(find.text('Bill'), findsOneWidget);
    expect(find.text('€1,200.00 · due Friday'), findsOneWidget);
    expect(find.text('Internet'), findsNothing);
  });

  _at('a bill due today says so', 9, 0, (t) async {
    await _pump(t, bills: [_bill('r1', 'Rent', _day)]);
    expect(find.text('€1,200.00 · due today'), findsOneWidget);
  });
}
