import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/background_uploads.dart';
import 'spinner.dart';

/// A photo on its way to the server, painted from this device: a spinner
/// while it uploads; when it failed, a retry the whole tile answers.
class PendingPhotoTile extends StatelessWidget {
  const PendingPhotoTile({
    super.key,
    required this.photo,
    required this.onRetry,
    required this.cacheWidth,
  });

  final PendingPhoto photo;
  final VoidCallback onRetry;
  final int cacheWidth;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final failed = photo.failed;
    return Semantics(
      label:
          failed ? l10n.pinwallPhotoUploadFailed : l10n.pinwallPhotoUploading,
      button: failed,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: failed ? onRetry : null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.memory(
              photo.bytes,
              fit: BoxFit.cover,
              cacheWidth: cacheWidth,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) =>
                  ColoredBox(color: scheme.surfaceContainerLow),
            ),
            ColoredBox(
              color: scheme.surface.withValues(alpha: failed ? 0.6 : 0.3),
            ),
            Center(
              child: failed
                  ? Icon(Icons.refresh, size: 18, color: scheme.error)
                  : AppSpinner(size: AppSpinnerSize.sm, color: scheme.primary),
            ),
          ],
        ),
      ),
    );
  }
}
