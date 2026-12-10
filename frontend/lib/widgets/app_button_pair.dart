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
  });

  /// The quieter action, on the left (or below when stacked).
  final Widget secondary;

  /// The action the pair is for, on the right (or on top when stacked).
  final Widget primary;

  /// Text scale above which the pair stacks.
  static const double stackAboveTextScale = 1.5;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.textScalerOf(context).scale(1) > stackAboveTextScale) {
      return Column(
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
          Expanded(child: primary),
        ],
      ),
    );
  }
}
