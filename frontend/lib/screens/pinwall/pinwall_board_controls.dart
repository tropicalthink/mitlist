// The board's floating controls: its label chip, Add a note and Close.

import 'package:flutter/material.dart';
import '../../moments/moment_director.dart';
import '../../theme/colors.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../l10n/app_localizations.dart';

class BoardChip extends StatelessWidget {
  const BoardChip(
      {super.key, required this.label, required this.icon, required this.dark});
  final String label;
  final IconData icon;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final bg = dark
        ? MitlistColors.neutral950.withValues(alpha: 0.72)
        : MitlistColors.pinwallBoardBorder.withValues(alpha: 0.75);
    return ClipRRect(
      borderRadius: BorderRadius.circular(MitlistTheme.radiusFull),
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: MitlistSpacing.md, vertical: MitlistSpacing.xs + 2),
        color: bg,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: MitlistColors.surfaceSoft),
            const SizedBox(width: MitlistSpacing.xs),
            // Flexible so a long localized label at a large text size ellipsizes
            // instead of overflowing the chip off the side of the board.
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: MitlistColors.surfaceSoft,
                    ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Add-note button + composer sheet ────────────────────────────────────────

class BoardAddNoteButton extends StatelessWidget {
  const BoardAddNoteButton({
    super.key,
    required this.dark,
    required this.compact,
    required this.onTap,
  });
  final bool dark;

  /// On a phone the top row has no room for the words: a plus, named for
  /// screen readers and on long press.
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final bg = dark
        ? MitlistColors.neutral950.withValues(alpha: 0.72)
        : MitlistColors.pinwallBoardBorder.withValues(alpha: 0.75);
    return Semantics(
      button: true,
      label: l10n.pinwallAddNote,
      child: GestureDetector(
        onTap: onTap,
        child: compact
            ? Tooltip(
                message: l10n.pinwallAddNote,
                excludeFromSemantics: true,
                child: Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius:
                        BorderRadius.circular(MitlistTheme.radiusFull),
                  ),
                  child: const Icon(Icons.add,
                      size: 20, color: MitlistColors.surfaceSoft),
                ),
              )
            : Container(
                height: 44,
                padding:
                    const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(MitlistTheme.radiusFull),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.push_pin_outlined,
                        size: 16, color: MitlistColors.surfaceSoft),
                    const SizedBox(width: MitlistSpacing.xs),
                    Flexible(
                      child: Text(
                        l10n.pinwallAddNote,
                        style:
                            Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: MitlistColors.surfaceSoft,
                                ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

// ─── Close button ─────────────────────────────────────────────────────────────

class BoardCloseButton extends StatelessWidget {
  const BoardCloseButton(
      {super.key, required this.dark, required this.onClose});
  final bool dark;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final bg = dark
        ? MitlistColors.neutral950.withValues(alpha: 0.72)
        : MitlistColors.pinwallBoardBorder.withValues(alpha: 0.75);
    return Semantics(
      button: true,
      label: l10n.pinwallCloseBoard,
      child: GestureDetector(
        onTap: () {
          MomentDirector.of(context).touch();
          onClose();
        },
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(MitlistTheme.radiusFull),
          ),
          child: const Icon(Icons.close,
              size: 18, color: MitlistColors.surfaceSoft),
        ),
      ),
    );
  }
}
