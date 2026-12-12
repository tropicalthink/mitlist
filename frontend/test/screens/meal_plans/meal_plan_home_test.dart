import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/calendar_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/calendar_provider.dart';
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, sseServiceProvider;
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/presence_provider.dart'
    show boardMembersProvider;
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/meal_plans/meal_plan_screen.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';

import '../../support/fakes.dart';

// plans/064 E2: servings follow who is home, from the calendars the
// household shares. The taps test is the measure: taps to get a week's
// dinner servings right when two evenings have someone away.
// Run: flutter test test/screens/meal_plans/meal_plan_home_test.dart

const _groupId = '11111111-1111-1111-1111-111111111111';

final _now = DateTime.now();
final _today = DateTime(_now.year, _now.month, _now.day);
DateTime _dayAt(int day, [int hour = 0, int minute = 0]) =>
    DateTime(_today.year, _today.month, _today.day + day, hour, minute);
String _date(int day) => DateFormat('yyyy-MM-dd').format(_dayAt(day));

const _members = [
  GroupMemberProfile(userId: 'mira', displayName: 'Mira Berg', role: 'admin'),
  GroupMemberProfile(userId: 'jonas', displayName: 'Jonas', role: 'member'),
  GroupMemberProfile(userId: 'lea', displayName: 'Lea Roth', role: 'member'),
  GroupMemberProfile(userId: 'tom', displayName: 'Tom', role: 'member'),
];

CalendarEvent _busy(String userId, int day, int fromHour, int toHour) =>
    CalendarEvent(
      id: '$userId-$day-$fromHour',
      type: CalendarEventType.externalEvent,
      title: '',
      date: _dayAt(day, fromHour),
      groupId: _groupId,
      external: CalendarExternalEvent(
        userId: userId,
        startsAt: _dayAt(day, fromHour).toUtc(),
        endsAt: _dayAt(day, toHour).toUtc(),
        allDay: false,
        busyOnly: true,
        free: false,
      ),
    );

CalendarEvent _allDay(String userId, int day) {
  final d = _dayAt(day);
  return CalendarEvent(
    id: '$userId-all-$day',
    type: CalendarEventType.externalEvent,
    title: '',
    date: d,
    groupId: _groupId,
    external: CalendarExternalEvent(
      userId: userId,
      startsAt: DateTime.utc(d.year, d.month, d.day),
      endsAt: DateTime.utc(d.year, d.month, d.day + 1),
      allDay: true,
      busyOnly: true,
      free: false,
    ),
  );
}

/// Two evenings with someone away: Jonas works late tomorrow, Lea is away
/// all day in three days. Mira shares a calendar with nothing in the
/// evenings; Tom shares nothing.
final _twoEveningsAway = [
  _busy('mira', 0, 9, 17),
  _busy('jonas', 1, 16, 23),
  _allDay('lea', 3),
];

Recipe _recipe(int i) => Recipe.fromJson({
      'id': 'recipe-$i',
      'title': 'Dish $i',
      'servings': 4,
      'created_at': '2026-01-0${i + 1}T00:00:00Z',
      'updated_at': '2026-01-0${i + 1}T00:00:00Z',
    });

class _QuietSse extends SseService {
  _QuietSse() : super(FakeTokenStore());
  @override
  Stream<SseEvent> get events => const Stream.empty();
  @override
  Future<void> connect(String groupId) async {}
}

/// The server's week; every write stays queued on the device.
class _MealPlans implements MealPlanService {
  final List<Map<String, dynamic>> server;
  _MealPlans(this.server);

