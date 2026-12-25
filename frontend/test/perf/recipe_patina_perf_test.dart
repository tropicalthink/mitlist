// Plan 072, law 7: the Kitchen's wear (a pencil line under the title of a
// recipe cooked often, two under the most cooked and the house favourite)
// is painted, static, per row. A long
// collection scrolls within the frame budget, and at rest nothing runs.
// Prints its numbers.

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/moments/patina.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/recipes_screen.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'perf_probe.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _recipes = 400;

class _Server implements RecipeService {
  _Server(this.recipes);
  final List<Recipe> recipes;

  @override
  Future<List<Recipe>> listRecipes({
    int limit = 50,
    int offset = 0,
    String? groupId,
    List<String> tags = const [],
    String? search,
  }) async =>
      recipes.skip(offset).take(limit).toList();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _Groups implements GroupService {
  final _group = Group(
      id: _groupId,
      name: 'Home',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1));

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      [_group];

  @override
  Future<Group> getGroup(String groupId) async => _group;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockStreamHandler(
        const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
        MockStreamHandler.inline(onListen: (arguments, events) {}));
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
  });

  /// Opens a collection of [_recipes] recipes, worn or all new, scrolls it
  /// a frame at a time and answers the frame times (ms, sorted) and how
  /// often the screen itself rebuilt.
  Future<({List<double> frames, int screen})> scroll(WidgetTester tester,
      {required bool worn}) async {
    final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    final recipes = [
      for (var i = 0; i < _recipes; i++)
        Recipe(
          id: 'r$i',
          title: 'Recipe $i',
          description: '',
          prepTime: 10,
          cookTime: 20,
          servings: 4,
          groupId: _groupId,
          visibility: RecipeVisibility.household,
          createdAt: DateTime.utc(2026, 1, 1).add(Duration(hours: i)),
          updatedAt: DateTime.utc(2026, 1, 1).add(Duration(hours: i)),
          // Most worn a little, some a lot, one the clear favourite; or
          // never cooked, for the same collection without its wear.
          cookCount: !worn ? 0 : (i == 7 ? 40 : i % 13),
        ),
    ];
    final server = _Server(recipes);
    final repo = RecipeRepository(db: db, remote: server, autoSync: false);
    await tester.pumpWidget(ProviderScope(
        key: ValueKey(worn),
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async => _Groups()),
          recipeServiceProviderAsync.overrideWith((ref) async => server),
          recipeRepositoryProvider.overrideWith((ref) async => repo),
          appDatabaseProvider.overrideWithValue(db),
        ],
        child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const RecipesScreen())));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    bool wear(Widget w) =>
        w is CustomPaint && w.foregroundPainter is RecipePatinaPainter;
    expect(find.byWidgetPredicate(wear), worn ? findsWidgets : findsNothing);
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
        reason: 'the collection at rest schedules nothing');

    final position =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final builds = BuildCounter()..start();
    final frames = <double>[];
    final watch = Stopwatch();
    for (var step = 0; step < 60; step++) {
      position.jumpTo(position.pixels + 240);
      watch
        ..reset()
        ..start();
      await tester.pump(const Duration(milliseconds: 16));
      frames.add(watch.elapsedMicroseconds / 1000);
      // Next pages of the collection load as the end comes near.
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)));
    }
    builds.stop();
    await tester.pump(const Duration(seconds: 2));
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
        reason: 'the wear never animates: zero cost at rest');
    return (frames: frames..sort(), screen: builds.of('RecipesScreen'));
  }

  testWidgets(
      'a 400-recipe collection, worn and with a favourite, scrolls as fast '
      'as the same collection new, and costs nothing at rest', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // Warm up (first layouts, fonts, shaders), then each twice, alternating.
    await scroll(tester, worn: false);
    final plain = <double>[], worn = <double>[];
    var screen = 0;
    for (var round = 0; round < 2; round++) {
      final a = await scroll(tester, worn: true);
      final b = await scroll(tester, worn: false);
      worn.addAll(a.frames);
      plain.addAll(b.frames);
      screen = a.screen > screen ? a.screen : screen;
    }
    worn.sort();
    plain.sort();
    double p(List<double> f, double q) => f[(f.length * q).floor()];
    // ignore: avoid_print
    print('PERF recipe patina ($_recipes recipes, a frame per 240 px): '
        'worn median ${p(worn, .5).toStringAsFixed(2)} ms, '
        'p90 ${p(worn, .9).toStringAsFixed(2)} ms, '
        'worst ${worn.last.toStringAsFixed(2)} ms; '
        'new median ${p(plain, .5).toStringAsFixed(2)} ms, '
        'p90 ${p(plain, .9).toStringAsFixed(2)} ms, '
        'worst ${plain.last.toStringAsFixed(2)} ms; screen=$screen');

    // Scrolling builds the rows coming into view; the screen only when a
    // further page of the collection arrives, never per frame.
    expect(screen, lessThanOrEqualTo(_recipes ~/ 50));
    // The wear is a static paint on the rows already built: it adds no
    // more than noise to a frame (debug-mode timings, so a loose bound).
    expect(p(worn, .5), lessThan(p(plain, .5) * 1.3 + 2));
    // The two runs are measured one after the other: on a machine shared
    // with other builds their slow frames differ by more than the wear
    // could add, so there the middle frame decides.
    if (slowMachine == 1) expect(p(worn, .9), lessThan(p(plain, .9) * 1.3 + 4));
    expect(tester.takeException(), isNull);
  });
}
