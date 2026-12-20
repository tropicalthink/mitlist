import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../theme/animations.dart';
import '../ink.dart';
import '../pen.dart';
import 'ink_stroke.dart';

/// Someone's ink seen for the first time (plan 072, Together + First): a
/// ring drawn round their badge by their own hand, in their ink, the first
/// time this person sees them in a roster. It stays for the visit, dry.
///
/// [play] on when it is built draws it after the first frame; with reduced
/// motion the ring is there at once. No haptic here: the one buzz of
/// someone moving in is the list's ([HousemateJoined], D-84). A screen
/// reader hears [announcement], not the ring.
class InkRing extends StatefulWidget {
  const InkRing({
    super.key,
    required this.userId,
    required this.roster,
    required this.play,
    required this.child,
    this.size = 24,
    this.announcement,
  });

  final String userId;
  final Iterable<String> roster;
  final bool play;
  final Widget child;

  /// The badge's size; the ring is drawn just outside it.
  final double size;
  final String? announcement;

  @override
  State<InkRing> createState() => _InkRingState();
}

class _InkRingState extends State<InkRing> {
  bool _drawn = false;

  @override
  void initState() {
    super.initState();
    if (widget.play) _start();
  }

  @override
  void didUpdateWidget(InkRing old) {
    super.didUpdateWidget(old);
    if (widget.play && !old.play) _start();
  }

  void _start() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _drawn) return;
      setState(() => _drawn = true);
      final announcement = widget.announcement;
      if (announcement != null) {
        unawaited(SemanticsService.sendAnnouncement(
          View.of(context),
          announcement,
          Directionality.of(context),
        ));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.play && !_drawn) return widget.child;
    final theme = Theme.of(context);
    final ring = widget.size + 8;
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        widget.child,
        Positioned(
          left: (widget.size - ring) / 2,
          top: (widget.size - ring) / 2,
          child: IgnorePointer(
            child: InkStroke(
              kind: StrokeKind.ring,
              drawn: _drawn,
              hand: InkHand.of(widget.userId),
              ink: InkColor.of(
                widget.userId,
                theme.brightness,
                roster: widget.roster,
                surface: theme.colorScheme.surface,
              ),
              animate: MitlistAnimations.enabled(context),
              size: Size.square(ring),
            ),
          ),
        ),
      ],
    );
  }
}
