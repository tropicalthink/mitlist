import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'animations.dart';

/// Page pushes and pops for every platform the app ships to, each in
/// [MitlistAnimations.page]. Flutter's defaults take 450 ms on Android and
/// 500 ms on iOS, a wait felt on every tap. Each builder keeps its platform's
/// motion and back gesture (predictive back on Android, the edge swipe on
/// iOS); only the duration changes. With reduced motion the new page is
/// simply there: no slide, zoom or fade.
const mitlistPageTransitions = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: _PredictiveBack(),
    TargetPlatform.iOS: _Cupertino(),
    TargetPlatform.macOS: _Cupertino(),
    TargetPlatform.linux: _Zoom(),
    TargetPlatform.windows: _Zoom(),
    TargetPlatform.fuchsia: _Zoom(),
  },
);

class _PredictiveBack extends PredictiveBackPageTransitionsBuilder {
  const _PredictiveBack();

  @override
  Duration get transitionDuration => MitlistAnimations.page;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      MitlistAnimations.enabled(context)
          ? super.buildTransitions(
              route, context, animation, secondaryAnimation, child)
          : child;
}

class _Cupertino extends CupertinoPageTransitionsBuilder {
  const _Cupertino();

  @override
  Duration get transitionDuration => MitlistAnimations.page;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      MitlistAnimations.enabled(context)
          ? super.buildTransitions(
              route, context, animation, secondaryAnimation, child)
          : child;
}

class _Zoom extends ZoomPageTransitionsBuilder {
  const _Zoom();

  @override
  Duration get transitionDuration => MitlistAnimations.page;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      MitlistAnimations.enabled(context)
          ? super.buildTransitions(
              route, context, animation, secondaryAnimation, child)
          : child;
}
