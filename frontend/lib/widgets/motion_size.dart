import 'package:flutter/widgets.dart';

import '../theme/animations.dart';

/// [AnimatedSize] that follows reduced motion: with animations off the child
/// takes its new size at once.
///
/// An [AnimatedSize] given [Duration.zero] re-dirties its own layout when the
/// child's size changes and fails, so reduced motion must skip it rather than
/// pass it a zero duration.
class MotionSize extends StatelessWidget {
  const MotionSize({
    super.key,
    required this.child,
    this.duration = MitlistAnimations.fast,
    this.curve = MitlistAnimations.easeMove,
    this.alignment = Alignment.topCenter,
  });

  final Widget child;
  final Duration duration;
  final Curve curve;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    if (!MitlistAnimations.enabled(context)) return child;
    return AnimatedSize(
      duration: duration,
      curve: curve,
      alignment: alignment,
      child: child,
    );
  }
}
