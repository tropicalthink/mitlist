import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/spacing.dart';
import '../chip.dart';
import '../item_icon.dart';

/// The three things nearly every household runs out of, in the app's
/// language: what an empty shopping list offers under its add line (D-79;
/// shopping lists only, D-51). One tap adds one. The catalog has no ranking
/// of first-week staples a household has not bought yet, so these are the
/// words themselves.
List<String> stapleWords(AppLocalizations l10n) =>
    [l10n.stapleMilk, l10n.stapleBread, l10n.stapleEggs];

/// Chips for the [stapleWords] not already on the list ([onList], compared
/// without case). Nothing when all of them are.
class StapleChips extends StatelessWidget {
  const StapleChips({super.key, required this.onAdd, this.onList = const {}});

  final ValueChanged<String> onAdd;
  final Set<String> onList;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final words = [
      for (final w in stapleWords(l10n))
        if (!onList.contains(w.toLowerCase())) w,
    ];
    if (words.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MitlistSpacing.md,
        MitlistSpacing.xs,
        MitlistSpacing.md,
        MitlistSpacing.sm,
      ),
      child: Wrap(
        spacing: MitlistSpacing.sm,
        runSpacing: MitlistSpacing.sm,
        children: [
          for (final word in words)
            Semantics(
              label: l10n.listStapleAdd(word),
              excludeSemantics: true,
              button: true,
              child: AppChip(
                key: ValueKey('staple-$word'),
                label: word,
                leading: ItemIcon(name: word, size: 16),
                onSelected: (_) => onAdd(word),
              ),
            ),
        ],
      ),
    );
  }
}
