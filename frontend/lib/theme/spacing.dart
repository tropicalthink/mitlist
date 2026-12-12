import 'dart:math' as math;

import 'package:flutter/widgets.dart';

class MitlistSpacing {
  static const double space0 = 0;
  static const double space0_5 = 2;
  static const double space1 = 4;
  static const double space2 = 8;
  static const double space3 = 12;
  static const double space4 = 16;
  static const double space5 = 20;
  static const double space6 = 24;
  static const double space7 = 28;
  static const double space8 = 32;
  static const double space9 = 36;
  static const double space10 = 40;
  static const double space11 = 44;
  static const double space12 = 48;
  static const double space14 = 56;
  static const double space16 = 64;
  static const double space20 = 80;
  static const double space24 = 96;

  static const double xs = space1;
  static const double sm = space2;
  static const double md = space4;
  static const double lg = space6;
  static const double xl = space8;
  static const double xxl = space12;

  /// Room a scroll view under a floating action button leaves after its last
  /// item: the button (with a long translation or large text), its margin and
  /// a gap, so the button never covers the last row or an empty state's
  /// button.
  static const double fabClearance = 96;

  /// [fabClearance] at the reader's text size: the button's label (up to two
  /// lines) grows with large text, so the room under the last row does too.
  static double fabClearanceOf(BuildContext context) {
    const label = 14.0, lineHeight = 1.43, lines = 2;
    final grown = MediaQuery.textScalerOf(context).scale(label) - label;
    return fabClearance + math.max(0.0, grown) * lineHeight * lines;
  }
}
