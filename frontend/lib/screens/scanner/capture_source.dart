import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/spacing.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/spinner.dart';
import 'smart_capture_flow.dart'
    if (dart.library.js_interop) 'smart_capture_deferred.dart';

/// Asks whether to take a photo or pick one from the gallery.
Future<ImageSource?> pickCaptureSource(
  BuildContext context, {
  required String title,
}) {
  final l10n = AppLocalizations.of(context)!;
  prepareSmartCapture();
  return showAppBottomSheet<ImageSource>(
    context: context,
    title: title,
    body: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const AppIcon(name: 'devicePhoneMobile'),
          title: Text(l10n.scanTakePhoto),
          onTap: () => Navigator.of(context).pop(ImageSource.camera),
        ),
        ListTile(
          leading: const AppIcon(name: 'eye'),
          title: Text(l10n.scanChooseFromGallery),
          onTap: () => Navigator.of(context).pop(ImageSource.gallery),
        ),
      ],
    ),
  );
}

/// A blocking "reading…" panel over the whole app while a photo is read on
/// the device. Close it with the returned function, which removes this panel
/// and nothing else: a page pushed over it meanwhile stays, and when a page
/// swap already took it away with the page below, closing does nothing.
VoidCallback showScanProgress(BuildContext context, String message) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
    context: context,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    barrierColor: Theme.of(context).dialogTheme.barrierColor ?? Colors.black54,
    barrierDismissible: false,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    builder: (dialogContext) {
      final colorScheme = Theme.of(dialogContext).colorScheme;
      final textTheme = Theme.of(dialogContext).textTheme;
      return PopScope(
        canPop: false,
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: MitlistSpacing.lg,
              vertical: MitlistSpacing.md,
            ),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppSpinner(size: AppSpinnerSize.lg),
                const SizedBox(height: MitlistSpacing.md),
                Text(message, style: textTheme.bodyMedium),
              ],
            ),
          ),
        ),
      );
    },
  );
  unawaited(navigator.push(route));
  return () {
    if (navigator.mounted && route.isActive) navigator.removeRoute(route);
  };
}
