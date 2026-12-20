import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../ink.dart';
import '../pen.dart';
import 'ink_stroke.dart';

/// A checkbox whose tick is drawn, not toggled (plan 072, law 1): a square
/// in the controls' outline colour and, once ticked, a pen stroke in the
/// maker's [hand] and [ink] that runs a little past the box, as a hand
/// ticks a paper list.
///
/// The box answers the finger in the same frame: it gives under a press on
/// the [MitlistSprings.snap] spring and springs back with the release's
/// speed. The tap's value goes to [onChanged] at once; the stroke plays on
/// top.
class InkCheck extends StatefulWidget {
  const InkCheck({
    super.key,
    required this.value,
    required this.hand,
    required this.ink,
    this.onChanged,
    this.own = true,
    this.animate = true,
    this.speed = 1,
    this.size = 22,
    this.onLifted,
    this.semanticLabelOn,
    this.semanticLabelOff,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  /// The maker's hand and ink: the person's own for their ticks, a
  /// housemate's for theirs.
  final InkHand hand;
  final Color ink;

  /// The tick is the person's own: its haptic plays along the stroke.
  final bool own;
  final bool animate;
  final double speed;
  final double size;
  final VoidCallback? onLifted;
  final String? semanticLabelOn;
  final String? semanticLabelOff;

  @override
  State<InkCheck> createState() => _InkCheckState();
}

class _InkCheckState extends State<InkCheck> with TickerProviderStateMixin {
  /// The box's press, 0 at rest to 1 held. Made on the first press.
  SpringMotion? _press;

  SpringMotion _pressMotion() => _press ??= SpringMotion(
        vsync: this,
        spring: MitlistSprings.snap,
      );

  void _down() {
    if (widget.onChanged == null || !MitlistAnimations.enabled(context)) {
      return;
    }
    final fresh = _press == null;
    _pressMotion().to(1);
    if (fresh) setState(() {});
  }

  void _up() {
    final press = _press;
    if (press == null) return;
    press.to(0);
  }

  @override
  void dispose() {
    _press?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final interactive = widget.onChanged != null;
    final label = widget.value
        ? (widget.semanticLabelOn ?? l10n.checkToggleChecked)
        : (widget.semanticLabelOff ?? l10n.checkToggleNotChecked);
    final s = widget.size;
    Widget box = SizedBox(
      width: s,
      height: s,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(
            color: widget.value ? scheme.outlineVariant : scheme.outline,
            width: 1.5,
          ),
        ),
      ),
    );
    final press = _press;
    if (press != null) {
      box = AnimatedBuilder(
        animation: press,
        builder: (context, child) => Transform.scale(
          scale: 1 - 0.12 * press.value,
          child: child,
        ),
        child: box,
      );
    }
    // The tick is a little larger than the box and sits up and right of
    // its middle: the pen starts inside and runs out past the corner.
    final tickSize = s * 1.3;
    Widget check = SizedBox(
      width: MitlistSpacing.space11,
      height: MitlistSpacing.space11,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          box,
          Transform.translate(
            offset: Offset(s * 0.14, -s * 0.12),
            child: IgnorePointer(
              child: InkStroke(
                kind: StrokeKind.tick,
                drawn: widget.value,
                hand: widget.hand,
                ink: widget.ink,
                own: widget.own,
                animate: widget.animate,
                speed: widget.speed,
                onLifted: widget.onLifted,
                size: Size.square(tickSize),
              ),
            ),
          ),
        ],
      ),
    );
    check = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: interactive ? (_) => _down() : null,
      onTapUp: interactive ? (_) => _up() : null,
      onTapCancel: interactive ? _up : null,
      onTap: interactive ? () => widget.onChanged!(!widget.value) : null,
      child: check,
    );
    check = Semantics(
      checked: widget.value,
      button: interactive,
      label: label,
      child: check,
    );
    if (interactive && label.isNotEmpty) {
      check = Tooltip(message: label, child: check);
    }
    return check;
  }
}
