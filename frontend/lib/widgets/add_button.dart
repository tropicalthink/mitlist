import 'package:flutter/material.dart';

import '../theme/spacing.dart';
import 'app_button.dart';
import 'app_icon.dart';

/// The one way to add on a page that is a pile of things: a plus in the
/// bottom corner. On a phone it is a square with the plus alone, so what it
/// lies over can still be read; [label] is its name for a long press and a
/// screen reader. A window with room writes the label out.
class AddButton extends StatelessWidget {
  const AddButton({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  /// The square's side, and how tall the button is with its label.
  static const double size = MitlistSpacing.space14;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= MitlistSpacing.wideWindow;
    final button = AppButton(
      size: wide ? AppButtonSize.lg : AppButtonSize.xs,
      icon: const AppIcon(name: 'plus', size: MitlistSpacing.space6),
      text: wide ? label : null,
      tooltip: label,
      onPressed: onPressed,
    );
    return wide
        ? SizedBox(height: size, child: button)
        : SizedBox.square(dimension: size, child: button);
  }
}
