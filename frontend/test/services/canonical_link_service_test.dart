import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/resolution/resolution_features.dart';

class _Answers implements CanonicalResolverService {
  _Answers(this.id);
  final String id;

  @override
  Future<ResolveResult> resolve(String extractedName, String groupId,
          {List<String> listContext = const [],
          ResolutionContext? context}) async =>
      ResolveResult(canonicalItemId: id, displayName: id, score: 0.99);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a word the catalog has nothing for is not linked to its neighbour',
      () async {
    Future<String?> link(String name, String id) =>
        CanonicalLinkService(_Answers(id)).resolveHighConfidence(name, 'g');
    expect(await link('Rosinen', 'raisin_braid'), isNull);
    expect(await link('Kuchen', 'kitchen_cleaner'), isNull);
    expect(await link('Milch', 'milk'), 'milk');
    expect(await link('Sprudel', 'mineral_water'), 'mineral_water');
    expect(await link('Rosinenbrot', 'raisin_bread'), 'raisin_bread');
    // The household's own item for it.
    const own = '6f1c2b0e-9a3d-4c55-8e21-0d7b6a1f2c3e';
    expect(await link('Rosinen', own), own);
  });

  group('CanonicalLinkService acceptance', () {
    test('accepts a candidate at its calibrated auto threshold', () {
      const result = ResolveResult(
        canonicalItemId: 'milk',
        displayName: 'Milk',
        score: 0.91,
        autoThreshold: 0.91,
      );

      expect(CanonicalLinkService.acceptedCanonicalId(result), 'milk');
    });

    test('rejects a candidate below its calibrated auto threshold', () {
      const result = ResolveResult(
        canonicalItemId: 'milk',
        displayName: 'Milk',
        score: 0.90,
        autoThreshold: 0.91,
      );

      expect(CanonicalLinkService.acceptedCanonicalId(result), isNull);
    });

    test('uses the conservative default when calibration is absent', () {
      const uncertain = ResolveResult(
        canonicalItemId: 'milk',
        displayName: 'Milk',
        score: 0.84,
      );
      const confident = ResolveResult(
        canonicalItemId: 'milk',
        displayName: 'Milk',
        score: 0.85,
      );

      expect(CanonicalLinkService.acceptedCanonicalId(uncertain), isNull);
      expect(CanonicalLinkService.acceptedCanonicalId(confident), 'milk');
    });
  });
}
