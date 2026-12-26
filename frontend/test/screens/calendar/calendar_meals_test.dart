import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/calendar_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/providers/calendar_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show sseServiceProvider;
import 'package:mitlist/providers/presence_provider.dart'
    show boardMembersProvider;
import 'package:mitlist/screens/calendar/calendar_screen.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

// plans/064 B: the calendar leads into the meal plan instead of being a
// dead end for meals.

const _groupId = '11111111-1111-1111-1111-111111111111';
final _ymd = DateFormat('yyyy-MM-dd');

class _QuietSse extends SseService {
  @override
  Future<void> connect(String groupId) async {}
  @override
  Stream<SseEvent> get events => const Stream.empty();
}

DateTime get _today {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

CalendarEvent _meal({String title = 'Lasagne', String slot = 'dinner'}) =>
    CalendarEvent(
      id: 'meal_1',
      type: CalendarEventType.mealPlan,
      title: title,
      date: _today,
      groupId: _groupId,
      mealPlan: CalendarMealPlan(
          mealPlanId: 'm1', slot: slot, entry: RecipeMeal('r1'), servings: 4),
    );

final _chore = CalendarEvent(
  id: 'chore_1',
  type: CalendarEventType.chore,
  title: 'Bins out',
  date: _today,
  groupId: _groupId,
);

Future<void> _pump(WidgetTester tester, List<CalendarEvent> events,
    {Locale? locale}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(1200, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final router = GoRouter(
    initialLocation: '/calendar',
    routes: [
      GoRoute(path: '/calendar', builder: (_, __) => const CalendarScreen()),
      GoRoute(
        path: '/meal-plan',
        name: 'mealPlan',
        builder: (_, state) => Text('meal plan '
            '${state.uri.queryParameters['date']} '
            '${state.uri.queryParameters['add']}'),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      cachedGroupsProvider.overrideWith((ref) async => [
            Group(
              id: _groupId,
              name: 'Home',
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
          ]),
      calendarEventsProvider.overrideWith((ref, range) async => events),
      sseServiceProvider.overrideWithValue(_QuietSse()),
      boardMembersProvider.overrideWith((ref, id) async => const []),
      currentUserIdProvider.overrideWith((ref) async => 'me'),
      calendarConnectionsProvider.overrideWith((ref) async => const []),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('a meal opens the meal plan on the week of its day',
      (tester) async {
    await _pump(tester, [_meal()]);
    await tester.tap(find.text('Lasagne').first);
    await _settle(tester);
    expect(find.text('meal plan ${_ymd.format(_today)} null'), findsOneWidget);
  });

  testWidgets('a meal without a title shows which meal, in German',
      (tester) async {
    await _pump(tester, [_meal(title: '')], locale: const Locale('de'));
    expect(find.text('Abendessen'), findsWidgets);
    expect(find.text('dinner'), findsNothing);
  });

  testWidgets('a day with no meal offers Plan a meal, opening the plan there',
      (tester) async {
    await _pump(tester, [_chore]);
    final planToday = find.byTooltip('Plan a meal');
    expect(planToday, findsWidgets);
    await tester.tap(planToday.first);
    await _settle(tester);
    expect(find.text('meal plan ${_ymd.format(_today)} 1'), findsOneWidget);
  });

  testWidgets('a day that has a meal does not offer another', (tester) async {
    await _pump(tester, [_meal()]);
    final rows = find.byTooltip('Plan a meal');
    // Today ends the shown week: no later day to offer.
    if (rows.evaluate().isEmpty) return;
    await tester.tap(rows.first);
    await _settle(tester);
    expect(find.text('meal plan ${_ymd.format(_today)} 1'), findsNothing);
    expect(find.textContaining('meal plan '), findsOneWidget);
  });

  testWidgets('an empty week offers Plan a meal next to Add chore',
      (tester) async {
    await _pump(tester, const []);
    await tester.tap(find.text('Plan a meal'));
    await _settle(tester);
    expect(find.text('meal plan ${_ymd.format(_today)} 1'), findsOneWidget);
  });
}
