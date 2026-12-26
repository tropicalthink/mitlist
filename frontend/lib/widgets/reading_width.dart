import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The `arguments` of a page that takes the whole window: the tab shell
/// (its tabs keep [ReadingWidth] themselves), a photo, the camera.
const Object fullWidthPage = 'fullWidthPage';

/// The `arguments` of a page that lays itself out in columns where there is
/// room for them (Home, the lists): up to [ReadingWidth.wide].
const Object widePage = 'widePage';

/// Keeps a page no wider than reads well and centres it, so on a wide
/// desktop window a row's name and the control at its other end stay
/// together. A phone or a small tablet is narrower than that and gets its
/// page as it is.
///
/// Every pushed page has it from the page transitions
/// (`mitlistPageTransitions`), except a [fullWidthPage].
class ReadingWidth extends StatelessWidget {
  const ReadingWidth({super.key, this.width = max, required this.child});

  static const double max = 840;
  static const double wide = 1160;

  /// How wide the page may get.
  final double width;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final side = math.max(0.0, (media.size.width - width) / 2);
    EdgeInsets inside(EdgeInsets p) => p.copyWith(
          left: math.max(0, p.left - side),
          right: math.max(0, p.right - side),
        );
    // The same widgets at every width, so resizing the window keeps the
    // page's state.
    return ColoredBox(
      color: side == 0
          ? Colors.transparent
          : Theme.of(context).colorScheme.surface,
      child: Center(
        child: SizedBox(
          width: math.min(media.size.width, width),
          child: MediaQuery(
            data: side == 0
                ? media
                : media.copyWith(
                    size: Size(width, media.size.height),
                    padding: inside(media.padding),
                    viewPadding: inside(media.viewPadding),
                  ),
            child: child,
          ),
        ),
      ),
    );
  }
}
