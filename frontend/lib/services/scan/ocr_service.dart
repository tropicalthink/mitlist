import 'dart:typed_data';

import 'ppocr_inference_native.dart'
    if (dart.library.js_interop) 'ppocr_inference_web.dart';
import 'scan_models.dart';

/// Cross-platform, fully offline PP-OCRv6 service.
///
/// Android and iOS use the same bundled detector, recognizer, ONNX Runtime CPU
/// execution, and Dart pre/post-processing implementation.
class OcrService {
  OcrService() : _inference = PpOcrInference();

  final PpOcrInference _inference;

  /// Reads [imageBytes]. A [OcrPageKind.list] prefers the household's own
  /// words in [household] (each spelling and how often it was used, see
  /// AppDatabase.getHouseholdVocabulary) wherever the pixels support them; a
  /// [OcrPageKind.document] is read as it stands. [onSeen] follows a list
  /// while it is read (the one scanner only).
  Future<List<OcrLine>> recognise(
    Uint8List imageBytes, {
    Map<String, int> household = const {},
    OcrPageKind kind = OcrPageKind.list,
    void Function(PageSeen seen)? onSeen,
  }) =>
      _inference.recognise(imageBytes,
          household: household, kind: kind, onSeen: onSeen);

  Future<List<OcrLine>> recogniseFromPath(String path) =>
      _inference.recogniseFromPath(path);

  Future<void> dispose() => _inference.dispose();
}
