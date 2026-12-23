import 'package:flutter/foundation.dart' show kIsWeb;

/// The one small scanner for phones and browsers alike
/// (`--dart-define=MITLIST_ONE_SCANNER=true`). Off, phones keep the first,
/// larger models and a browser has no scanner.
const bool kOneScanner = bool.fromEnvironment('MITLIST_ONE_SCANNER');

/// Whether this device can read photos.
const bool canScanPhotos = !kIsWeb || kOneScanner;
