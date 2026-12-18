import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../app_button.dart';
import '../app_icon.dart';
import '../item_icon.dart';
import 'list_quiet_line.dart';

/// A fully checked-off list's quiet "All done": one line that fades in once
/// the last tick has folded away, with the one thing that comes next mid-
/// errand, clearing the checked items, as a ghost button.
///
/// When the last ticked line carried a price and there is someone to split
/// with, a quiet "Split this shop?" follows (D-79): one tap records the
/// shop as an expense shared equally ([onSplitShop]).
class ListAllDonePanel extends StatelessWidget {
  const ListAllDonePanel({
    super.key,
    required this.onClearChecked,
    this.onSplitShop,
    this.pictures = true,
  });

  final VoidCallback onClearChecked;
  final VoidCallback? onSplitShop;

  /// The list draws item pictures: the words sit on the names' column, the
  /// tick in the checkboxes' one ([ListQuietLine]).
  final bool pictures;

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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: MitlistSpacing.sm,
              vertical: MitlistSpacing.xs,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: MitlistSpacing.space11 +
                      (pictures ? ItemIcon.boxWidth(context) : 0),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SizedBox(
                      width: MitlistSpacing.space11,
                      child: Center(
                        child: AppIcon(
                          name: 'checkCircle',
                          size: 20,
                          color: colorScheme.tertiary,
                        ),
                      ),
                    ),
                  ),
                ),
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
          if (onSplitShop != null)
            ListQuietLine(
              key: const ValueKey('split-shop-line'),
              pictures: pictures,
              icon: 'banknotes',
              text: l10n.listSplitShopLine,
              actionLabel: l10n.listSplitShopAction,
              onAction: onSplitShop,
            ),
        ],
      ),
    );
  }
}
