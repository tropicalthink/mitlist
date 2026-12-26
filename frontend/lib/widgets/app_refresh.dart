import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/animations.dart';
import '../theme/shadows.dart';
import 'brand/brand_spinner.dart';

/// Pull to refresh with the app's own spinner.
///
/// Everything a pull does is the platform's [RefreshIndicator]: when one
/// starts, how far it must go, the refresh itself, the overscroll glow it
/// holds back. Only what is drawn is ours: the tail turns with the pull
/// (once round when it has gone all the way) and spins by itself when let
/// go. A page under it keeps what it shows while it refreshes.
class AppRefresh extends StatefulWidget {
  const AppRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.notificationPredicate = defaultScrollNotificationPredicate,
  });

  final RefreshCallback onRefresh;
  final Widget child;
  final ScrollNotificationPredicate notificationPredicate;

  /// How far down the tile hangs once let go: the platform's 40, and the
  /// 4.5 its own, a little bigger, keeps round it, so ours rests where that
  /// one did.
  static const displacement = 44.5;

  /// The paper tile the spinner sits on, and the spinner.
  static const tile = 40.0, spinner = 24.0;

  @override
  State<AppRefresh> createState() => _AppRefreshState();
}

class _AppRefreshState extends State<AppRefresh> with TickerProviderStateMixin {
  // The platform's own numbers (material/refresh_indicator.dart): a pull of
  // a quarter of the page is all the way, two thirds of that is enough.
  static const _allTheWay = 0.25, _enough = 1 / 1.5;

  /// How far it is pulled, 0 to 1.
  late final AnimationController _pulled;

  /// Going away after the refresh, 0 to 1.
  late final AnimationController _leaving;

  /// Turns the tail stands at while a finger holds it; null: it spins.
  final _held = ValueNotifier<double?>(null);

  RefreshIndicatorStatus? _status;
  bool _shown = false;
  bool _first = false;
  double _drag = 0;

  bool get _inHand =>
      _status == RefreshIndicatorStatus.drag ||
      _status == RefreshIndicatorStatus.armed;

  // Made here and not at their first use: on a page nobody pulled that would
  // be [dispose], where it is too late to ask for a ticker.
  @override
  void initState() {
    super.initState();
    _pulled = AnimationController(vsync: this);
    _leaving = AnimationController(vsync: this);
  }

  void _onStatus(RefreshIndicatorStatus? status) {
    _status = status;
    switch (status) {
      case RefreshIndicatorStatus.drag:
        _drag = 0;
        _first = true;
        _pulled.value = 0;
        _leaving.value = 0;
        _held.value = 0;
        _show(true);
      case RefreshIndicatorStatus.snap:
        // Let go far enough, or asked for without a pull.
        _leaving.value = 0;
        _held.value = null;
        _show(true);
        _pulled.animateTo(
          _enough,
          duration: MitlistAnimations.resolve(context, MitlistAnimations.micro),
        );
      case RefreshIndicatorStatus.done:
        _away(_leaving, 1);
      case RefreshIndicatorStatus.canceled:
        _away(_pulled, 0);
      case RefreshIndicatorStatus.armed:
      case RefreshIndicatorStatus.refresh:
      case null:
        break;
    }
  }

  void _show(bool shown) {
    if (_shown == shown || !mounted) return;
    setState(() => _shown = shown);
  }

  Future<void> _away(AnimationController by, double to) async {
    final leaving = _status;
    await by.animateTo(
      to,
      duration: MitlistAnimations.resolve(context, MitlistAnimations.fast),
    );
    // Not when another pull began meanwhile.
    if (mounted && _status == leaving) {
      _status = null;
      _held.value = null;
      _show(false);
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (!_inHand || !widget.notificationPredicate(notification)) return false;
    if (_first) {
      // The one that began the pull: the platform counts from the next.
      _first = false;
      return false;
    }
    final double moved;
    if (notification is ScrollUpdateNotification) {
      moved = notification.scrollDelta ?? 0;
    } else if (notification is OverscrollNotification) {
      moved = notification.overscroll;
    } else {
      return false;
    }
    final metrics = notification.metrics;
    _drag += metrics.axisDirection == AxisDirection.up ? moved : -moved;
    var pulled = _drag / (metrics.viewportDimension * _allTheWay);
    if (_status == RefreshIndicatorStatus.armed) {
      pulled = math.max(pulled, _enough);
    }
    _pulled.value = pulled.clamp(0.0, 1.0);
    // Once round when it is pulled all the way: the tail is back where the
    // mark has it.
    _held.value = _pulled.value;
    return false;
  }

  @override
  void dispose() {
    _pulled.dispose();
    _leaving.dispose();
    _held.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: RefreshIndicator.noSpinner(
            onRefresh: widget.onRefresh,
            onStatusChange: _onStatus,
            notificationPredicate: widget.notificationPredicate,
            child: widget.child,
          ),
        ),
        if (_shown)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              // It comes down from above the page, as the platform's does:
              // hidden while it is above, its shadow whole below.
              child: ClipRect(
                clipper: const _FromTheTop(),
                child: SlideTransition(
                  position: _pulled.drive(Tween(
                    begin: const Offset(0, -1),
                    end: const Offset(0, 1 / _enough - 1),
                  )),
                  child: Padding(
                    padding:
                        const EdgeInsets.only(top: AppRefresh.displacement),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ScaleTransition(
                        scale: _leaving.drive(Tween(begin: 1.0, end: 0.0)),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: scheme.surface,
                            border: Border.all(color: scheme.outlineVariant),
                            boxShadow: MitlistShadows.lifted,
                          ),
                          child: SizedBox.square(
                            dimension: AppRefresh.tile,
                            child: Center(
                              // Faint until the pull is enough.
                              child: FadeTransition(
                                opacity: _pulled.drive(CurveTween(
                                  curve: const Interval(0, _enough),
                                )),
                                child: BrandSpinner(
                                  size: AppRefresh.spinner,
                                  held: _held,
                                  semanticsLabel:
                                      MaterialLocalizations.of(context)
                                          .refreshIndicatorSemanticLabel,
                                ),
                              ),
                            ),
                          ),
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

/// Everything below the top of the page.
class _FromTheTop extends CustomClipper<Rect> {
  const _FromTheTop();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, 0, size.width, size.height * 4);

  @override
  bool shouldReclip(_FromTheTop old) => false;
}
