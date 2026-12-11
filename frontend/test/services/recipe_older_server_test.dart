import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/services/api_client.dart' show dioProvider;
import 'package:mitlist/services/recipe_service.dart';

/// POST /recipes on a server that knows ingredient notes and groups and the
/// total time, or on one from before them, which refuses an unknown field
/// with a 400 and saves nothing.
class _Server implements HttpClientAdapter {
  final bool knowsImportStructure;
  final saved = <({Map<String, dynamic> body, String? key})>[];
  var requests = 0;

  _Server({required this.knowsImportStructure});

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
    requests++;
    final body = jsonDecode(jsonEncode(options.data)) as Map<String, dynamic>;
    final ingredients = (body['ingredients'] as List).cast<Map>();
    final newer = body.containsKey('total_time') ||
        ingredients
            .any((i) => i.containsKey('note') || i.containsKey('section'));
    if (newer && !knowsImportStructure) {
      return _json(
          {'error': 'validation_error', 'message': 'invalid request body'},
          400);
    }
    saved.add((body: body, key: options.headers['Idempotency-Key'] as String?));
    return _json({
      'id': 'r1',
      'title': body['title'],
      'total_time': body['total_time'] ?? 0,
      'created_at': '2026-12-11T10:00:00Z',
      'updated_at': '2026-12-11T10:00:00Z',
    }, 201);
  }

  @override
  void close({bool force = false}) {}
}

Future<RecipeService> _serviceFor(_Server server) {
  final dio = Dio(BaseOptions(baseUrl: 'https://mitlist.test/api/v1'))
    ..httpClientAdapter = server;
  final container = ProviderContainer(
    overrides: [dioProvider.overrideWithValue(dio)],
  );
  addTearDown(container.dispose);
  return container.read(recipeServiceProviderAsync.future);
}

const _imported = CreateRecipeRequest(
  title: 'Spaghetti',
  totalTime: 45,
  ingredients: [
    CreateIngredientRequest(
      name: 'onion',
      quantity: '1',
      rawText: '1 onion, finely chopped',
      note: 'finely chopped',
      section: 'For the sauce',
    ),
  ],
);

void main() {
  test('a server that knows them keeps the note, group and total time',
      () async {
    final server = _Server(knowsImportStructure: true);
    final service = await _serviceFor(server);

    final recipe = await service.createRecipe(_imported,
        idempotencyKey: 'createRecipe:t1');

    expect(recipe.totalTime, 45);
    final saved = server.saved.single;
    expect(saved.key, 'createRecipe:t1');
    expect(saved.body['total_time'], 45);
    expect(saved.body['ingredients'], [
      containsPair('note', 'finely chopped'),
    ]);
    expect(
        (saved.body['ingredients'] as List).single['section'], 'For the sauce');
  });

  test('an older server still saves the recipe, without them', () async {
    final server = _Server(knowsImportStructure: false);
    final service = await _serviceFor(server);

    final recipe = await service.createRecipe(_imported,
        idempotencyKey: 'createRecipe:t1');

    expect(recipe.title, 'Spaghetti');
    final saved = server.saved.single;
    // The server keeps its refusal under the first key, so the second try
    // needs its own.
    expect(saved.key, 'createRecipe:t1:older');
    expect(saved.body.containsKey('total_time'), isFalse);
    expect((saved.body['ingredients'] as List).single, {
      'name': 'onion',
      'quantity': '1',
      'unit': '',
      'raw_text': '1 onion, finely chopped',
    });
  });

  test('a recipe typed by hand reaches an older server on the first try',
      () async {
    final server = _Server(knowsImportStructure: false);
    final service = await _serviceFor(server);

    await service.createRecipe(const CreateRecipeRequest(
      title: 'Toast',
      ingredients: [CreateIngredientRequest(name: 'bread', rawText: 'bread')],
    ));

    expect(server.requests, 1);
    expect(server.saved, hasLength(1));
  });
}
