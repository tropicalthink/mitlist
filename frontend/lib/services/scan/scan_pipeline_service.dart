import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute;
import 'package:uuid/uuid.dart';

import '../../config/scan_config.dart';
import '../../storage/app_database.dart';
import 'canonical_resolver_service.dart';
import 'confidence_service.dart';
import 'document_rectifier_service.dart';
import 'extraction_service.dart';
import 'ocr_service.dart';
import 'resolution/string_sim.dart';
import 'static_embedding_service.dart';
import 'scan_line_filter.dart';
import 'scan_models.dart';

const _uuid = Uuid();

/// Below this recognizer confidence a line is never auto-accepted.
const double kMinOcrConfidenceForAutoAccept = 0.7;

/// Below this the reading is as good as a guess. The one scanner's confidence
/// is how likely the name is right: of the lines it gave less than this, one
/// in five was (tool/scan_bar/items.dart).
const double kGuessedOcrConfidence = 0.35;

/// Single entry point for the grocery scan pipeline.
///
/// Flow: portable crop → PP-OCRv6 → extract → resolve → aisle → confidence
class ScanPipelineService {
  final AppDatabase _db;
  final OcrService _ocr;
  final ExtractionService _extraction;
  final CanonicalResolverService _resolver;
  final ConfidenceService _confidence;
  final bool _readsWithNames;

  ScanPipelineService({
    required AppDatabase db,
    CanonicalResolverService? resolver,
    OcrService? ocr,
    bool readsWithNames = kOneScanner,
  })  : _db = db,
        _ocr = ocr ?? OcrService(),
        _extraction = ExtractionService(),
        _resolver = resolver ??
            CanonicalResolverService(
              db,
              // Same configuration as canonicalResolverServiceProvider.
              embedder: StaticEmbeddingService(),
              // Plan 037: the calibrated ensemble (candidate-union + household
              // prior + canonicalNameSim) — on the eval it lifts precision@auto
              // 73%→100% with no confident-wrong auto-accepts. Eager model voting
              // costs a bit more per line; both models are fast.
              useEnsemble: true,
            ),
        _confidence = ConfidenceService(),
        _readsWithNames = readsWithNames;

