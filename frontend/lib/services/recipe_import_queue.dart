import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/recipe_models.dart';
import '../repositories/outbox_error_classifier.dart';
import 'recipe_service.dart' show VideoWithoutRecipe;

/// Where one queued recipe link stands: `queued -> importing -> done |
/// failed`. An import that cannot reach the server goes back to [queued]; one
/// the server keeps refusing ends [failed], saved as a link-only recipe.
enum RecipeImportStatus { queued, importing, done, failed }

/// A recipe link waiting to be imported once the server can be reached. The
/// link is its identity: the queue holds at most one open job per link.
class RecipeImportJob {
  const RecipeImportJob({
    required this.url,
    required this.queuedAt,
    this.status = RecipeImportStatus.queued,
    this.attempts = 0,
    this.groupId,
    this.startedAt,
  });

  final String url;
  final RecipeImportStatus status;

  /// Imports the server answered with an error of its own (a 5xx). Not
  /// reaching it at all costs no attempt.
  final int attempts;

  /// The household to share the recipe with; null keeps it private.
  final String? groupId;
  final DateTime queuedAt;

  /// When the last import began, to recognise its recipe after a crash.
  final DateTime? startedAt;

  bool get isOpen =>
      status == RecipeImportStatus.queued ||
      status == RecipeImportStatus.importing;

  RecipeImportJob copyWith({
    RecipeImportStatus? status,
    int? attempts,
    DateTime? startedAt,
  }) =>
      RecipeImportJob(
        url: url,
        queuedAt: queuedAt,
        status: status ?? this.status,
        attempts: attempts ?? this.attempts,
        groupId: groupId,
        startedAt: startedAt ?? this.startedAt,
      );

  Map<String, Object?> toJson() => {
        'url': url,
        'status': status.name,
        'attempts': attempts,
        if (groupId != null) 'group_id': groupId,
        'queued_at': queuedAt.toUtc().toIso8601String(),
        if (startedAt != null)
          'started_at': startedAt!.toUtc().toIso8601String(),
      };

  /// Null for a row this build cannot read, which the queue then drops.
  static RecipeImportJob? fromJson(Object? json) {
    if (json is! Map) return null;
    final url = json['url'];
    final status = RecipeImportStatus.values
        .where((s) => s.name == json['status'])
        .firstOrNull;
    final queuedAt = DateTime.tryParse('${json['queued_at']}');
    if (url is! String || status == null || queuedAt == null) return null;
    return RecipeImportJob(
      url: url,
      status: status,
      attempts: (json['attempts'] as num?)?.toInt() ?? 0,
      groupId: json['group_id'] as String?,
      queuedAt: queuedAt,
      startedAt: DateTime.tryParse('${json['started_at']}'),
    );
  }
}

/// What one run of the queue finished: recipes imported, pages that could
/// not be read and were saved as links instead, and videos with no written
/// recipe, saved with their title, picture and link.
class RecipeImportRun {
  const RecipeImportRun({
    this.imported = 0,
    this.savedAsLinks = 0,
    this.videosWithoutRecipe = 0,
  });

  final int imported;
  final int savedAsLinks;
  final int videosWithoutRecipe;

  bool get isEmpty =>
      imported == 0 && savedAsLinks == 0 && videosWithoutRecipe == 0;
}

/// Recipe links the person asked to import while the server was out of
/// reach, kept on the device (per signed-in person) until it answers.
///
/// [run] imports each queued link once: through the same clip request as
/// the import screen, then the offline-first recipe repository. Runs are
/// single-flight, every step is written before the next, and a job left
/// `importing` by a crash is settled from the recipes on the device: its
/// recipe is there (done) or it is queued again.
class RecipeImportQueue {
  RecipeImportQueue({
    required SharedPreferences prefs,
    required String userId,
    required Future<RecipeClipResponse> Function(String url) clip,
    required Future<void> Function(CreateRecipeRequest request) create,
    required Future<List<Recipe>> Function() savedRecipes,
    bool Function()? isKnownOffline,
    DateTime Function()? now,
  })  : _prefs = prefs,
        _key = 'recipe_import_queue:$userId',
        _clip = clip,
        _create = create,
        _savedRecipes = savedRecipes,
        _isKnownOffline = isKnownOffline ?? (() => false),
        _now = now ?? DateTime.now;

