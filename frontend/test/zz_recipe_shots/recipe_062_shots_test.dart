import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/cook_mode_screen.dart';
import 'package:mitlist/screens/recipes/recipe_creation_screen.dart';
import 'package:mitlist/screens/recipes/recipe_detail_screen.dart';
import 'package:mitlist/services/api_client.dart' show dioProvider;
import 'package:mitlist/services/recipe_import_queue.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Screens of the plan 062 import flow as PNGs at 390x844, light and dark,
/// English and German, for the lead to look at. Runs only with
/// RECIPE_SHOTS=1; writes to build/recipe_shots/.
final _on = Platform.environment['RECIPE_SHOTS'] == '1';
const _out = 'build/recipe_shots';

const _video = 'https://www.tiktok.com/@cook/video/7301';

const _texts = {
  'en': '''Fluffy pancakes
Ingredients
200 g flour
2 eggs
300 ml milk
Method
Whisk everything together until smooth.
Fry small rounds in a hot pan until golden.''',
  'de': '''Fluffige Pfannkuchen
Zutaten
200 g Mehl
2 Eier
300 ml Milch
Zubereitung
Alles glatt rühren.
Kleine Pfannkuchen in einer heißen Pfanne goldbraun backen.''',
};

class _ClipServer implements HttpClientAdapter {
  _ClipServer(this.lang);
  final String lang;

  static ResponseBody _json(Object body, int status) => ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final body = jsonDecode(jsonEncode(options.data)) as Map<String, dynamic>;
    final de = lang == 'de';
    if (body.containsKey('text')) {
      return _json({
        'title': de ? 'Fluffige Pfannkuchen' : 'Fluffy pancakes',
        'source_url': body['url'] ?? '',
        'instructions_md': de
            ? 'Alles glatt rühren.\n\nKleine Pfannkuchen in einer heißen '
                'Pfanne goldbraun backen.'
            : 'Whisk everything together until smooth.\n\nFry small '
                'rounds in a hot pan until golden.',
        'ingredients': [
          for (final line in de
              ? ['200 g Mehl', '2 Eier', '300 ml Milch']
              : ['200 g flour', '2 eggs', '300 ml milk'])
            {'raw_text': line},
        ],
        'servings': '4',
        'image_options': <String>[],
        'tags': <String>[],
      }, 200);
    }
    return _json({
      'error': 'video_without_recipe',
      'message': 'This video has no recipe text.',
      'clip': {
        'title': de ? 'Pasta in 5 Minuten' : 'Pasta in 5 minutes',
        'source_url': _video,
        'video_url': _video,
        'image_url': 'https://p16.tiktokcdn.com/cover.jpg',
        'image_options': ['https://p16.tiktokcdn.com/cover.jpg'],
        'instructions_md': '',
        'ingredients': <Object>[],
        'tags': <String>[],
      },
    }, 422);
  }

  @override
  void close({bool force = false}) {}
}

/// Keeps create bodies and answers reads from them, as the server does.
class _RecipeServer implements RecipeService {
  final recipes = <String, Map<String, dynamic>>{};

