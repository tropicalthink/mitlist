import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../moments/line_ink.dart';
import '../../moments/pieces/closing_line.dart';
import 'list_quiet_line.dart';

/// A fully checked-off list's close (plan 072, tier 2): an ink line under
/// the list in the hand of whoever finished it, then one quiet line with
/// the one thing that comes next mid-errand, clearing the checked items.
///
/// [closing] is the moment's words ("All 14 done, between you and Sam.") when the
/// last line was ticked just now and the director let it speak; otherwise
/// the plain "All checked off". [drawNow] draws the ink line as the list is
/// finished; a list opened already finished shows it drawn.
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
    this.closing,
    this.drawNow = false,
    this.ink,
  });

  final VoidCallback onClearChecked;
  final VoidCallback? onSplitShop;

  /// The list draws item pictures: the words sit on the names' column, the
  /// tick in the checkboxes' one ([ListQuietLine]).
  final bool pictures;
  final String? closing;
  final bool drawNow;
  final LineInk? ink;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final lineInk = ink ?? LineInk.plain(Theme.of(context).colorScheme);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClosingLine(
          hand: lineInk.hand,
          ink: lineInk.ink,
          text: closing,
          fallbackText: l10n.listDetailAllCheckedOff,
          actionLabel: l10n.listDetailClearChecked,
          onAction: onClearChecked,
          play: drawNow,
          pictures: pictures,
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
    );
  }
}
