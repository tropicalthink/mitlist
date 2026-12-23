// The scan eval: 65 lines as they come off a scanned shopping list
// (test/fixtures/scan_lines.jsonl: 35 handwritten, 30 printed),
// read the way the scanner reads them: extraction strips amounts and
// prices, then the production resolver links with the shipped words and the
// household's purchase history from the row. Each line ends correct (linked to the expected item),
// wrong (linked silently to another item) or missed (offered, not linked).
// Set SCAN_REPORT=1 to print every line.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/extraction_service.dart';
import 'package:mitlist/services/scan/scan_models.dart';

import '../support/memory_db.dart';
import '../support/words.dart';

const _evalPath = 'test/fixtures/scan_lines.jsonl';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('scanned list lines link to the right item', () async {
    final file = File(_evalPath);
    if (!file.existsSync()) {
      fail('eval set missing at $_evalPath: this gate must not pass vacuously');
    }
    final cases = [
      for (final line in file.readAsLinesSync())
        if (line.trim().isNotEmpty) jsonDecode(line) as Map<String, dynamic>,
    ];

    final db = memoryDb();
    addTearDown(db.close);
    attachWords(db);
    final resolver = CanonicalResolverService(db);
    final extraction = ExtractionService();
    final report = Platform.environment['SCAN_REPORT'] != null;

    var correct = 0;
    final wrong = <String>[];
    final missed = <String>[];
    for (final c in cases) {
      final raw = c['raw_text'] as String;
      final wanted = c['expected_canonical_id'] as String;
      final parsed = extraction.extract(OcrLine(text: raw));
      final counts = <String, int>{};
      for (final id
          in (c['household_purchases'] as List? ?? []).cast<String>()) {
        counts[id] = (counts[id] ?? 0) + 1;
      }
      final result = await resolver.resolve(
        parsed.itemName,
        'scan-eval-household',
        context: ResolutionContext(purchaseCounts: counts),
      );
      final linked = CanonicalLinkService.acceptedCanonicalId(result);
      final String verdict;
      if (linked == wanted) {
        correct++;
        verdict = 'ok  ';
      } else if (linked != null) {
        wrong.add('$raw → $linked (want $wanted)');
        verdict = 'WRONG';
      } else {
        missed.add(raw);
        verdict = 'miss';
      }
      if (report) {
        // ignore: avoid_print
        print('$verdict ${'${c['input_type']}'.padRight(11)} '
            '${raw.padRight(22)} ${result.score.toStringAsFixed(2)} '
            '${result.canonicalItemId} | want=$wanted');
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
const int kScanMinCorrect = 46; // measured 46 correct, 1 wrong, 18 missed
const int kScanMaxWrong = 1;