  Future<GroceryScanResult> run({
    required Uint8List imageBytes,
    required String groupId,
    String? storeId,
    List<String> listContextCanonicalIds = const [],
    bool isOnline = true,
    CaptureCropHint? cropHint,
  }) async {
    // 1. Apply the optional live-boundary crop using portable Dart code.
    final cropped = cropHint == null || !kEnableBoundaryCrop
        ? imageBytes
        : await compute(_rectifyIsolate, _RectifyRequest(imageBytes, cropHint));

    // 2. PP-OCRv6 receives the natural color image and performs its own exact
    //    model normalization. Preview enhancement is deliberately separate.
    //    Lines are read against what this household writes and buys: a list
    //    is mostly its own vocabulary in its own handwriting.
    final lines = await _ocr.recognise(
      cropped,
      household: await _db.getHouseholdVocabulary(groupId),
    );

    // 3. Set aside print and smudges around the list, then extract qty /
    //    unit / price / name.
    final notList = likelyNotListLines(lines);
    final parsed = _extraction.extractAll([
      for (var i = 0; i < lines.length; i++)
        notList.contains(i) && lines[i].markStatus == MarkStatus.normal
            ? OcrLine(
                text: lines[i].text,
                bbox: lines[i].bbox,
                confidence: lines[i].confidence,
                markStatus: MarkStatus.notList,
                alternatives: lines[i].alternatives,
              )
            : lines[i],
    ]);

    // 4. Canonical resolve + confidence.
    final predictions = <GroceryPrediction>[];
    final ignored = <GroceryPrediction>[];
    final aisleByCanonicalId = <String, StoreAislesTableData?>{};
    final canonicalById = <String, CanonicalItemsTableData?>{};

    // Build the household resolution context once per scan (purchase history +
    // co-occurrence) so it is not redundantly rebuilt for every scanned line.
    final resolutionContext = await _resolver.prepareContext(
      groupId,
      listContext: listContextCanonicalIds,
    );

    for (final item in parsed) {
      var resolved = await _resolver.resolve(
        item.itemName,
        groupId,
        listContext: listContextCanonicalIds,
        context: resolutionContext,
      );
      final primaryAutoThreshold = resolved.autoThreshold ?? 0.85;
      // The one scanner weighed every reading against the names already.
      if (!_readsWithNames && resolved.score < primaryAutoThreshold) {
        for (final alternative in item.alternatives) {
          if (alternative.text.isEmpty || alternative.relativeScore < 0.05) {
            continue;
          }
          final candidate = await _resolver.resolve(
            alternative.text,
            groupId,
            listContext: listContextCanonicalIds,
            context: resolutionContext,
          );
          final candidateAutoThreshold = candidate.autoThreshold ?? 0.85;
          // Beam readings may influence the result only when local grocery and
          // household evidence can auto-accept one and it is materially better
          // than the greedy reading. Otherwise the original OCR remains the
          // reviewable result instead of being silently dictionary-corrected.
          if (candidate.score >= candidateAutoThreshold &&
              candidate.score >= resolved.score + 0.10) {
            resolved = candidate;
          }
        }
      }

      // 5. Aisle assignment. With a store selected, use its shipped layout
      //    (shopping-path sort order); otherwise fall back to the item's
      //    category as a coarse aisle label.
      String? aisle;
      int aisleSortOrder = 99;
      if (resolved.canonicalItemId != null) {
        final canonicalItemId = resolved.canonicalItemId!;
        if (storeId != null) {
          final row = aisleByCanonicalId.containsKey(canonicalItemId)
              ? aisleByCanonicalId[canonicalItemId]
              : await _db.getStoreAisle(
                  groupId: groupId,
                  storeId: storeId,
                  canonicalItemId: canonicalItemId,
                );
          if (!aisleByCanonicalId.containsKey(canonicalItemId)) {
            aisleByCanonicalId[canonicalItemId] = row;
          }
          aisle = row?.aisle;
          aisleSortOrder = row?.sortOrder ?? 99;
        }

        // Fall back to category-level default from canonical item.
        if (aisle == null) {
          final canonical = canonicalById.containsKey(canonicalItemId)
              ? canonicalById[canonicalItemId]
              : await _db.getCanonicalItemById(canonicalItemId);
          canonicalById[canonicalItemId] = canonical;
          aisle = canonical?.category;
        }
      }

      var prediction = _confidence.applyTo(
        GroceryPrediction(
          id: _uuid.v4(),
          rawText: item.rawText,
          itemName: item.itemName,
          displayName: resolved.displayName,
          bbox: item.bbox,
          canonicalItemId: resolved.canonicalItemId,
          quantity: item.quantity,
          unit: item.unit,
          priceCents: item.priceCents,
          markStatus: item.markStatus,
          alternatives: resolved.alternatives,
          aisle: aisle,
          aisleSortOrder: aisleSortOrder,
        ),
        resolved.score,
        autoThreshold: resolved.autoThreshold,
        reviewThreshold: resolved.reviewThreshold,
      );
      if (_readsWithNames) prediction = _asRead(prediction, item);

      // A shaky reading can still collide with a real alias. The resolver
      // only sees the text, so the recognizer's doubt caps it at review.
      final ocrConfidence = item.ocrConfidence;
      if (ocrConfidence != null &&
          ocrConfidence < kMinOcrConfidenceForAutoAccept &&
          prediction.confidenceLevel == ConfidenceLevel.autoAccept) {
        prediction =
            prediction.copyWith(confidenceLevel: ConfidenceLevel.review);
      }

      if (item.markStatus != MarkStatus.normal) {
        ignored.add(prediction);
      } else {
        predictions.add(prediction);
      }
    }

    // Sort by aisle order so the list follows the shopping path.
    predictions.sort((a, b) => a.aisleSortOrder.compareTo(b.aisleSortOrder));

    final needsReview = predictions.any(
      (p) => p.confidenceLevel != ConfidenceLevel.autoAccept,
    );

    return GroceryScanResult(
      // OCR boxes are expressed in this rectified image's coordinate space.
      // Keeping the matching bytes lets the optional local training collector
      // extract exact line crops without retaining the full original capture.
      imageBytes: cropped,
      items: predictions,
      ignored: ignored,
      engine: _readsWithNames
          ? 'one-scanner'
          : 'ppocrv6-small-det-medium-rec-ctc-beam-onnx',
      needsReview: needsReview,
    );
  }

  /// The one scanner reads with every name at hand, so what it says stands: a
  /// line that is no sure match keeps its own spelling rather than the nearest
  /// product's, and where the reading is in doubt its runners-up are offered.
  static GroceryPrediction _asRead(
    GroceryPrediction prediction,
    ParsedItem item,
  ) {
    final share = item.ocrConfidence ?? 0;
    final sure = share >= kMinOcrConfidenceForAutoAccept;
    final linked = prediction.confidenceLevel == ConfidenceLevel.autoAccept;
    final seen = {
      normaliseText(item.itemName),
      if (linked) normaliseText(prediction.displayName),
    };
    final others = [
      if (!sure)
        for (final other in item.alternatives)
          if (other.text.isNotEmpty && seen.add(normaliseText(other.text)))
            ResolveAlternative(displayName: other.text),
      for (final other in prediction.alternatives)
        if (seen.add(normaliseText(other.displayName))) other,
    ];
    if (linked) return prediction.copyWith(alternatives: others);
    return prediction.unlinked().copyWith(
          displayName: item.itemName,
          alternatives: others,
          confidenceScore: share,
          confidenceLevel: sure
              ? ConfidenceLevel.autoAccept
              : share >= kGuessedOcrConfidence
                  ? ConfidenceLevel.review
                  : ConfidenceLevel.ask,
        );
  }
}

/// Isolate-sendable request for the optional live-boundary crop.
class _RectifyRequest {
  const _RectifyRequest(this.bytes, this.hint);

  final Uint8List bytes;
  final CaptureCropHint? hint;
}

/// Top-level function used by [compute()] to run the portable boundary crop on
/// a worker isolate without blocking the UI thread. It is inert while
/// [kEnableBoundaryCrop] is false.
Uint8List _rectifyIsolate(_RectifyRequest req) {
  try {
    return const DocumentRectifierService()
        .rectifyWithHint(req.bytes, req.hint)
        .bytes;
  } catch (_) {
    return req.bytes;
  }
}
