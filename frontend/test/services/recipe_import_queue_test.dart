import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/services/recipe_import_queue.dart';
import 'package:mitlist/services/recipe_service.dart' show VideoWithoutRecipe;
import 'package:shared_preferences/shared_preferences.dart';

const _soup = 'https://example.com/lentil-soup';
const _cake = 'https://example.org/cake';

RecipeClipResponse _clipOf(String url) => RecipeClipResponse(
      title: url == _soup ? 'Lentil soup' : 'Cake',
      sourceUrl: url,
      instructionsMd: 'Chop.\n\nSimmer.',
      prepTimeMinutes: 10,
      cookTimeMinutes: 30,
      servings: '4',
      ingredients: const [
        RecipeClipIngredient(rawText: '200 g lentils', name: 'lentils'),
      ],
      imageUrl: null,
      imageOptions: const [],
      tags: const [],
    );

DioException _failure({int? status}) {
  final request = RequestOptions(path: '/recipes/clip');
  return status == null
      ? DioException(
          requestOptions: request, type: DioExceptionType.connectionError)
      : DioException(
          requestOptions: request,
          type: DioExceptionType.badResponse,
          response: Response(requestOptions: request, statusCode: status),
        );
}

/// The server and the device's recipes as a queue sees them.
class _World {
  final clipped = <String>[];
  final created = <CreateRecipeRequest>[];
  final saved = <Recipe>[];

  /// What the server answers next for a link; a clip when unset.
  final failures = <String, Exception>{};
  var now = DateTime.utc(2026, 12, 11, 9);

  RecipeImportQueue queue(SharedPreferences prefs) => RecipeImportQueue(
        prefs: prefs,
        userId: 'user-1',
        clip: (url) async {
          clipped.add(url);
          final failure = failures[url];
          if (failure != null) throw failure;
          return _clipOf(url);
        },
        create: (request) async {
          created.add(request);
          saved.add(Recipe(
            id: 'r${saved.length}',
            title: request.title,
            description: request.description,
            prepTime: request.prepTime,
            cookTime: request.cookTime,
            servings: request.servings,
            sourceUrl: request.sourceUrl,
            visibility: request.visibility,
            createdAt: now,
            updatedAt: now,
          ));
        },
        savedRecipes: () async => saved,
        now: () => now,
      );
}

