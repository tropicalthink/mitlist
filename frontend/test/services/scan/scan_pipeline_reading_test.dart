import 'dart:typed_data';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/ocr_service.dart';
import 'package:mitlist/services/scan/scan_models.dart';
import 'package:mitlist/services/scan/scan_pipeline_service.dart';
import 'package:mitlist/storage/app_database.dart';

class _Reader extends OcrService {
  _Reader(this.lines);
  final List<OcrLine> lines;

  @override
  Future<List<OcrLine>> recognise(
    Uint8List imageBytes, {
    Map<String, int> household = const {},
    OcrPageKind kind = OcrPageKind.list,
    void Function(PageSeen seen)? onSeen,
  }) async =>
      lines;
}

/// Knows Milk for sure and takes anything else for Challah, half sure.
class _Resolver extends CanonicalResolverService {
  _Resolver(super.db);

  @override
  Future<ResolutionContext> prepareContext(String groupId) async =>
      const ResolutionContext();

  @override
  Future<ResolveResult> resolve(
    String itemName,
    String groupId, {
    ResolutionContext? context,
  }) async =>
      itemName == 'Milk'
          ? const ResolveResult(
              canonicalItemId: 'milk', displayName: 'Milk', score: 1)
          : const ResolveResult(
              canonicalItemId: 'challah', displayName: 'Challah', score: 0.6);
}

void main() {
  Future<GroceryPrediction> scan(OcrLine line) async {
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final result = await ScanPipelineService(
      db: db,
      ocr: _Reader([line]),
      resolver: _Resolver(db),
      readsWithNames: true,
    ).run(imageBytes: Uint8List(0), groupId: 'g');
    return result.items.single;
  }

  test('a word read surely keeps its spelling, whatever looks like it',
      () async {
    final item = await scan(const OcrLine(text: 'Klah', confidence: 0.93));
    expect(item.listName, 'Klah');
    expect(item.listCanonicalItemId, isNull);
    expect(item.confidenceLevel, ConfidenceLevel.autoAccept);
  });

  test('a doubtful reading asks, and offers its runners-up', () async {
    final item = await scan(const OcrLine(
      text: 'comin',
      confidence: 0.55,
      alternatives: [
        OcrAlternative(text: 'cumin', relativeScore: 0.8),
        OcrAlternative(text: 'Comin', relativeScore: 0.2),
      ],
    ));
    expect(item.listName, 'comin');
    expect(item.confidenceLevel, ConfidenceLevel.review);
    expect(
        [for (final other in item.alternatives) other.displayName], ['cumin']);
    expect(item.alternatives.single.canonicalItemId, isNull);
  });

  test('a sure reading keeps its runners-up, and every line its place',
      () async {
    final item = await scan(const OcrLine(
      text: 'Milk',
      confidence: 0.95,
      place: OcrPlace(50, 40, 80, 20, 0.1),
      alternatives: [OcrAlternative(text: 'Silk', relativeScore: 0.1)],
    ));
    expect(item.confidenceLevel, ConfidenceLevel.autoAccept);
    expect(item.alternatives.single.displayName, 'Silk');
    expect(item.place!.width, 80);
    expect(item.copyWith(quantity: 2).place, same(item.place));
    expect(item.unlinked().place, same(item.place));
  });

  test('a known item read in doubt is linked but still wants a look', () async {
    final item = await scan(const OcrLine(text: 'Milk', confidence: 0.5));
    expect(item.canonicalItemId, 'milk');
    expect(item.confidenceLevel, ConfidenceLevel.review);
  });

  test('a guess is asked about', () async {
    final item = await scan(const OcrLine(text: 'Mxqv', confidence: 0.2));
    expect(item.confidenceLevel, ConfidenceLevel.ask);
    expect(item.listName, 'Mxqv');
  });
}
