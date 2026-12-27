import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../theme/animations.dart';

/// The body of a sheet that is written on: a [page] that scrolls, and a
/// [foot] under it that is always there.
///
/// The page's top edge stays where it is. What opens in the foot takes its
/// room from the page's empty end, and when the keyboard goes the sheet
/// reaches further down instead of falling after it. The edge only ever
/// rises, and only when the page has grown past the room there is.
///
/// Used as the body of a bottom sheet with `bodyScrolls: false`, which hands
/// it as much height as there is above the keyboard.
class SteadyPage extends StatefulWidget {
  const SteadyPage({
    super.key,
    required this.page,
    required this.foot,
    required this.footAtRest,
    this.least = 0,
    this.onTapBeside,
  });

  final Widget page;
  final Widget foot;

  /// Nothing is open in the foot: as tall as it is now, the sheet makes room
  /// for it. Taller, it takes the room from the page.
  final bool footAtRest;

  /// How tall the two are at least, with no keyboard up.
  final double least;

  /// The page was pressed where nothing stands.
  final VoidCallback? onTapBeside;

  @override
  State<SteadyPage> createState() => _SteadyPageState();
}

class _SteadyPageState extends State<SteadyPage>
    with SingleTickerProviderStateMixin {
  final _pageHeight = _Height();
  late final AnimationController _rise = AnimationController(vsync: this);

  @override
  void dispose() {
    _rise.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _SteadyLayout(
        page: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: widget.onTapBeside,
          child: SingleChildScrollView(
            // Pulled down at its top, it takes the sheet with it.
            physics: const AlwaysScrollableScrollPhysics(
              parent: ClampingScrollPhysics(),
            ),
            child: _Measured(height: _pageHeight, child: widget.page),
          ),
        ),
        foot: widget.foot,
        footAtRest: widget.footAtRest,
        least: widget.least,
        keyboard: MediaQuery.viewInsetsOf(context).bottom,
        screen: MediaQuery.sizeOf(context),
        rise: _rise,
        riseTime: MitlistAnimations.resolve(context, MitlistAnimations.fast),
        pageHeight: _pageHeight,
      );
}

/// How tall the page is, whatever part of it shows.
class _Height {
  double value = 0;
}

class _Measured extends SingleChildRenderObjectWidget {
  const _Measured({required this.height, required super.child});

  final _Height height;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasured(height);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasured renderObject) =>
      renderObject.height = height;
}

class _RenderMeasured extends RenderProxyBox {
  _RenderMeasured(this.height);

  _Height height;

  @override
  void performLayout() {
    super.performLayout();
    height.value = size.height;
  }
}

enum _Slot { page, foot }

class _SteadyLayout
    extends SlottedMultiChildRenderObjectWidget<_Slot, RenderBox> {
  const _SteadyLayout({
    required this.page,
    required this.foot,
    required this.footAtRest,
    required this.least,
    required this.keyboard,
    required this.screen,
    required this.rise,
    required this.riseTime,
    required this.pageHeight,
  });

  final Widget page;
  final Widget foot;
  final bool footAtRest;
  final double least;
  final double keyboard;
  final Size screen;
  final AnimationController rise;
  final Duration riseTime;
  final _Height pageHeight;

  @override
  Iterable<_Slot> get slots => _Slot.values;

  @override
  Widget childForSlot(_Slot slot) => switch (slot) {
        _Slot.page => page,
        _Slot.foot => foot,
      };

  @override
  _RenderSteady createRenderObject(BuildContext context) =>
      _RenderSteady(rise, pageHeight)..take(this);

  @override
  void updateRenderObject(BuildContext context, _RenderSteady renderObject) =>
      renderObject.take(this);
}

