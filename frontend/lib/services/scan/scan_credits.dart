import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Lists where the scanner's models come from with the app's other licences.
void addScanCredits() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      const ['PP-OCRv6, GNHK, ScaDS.AI German handwriting'],
      await rootBundle.loadString('assets/models/scan/CREDITS.txt'),
    );
  });
}
