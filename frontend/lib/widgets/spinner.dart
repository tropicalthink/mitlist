import 'package:flutter/material.dart';

import 'brand/brand_spinner.dart';

enum AppSpinnerSize { sm, md, lg }

/// The app's spinner: the tail turning round the acorn ([BrandSpinner]).
/// In colour, or in one ink when [color] is given (a solid button passes
/// its label's colour).
///
/// It is as big as its [size] says, in the middle of whatever room it is
/// given, so a box that held another spinner keeps its size.
class AppSpinner extends StatelessWidget {
  final AppSpinnerSize size;
  final Color? color;

  /// Width and height of the room it stands in the middle of, where that is
  /// more than itself.
  final double? room;

  /// What a screen reader says for it, where the wait has a name.
  final String? semanticsLabel;

  const AppSpinner({
    super.key,
    this.size = AppSpinnerSize.md,
    this.color,
    this.room,
    this.semanticsLabel,
  });

  /// What a page, a sheet or a part of one shows while it loads: the large
  /// spinner in the 36 of room the platform's took there, so nothing around
  /// it moved when this took its place.
  const AppSpinner.page({super.key, this.semanticsLabel})
      : size = AppSpinnerSize.lg,
        color = null,
        room = 36;

  /// Width and height at [size].
  static double dimensionOf(AppSpinnerSize size) => switch (size) {
        AppSpinnerSize.sm => 16,
        AppSpinnerSize.md => 24,
        AppSpinnerSize.lg => 32,
      };

  @override
  Widget build(BuildContext context) {
    final spinner = BrandSpinner(
      size: dimensionOf(size),
      ink: color,
      semanticsLabel: semanticsLabel,
    );
    if (room case final room?) {
      return SizedBox.square(dimension: room, child: Center(child: spinner));
    }
    return Center(widthFactor: 1, heightFactor: 1, child: spinner);
  }
}
