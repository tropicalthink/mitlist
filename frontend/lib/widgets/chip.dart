import 'package:flutter/material.dart';
import '../theme/spacing.dart';
import '../theme/theme.dart';
import 'app_tap.dart';

class AppChip extends StatelessWidget {
  const AppChip({
    super.key,
    required this.label,
    this.detail,
    this.selected = false,
    this.onSelected,
    this.onLongPress,
    this.leading,
    this.leadingSize = MitlistSpacing.space4,
    this.semanticLabel,
    this.semanticHint,
  });

  final String label;

  /// What there is to know of it, quieter, after its name.
  final String? detail;
  final bool selected;
  final ValueChanged<bool>? onSelected;

  /// Secondary action on the chip itself — used for destructive edits (remove
  /// this zone) that shouldn't take a permanent × on every chip.
  final VoidCallback? onLongPress;
  final Widget? leading;

  /// How much room [leading] has: an icon's, or a person's badge.
  final double leadingSize;

  /// What a screen reader calls it when [label] alone does not say what a tap
  /// does ("Remove Bathroom").
  final String? semanticLabel;
  final String? semanticHint;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final texts = Theme.of(context).textTheme;
    final backgroundColor =
        selected ? colorScheme.onSurface : colorScheme.surface;
    final foregroundColor =
        selected ? colorScheme.surface : colorScheme.onSurfaceVariant;

    final words = texts.labelMedium?.copyWith(color: foregroundColor);
    final body = Container(
      height: MitlistSpacing.space11,
      // "Mo" is as easy to hit as "Monday".
      constraints: const BoxConstraints(minWidth: MitlistSpacing.space11),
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
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (leading != null) ...[
            SizedBox(
              width: leadingSize,
              height: leadingSize,
              child: Center(
                child: IconTheme(
                  data: IconThemeData(
                    color: foregroundColor,
                    size: leadingSize,
                  ),
                  child: leading!,
                ),
              ),
            ),
            const SizedBox(width: MitlistSpacing.space1),
          ],
          Flexible(
            child: detail == null
                ? Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                    style: words,
                  )
                : Text.rich(
                    TextSpan(text: label, children: [
                      const WidgetSpan(
                          child: SizedBox(width: MitlistSpacing.space2)),
                      TextSpan(
                        text: detail,
                        style:
                            texts.bodySmall?.copyWith(color: foregroundColor),
                      ),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                    style: words,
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
