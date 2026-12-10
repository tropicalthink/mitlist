// The scan eval: 65 lines as they come off a scanned shopping list
// (intelligence/ml/data/resolution_eval.jsonl: 35 handwritten, 30 printed),
// read the way the scanner reads them: extraction strips amounts and
// prices, then the production resolver links against the real bundled
// reference database and embedder, with the household's purchase history
// from the row. Each line ends correct (linked to the expected item),
// wrong (linked silently to another item) or missed (offered, not linked).
// Set SCAN_REPORT=1 to print every line.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/extraction_service.dart';
import 'package:mitlist/services/scan/resolution/eval_harness.dart';
import 'package:mitlist/services/scan/resolution/resolution_features.dart';
import 'package:mitlist/services/scan/scan_models.dart';
import 'package:mitlist/services/scan/static_embedding_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/storage/grocery_reference_database.dart';

import '../support/grocery_seed_test_helper.dart';

const _evalPath = '../intelligence/ml/data/resolution_eval.jsonl';

String _installReferenceDb() {
  final dir = Directory.systemTemp.createTempSync('scan-eval-ref');
  final path = '${dir.path}/grocery_ref.sqlite';
  final gz = File('assets/grocery/grocery_ref.sqlite.gz').readAsBytesSync();
  File(path).writeAsBytesSync(gzip.decode(gz));
  return path;
}

StaticEmbeddingService _realEmbedder() {
  final vocab =
      jsonDecode(File('assets/grocery/embedder_vocab.json').readAsStringSync())
          as Map<String, dynamic>;
  final catalog =
      jsonDecode(File('assets/grocery/catalog_vectors.json').readAsStringSync())
          as Map<String, dynamic>;
  List<Float32List> dequantise(List rows, int dim, double scale) => [
        for (final row in rows)
          Float32List.fromList([
            for (var i = 0; i < dim; i++) ((row as List)[i] as num) * scale,
          ]),
      ];
  return StaticEmbeddingService()
    ..seedForTest(
      vocab: (vocab['vocab'] as List).cast<String>(),
      vocabVectors: dequantise(vocab['vectors_int8'] as List,
          vocab['dim'] as int, (vocab['scale'] as num).toDouble()),
      itemIds: (catalog['item_ids'] as List).cast<String>(),
      catalogVectors: dequantise(catalog['vectors_int8'] as List,
          catalog['dim'] as int, (catalog['scale'] as num).toDouble()),
    );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('scanned list lines link to the right item', () async {
    final file = File(_evalPath);
    if (!file.existsSync()) {
      fail('eval set missing at $_evalPath: this gate must not pass vacuously');
    }
    final cases = ResolutionEvalCase.parseJsonl(file.readAsStringSync());

    final db = memoryDb();
    addTearDown(db.close);
    db.attachReference(GroceryReferenceDatabase.open(_installReferenceDb()));
    final resolver = CanonicalResolverService(db,
        embedder: _realEmbedder(), useEnsemble: true);
    final extraction = ExtractionService();
    final report = Platform.environment['SCAN_REPORT'] != null;

    var correct = 0;
    final wrong = <String>[];
    final missed = <String>[];
    for (final c in cases) {
      final parsed = extraction.extract(OcrLine(text: c.rawText));
      final counts = <String, int>{};
      for (final id in c.householdPurchases) {
        counts[id] = (counts[id] ?? 0) + 1;
      }
      final result = await resolver.resolve(
        parsed.itemName,
        'scan-eval-household',
        context: ResolutionContext(purchaseCounts: counts),
      );
      final linked = CanonicalLinkService.acceptedCanonicalId(result);
      final String verdict;
      if (linked == c.expectedCanonicalId) {
        correct++;
        verdict = 'ok  ';
      } else if (linked != null) {
        wrong.add('${c.rawText} → $linked (want ${c.expectedCanonicalId})');
        verdict = 'WRONG';
      } else {
        missed.add(c.rawText);
        verdict = 'miss';
      }
      if (report) {
        // ignore: avoid_print
        print('$verdict ${c.inputType.padRight(11)} '
            '${c.rawText.padRight(22)} ${result.score.toStringAsFixed(2)} '
            '${result.canonicalItemId} | want=${c.expectedCanonicalId}');
      }
    }
    // ignore: avoid_print
    print('scan eval: ${cases.length} lines, correct $correct, '
        'wrong ${wrong.length}, missed ${missed.length}');
    // ignore: avoid_print
    print('wrong: $wrong');

    expect(cases, hasLength(65));
    expect(wrong.length, lessThanOrEqualTo(kScanMaxWrong),
        reason: 'a scanned line linked silently to the wrong item');
    expect(correct, greaterThanOrEqualTo(kScanMinCorrect));
  }, timeout: const Timeout(Duration(minutes: 5)));
}

/// Measured; raise them when the resolver or catalog improves, never lower
/// them to pass.
const int kScanMinCorrect = 44; // measured 44 correct, 2 wrong, 19 missed
const int kScanMaxWrong = 2;
