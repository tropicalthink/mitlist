import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../theme/animations.dart';
import '../../theme/spacing.dart';

/// A housemate's mark reaching you (plan 072, tier 3): their stroke draws
/// itself on the line (the row's own [InkStroke], in their hand) and their
/// first [name] shows at the line's end in their [ink] for a moment, then
/// goes. No haptic: it was not your hand.
///
/// [show] turning on plays it once. A screen reader hears the fact
/// ([announcement]), not the decoration.
class InkArrival extends StatefulWidget {
  const InkArrival({
    super.key,
    required this.name,
    required this.ink,
    required this.show,
    required this.child,
    this.announcement,
    this.alignment = AlignmentDirectional.centerEnd,
  });

  final String name;
  final Color ink;
  final bool show;
  final Widget child;

  /// What a screen reader says ("Milk ticked by Sam").
  final String? announcement;

  /// Where on the child the name shows: at a line's end, or at a note's
  /// foot.
  final AlignmentGeometry alignment;

  @override
  State<InkArrival> createState() => _InkArrivalState();
}

class _InkArrivalState extends State<InkArrival>
    with SingleTickerProviderStateMixin {
  AnimationController? _fade;
  Timer? _hold;

  @override
  void initState() {
    super.initState();
    if (widget.show) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _play());
    }
  }

  @override
  void didUpdateWidget(InkArrival old) {
    super.didUpdateWidget(old);
    if (widget.show && !old.show) _play();
  }

  void _play() {
    if (!mounted) return;
    final announcement = widget.announcement;
    if (announcement != null) {
      unawaited(SemanticsService.sendAnnouncement(
        View.of(context),
        announcement,
        Directionality.of(context),
      ));
    }
    if (!MitlistAnimations.enabled(context)) return;
    final fade = _fade ??= AnimationController(
      vsync: this,
      duration: MitlistAnimations.fast,
    );
    setState(() {});
    fade.forward(from: 0);
    _hold?.cancel();
    _hold = Timer(MitlistAnimations.inkArrivalName, () {
      if (mounted) fade.reverse();
    });
  }

  @override
  void dispose() {
    _hold?.cancel();
    _fade?.dispose();
    super.dispose();
  }

  /// Behind the name. At a line's end it takes the place of the price or
  /// amount there, whole: over half of one it read "€ Alex".
  Widget _backdrop(
    BuildContext context,
    Color surface, {
    required bool foot,
    required Widget child,
  }) {
    if (foot) {
      return ColoredBox(
        color: surface,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.xs),
          child: child,
        ),
      );
    }
    return Container(
      constraints: BoxConstraints(
        minWidth:
            MediaQuery.textScalerOf(context).scale(MitlistSpacing.space24),
      ),
      padding: const EdgeInsetsDirectional.only(
        start: MitlistSpacing.lg,
        end: MitlistSpacing.xs,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
          colors: [surface.withValues(alpha: 0), surface],
          stops: const [0, 0.25],
        ),
      ),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        widthFactor: 1,
        heightFactor: 1,
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fade = _fade;
    // Shown, it keeps one shape from its first frame, so the line or note
    // under it is never built again when the name arrives.
    if (fade == null && !widget.show) return widget.child;
    final scheme = Theme.of(context).colorScheme;
    final foot = widget.alignment.resolve(Directionality.of(context)).y > 0;
    final style = Theme.of(context).textTheme.labelMedium?.copyWith(
          color: widget.ink,
        );
    return Stack(
      children: [
        widget.child,
        if (fade != null)
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: FadeTransition(
                  opacity: fade,
                  child: Padding(
                    // At a note's foot it keeps off the edge below too.
                    padding: EdgeInsets.fromLTRB(
                      MitlistSpacing.sm,
                      0,
                      MitlistSpacing.sm,
                      foot ? MitlistSpacing.sm : 0,
                    ),
                    child: Align(
                      alignment: widget.alignment,
                      child: _backdrop(
                        context,
                        scheme.surface,
                        foot: foot,
                        child: Text(
                          widget.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
