import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/recipes_screen.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';

/// Plan 072 law 6: the Kitchen's worn recipes (a pencil line under a
/// title cooked 3 times or more, two from 10 and on the house favourite), at 360 wide in en light, en
/// dark and de light. Runs only with `PATINA_SHOTS=<dir>`.
final _out = Platform.environment['PATINA_SHOTS'];

const _groupId = '11111111-1111-1111-1111-111111111111';

Future<void> _loadFonts() async {
  for (final (family, asset) in [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('JetBrains Mono', 'assets/fonts/JetBrainsMono.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]) {
    try {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    } catch (_) {}
  }
}

Recipe _recipe(String id, String title, {int? cooks, int day = 1}) => Recipe(
    id: id,
    title: title,
    description: '',
    prepTime: 10,
    cookTime: 25,
    servings: 4,
    groupId: _groupId,
    visibility: RecipeVisibility.household,
    createdAt: DateTime.utc(2026, 1, day),
    updatedAt: DateTime.utc(2026, 1, day),
    cookCount: cooks);

class _Recipes implements RecipeService {
  _Recipes(this.recipes);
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
      throw StateError('offline: ${invocation.memberName}');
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
      throw StateError('offline: ${invocation.memberName}');
}

void main() {
  final key = GlobalKey();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  {
    for (final (lang, dark) in const [
      ('en', false),
      ('en', true),
      ('de', false)
    ]) {
      final tag = '$lang-${dark ? 'dark' : 'light'}';
      testWidgets('the kitchen wears in $tag', (tester) async {
        await _loadFonts();
        tester.view.physicalSize = const Size(360 * 2, 640 * 2);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        tester.binding.defaultBinaryMessenger.setMockStreamHandler(
          const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
          MockStreamHandler.inline(onListen: (arguments, events) {}),
        );
        SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
        final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
            closeStreamsSynchronously: true));
        addTearDown(db.close);
        final de = lang == 'de';
        final recipes = [
          _recipe('a', de ? 'Linsensuppe' : 'Lentil soup', cooks: 14, day: 9),
          _recipe('b', 'Curry', cooks: 6, day: 2),
          _recipe(
              'c',
              de
                  ? 'Ofengemüse mit Feta und Kichererbsen'
                  : 'Roast vegetables with feta and chickpeas',
              cooks: 3,
              day: 3),
          _recipe('d', 'Ramen', cooks: 1, day: 4),
          _recipe('e', de ? 'Bananenbrot' : 'Banana bread', cooks: 0, day: 5),
          _recipe('f', de ? 'Pfannkuchen' : 'Pancakes', cooks: 11, day: 6),
          _recipe('g', 'Shakshuka', cooks: 0, day: 7),
        ];
        final server = _Recipes(recipes);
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
            debugShowCheckedModeBanner: false,
            theme: MitlistTheme.light,
            darkTheme: MitlistTheme.dark,
            themeMode: dark ? ThemeMode.dark : ThemeMode.light,
            locale: Locale(lang),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: RepaintBoundary(key: key, child: const RecipesScreen()),
          ),
        ));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          Directory(_out!).createSync(recursive: true);
          File('$_out/recipes-patina-$tag.png')
              .writeAsBytesSync(png!.buffer.asUint8List());
        });
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
      }, skip: _out == null);
    }
  }
}
