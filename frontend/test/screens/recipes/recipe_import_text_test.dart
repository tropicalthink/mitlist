import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/screens/recipes/recipe_creation_screen.dart';
import 'package:mitlist/services/api_client.dart' show dioProvider;
import 'package:shared_preferences/shared_preferences.dart';

const _video = 'https://www.tiktok.com/@cook/video/7301';
const _picture = 'https://p16.tiktokcdn.com/cover.jpg';

const _recipeText = '''Fluffy pancakes
Ingredients
200 g flour
2 eggs
300 ml milk
Method
Whisk everything together until smooth.
Fry small rounds in a hot pan until golden.''';

/// POST /recipes/clip as a server answers it: a link to a video with no
/// written recipe, a pasted text read into a recipe, or, on a server from
/// before reading text, the unknown field refused.
class _ClipServer implements HttpClientAdapter {
  _ClipServer({this.readsText = true});

  final bool readsText;
  final bodies = <Map<String, dynamic>>[];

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
    bodies.add(body);
    if (body.containsKey('text')) {
      if (!readsText) {
        return _json(
          {'error': 'validation_error', 'message': 'invalid JSON body'},
          400,
        );
      }
      return _json({
        'title': 'Fluffy pancakes',
        'source_url': body['url'] ?? '',
        'instructions_md': 'Whisk everything together until smooth.\n\n'
            'Fry small rounds in a hot pan until golden.',
        'ingredients': [
          {'raw_text': '200 g flour'},
          {'raw_text': '2 eggs'},
          {'raw_text': '300 ml milk'},
        ],
        'image_options': <String>[],
        'tags': <String>[],
      }, 200);
    }
    return _json({
      'error': 'video_without_recipe',
      'message': 'This video has no recipe text. The link can still be saved.',
      'clip': {
        'title': 'Pasta in 5 minutes',
        'source_url': _video,
        'video_url': _video,
        'image_url': _picture,
        'image_options': [_picture],
        'instructions_md': '',
        'ingredients': <Object>[],
        'tags': <String>[],
      },
    }, 422);
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _pump(WidgetTester tester, _ClipServer server) async {
  tester.view.physicalSize = const Size(1290, 2796);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final dio = Dio(BaseOptions(baseUrl: 'https://mitlist.test/api/v1'))
    ..httpClientAdapter = server;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(dio),
        cachedGroupsProvider.overrideWith((ref) async => const <Group>[]),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const RecipeCreationScreen(startWithLink: true),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _import(WidgetTester tester, String input) async {
  await tester.enterText(find.byType(TextField).first, input);
  await tester.pump();
  await tester.ensureVisible(find.text('Fetch details'));
  await tester.tap(find.text('Fetch details'));
  await _settle(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a pasted recipe, not a link, is read as text', (tester) async {
    final server = _ClipServer();
    await _pump(tester, server);

    await _import(tester, _recipeText);

    expect(server.bodies, [
      {'text': _recipeText},
    ]);
    expect(find.text('Imported 3 ingredients and 2 steps'), findsOneWidget);
    expect(find.text('Fluffy pancakes', skipOffstage: false), findsOneWidget);
  });

  testWidgets(
      'an older server that cannot read text is named plainly and the app '
      'reads the recipe itself', (tester) async {
    final server = _ClipServer(readsText: false);
    await _pump(tester, server);

    await _import(tester, _recipeText);

    expect(
      find.text("This server can't read pasted recipes yet, so the app read "
          'it. Check what it found.'),
      findsOneWidget,
    );
    expect(find.textContaining('invalid JSON'), findsNothing);
    expect(find.text('Fluffy pancakes', skipOffstage: false), findsOneWidget);
  });

  testWidgets(
      'a video without a written recipe keeps its title, picture and link, '
      'says so, and imports the caption pasted next', (tester) async {
    final server = _ClipServer();
    String? clipboard;
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return clipboard == null ? null : {'text': clipboard};
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await _pump(tester, server);

    await _import(tester, _video);

    expect(
      find.text('This video has no written recipe. Copy its caption, then '
          'paste it here.'),
      findsOneWidget,
    );
    expect(
        find.text('Pasta in 5 minutes', skipOffstage: false), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) {
        if (w is! Image) return false;
        final image = w.image;
        final source = image is ResizeImage ? image.imageProvider : image;
        return source is NetworkImage && source.url == _picture;
      }),
      findsOneWidget,
    );
    expect(find.textContaining('Imported'), findsNothing);

    await tester.ensureVisible(find.text('Paste caption'));
    await tester.tap(find.text('Paste caption'));
    await _settle(tester);
    expect(
      find.text("Nothing to paste yet. Copy the video's caption first."),
      findsOneWidget,
    );
    expect(server.bodies, hasLength(1));

    clipboard = _recipeText;
    await tester.tap(find.text('Paste caption'));
    await _settle(tester);

    expect(server.bodies.last, {'text': _recipeText, 'url': _video});
    expect(find.text('Imported 3 ingredients and 2 steps'), findsOneWidget);
    expect(
        find.text('Pasta in 5 minutes', skipOffstage: false), findsOneWidget);
  });
}
