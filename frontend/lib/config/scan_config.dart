import 'package:flutter/foundation.dart' show kIsWeb;

/// The one small scanner for phones and browsers alike. Off, phones keep the
/// first, larger models and a browser has no scanner.
///
/// `defaultValue` is the switch: tool/fetch_ocr_models.py and Dockerfile.prod
/// read it too, so turning it on here is all a phone or web build needs. One
/// build can differ with `--dart-define=MITLIST_ONE_SCANNER=true` and the same
/// name in the environment of the fetch script.
const bool kOneScanner = bool.fromEnvironment(
  'MITLIST_ONE_SCANNER',
  defaultValue: false,
);

/// Whether this device can read photos.
const bool canScanPhotos = !kIsWeb || kOneScanner;
