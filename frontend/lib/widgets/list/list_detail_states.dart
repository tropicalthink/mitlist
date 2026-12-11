import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/spacing.dart';
import '../alert.dart';
import '../app_button.dart';

/// Error state for the list detail screen: the failure message, Retry, and
/// Back to leave the list.
class ListDetailErrorView extends StatelessWidget {
  const ListDetailErrorView({
    super.key,
    required this.message,
    required this.onRetry,
    required this.onDismiss,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppAlert(type: AppAlertType.error, message: message),
            const SizedBox(height: MitlistSpacing.md),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: MitlistSpacing.md,
              runSpacing: MitlistSpacing.sm,
              children: [
                AppButton(
                  text: l10n.commonRetry,
                  variant: AppButtonVariant.outline,
                  onPressed: onRetry,
                ),
                AppButton(
                  text: l10n.commonBack,
                  variant: AppButtonVariant.ghost,
                  onPressed: onDismiss,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
