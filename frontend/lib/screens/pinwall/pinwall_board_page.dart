import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'pinwall_board_layout.dart';

/// The board's page: it fades over the screen it was opened from while the
/// board zooms out of its card.
Page<void> pinwallBoardPage({LocalKey? key, required Widget child}) =>
    CustomTransitionPage<void>(
      key: key,
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: BoardLayout.zoomDuration,
      reverseTransitionDuration: BoardLayout.zoomDuration,
      child: child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(opacity: animation, child: child),
    );