  @override
  Future<Recipe> createRecipeRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    final id = 'server-${recipes.length + 1}';
    recipes[id] = {
      ...jsonDecode(jsonEncode(body)) as Map<String, dynamic>,
      'id': id,
      'created_at': '2026-12-11T10:00:00Z',
      'updated_at': '2026-12-11T10:00:00Z',
    };
    return Recipe.fromJson(recipes[id]!);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

RecipeClipResponse _structured(String lang) {
  final de = lang == 'de';
  return RecipeClipResponse(
    title: de ? 'Spaghetti al pomodoro' : 'Spaghetti al pomodoro',
    sourceUrl: 'https://example.com/spaghetti',
    instructionsMd: de
        ? 'Zwiebel und Tomaten in Olivenöl 20 Minuten köcheln lassen.\n\n'
            'Spaghetti 9 Minuten kochen.'
        : 'Simmer the onion and tomatoes in olive oil for 20 minutes.\n\n'
            'Boil the spaghetti for 9 minutes.',
    prepTimeMinutes: null,
    cookTimeMinutes: null,
    totalTimeMinutes: 45,
    servings: '4',
    servingsCount: 4,
    ingredients: [
      RecipeClipIngredient(
        rawText: de ? '1 Zwiebel, fein gehackt' : '1 onion, finely chopped',
        name: de ? 'Zwiebel' : 'onion',
        quantity: 1,
        note: de ? 'fein gehackt' : 'finely chopped',
        section: de ? 'Für die Soße' : 'For the sauce',
      ),
      RecipeClipIngredient(
        rawText: de ? '400 g Tomaten' : '400 g tomatoes',
        name: de ? 'Tomaten' : 'tomatoes',
        quantity: 400,
        unit: 'g',
        section: de ? 'Für die Soße' : 'For the sauce',
      ),
      RecipeClipIngredient(
        rawText: de ? '2 EL Olivenöl' : '2 tbsp olive oil',
        name: de ? 'Olivenöl' : 'olive oil',
        quantity: 2,
        unit: de ? 'EL' : 'tbsp',
        section: de ? 'Für die Soße' : 'For the sauce',
      ),
      RecipeClipIngredient(
        rawText: de ? '200 g Spaghetti' : '200 g spaghetti',
        name: 'spaghetti',
        quantity: 200,
        unit: 'g',
        note: de ? 'oder andere lange Nudeln' : 'or any long pasta',
        section: de ? 'Für die Nudeln' : 'For the pasta',
      ),
    ],
    imageUrl: null,
    imageOptions: const [],
    tags: const [],
  );
}

Future<void> _loadFonts() async {
  for (final (family, asset) in [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('JetBrains Mono', 'assets/fonts/JetBrainsMono.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]) {
    try {
      final loader = FontLoader(family)..addFont(rootBundle.load(asset));
      await loader.load();
    } catch (_) {}
  }
}

final _shotKey = GlobalKey();

Widget _app(String lang, bool dark, Widget home, List<Override> overrides) =>
    ProviderScope(
      overrides: overrides,
      child: RepaintBoundary(
        key: _shotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: Locale(lang),
          theme: MitlistTheme.light,
          darkTheme: MitlistTheme.dark,
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      ),
    );

Future<void> _shoot(WidgetTester tester, String name) async {
  await tester.pump(const Duration(milliseconds: 400));
  final boundary =
      _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.5);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(_out).createSync(recursive: true);
    File('$_out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> _fetch(WidgetTester tester, String input, String label) async {
  await tester.enterText(find.byType(TextField).first, input);
  await tester.pump();
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await _settle(tester);
}

void main() {
  setUpAll(_loadFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const variants = [('en', false), ('en', true), ('de', false), ('de', true)];
  for (final (lang, dark) in variants) {
    final suffix = '$lang-${dark ? 'dark' : 'light'}';
    final fetch = lang == 'de' ? 'Details abrufen' : 'Fetch details';
    List<Override> importOverrides() {
      final dio = Dio(BaseOptions(baseUrl: 'https://mitlist.test/api/v1'))
        ..httpClientAdapter = _ClipServer(lang);
      return [
        dioProvider.overrideWithValue(dio),
        cachedGroupsProvider.overrideWith((ref) async => const <Group>[]),
      ];
    }

    testWidgets('video without recipe $suffix', skip: !_on, (tester) async {
      _phone(tester);
      await tester.pumpWidget(_app(lang, dark,
          const RecipeCreationScreen(startWithLink: true), importOverrides()));
      await tester.pump();
      await _fetch(tester, _video, fetch);
      await _shoot(tester, 'video-without-recipe-$suffix');
    });

    testWidgets('pasted text $suffix', skip: !_on, (tester) async {
      _phone(tester);
      await tester.pumpWidget(_app(lang, dark,
          const RecipeCreationScreen(startWithLink: true), importOverrides()));
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, _texts[lang]!);
      await tester.pump();
      await _shoot(tester, 'paste-text-$suffix');
      await tester.tap(find.text(fetch));
      await _settle(tester);
      await _shoot(tester, 'paste-text-imported-$suffix');
    });

    final full = (lang == 'en' && !dark) || (lang == 'de' && dark);
    testWidgets('detail and cook mode $suffix', skip: !_on || !full,
        (tester) async {
      _phone(tester);
      // Cook mode keeps the screen on; there is no plugin in a test.
      tester.binding.defaultBinaryMessenger.setMockMessageHandler(
        'dev.flutter.pigeon.wakelock_plus_platform_interface.'
        'WakelockPlusApi.toggle',
        (_) async => const StandardMessageCodec().encodeMessage(<Object?>[]),
      );
      final db = AppDatabase(drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ));
      addTearDown(db.close);
      final repo =
          RecipeRepository(db: db, remote: _RecipeServer(), autoSync: false);
      final saved = await tester.runAsync(() => repo.createRecipeOfflineFirst(
          recipeRequestFromClip(_structured(lang),
              url: 'https://example.com/spaghetti')));
      final overrides = [
        recipeRepositoryProvider.overrideWith((ref) async => repo),
      ];
      await tester.pumpWidget(
          _app(lang, dark, RecipeDetailScreen(recipeId: saved!.id), overrides));
      await _settle(tester);
      await _shoot(tester, 'detail-$suffix');

      final ingredients =
          await tester.runAsync(() => repo.loadIngredients(saved.id));
      final steps = await tester.runAsync(() => repo.loadSteps(saved.id));
      await tester.pumpWidget(_app(
        lang,
        dark,
        CookModeScreen(
          key: UniqueKey(),
          recipeId: saved.id,
          recipe: saved,
          ingredients: ingredients,
          steps: steps,
        ),
        overrides,
      ));
      await _settle(tester);
      await tester
          .tap(find.text(lang == 'de' ? 'Kochen starten' : 'Start cooking'));
      await _settle(tester);
      await _shoot(tester, 'cook-timer-$suffix');
    });
  }
}