void main() {
  late SharedPreferences prefs;
  late _World world;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    world = _World();
  });

  test('a link queued twice imports once, as a private recipe', () async {
    final queue = world.queue(prefs);

    expect(queue.enqueue([_soup]), 1);
    expect(queue.enqueue([' $_soup ']), 0);
    final results = <RecipeImportRun>[];
    queue.results.listen(results.add);

    final runs = await Future.wait([queue.run(), queue.run()]);
    await queue.run();

    expect(world.clipped, [_soup]);
    expect(world.created, hasLength(1));
    final recipe = world.created.single;
    expect(recipe.title, 'Lentil soup');
    expect(recipe.sourceUrl, _soup);
    expect(recipe.visibility, RecipeVisibility.private);
    expect(recipe.groupId, isNull);
    expect(recipe.servings, 4);
    expect(recipe.steps.map((s) => s.description), ['Chop.', 'Simmer.']);
    expect(runs.first.imported, 1);
    expect(results, hasLength(1));
    expect(queue.jobs, isEmpty);
  });

  test('offline, the link stays queued without spending an attempt', () async {
    final queue = world.queue(prefs);
    queue.enqueue([_soup, _cake]);
    world.failures[_soup] = _failure();

    final run = await queue.run();

    expect(run.isEmpty, isTrue);
    expect(world.clipped, [_soup], reason: 'stops at the first unreachable');
    expect(world.created, isEmpty);
    expect(queue.jobs.map((j) => (j.url, j.status, j.attempts)), [
      (_soup, RecipeImportStatus.queued, 0),
      (_cake, RecipeImportStatus.queued, 0),
    ]);
  });

  test(
      'a video without a written recipe is kept with its title, picture '
      'and link, and not tried again', () async {
    const video = 'https://www.tiktok.com/@cook/video/7301';
    const picture = 'https://p16.tiktokcdn.com/cover.jpg';
    final queue = world.queue(prefs);
    queue.enqueue([video]);
    world.failures[video] = const VideoWithoutRecipe(RecipeClipResponse(
      title: 'Pasta in 5 minutes',
      sourceUrl: video,
      videoUrl: video,
      instructionsMd: '',
      prepTimeMinutes: null,
      cookTimeMinutes: null,
      servings: null,
      ingredients: [],
      imageUrl: picture,
      imageOptions: [picture],
      tags: [],
    ));

    final run = await queue.run();
    await queue.run();

    expect(run.videosWithoutRecipe, 1);
    expect(run.savedAsLinks, 0);
    expect(world.clipped, [video]);
    final recipe = world.created.single;
    expect(recipe.title, 'Pasta in 5 minutes');
    expect(recipe.imageUrl, picture);
    expect(recipe.sourceUrl, video);
    expect(recipe.ingredients, isEmpty);
    expect(queue.jobs, isEmpty);
  });

  test('a queue survives a restart and imports once the server answers',
      () async {
    world.queue(prefs).enqueue([_soup, _cake]);

    final afterRestart = world.queue(prefs);
    final run = await afterRestart.run();

    expect(run.imported, 2);
    expect(world.created.map((r) => r.sourceUrl), [_soup, _cake]);
  });

  test('an import a crash interrupted after saving is not saved again',
      () async {
    final queue = world.queue(prefs);
    queue.enqueue([_soup, _cake]);
    // The app died between saving the soup and recording it done.
    final started = world.now;
    await prefs.setString(
      'recipe_import_queue:user-1',
      '[{"url":"$_soup","status":"importing","attempts":0,'
          '"queued_at":"${started.toIso8601String()}",'
          '"started_at":"${started.toIso8601String()}"},'
          '{"url":"$_cake","status":"importing","attempts":0,'
          '"queued_at":"${started.toIso8601String()}",'
          '"started_at":"${started.toIso8601String()}"}]',
    );
    world.saved.add(Recipe(
      id: 'server-1',
      title: 'Lentil soup',
      description: '',
      prepTime: 0,
      cookTime: 0,
      servings: 1,
      sourceUrl: _soup,
      visibility: RecipeVisibility.private,
      createdAt: started.add(const Duration(seconds: 2)),
      updatedAt: started,
    ));

    final run = await world.queue(prefs).run();

    expect(world.clipped, [_cake], reason: 'the soup is already on the device');
    expect(world.created.map((r) => r.sourceUrl), [_cake]);
    expect(run.imported, 2);
  });

  test('a page the server cannot read is kept as a link-only recipe', () async {
    final queue = world.queue(prefs);
    queue.enqueue([_soup]);
    world.failures[_soup] = _failure(status: 422);

    final run = await queue.run();

    expect(run.savedAsLinks, 1);
    expect(world.created.single.sourceUrl, _soup);
    expect(world.created.single.title, 'example.com');
    expect(queue.jobs, isEmpty);
  });

  test('a server error is retried on later runs, then kept as a link',
      () async {
    final queue = world.queue(prefs);
    queue.enqueue([_soup]);
    world.failures[_soup] = _failure(status: 500);

    for (var i = 1; i < RecipeImportQueue.maxAttempts; i++) {
      final run = await queue.run();
      expect(run.isEmpty, isTrue);
      expect(queue.jobs.single.attempts, i);
    }
    expect(world.created, isEmpty);

    final last = await queue.run();
    expect(last.savedAsLinks, 1);
    expect(world.clipped, hasLength(RecipeImportQueue.maxAttempts));
    expect(world.created.single.sourceUrl, _soup);
  });

  test('a household chosen for the link shares the imported recipe', () async {
    final queue = world.queue(prefs);
    queue.enqueue([_soup], groupId: 'group-1');

    await queue.run();

    expect(world.created.single.groupId, 'group-1');
    expect(world.created.single.visibility, RecipeVisibility.household);
  });
}
