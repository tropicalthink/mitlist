import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/scan_config.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/ocr_provider.dart';
import '../../services/scan/scan_models.dart';
import '../../widgets/app_toast.dart';
import 'smart_capture_launcher.dart';
import 'smart_capture_screen.dart';

/// A photographed page, the text read from it, and what was made of it.
class DocumentPhoto<T> {
  const DocumentPhoto({
    required this.capture,
    required this.lines,
    required this.result,
  });

  final SmartCaptureResult capture;
  final List<OcrLine> lines;
  final T result;
}

/// Whether this device can read photos.
bool get canReadDocumentPhotos => canScanPhotos;

/// Takes or picks a photo of a printed page (a receipt, a recipe) and reads
/// it on the device, as written: no household vocabulary, nothing sent off
/// the phone. [interpret] turns the lines into what the caller needs while
/// the "reading" panel is still up. Returns null when the person backs out
/// or nothing could be read; the failure toast is shown here. With
/// [keepPhoto] a photo that could not be read comes back all the same, with no
/// lines and nothing said: the paper may be gone by now.
Future<DocumentPhoto<T>?> captureDocumentPhoto<T>(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required String readingMessage,
  required Future<T> Function(List<OcrLine> lines) interpret,
  bool keepPhoto = false,
}) async {
  final source = await pickCaptureSource(context, title: title);
  if (source == null || !context.mounted) return null;

  final capture = await pickSmartCapture(context, source: source, title: title);
  if (capture == null || !context.mounted) return null;

  return readDocumentPhoto(
    context,
    ref,
    capture: capture,
    readingMessage: readingMessage,
    interpret: interpret,
    keepPhoto: keepPhoto,
  );
}

/// Reads [capture] behind the "reading" panel; see [captureDocumentPhoto].
Future<DocumentPhoto<T>?> readDocumentPhoto<T>(
  BuildContext context,
  WidgetRef ref, {
  required SmartCaptureResult capture,
  required String readingMessage,
  required Future<T> Function(List<OcrLine> lines) interpret,
  bool keepPhoto = false,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final closeProgress = showScanProgress(context, readingMessage);
  List<OcrLine> lines = const [];
  T? result;
  try {
    lines = await ref.read(ocrServiceProvider).recognise(
          capture.originalBytes,
          kind: OcrPageKind.document,
        );
    if (lines.isNotEmpty) result = await interpret(lines);
  } catch (e, stack) {
    debugPrint('document photo read failed: $e\n$stack');
    lines = const [];
  }
  closeProgress();
  if (!context.mounted) return null;

  if (lines.isEmpty && keepPhoto) {
    result = await interpret(const []);
    return DocumentPhoto(capture: capture, lines: lines, result: result as T);
  }
  if (lines.isEmpty) {
    AppToast.error(context, l10n.scanCouldNotProcess);
    return null;
  }
  return DocumentPhoto(capture: capture, lines: lines, result: result as T);
}
