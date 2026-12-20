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
  });

  final String name;
  final Color ink;
  final bool show;
  final Widget child;

  /// What a screen reader says ("Milk ticked by Sam").
  final String? announcement;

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

  @override
  Widget build(BuildContext context) {
    final fade = _fade;
    if (fade == null) return widget.child;
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.labelMedium?.copyWith(
          color: widget.ink,
        );
    return Stack(
      children: [
        widget.child,
        PositionedDirectional(
          end: MitlistSpacing.sm,
          top: 0,
          bottom: 0,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: FadeTransition(
                opacity: fade,
                child: Center(
                  child: ColoredBox(
                    color: scheme.surface,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: MitlistSpacing.xs,
                      ),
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
