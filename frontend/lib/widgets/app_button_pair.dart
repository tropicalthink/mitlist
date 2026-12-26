import 'package:flutter/widgets.dart';

import '../theme/spacing.dart';

/// Two actions side by side at equal width and equal height (one label
/// wrapping to two lines makes both buttons taller, not just one). At large
/// text sizes they stack, the primary action on top, so no label breaks
/// mid-word.
class AppButtonPair extends StatelessWidget {
  const AppButtonPair({
    super.key,
    required this.secondary,
    required this.primary,
    this.equal = true,
  });

  /// Off, the primary takes only the room of its short label and the
  /// secondary the rest ("Zur Liste hinzufügen" beside "Kochen").
  final bool equal;

  /// Whether what stands side by side at ordinary text goes under each other.
  static bool stacks(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1) > stackAboveTextScale;

  /// The quieter action, on the left (or below when stacked).
  final Widget secondary;

  /// The action the pair is for, on the right (or on top when stacked).
  final Widget primary;

  /// Text scale above which the pair stacks.
  static const double stackAboveTextScale = 1.5;

  @override
  Widget build(BuildContext context) {
    if (stacks(context)) {
      return Column(
        // In a bar at the foot of a page: no more than they need.
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          primary,
          const SizedBox(height: MitlistSpacing.sm),
          secondary,
        ],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: secondary),
          const SizedBox(width: MitlistSpacing.sm),
          if (equal) Expanded(child: primary) else primary,
        ],
      ),
    );
  }
}

/// Words and the one button that deals with them: the button at the end of
/// the row, or under the words at large text, where it would leave them no
/// room.
class WordsWithButton extends StatelessWidget {
  const WordsWithButton({super.key, required this.words, required this.button});

  final Widget words;
  final Widget button;

  @override
  Widget build(BuildContext context) => AppButtonPair.stacks(context)
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            words,
            const SizedBox(height: MitlistSpacing.sm),
            button,
          ],
        )
      : Row(
          children: [
            Expanded(child: words),
            const SizedBox(width: MitlistSpacing.sm),
            button,
          ],
        );
}
