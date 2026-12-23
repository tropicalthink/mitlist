import 'dart:typed_data';

import 'ocr_line.dart';
import 'resolve_result.dart';

export 'ocr_line.dart';

/// How likely the one scanner's reading of a line must be before the review
/// shows it as settled. Below, it is marked as unsure and offers the
/// runners-up: an invented item costs more than a second look. At 0.85 about
/// one settled line in twelve is wrong or no item at all (tune, new household),
/// at 0.7 one in eight.
const double kSureReading = 0.85;

/// Below this a reading is more often wrong, or no item at all, than right
/// (tune, new household: 20 right, 45 wrong, 34 no item): the check leaves it
/// out until the person says what it is.
const double kGuessedReading = 0.5;

/// Confidence level drives how the review screen treats a prediction.
enum ConfidenceLevel {
  /// > 0.85 — auto-accepted, shown in green, no user action required.
  autoAccept,

  /// 0.50–0.85 — shown in yellow, user should confirm or correct.
  review,

  /// < 0.50 or completely unknown — shown in red, user must resolve.
  ask,
}

/// Structured extraction output for one raw line.
class ParsedItem {
  final String rawText;
  final String itemName;
  final OcrBBox? bbox;
  final OcrPlace? place;
  final double quantity;
  final String unit;
  final int? priceCents;
  final MarkStatus markStatus;
  final List<OcrAlternative> alternatives;

  /// The recognizer's own confidence in the line text, when it reported one.
  final double? ocrConfidence;

  const ParsedItem({
    required this.rawText,
    required this.itemName,
    this.bbox,
    this.place,
    this.quantity = 1,
    this.unit = '',
    this.priceCents,
    this.markStatus = MarkStatus.normal,
    this.alternatives = const [],
    this.ocrConfidence,
  });
}

/// One resolved grocery item — the output the review screen operates on.
class GroceryPrediction {
  final String id;
  final String rawText;

  /// The OCR line with bullets, quantity, unit and price stripped. Null for
  /// predictions that did not come from OCR (suggestions, tests).
  final String? itemName;
  final String displayName;
  final OcrBBox? bbox;

  /// Where it stands on the photo.
  final OcrPlace? place;
  final String? canonicalItemId;
  final double quantity;
  final String unit;
  final int? priceCents;
  final ConfidenceLevel confidenceLevel;
  final double confidenceScore;
  final MarkStatus markStatus;
  final List<ResolveAlternative> alternatives;
  final String? aisle;
  final int aisleSortOrder;
  final bool userConfirmed;

  const GroceryPrediction({
    required this.id,
    required this.rawText,
    this.itemName,
    required this.displayName,
    this.bbox,
    this.place,
    this.canonicalItemId,
    this.quantity = 1,
    this.unit = '',
    this.priceCents,
    this.confidenceLevel = ConfidenceLevel.ask,
    this.confidenceScore = 0,
    this.markStatus = MarkStatus.normal,
    this.alternatives = const [],
    this.aisle,
    this.aisleSortOrder = 99,
    this.userConfirmed = false,
  });

  GroceryPrediction copyWith({
    String? displayName,
    String? canonicalItemId,
    double? quantity,
    String? unit,
    ConfidenceLevel? confidenceLevel,
    double? confidenceScore,
    String? aisle,
    int? aisleSortOrder,
    List<ResolveAlternative>? alternatives,
    bool? userConfirmed,
  }) {
    return GroceryPrediction(
      id: id,
      rawText: rawText,
      itemName: itemName,
      displayName: displayName ?? this.displayName,
      bbox: bbox,
      place: place,
      canonicalItemId: canonicalItemId ?? this.canonicalItemId,
      quantity: quantity ?? this.quantity,
      unit: unit ?? this.unit,
      priceCents: priceCents,
      confidenceLevel: confidenceLevel ?? this.confidenceLevel,
      confidenceScore: confidenceScore ?? this.confidenceScore,
      markStatus: markStatus,
      alternatives: alternatives ?? this.alternatives,
      aisle: aisle ?? this.aisle,
      aisleSortOrder: aisleSortOrder ?? this.aisleSortOrder,
      userConfirmed: userConfirmed ?? this.userConfirmed,
    );
  }

  /// This line without the grocery item it was taken for.
  GroceryPrediction unlinked() => GroceryPrediction(
        id: id,
        rawText: rawText,
        itemName: itemName,
        displayName: displayName,
        bbox: bbox,
        place: place,
        quantity: quantity,
        unit: unit,
        priceCents: priceCents,
        confidenceLevel: confidenceLevel,
        confidenceScore: confidenceScore,
        markStatus: markStatus,
        alternatives: alternatives,
        aisle: aisle,
        aisleSortOrder: aisleSortOrder,
        userConfirmed: userConfirmed,
      );

  /// What was written on the list, without bullets or quantities.
  String get cleanName {
    final name = itemName?.trim();
    return name == null || name.isEmpty ? rawText.trim() : name;
  }

  /// An unconfirmed low-confidence match: the resolver's guess is only a hint,
  /// so the review shows, and the list receives, what was actually written.
  bool get leadsWithWrittenText =>
      !userConfirmed &&
      confidenceLevel == ConfidenceLevel.ask &&
      cleanName.isNotEmpty;

  /// The name added to the list — always the headline the review shows.
  String get listName => leadsWithWrittenText ? cleanName : displayName;

  /// Only a match the person can see as the headline is linked.
  String? get listCanonicalItemId =>
      leadsWithWrittenText ? null : canonicalItemId;
}

/// The full output of `ScanPipelineService.run`.
class GroceryScanResult {
  final Uint8List? imageBytes;
  final List<GroceryPrediction> items;
  final List<GroceryPrediction> ignored;
  final String engine;
  final bool needsReview;

  const GroceryScanResult({
    this.imageBytes,
    required this.items,
    this.ignored = const [],
    this.engine = 'ppocrv6-small-det-medium-rec-onnx-fp16w',
    this.needsReview = false,
  });
}
