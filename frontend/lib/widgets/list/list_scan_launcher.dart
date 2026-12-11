import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/grocery_provider.dart';
import '../../providers/list_provider.dart'
    show grocerySeedProvider, listRepositoryProvider;
import '../../providers/store_provider.dart';
import '../../screens/scanner/scan_review_screen.dart';
import '../../screens/scanner/smart_capture_launcher.dart';
import '../../services/scan/scan_models.dart' show GroceryScanResult;

import '../app_toast.dart';

/// Picks an image, runs the on-device grocery scan pipeline, and opens
/// [ScanReviewScreen] with [listId] as the target list (skips list picker).
///
/// Returns the number of items added when [ScanReviewScreen] completes
/// successfully, or `null` if the user cancelled or no items were added.
Future<int?> launchListScan(
  BuildContext context,
  WidgetRef ref, {
  required String groupId,
  required String userId,
  required String listId,
  String? listName,
  ImageSource? source,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final pickedSource =
      source ?? await pickCaptureSource(context, title: l10n.scanSnapYourList);
  if (pickedSource == null || !context.mounted) return null;

  final capture = await pickSmartCapture(
    context,
    source: pickedSource,
    title: l10n.scanCheckListPhoto,
  );
  if (capture == null || !context.mounted) return null;

  if (!context.mounted) return null;
  // Closed through the navigator that opened it, even if the person has
  // left the list meanwhile (the panel would otherwise stay up for good).
  final closeProgress = showScanProgress(context, l10n.scanReadingList);

  final GroceryScanResult result;
  try {
    await ref.read(grocerySeedProvider.future);
    final pipeline = await ref.read(scanPipelineProvider.future);
    final repo = await ref.read(listRepositoryProvider.future);
    final listContextCanonicalIds = (await repo.getItemsByListOnce(listId))
        .map((item) => item.canonicalItemId)
        .whereType<String>()
        .toSet()
        .toList(growable: false);
    // The cached reachability verdict, not a fresh probe: scanning is fully
    // on-device, and a probe with no real connection stalled the scan for
    // seconds before it even started.
    final isOnline = !ref.read(connectivityServiceProvider).isKnownOffline;

    result = await pipeline.run(
      // Feed the original color capture. PP-OCRv6 performs its own exact
      // normalization; processedBytes is preview-only.
      imageBytes: capture.originalBytes,
      groupId: groupId,
      storeId: ref.read(selectedStoreIdProvider),
      listContextCanonicalIds: listContextCanonicalIds,
      isOnline: isOnline,
      cropHint: capture.cropHint,
    );
  } catch (e, stack) {
    // Keep the user-facing copy generic, but never lose the real cause.
    debugPrint('list scan failed: $e\n$stack');
    closeProgress();
    if (!context.mounted) return null;
    AppToast.error(context, l10n.scanCouldNotProcess);
    return null;
  }

  closeProgress();
  if (!context.mounted) return null;

  // Outside the try: the loading route is gone by now, so a failure from the
  // review must not run the handler above, which pops a route of its own.
  return Navigator.of(context).push<int>(
    MaterialPageRoute(
      builder: (_) => ScanReviewScreen(
        scanResult: result,
        groupId: groupId,
        userId: userId,
        targetListId: listId,
        targetListName: listName,
      ),
    ),
  );
}
