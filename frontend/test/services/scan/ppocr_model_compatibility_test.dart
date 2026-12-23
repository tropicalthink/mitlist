import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:onnxruntime/onnxruntime.dart';

/// Loads and runs the reader's models through the app's own ONNX Runtime
/// plugin. Needs the runtime version the phones ship (1.20.0) on the library
/// path, so it runs by hand:
///
///     LD_LIBRARY_PATH=<folder with libonnxruntime.so.1.20.0> \
///       RUN_PPOCR_MODEL_COMPATIBILITY=1 \
///       flutter test test/services/scan/ppocr_model_compatibility_test.dart
void main() {
  const old = 'assets/models/ocr', one = 'assets/models/scan';
  // The four the switch may leave in the app, with the page or line they read
  // and how many rows and columns come back.
  final models = {
    '$old/ppocrv6_small_det/inference.onnx': ([1, 3, 64, 96], [1, 1, 64, 96]),
    '$old/ppocrv6_medium_rec/inference.onnx': ([1, 3, 48, 96], null),
    '$one/detector.onnx': ([1, 3, 64, 96], [1, 1, 64, 96]),
    '$one/list_detector.onnx': ([1, 3, 64, 96], [1, 1, 64, 96]),
    '$one/recognizer.onnx': ([1, 3, 48, 96], null),
  };

  final runCompatibility =
      Platform.environment['RUN_PPOCR_MODEL_COMPATIBILITY'] == '1';

  test('bundled PP-OCRv6 graphs run in the shipped ONNX Runtime', () {
    OrtEnv.instance.init();
    final options = OrtSessionOptions()
      ..setIntraOpNumThreads(2)
      ..setInterOpNumThreads(1)
      ..setSessionGraphOptimizationLevel(GraphOptimizationLevel.ortEnableAll);
    var ran = 0;
    try {
      for (final MapEntry(key: path, value: (shape, expected))
          in models.entries) {
        if (!File(path).existsSync()) continue;
        final session = OrtSession.fromFile(File(path), options);
        final data = Float32List(shape.reduce((a, b) => a * b));
        for (var i = 0; i < data.length; i++) {
          data[i] = (i % 7) / 7;
        }
        final input = OrtValueTensor.createTensorWithDataList(data, shape);
        final run = OrtRunOptions();
        try {
          expect(session.inputNames, ['x']);
          final output = session.run(run, {'x': input}).single!;
          final tensor = output as OrtValueTensor;
          if (expected != null) expect(tensor.shape, expected);
          final floats = tensor.floats;
          expect(floats.length, tensor.shape.reduce((a, b) => a * b));
          expect(floats.every((v) => v.isFinite), isTrue);
          // The same numbers as the slow way, in the same places.
          var flat = tensor.value as List;
          while (flat.first is List) {
            flat = [for (final part in flat) ...part as List];
          }
          expect(floats, flat);
          output.release();
          ran++;
        } finally {
          input.release();
          run.release();
          session.release();
        }
      }
      expect(ran, greaterThan(1));
    } finally {
      options.release();
      OrtEnv.instance.release();
    }
  },
      skip: runCompatibility
          ? false
          : 'Set RUN_PPOCR_MODEL_COMPATIBILITY=1 for the native graph check.');
}
