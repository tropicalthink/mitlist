import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/weekly_summary_models.dart';
import 'package:mitlist/providers/weekly_summary_provider.dart';
import 'package:mitlist/screens/you/weekly_summary_screen.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';

WeeklySummary _summary({
  int total = 47,
  int previous = 40,
  int mine = 12,
  int minePrevious = 9,
  List<WeeklyCategoryCount>? categories,
  List<WeeklyDayCount>? days,
  int activeMembers = 3,
  int memberCount = 4,
  WeekStory? story,
}) {
  final start = DateTime(2026, 8, 19);
  return WeeklySummary(
    groupId: _groupId,
    periodStart: start,
    periodEnd: DateTime(2026, 8, 26),
    total: total,
    previous: previous,
    mine: mine,
    minePrevious: minePrevious,
    categories: categories ??
        const [
          WeeklyCategoryCount(
              category: 'lists', count: 21, previous: 17, mine: 8),
          WeeklyCategoryCount(
              category: 'expenses', count: 8, previous: 10, mine: 2),
          WeeklyCategoryCount(
              category: 'chores', count: 11, previous: 5, mine: 2),
          WeeklyCategoryCount(
              category: 'meals', count: 5, previous: 5, mine: 0),
          WeeklyCategoryCount(
              category: 'recipes', count: 2, previous: 3, mine: 0),
        ],
    days: days ??
        List.generate(
          7,
          (i) => WeeklyDayCount(
              date: start.add(Duration(days: i)), count: i == 3 ? 0 : i + 2),
        ),
    activeMembers: activeMembers,
    memberCount: memberCount,
    story: story,
  );
}

Future<void> _pump(WidgetTester tester, WeeklySummary summary) async {
  await tester.binding.setSurfaceSize(const Size(900, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        weeklySummaryProvider(_groupId).overrideWith((ref) async => summary),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('en'),
        home: WeeklySummaryScreen(groupId: _groupId),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// A Monday morning.
final _monday = DateTime(2027, 3, 1, 9);

Future<void> _pumpOnMonday(WidgetTester tester, WeeklySummary summary) =>
    withClock(Clock.fixed(_monday), () => _pump(tester, summary));

void main() {
  testWidgets('tells the week: what got done, then what is coming',
      (tester) async {
    await _pumpOnMonday(
      tester,
      _summary(
        story: WeekStory(
          choresDone: 6,
          itemsBought: 14,
          mealsAhead: 4,
          choresAhead: 1,
          billsAhead: [
            WeekBill(name: 'Internet', due: DateTime(2027, 3, 1)),
            WeekBill(name: 'Rent', due: DateTime(2027, 3, 5)),
          ],
        ),
      ),
    );

    expect(find.text('Week in review'), findsOneWidget);
    expect(find.text('Last week'), findsOneWidget);
    expect(find.text('6 chores done'), findsOneWidget);
    expect(find.text('14 things bought'), findsOneWidget);
    expect(find.text('This week'), findsOneWidget);
    expect(find.text('Internet due today'), findsOneWidget);
    expect(find.text('Rent due Friday'), findsOneWidget);
    expect(find.text('1 chore due'), findsOneWidget);
    expect(find.text('4 meals planned'), findsOneWidget);
    // Things, never "activities", totals, percentages or streaks.
    expect(find.textContaining('activit'), findsNothing);
    expect(find.textContaining('%'), findsNothing);
    expect(find.text('47'), findsNothing);
    expect(find.text('You are on a roll'), findsNothing);
  });

  testWidgets('a week with nothing coming says so, quietly', (tester) async {
    await _pumpOnMonday(
        tester, _summary(story: const WeekStory(choresDone: 2)));

    expect(find.text('2 chores done'), findsOneWidget);
    expect(find.text('Nothing planned yet.'), findsOneWidget);
  });

  testWidgets('an older server: the chores done from its counts',
      (tester) async {
    await _pumpOnMonday(tester, _summary());

    expect(find.text('11 chores done'), findsOneWidget);
    expect(find.text('Nothing planned yet.'), findsOneWidget);
    expect(find.textContaining('activit'), findsNothing);
  });

  testWidgets('renders an empty state when the week had no activity',
      (tester) async {
    await _pump(
        tester,
        _summary(
          total: 0,
          previous: 0,
          mine: 0,
          minePrevious: 0,
          categories: const [
            WeeklyCategoryCount(
                category: 'lists', count: 0, previous: 0, mine: 0),
          ],
          days: List.generate(
            7,
            (i) => WeeklyDayCount(date: DateTime(2026, 8, 19 + i), count: 0),
          ),
          activeMembers: 0,
        ));

    expect(find.text('A quiet week'), findsOneWidget);
    expect(find.text('Last week'), findsNothing);
  });

  testWidgets('shows a failure state with a retry when the load fails',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          weeklySummaryProvider(_groupId)
              .overrideWith((ref) async => throw Exception('offline')),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: WeeklySummaryScreen(groupId: _groupId),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("Couldn't load your week"), findsOneWidget);
    // AppButton uppercases its label.
    expect(find.text('Retry'), findsOneWidget);
  });
}
