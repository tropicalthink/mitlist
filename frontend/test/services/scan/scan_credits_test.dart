import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/scan/scan_credits.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the licences page credits the models and the handwriting', () async {
    addScanCredits();
    final entries = await LicenseRegistry.licenses
        .where((entry) => entry.packages.single.startsWith('PP-OCRv6'))
        .toList();
    final text =
        entries.single.paragraphs.map((paragraph) => paragraph.text).join('\n');
    for (final name in ['PaddlePaddle', 'GNHK', 'ScaDS.AI', 'CC BY 4.0']) {
      expect(text, contains(name));
    }
    expect(text, contains('Apache License'));
  });
}
