import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;

import 'smart_capture_flow.dart' deferred as flow;
import 'smart_capture_screen.dart' show SmartCaptureResult;

/// Fetches the camera's code while the person still chooses: a browser opens
/// a file picker only within moments of a tap, not after a slow download.
void prepareSmartCapture() => flow.loadLibrary().ignore();

Future<SmartCaptureResult?> pickSmartCapture(
  BuildContext context, {
  required ImageSource source,
  String? title,
  bool look = true,
}) async {
  await flow.loadLibrary();
  if (!context.mounted) return null;
  return flow.pickSmartCapture(context,
      source: source, title: title, look: look);
}
