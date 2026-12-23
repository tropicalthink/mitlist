import 'package:flutter/material.dart';
import '../theme/spacing.dart';
import '../theme/theme.dart';
import 'app_tap.dart';

class AppChip extends StatelessWidget {
  const AppChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onSelected,
    this.onLongPress,
    this.leading,
    this.semanticLabel,
    this.semanticHint,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool>? onSelected;

  /// Secondary action on the chip itself — used for destructive edits (remove
  /// this zone) that shouldn't take a permanent × on every chip.
  final VoidCallback? onLongPress;
  final Widget? leading;

  /// What a screen reader calls it when [label] alone does not say what a tap
  /// does ("Remove Bathroom").
  final String? semanticLabel;
  final String? semanticHint;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final backgroundColor =
        selected ? colorScheme.onSurface : colorScheme.surface;
    final foregroundColor =
        selected ? colorScheme.surface : colorScheme.onSurfaceVariant;

    final body = Container(
      height: MitlistSpacing.space11,
      padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.space3),
      decoration: BoxDecoration(
        color: backgroundColor,
        // Chips are rounded; containers are square.
        borderRadius:
            const BorderRadius.all(Radius.circular(MitlistTheme.radiusFull)),
        border: Border.fromBorderSide(
          BorderSide(
            color: selected ? colorScheme.onSurface : colorScheme.outline,
          ),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[
            SizedBox(
              width: MitlistSpacing.space4,
              height: MitlistSpacing.space4,
              child: Center(
                child: IconTheme(
                  data: IconThemeData(
                    color: foregroundColor,
                    size: MitlistSpacing.space4,
                  ),
                  child: leading!,
                ),
              ),
            ),
            const SizedBox(width: MitlistSpacing.space1),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: foregroundColor),
            ),
          ),
        ],
      ),
    );
    // Only a word in a frame (a recipe's tag, a chore's supply).
    if (onSelected == null && onLongPress == null) {
      return Semantics(
        container: true,
        label: semanticLabel,
        child: semanticLabel == null ? body : ExcludeSemantics(child: body),
      );
    }
    // One node for a screen reader: "Produce, button, selected", with the
    // tap (and long press) the chip answers to.
    return AppTap(
      selected: selected,
      onTap: onSelected != null ? () => onSelected!(!selected) : null,
      onLongPress: onLongPress,
      label: semanticLabel,
      hint: semanticHint,
      child: body,
    );
  }
}
