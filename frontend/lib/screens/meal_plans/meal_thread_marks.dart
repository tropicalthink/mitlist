import 'package:flutter/material.dart';

import '../../moments/ink.dart';
import '../../moments/pen.dart';
import '../../moments/pieces/ink_stroke.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../widgets/list/list_quiet_line.dart';

/// The ink check on a planned meal whose list lines are all ticked (plan
/// 072, thread 1). Drawn once, the first time the plan shows it
/// ([animate]); afterwards it is simply there. The household's mark, so the
/// pen is nobody's own: no haptic.
class MealAllInMark extends StatefulWidget {
  const MealAllInMark({
    super.key,
    required this.label,
    this.animate = false,
    this.onLifted,
  });

  /// What a screen reader hears.
  final String label;
  final bool animate;

  /// The check is whole: the words may follow.
  final VoidCallback? onLifted;

  static const double size = 16;

  @override
  State<MealAllInMark> createState() => _MealAllInMarkState();
}

class _MealAllInMarkState extends State<MealAllInMark> {
  late bool _drawn = !widget.animate;

  @override
  void initState() {
    super.initState();
    if (!_drawn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _drawn = true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.label,
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: MealAllInMark.size,
          child: InkStroke(
            kind: StrokeKind.tick,
            drawn: _drawn,
            hand: InkHand.plain,
            // Success is green (the design system's tertiary).
            ink: Theme.of(context).colorScheme.tertiary,
            animate: widget.animate,
            onLifted: widget.onLifted,
          ),
        ),
      ),
    );
  }
}

/// The thread's words under a planned meal, said once: they fade in once
/// the check under them has lifted (at once with reduced motion).
class MealThreadWords extends StatelessWidget {
  const MealThreadWords({super.key, required this.text, required this.shown});

  final String text;
  final bool shown;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: MitlistAnimations.resolve(context, MitlistAnimations.medium),
      child: Padding(
        padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
        child: Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

/// "Curry leftovers for lunch?" on today's card, the morning after a cook
/// for more people than were home (plan 072, thread 1): one next step, put
/// away for good once shown.
class LeftoversOfferLine extends StatelessWidget {
  const LeftoversOfferLine({
    super.key,
    required this.text,
    required this.actionLabel,
    required this.onPlan,
    required this.onDismiss,
  });

  final String text;
  final String actionLabel;
  final VoidCallback onPlan;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return ListQuietLine(
      key: const ValueKey('leftovers-offer'),
      text: text,
      icon: 'restaurantOutline',
      actionLabel: actionLabel,
      onAction: onPlan,
      onDismiss: onDismiss,
      inList: false,
    );
  }
}
