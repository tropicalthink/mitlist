import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../chip.dart';
import '../item_icon.dart';

/// What nearly every household runs out of, most common first, in the app's
/// language: what an empty shopping list offers under its add line (D-79;
/// shopping lists only, D-51). The catalog has no ranking of first-week
/// staples a household has not bought yet, so these are the words
/// themselves.
List<String> stapleWords(AppLocalizations l10n) => [
      l10n.stapleMilk,
      l10n.stapleBread,
      l10n.stapleEggs,
      l10n.stapleButter,
      l10n.stapleBananas,
      l10n.stapleCoffee,
    ];

/// How many staples the row offers at once.
const kStapleChipCount = 3;

/// The height under the app bar from which the row is offered: the add line,
/// the row and one line of the list. With less (a small phone's keyboard, the
/// offline bar) it would be cut off, over a list with nothing to see.
const kStapleChipsRoom = 150.0;

/// The first [kStapleChipCount] [stapleWords] not already on the list
/// ([onList], compared without case).
List<String> staplesToOffer(AppLocalizations l10n, Set<String> onList) => [
      for (final w in stapleWords(l10n))
        if (!onList.contains(w.toLowerCase())) w,
    ].take(kStapleChipCount).toList();

/// A steady row of three staple chips: one tap adds one, and the next staple
/// takes its place, so the row keeps its shape while the list starts.
/// Nothing when every staple is on the list.
class StapleChips extends StatefulWidget {
  const StapleChips({
    super.key,
    required this.onAdd,
    this.onList = const {},
    this.padding = const EdgeInsets.fromLTRB(
      MitlistSpacing.md,
      MitlistSpacing.xs,
      MitlistSpacing.md,
      MitlistSpacing.sm,
    ),
  });

  final ValueChanged<String> onAdd;
  final Set<String> onList;
  final EdgeInsetsGeometry padding;

  @override
  State<StapleChips> createState() => _StapleChipsState();
}

class _StapleChipsState extends State<StapleChips> {
  /// Words the row showed when it was first drawn: only the ones that come
  /// in later fade in.
  Set<String>? _first;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final words = staplesToOffer(l10n, widget.onList);
    _first ??= words.toSet();
    if (words.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: widget.padding,
      child: Wrap(
        spacing: MitlistSpacing.sm,
        runSpacing: MitlistSpacing.sm,
        children: [
          for (final word in words)
            _FadeIn(
              key: ValueKey('staple-slot-$word'),
              animate: !_first!.contains(word),
              child: AppChip(
                semanticLabel: l10n.listStapleAdd(word),
                key: ValueKey('staple-$word'),
                label: word,
                leading: ItemIcon(name: word, size: 16),
                onSelected: (_) => widget.onAdd(word),
              ),
            ),
        ],
      ),
    );
  }
}

class _FadeIn extends StatelessWidget {
  const _FadeIn({super.key, required this.animate, required this.child});

  final bool animate;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!animate || !MitlistAnimations.enabled(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MitlistAnimations.fast,
      curve: MitlistAnimations.easeEnter,
      builder: (context, t, child) => Opacity(opacity: t, child: child),
      child: child,
    );
  }
}
