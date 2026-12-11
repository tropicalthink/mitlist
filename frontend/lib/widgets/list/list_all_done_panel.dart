import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../app_button.dart';
import '../app_icon.dart';

/// A fully checked-off list's quiet "All done": one line that fades in once
/// the last tick has folded away, with the one thing that comes next mid-
/// errand, clearing the checked items, as a ghost button.
class ListAllDonePanel extends StatelessWidget {
  const ListAllDonePanel({super.key, required this.onClearChecked});

  final VoidCallback onClearChecked;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: reduceMotion ? 1 : 0, end: 1),
      duration: reduceMotion ? Duration.zero : MitlistAnimations.medium,
      curve: MitlistAnimations.easeEnter,
      builder: (context, t, child) => Opacity(opacity: t, child: child),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.md,
          vertical: MitlistSpacing.sm,
        ),
        child: Row(
          children: [
            AppIcon(name: 'checkCircle', size: 20, color: colorScheme.tertiary),
            const SizedBox(width: MitlistSpacing.sm),
            Expanded(
              child: Text(
                l10n.listDetailAllCheckedOff,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            AppButton(
              text: l10n.listDetailClearChecked,
              variant: AppButtonVariant.ghost,
              color: AppButtonColor.neutral,
              onPressed: onClearChecked,
            ),
          ],
        ),
      ),
    );
  }
}
