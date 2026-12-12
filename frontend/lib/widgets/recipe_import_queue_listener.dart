import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../providers/outbox_provider.dart' show connectivityServiceProvider;
import '../providers/recipe_import_queue_provider.dart';
import '../services/recipe_import_queue.dart';
import 'app_toast.dart';

/// Queues recipe links to import once the server can be reached, tells the
/// person, and starts a run (which imports at once when it already can).
/// False when nobody is signed in.
Future<bool> queueRecipeLinks(
  BuildContext context,
  WidgetRef ref,
  List<String> urls,
) async {
  final queue = await ref.read(recipeImportQueueProvider.future);
  if (queue == null || !context.mounted) return false;
  queue.enqueue(urls);
  AppToast.success(
    context,
    AppLocalizations.of(context)!.recipeImportQueued(urls.length),
  );
  unawaited(queue.run());
  return true;
}

/// Runs the recipe import queue when it can succeed (sign-in, the
/// connection coming back, the app returning to the foreground) and tells
/// the person what a run imported, in one toast.
class RecipeImportQueueListener extends ConsumerStatefulWidget {
  const RecipeImportQueueListener({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<RecipeImportQueueListener> createState() =>
      _RecipeImportQueueListenerState();
}

class _RecipeImportQueueListenerState
    extends ConsumerState<RecipeImportQueueListener> {
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<bool>? _connectivity;
  StreamSubscription<RecipeImportRun>? _results;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _run);
    _connectivity =
        ref.read(connectivityServiceProvider).onStatusChange.listen((online) {
      if (online) _run();
    });
    ref.listenManual<AsyncValue<RecipeImportQueue?>>(
      recipeImportQueueProvider,
      (previous, next) {
        unawaited(_results?.cancel());
        final queue = next.valueOrNull;
        _results = queue?.results.listen(_tell);
        _run();
      },
      fireImmediately: true,
    );
  }

  void _run() {
    final queue = ref.read(recipeImportQueueProvider).valueOrNull;
    if (queue == null) return;
    unawaited(queue.run().catchError((Object _) => const RecipeImportRun()));
  }

  void _tell(RecipeImportRun run) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    final message = [
      if (run.imported > 0) l10n.recipeImportQueueImported(run.imported),
      if (run.savedAsLinks > 0)
        l10n.recipeImportQueueSavedAsLinks(run.savedAsLinks),
      if (run.videosWithoutRecipe > 0)
        l10n.recipeImportQueueVideos(run.videosWithoutRecipe),
    ].join(' ');
    if (run.savedAsLinks > 0 || run.videosWithoutRecipe > 0) {
      AppToast.info(context, message);
    } else {
      AppToast.success(context, message);
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    unawaited(_connectivity?.cancel());
    unawaited(_results?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
