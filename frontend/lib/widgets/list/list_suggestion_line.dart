import 'package:flutter/material.dart';

import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../app_icon.dart';
import '../app_tap.dart';

/// A suggested item drawn as a faint line of the list itself: an icon where
/// the checkbox would be, the name, and a quiet note on the right. Tapping it
/// puts the item on the list. Suggestions look like what they become, so
/// they need no cards, colours or headings of their own to be understood.
class ListSuggestionLine extends StatelessWidget {
  const ListSuggestionLine({
    super.key,
    required this.name,
    required this.onTap,
    this.icon = 'plus',
    this.detail,
    this.reason,
    this.semanticLabel,
    this.picture,
    this.highlighted = false,
    this.onRemove,
    this.removeLabel,
  });

  /// The arrow keys are on this line: Enter takes it.
  final bool highlighted;

  /// What swiping the line away does, for the Delete key and screen readers.
  final VoidCallback? onRemove;
  final String? removeLabel;

  /// The item's picture between the icon and the name, as on a list line.
  final Widget? picture;

  final String name;
  final VoidCallback onTap;

  /// `plus` adds; other icons say the tap does something else (an item
  /// already on the list, a checked-off one coming back).
  final String icon;

  /// Quiet text at the end of the line: a category, "on the list", a reason.
  final String? detail;

  /// Why it is offered, in words, under the name.
  final String? reason;
  final String? semanticLabel;

  /// The line as a screen reader says it: "Milk, on the list".
  static String spoken(String name, String? detail) =>
      detail == null || detail.isEmpty ? name : '$name, $detail';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AppTap(
      label: semanticLabel ?? spoken(name, detail),
      selected: highlighted,
      onTap: onTap,
      onRemove: onRemove,
      removeLabel: removeLabel,
      ink: true,
      child: Ink(
          color: highlighted ? scheme.surfaceContainerHighest : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.sm),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  SizedBox(
                    width: MitlistSpacing.space11,
                    child: Center(
                      child: AppIcon(
                        name: icon,
                        size: 20,
                        color: MitlistTones.of(context).primaryText,
                      ),
                    ),
                  ),
                  if (picture != null) picture!,
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: highlighted
                                ? scheme.onSurface
                                : scheme.onSurfaceVariant,
                            height: 1.3,
                          ),
                        ),
                        if (reason case final reason?)
                          Padding(
                            padding: const EdgeInsets.only(
                                bottom: MitlistSpacing.xs),
                            child: Text(
                              reason,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (detail != null && detail!.isNotEmpty) ...[
                    const SizedBox(width: MitlistSpacing.sm),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 160),
                      child: Text(
                        detail!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: MitlistSpacing.sm),
                  ],
                ],
              ),
            ),
          )),
    );
  }
}