  @override
  Future<List<dynamic>> listMealPlansRaw(
    String groupId, {
    required String from,
    required String to,
  }) async =>
      [
        for (final p in server)
          if ((p['date'] as String).compareTo(from) >= 0 &&
              (p['date'] as String).compareTo(to) <= 0)
            p,
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

class _OfflineRecipes implements RecipeService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

class _Planner {
  final WidgetTester tester;
  final MealPlanRepository repo;
  int taps = 0;
  _Planner(this.tester, this.repo);

  Future<void> tap(Finder finder) async {
    taps++;
    await tester.tap(finder);
    await settle(tester);
  }

  /// Dinner servings per day from today, as the device now has them.
  Future<Map<int, int>> dinnerServings() async {
    final plans = await repo.load(_groupId, from: _date(0), to: _date(6));
    return {
      for (var d = 0; d < 7; d++)
        for (final p in plans)
          if (MealPlanRepository.day(p.date) == _date(d) && p.slot == 'dinner')
            d: p.servings,
    };
  }

  /// Puts one day's dinner at [want] servings the quickest way the screen
  /// offers: its one-tap suggestion, else the meal's menu and the stepper.
  Future<void> setServings(int day, int have, int want) async {
    final makeIt = find.text('Make it $want');
    if (makeIt.evaluate().isNotEmpty) {
      await tap(makeIt.first);
      return;
    }
    await tap(find.byTooltip('Options').at(day));
    await tap(find.text('Servings').last);
    for (var i = have; i != want; i += want > have ? 1 : -1) {
      await tap(
          find.byTooltip(want > have ? 'More servings' : 'Fewer servings'));
    }
    await tap(find.text('Confirm'));
  }
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<_Planner> _open(
  WidgetTester tester, {
  List<CalendarEvent> events = const [],
  List<Map<String, dynamic>> server = const [],
  Locale locale = const Locale('en'),
  Size size = const Size(1200, 4000),
  double textScale = 1,
  ThemeData? theme,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final db = AppDatabase(drift.DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(() => db.close());
  final recipeRepo = RecipeRepository(db: db, remote: _OfflineRecipes());
  await recipeRepo.cacheRecipes([for (var i = 0; i < 7; i++) _recipe(i)]);
  final repo =
      MealPlanRepository(db: db, remote: _MealPlans(server), autoSync: false);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      sseServiceProvider.overrideWithValue(_QuietSse()),
      mealPlanRepositoryProvider.overrideWith((ref) async => repo),
      recipeRepositoryProvider.overrideWith((ref) async => recipeRepo),
      calendarEventsProvider.overrideWith((ref, range) async => events),
      boardMembersProvider.overrideWith((ref, id) async => _members),
    ],
    child: MaterialApp(
      locale: locale,
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const MealPlanScreen(groupId: _groupId),
    ),
  ));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return _Planner(tester, repo);
}

Map<String, dynamic> _plan(int day, {int servings = 4}) => {
      'id': 'plan-$day',
      'group_id': _groupId,
      'date': _date(day),
      'slot': 'dinner',
      'recipe_id': 'recipe-$day',
      'servings': servings,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
    };

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'taps to get the week right with two evenings someone away (measure)',
      (tester) async {
    final planner = await _open(tester, events: _twoEveningsAway);
    const want = {0: 4, 1: 3, 2: 4, 3: 3, 4: 4, 5: 4, 6: 4};
    await planner.tap(find.text('Fill empty dinners'));
    final have = await planner.dinnerServings();
    expect(have.keys, hasLength(7));
    for (final day in want.keys) {
      if (have[day] != want[day]) {
        await planner.setServings(day, have[day]!, want[day]!);
      }
    }
    expect(await planner.dinnerServings(), want);
    // ignore: avoid_print
    print('taps to set a week of dinner servings right: ${planner.taps}');
    expect(planner.taps, 1);
  });

  testWidgets('a day says who is home only when it is not everyone',
      (tester) async {
    await _open(tester, events: [
      ..._twoEveningsAway,
      _busy('jonas', 5, 17, 23),
      _allDay('lea', 5),
      _allDay('tom', 5),
    ]);
    expect(find.text('3 of 4 home · Jonas away'), findsOneWidget);
    expect(find.text('3 of 4 home · Lea away'), findsOneWidget);
    // One person home: say so, so the evening can be leftovers.
    expect(find.text('Only Mira home'), findsOneWidget);
    // Every other day everyone is home: no line.
    expect(find.textContaining('home'), findsNWidgets(3));
  });

  testWidgets('two away are both named, three are counted', (tester) async {
    await _open(tester, events: [
      _busy('mira', 1, 17, 23),
      _busy('jonas', 1, 17, 23),
      _busy('mira', 2, 17, 23),
      _busy('jonas', 2, 17, 23),
      _allDay('lea', 2),
    ]);
    expect(find.text('2 of 4 home · Mira and Jonas away'), findsOneWidget);
    expect(find.text('Only Tom home'), findsOneWidget);
  });

  testWidgets('nobody shares a calendar: no line, the usual servings',
      (tester) async {
    final planner = await _open(tester, server: [_plan(0, servings: 2)]);
    expect(find.textContaining('home'), findsNothing);
    await planner.tap(find.text('Fill empty dinners'));
    final servings = await planner.dinnerServings();
    expect(servings.values.toSet(), {2});
  });

