import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../l10n/app_localizations.dart';
import '../../services/scan/capture_preprocessor_service.dart';
import '../../utils/inline_camera_route.dart';
import 'live_smart_capture_screen.dart';
import 'smart_capture_screen.dart';

/// Nothing to fetch on a phone.
void prepareSmartCapture() {}

Future<SmartCaptureResult?> pickSmartCapture(
  BuildContext context, {
  required ImageSource source,
  String? title,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final resolvedTitle = title ?? l10n.smartCaptureLaunchTitle;
  // A browser opens the phone's own camera from the picker below.
  if (source == ImageSource.camera && !kIsWeb) {
    return pushInlineCamera<SmartCaptureResult>(
      context,
      builder: (_) => LiveSmartCaptureScreen(title: resolvedTitle),
    );
  }

  final picker = ImagePicker();
  final picked = await picker.pickImage(
    source: source,
    maxWidth: 2200,
    maxHeight: 2200,
    imageQuality: 96,
  );
  if (picked == null || !context.mounted) return null;

  final originalBytes = await picked.readAsBytes();
  final processed = await preprocessCaptureInBackground(originalBytes);
  if (!context.mounted) return null;

  return Navigator.of(context).push<SmartCaptureResult>(
    MaterialPageRoute(
      builder: (_) => SmartCaptureScreen(
        title: resolvedTitle,
        originalPath: picked.path,
        originalBytes: processed.originalBytes,
        processedBytes: processed.processedBytes,
        quality: processed.quality,
        cropHint: null, // Gallery picks have no live boundary detection.
      ),
    ),
  );
}
