import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'app_button.dart';
import 'app_icon.dart';
import 'empty_state.dart';

/// The one design for "this screen could not load": what failed, what to do
/// about it, and Retry. Screens wrap it to stay pull-to-refresh scrollable.
class LoadErrorState extends StatelessWidget {
  const LoadErrorState({
    super.key,
    required this.title,
    this.message,
    required this.onRetry,
  });

  /// What failed, e.g. "Couldn't load chores".
  final String title;

  /// A friendly reason; defaults to "Check your connection and try again."
  final String? message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: AppEmptyState(
        icon: AppIcon(
          name: 'alertCircleOutline',
          size: 48,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        title: title,
        description: message ?? l10n.commonCheckConnection,
        actions: [
          AppButton(
            variant: AppButtonVariant.outline,
            color: AppButtonColor.neutral,
            text: l10n.commonRetry,
            icon: const AppIcon(name: 'arrowPath'),
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}