  final SharedPreferences _prefs;
  final String _key;
  final Future<RecipeClipResponse> Function(String url) _clip;
  final Future<void> Function(CreateRecipeRequest request) _create;
  final Future<List<Recipe>> Function() _savedRecipes;
  final bool Function() _isKnownOffline;
  final DateTime Function() _now;

  /// A server error this many times over (a 5xx each run) ends the job.
  static const maxAttempts = 5;

  /// How far a recipe's creation may precede its import's recorded start
  /// (the server's clock, after a sync) and still be that import's recipe.
  static const _clockSlack = Duration(minutes: 5);

  final _results = StreamController<RecipeImportRun>.broadcast();
  Future<RecipeImportRun>? _running;

  /// Every finished run that imported or saved something.
  Stream<RecipeImportRun> get results => _results.stream;

  List<RecipeImportJob> get jobs {
    final raw = _prefs.getString(_key);
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .map(RecipeImportJob.fromJson)
          .whereType<RecipeImportJob>()
          .toList();
    } on FormatException {
      return const [];
    }
  }

  // Each change reads and writes the list with no await in between, and
  // SharedPreferences updates its cache synchronously, so concurrent callers
  // in this isolate never overwrite each other's change.
  void _save(List<RecipeImportJob> jobs) {
    unawaited(_prefs.setString(
      _key,
      jsonEncode([for (final j in jobs) j.toJson()]),
    ));
  }

  void _put(RecipeImportJob job) =>
      _save([for (final j in jobs) j.url == job.url ? job : j]);

  /// Queues each link not already waiting; answers how many it added. A
  /// second tap, or the same link shared twice, adds nothing.
  int enqueue(Iterable<String> urls, {String? groupId}) {
    final current = jobs;
    final open = {
      for (final j in current)
        if (j.isOpen) j.url
    };
    final added = <RecipeImportJob>[];
    for (final raw in urls) {
      final url = raw.trim();
      if (url.isEmpty || !open.add(url)) continue;
      added.add(RecipeImportJob(url: url, queuedAt: _now(), groupId: groupId));
    }
    if (added.isEmpty) return 0;
    _save([
      for (final j in current)
        if (j.isOpen || !added.any((a) => a.url == j.url)) j,
      ...added,
    ]);
    return added.length;
  }

  /// Imports what is queued. A run already going is shared, not repeated.
  Future<RecipeImportRun> run() =>
      _running ??= _run().whenComplete(() => _running = null);

  Future<RecipeImportRun> _run() async {
    if (_isKnownOffline() || !jobs.any((j) => j.isOpen)) {
      return const RecipeImportRun();
    }
    var imported = await _settleInterrupted();
    var savedAsLinks = 0;
    var videosWithoutRecipe = 0;
    final triedThisRun = <String>{};
    while (true) {
      final job = jobs
          .where((j) =>
              j.status == RecipeImportStatus.queued &&
              !triedThisRun.contains(j.url))
          .firstOrNull;
      if (job == null) break;
      triedThisRun.add(job.url);
      final started =
          job.copyWith(status: RecipeImportStatus.importing, startedAt: _now());
      _put(started);
      final outcome = await _import(started);
      if (outcome == _Outcome.imported) imported++;
      if (outcome == _Outcome.savedAsLink) savedAsLinks++;
      if (outcome == _Outcome.videoWithoutRecipe) videosWithoutRecipe++;
      // Out of reach again: the rest waits for the next connectivity
      // restore or resume.
      if (outcome == _Outcome.unreachable) break;
    }
    _save([
      for (final j in jobs)
        if (j.isOpen) j
    ]);
    final result = RecipeImportRun(
      imported: imported,
      savedAsLinks: savedAsLinks,
      videosWithoutRecipe: videosWithoutRecipe,
    );
    if (!result.isEmpty && !_results.isClosed) _results.add(result);
    return result;
  }

  Future<_Outcome> _import(RecipeImportJob job) async {
    final RecipeClipResponse clip;
    try {
      clip = await _clip(job.url);
    } on VideoWithoutRecipe catch (video) {
      // Nothing to retry: the video is all there is. Keep it with its
      // title, picture and link.
      await _create(recipeRequestFromClip(video.clip,
          url: job.url, groupId: job.groupId));
      _put(job.copyWith(status: RecipeImportStatus.done));
      return _Outcome.videoWithoutRecipe;
    } catch (e) {
      switch (classifyOutboxError(e)) {
        case OutboxErrorDisposition.unreachable:
          _put(job.copyWith(status: RecipeImportStatus.queued));
          return _Outcome.unreachable;
        case OutboxErrorDisposition.transient
            when job.attempts + 1 < maxAttempts:
          _put(job.copyWith(
            status: RecipeImportStatus.queued,
            attempts: job.attempts + 1,
          ));
          return _Outcome.retryLater;
        case _:
          // The server read the page and found no recipe, or kept failing:
          // keep the link the person wanted, as a recipe pointing at it.
          await _create(linkOnlyRecipeRequest(job.url, groupId: job.groupId));
          _put(job.copyWith(status: RecipeImportStatus.failed));
          return _Outcome.savedAsLink;
      }
    }
    await _create(
        recipeRequestFromClip(clip, url: job.url, groupId: job.groupId));
    _put(job.copyWith(status: RecipeImportStatus.done));
    return _Outcome.imported;
  }

  /// Jobs a crash left `importing`: done when their recipe is on the device,
  /// else queued again. Answers how many were done.
  Future<int> _settleInterrupted() async {
    final interrupted =
        jobs.where((j) => j.status == RecipeImportStatus.importing).toList();
    if (interrupted.isEmpty) return 0;
    final saved = await _savedRecipes();
    var done = 0;
    for (final job in interrupted) {
      final since = (job.startedAt ?? job.queuedAt).subtract(_clockSlack);
      final landed = saved
          .any((r) => r.sourceUrl == job.url && !r.createdAt.isBefore(since));
      if (landed) done++;
      _put(job.copyWith(
        status: landed ? RecipeImportStatus.done : RecipeImportStatus.queued,
      ));
    }
    return done;
  }

  void dispose() => _results.close();
}

