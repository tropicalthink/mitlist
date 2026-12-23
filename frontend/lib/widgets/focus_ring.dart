import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme/theme.dart';

/// Draws a ring round whatever the keyboard is on, over the whole app, so
/// every row, chip, icon and switch shows it the same way. Nothing is drawn
/// (and nothing runs) while the app is worked by touch or mouse; text fields
/// show their own caret and border, and a control inside [OwnFocusRing]
/// draws its own.
class FocusRing extends StatefulWidget {
  const FocusRing({super.key, required this.child});

  final Widget child;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  final _place = ValueNotifier<Rect?>(null);
  final _box = GlobalKey();
  bool _watching = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_changed);
    FocusManager.instance.addHighlightModeListener(_modeChanged);
    _changed();
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_changed);
    FocusManager.instance.removeHighlightModeListener(_modeChanged);
    _place.dispose();
    super.dispose();
  }

  void _modeChanged(FocusHighlightMode mode) => _changed();

  void _changed() {
    if (_target() == null) {
      // The focus can move while the tree is being built.
      _afterFrame(() => _place.value = null);
      return;
    }
    _watch();
  }

  /// The control the ring belongs round, if any.
  RenderBox? _target() {
    final focus = FocusManager.instance;
    if (focus.highlightMode != FocusHighlightMode.traditional) return null;
    final node = focus.primaryFocus;
    final context = node?.context;
    if (node == null || node is FocusScopeNode || context == null) return null;
    if (!context.mounted || context.widget is EditableText) return null;
    if (context.findAncestorWidgetOfExactType<EditableText>() != null) {
      return null;
    }
    if (context.findAncestorWidgetOfExactType<OwnFocusRing>() != null) {
      return null;
    }
    final box = context.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }

  void _afterFrame(VoidCallback run) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) run();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Follows the control while it scrolls or moves: each frame that is drawn
  /// anyway, its place is read again.
  void _watch() {
    if (_watching) return;
    _watching = true;
    _afterFrame(_follow);
  }

  void _follow() {
    _watching = false;
    final box = _target();
    final over = _box.currentContext?.findRenderObject();
    if (box == null || over is! RenderBox) {
      _place.value = null;
      return;
    }
    final place = MatrixUtils.transformRect(
      box.getTransformTo(over),
      Offset.zero & box.size,
    );
    // Something as big as the page is not a control.
    _place.value =
        place.width * place.height > over.size.width * over.size.height * .8
            ? null
            : place;
    _watching = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) _follow();
    });
  }

  @override
  Widget build(BuildContext context) => Stack(
        key: _box,
        fit: StackFit.passthrough,
        children: [
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: ValueListenableBuilder(
                  valueListenable: _place,
                  builder: (context, place, _) => place == null
                      ? const SizedBox.shrink()
                      : CustomPaint(
                          key: const ValueKey('focus-ring'),
                          painter: _RingPainter(
                            place,
                            MitlistTones.of(context).primaryText,
                            Theme.of(context).colorScheme.surface,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ],
      );
}

/// Round a control that draws its own keyboard focus.
class OwnFocusRing extends StatelessWidget {
  const OwnFocusRing({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.place, this.color, this.halo);

  final Rect place;
  final Color color;
  final Color halo;

  @override
  void paint(Canvas canvas, Size size) {
    // Inside the control's edge, so a full-width row's ring is not cut off
    // at the side of the screen.
    final ring = RRect.fromRectAndRadius(
      place.intersect(Offset.zero & size).deflate(1.5),
      const Radius.circular(4),
    );
    // A thin line of the page's colour keeps it visible over any fill.
    canvas.drawRRect(
      ring.deflate(1.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = halo,
    );
    canvas.drawRRect(
      ring,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.place != place || old.color != color || old.halo != halo;
}
