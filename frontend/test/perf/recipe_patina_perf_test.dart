// Plan 072, law 7: the Kitchen's wear (pot rings on recipes cooked often,
// the house favourite's folded corner) is painted, static, per row. A long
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

  testWidgets(
      'a 400-recipe collection, worn and with a favourite, scrolls within '
      'the frame budget and costs nothing at rest', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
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
          // Most worn a little, some a lot, one the clear favourite.
          cookCount: i == 7 ? 40 : i % 13,
        ),
    ];
    final server = _Server(recipes);
    final repo = RecipeRepository(db: db, remote: server, autoSync: false);
    await tester.pumpWidget(ProviderScope(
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

    bool worn(Widget w) => w is CustomPaint && w.painter is RecipePatinaPainter;
    expect(find.byWidgetPredicate(worn), findsWidgets,
        reason: 'the worn recipes carry their wear');
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
        reason: 'the collection at rest schedules nothing');

    final position =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final builds = BuildCounter()..start();
    final frames = <int>[];
    final watch = Stopwatch();
    for (var step = 0; step < 60; step++) {
      position.jumpTo(position.pixels + 240);
      watch
        ..reset()
        ..start();
      await tester.pump(const Duration(milliseconds: 16));
      frames.add(watch.elapsedMicroseconds);
      // Next pages of the collection load as the end comes near.
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)));
    }
    builds.stop();
    frames.sort();
    final worst = frames.last / 1000;
    final p90 = frames[(frames.length * 0.9).floor()] / 1000;
    // ignore: avoid_print
    print('PERF recipe patina ($_recipes recipes): worst scroll frame '
        '${worst.toStringAsFixed(2)} ms, p90 ${p90.toStringAsFixed(2)} ms, '
        'screen=${builds.of('RecipesScreen')} builds=${builds.total}, '
        'scrolled ${position.pixels.round()} px\n'
        '  top: ${builds.top()}');

    // Scrolling builds the rows coming into view; the screen only when a
    // further page of the collection arrives, never per frame.
    expect(builds.of('RecipesScreen'), lessThanOrEqualTo(_recipes ~/ 50));
    expect(p90, lessThan(16));
    expect(worst, lessThan(500));

    await tester.pump(const Duration(seconds: 2));
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
        reason: 'the wear never animates: zero cost at rest');
    expect(tester.takeException(), isNull);
  });
}