enum _Outcome {
  imported,
  savedAsLink,
  videoWithoutRecipe,
  retryLater,
  unreachable,
}

/// The recipe a clip describes, as the import screen saves it when nothing
/// was edited.
CreateRecipeRequest recipeRequestFromClip(
  RecipeClipResponse clip, {
  required String url,
  String? groupId,
}) {
  final title = clip.title.trim();
  final description = clip.description.trim();
  return CreateRecipeRequest(
    title: title.isEmpty ? _hostOf(url) : title,
    description: description,
    descriptionShort: description,
    author: clip.author,
    ratingValue: clip.ratingValue,
    ratingCount: clip.ratingCount,
    nutritionJson: clip.nutrition != null ? jsonEncode(clip.nutrition) : '',
    videoUrl: clip.videoUrl,
    equipmentJson: clip.equipment.isNotEmpty ? jsonEncode(clip.equipment) : '',
    sourceUrl: url,
    prepTime: _positive(clip.prepTimeMinutes) ?? 0,
    cookTime: _positive(clip.cookTimeMinutes) ?? 0,
    totalTime: _positive(clip.totalTimeMinutes) ?? 0,
    servings: clip.servingCount ?? 1,
    imageUrl: clip.imageUrl,
    imageOptions: clip.imageOptions,
    tags: clip.tags,
    visibility:
        groupId != null ? RecipeVisibility.household : RecipeVisibility.private,
    groupId: groupId,
    ingredients: [
      for (final i in clip.ingredients) CreateIngredientRequest.fromClip(i),
    ],
    steps: [
      for (final line in clip.instructionsMd.split('\n'))
        if (_stripListPrefix(line).isNotEmpty)
          CreateStepRequest(description: _stripListPrefix(line)),
    ],
  );
}

/// A recipe that is only its link, for a page the server could not read.
CreateRecipeRequest linkOnlyRecipeRequest(String url, {String? groupId}) =>
    CreateRecipeRequest(
      title: _hostOf(url),
      sourceUrl: url,
      visibility: groupId != null
          ? RecipeVisibility.household
          : RecipeVisibility.private,
      groupId: groupId,
    );

String _hostOf(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  return host.isEmpty ? url : host.replaceFirst(RegExp(r'^www\.'), '');
}

int? _positive(int? value) => value != null && value > 0 ? value : null;

final _listPrefix = RegExp(
  r'^(?:Step\s+\d+[:.)\s]\s*|\d+[.)]\s*|[-*•]\s*)',
  caseSensitive: false,
);

String _stripListPrefix(String line) =>
    line.trim().replaceFirst(_listPrefix, '').trim();