  testWidgets('a planned meal for more than are home offers one tap to fix',
      (tester) async {
    final planner = await _open(tester,
        events: _twoEveningsAway,
        server: [_plan(1), _plan(2), _plan(4, servings: 2)]);
    expect(find.text('4 servings'), findsNWidgets(2));
    // Only tomorrow, where Jonas is away. The day after everyone is home,
    // and on a night everyone is home a meal for two is the household's
    // own choice (cooking for some of them), not a mistake to point at.
    expect(find.text('Make it 3'), findsOneWidget);
    expect(find.textContaining('Make it'), findsOneWidget);
    await planner.tap(find.text('Make it 3'));
    expect(find.text('3 servings'), findsOneWidget);
    expect(find.textContaining('Make it'), findsNothing);
    expect((await planner.dinnerServings())[1], 3);
  });

  testWidgets('a meal for fewer than are home is left alone', (tester) async {
    await _open(tester,
        events: _twoEveningsAway, server: [_plan(1, servings: 2)]);
    expect(find.text('2 servings'), findsOneWidget);
    expect(find.textContaining('Make it'), findsNothing);
  });

  testWidgets('German fits at 360 wide and large text', (tester) async {
    await _open(
      tester,
      events: [
        ..._twoEveningsAway,
        _busy('mira', 2, 17, 23),
        _busy('jonas', 2, 17, 23),
        _allDay('lea', 5),
        _allDay('tom', 5),
        _busy('jonas', 5, 17, 23),
      ],
      server: [_plan(1), _plan(2), _plan(5)],
      locale: const Locale('de'),
      size: const Size(360, 6000),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('3 von 4 zu Hause · Jonas nicht da'), findsOneWidget);
    expect(find.text('Nur Mira zu Hause'), findsOneWidget);
    expect(find.text('Auf 3 ändern'), findsOneWidget);
  });

  // plans/064 polish: the week reads calm and fits every language.
  group('week layout', () {
    // Widths as a person sees them: the app's own fonts, not the test font
    // whose every glyph is a full square.
    setUpAll(() async {
      for (final (family, asset) in [
        ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
        ('Inter', 'assets/fonts/InterVariable.ttf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
      }
    });

    testWidgets('every meal menu lines up, with and without Make it',
        (tester) async {
      await _open(
        tester,
        events: _twoEveningsAway,
        server: [_plan(0), _plan(1), _plan(2)],
        locale: const Locale('de'),
        size: const Size(360, 3000),
        textScale: 1.3,
        theme: MitlistTheme.light,
      );
      expect(find.text('Auf 3 ändern'), findsOneWidget);
      final l10n =
          AppLocalizations.of(tester.element(find.byType(MealPlanScreen)))!;
      final menus = find.byTooltip(l10n.commonOptions);
      expect(menus, findsNWidgets(3));
      final xs = {
        for (var i = 0; i < 3; i++) tester.getCenter(menus.at(i)).dx,
      };
      expect(xs, hasLength(1));
      // "Abendessen · 4 Portionen" stays on one line on every meal.
      for (var i = 0; i < 3; i++) {
        expect(tester.getTopLeft(find.text('4 Portionen').at(i)).dy,
            tester.getTopLeft(find.text('Abendessen').at(i)).dy);
      }
    });

    testWidgets('German at 360 wide and 1.3x text cuts nothing off',
        (tester) async {
      await _open(
        tester,
        events: _twoEveningsAway,
        server: [_plan(1), _plan(2)],
        locale: const Locale('de'),
        size: const Size(360, 3000),
        textScale: 1.3,
        theme: MitlistTheme.light,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Mahlzeit hinzufügen'), findsNWidgets(7));
      final cut = [
        for (final e in find
            .descendant(
                of: find.byType(MealPlanScreen),
                matching: find.byType(RichText))
            .evaluate())
          if ((e.renderObject! as RenderParagraph).didExceedMaxLines)
            (e.widget as RichText).text.toPlainText(),
      ];
      expect(cut, isEmpty);
    });

    testWidgets('Shop for this week shows without scrolling', (tester) async {
      await _open(
        tester,
        server: [_plan(0), _plan(1), _plan(2)],
        size: const Size(390, 844),
        theme: MitlistTheme.light,
      );
      expect(find.text('Shop for this week').hitTestable(), findsOneWidget);
    });

    testWidgets("today's name is the accent as text", (tester) async {
      await _open(tester, server: [_plan(0)], theme: MitlistTheme.light);
      final context = tester.element(find.byType(MealPlanScreen));
      final today =
          tester.widget<Text>(find.text(DateFormat.EEEE('en').format(_today)));
      expect(today.style?.color, MitlistTones.of(context).primaryText);
    });
  });
}