class _RenderSteady extends RenderBox
    with SlottedContainerRenderObjectMixin<_Slot, RenderBox> {
  _RenderSteady(this._rise, this._pageHeight);

  final AnimationController _rise;
  final _Height _pageHeight;

  bool _footAtRest = true;
  double _least = 0;
  double _keyboard = 0;
  double _keyboardThen = 0;
  Size _screen = Size.zero;
  Duration _riseTime = Duration.zero;

  /// From the bottom of the screen to the page's top edge: where it was,
  /// where it goes, and how far on the way it is.
  double? _from;
  double _to = 0;
  double _way = 1;

  static const double _firstLines = 240;

  /// The foot with nothing open in it.
  double? _restingFoot;

  double get _held => _from! + (_to - _from!) * _way;

  void take(_SteadyLayout widget) {
    _riseTime = widget.riseTime;
    if (_footAtRest == widget.footAtRest &&
        _least == widget.least &&
        _keyboard == widget.keyboard &&
        _screen == widget.screen) {
      return;
    }
    if (_screen != widget.screen) {
      // Turned, or another window: there is no edge to keep.
      _from = null;
      _restingFoot = null;
    }
    _footAtRest = widget.footAtRest;
    _least = widget.least;
    _keyboard = widget.keyboard;
    _screen = widget.screen;
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _rise.addListener(_rising);
  }

  @override
  void detach() {
    _rise.removeListener(_rising);
    super.detach();
  }

  void _rising() {
    if (_way == 1) return;
    _way = MitlistAnimations.easeMove.transform(_rise.value);
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final page = childForSlot(_Slot.page)!;
    final foot = childForSlot(_Slot.foot)!;
    final width = constraints.maxWidth;
    final most = constraints.maxHeight;
    BoxConstraints upTo(double height) => BoxConstraints(
        minWidth: width, maxWidth: width, maxHeight: math.max(0, height));

    // How tall the page would be does not depend on how much of it shows.
    page.layout(upTo(page.hasSize ? page.size.height : most),
        parentUsesSize: true);
    final wanted = _pageHeight.value;
    // The first lines of the page are always there to be read.
    final leastPage = math.min(wanted, math.min(most * 0.3, _firstLines));
    if (_restingFoot == null || _footAtRest && _way == 1) {
      foot.layout(upTo(most - leastPage), parentUsesSize: true);
      _restingFoot =
          math.min(_restingFoot ?? double.infinity, foot.size.height);
    }

    final edge = math.min(wanted + _restingFoot!, most) + _keyboard;
    if (_from == null) {
      _from = _to = math.max(edge, math.min(_least, most + _keyboard));
      _way = 1;
    } else if (edge > _to + 0.5) {
      if (_keyboard != _keyboardThen || _riseTime == Duration.zero) {
        // The keyboard's own movement is the animation.
        _from = _to = math.max(edge, _held);
        _way = 1;
      } else {
        _from = _held;
        _to = edge;
        _way = 0;
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (!attached) return;
          _rise.duration = _riseTime;
          _rise.forward(from: 0);
        });
      }
    }
    _keyboardThen = _keyboard;

    final height =
        (_held - _keyboard).clamp(math.min(leastPage, most), most).toDouble();
    foot.layout(upTo(height - leastPage), parentUsesSize: true);
    final rest = math.max(0.0, height - foot.size.height);
    page.layout(
      // All but tight: given one size and no other, the page would keep it to
      // itself when it grows, and nothing here would make room for it.
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        minHeight: math.max(0, rest - 0.01),
        maxHeight: rest,
      ),
      parentUsesSize: true,
    );
    _at(page).offset = Offset.zero;
    _at(foot).offset = Offset(0, height - foot.size.height);
    size = constraints.constrain(Size(width, height));
  }

  static BoxParentData _at(RenderBox child) =>
      child.parentData! as BoxParentData;

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in children) {
      context.paintChild(child, _at(child).offset + offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final slot in const [_Slot.foot, _Slot.page]) {
      final child = childForSlot(slot)!;
      final hit = result.addWithPaintOffset(
        offset: _at(child).offset,
        position: position,
        hitTest: (result, at) => child.hitTest(result, position: at),
      );
      if (hit) return true;
    }
    return false;
  }
}
