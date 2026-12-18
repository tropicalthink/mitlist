import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/spacing.dart';
import '../app_icon.dart';

/// A list's title in the app bar: its name, its household under it (a new
/// household's, or which one among several) and how far along it is
/// ("6 of 14"), with a bell when the household is reminded. The list's page
/// and the first launch's list that becomes it (D-79) draw it the same, so
/// the swap between them is not seen.
///
/// The name gets the room first. At 360 wide in German or Dutch, with the
/// undo arrow showing, one shared row cut both ("Boodschap…", "2 vo…"), so
/// the count sits beside the name when both fit whole, else on a second
/// line under it, else (very large text) it leaves the bar: the done
/// section still counts the ticked items, and the menu holds the reminder
/// when the bell has no room.
class ListTitleLine extends StatelessWidget {
  const ListTitleLine({
    super.key,
    required this.name,
    this.household,
    this.done = 0,
    this.total = 0,
    this.onEditName,
    this.reminderTooltip,
    this.onReminder,
  });

  final String name;

  /// Shown under the name; null for none.
  final String? household;
  final int done;
  final int total;

  /// Tapping the name edits it; null where it cannot be renamed.
  final VoidCallback? onEditName;

  /// The bell's tooltip, when the list has a reminder; null for no bell.
  final String? reminderTooltip;
  final VoidCallback? onReminder;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return LayoutBuilder(builder: (context, constraints) {
      final theme = Theme.of(context);
      final muted = theme.colorScheme.onSurfaceVariant;
      final countStyle = theme.textTheme.labelMedium?.copyWith(color: muted);
      final scaler = MediaQuery.textScalerOf(context);
      final direction = Directionality.of(context);
      Size sizeOf(String text, TextStyle? style) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: direction,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final size = painter.size;
        painter.dispose();
        return size;
      }

      final household = this.household;
      final count =
          total > 0 ? l10n.listDetailProgressShort(done, total) : null;
      final nameSize = sizeOf(name, DefaultTextStyle.of(context).style);
      final countSize = count == null ? Size.zero : sizeOf(count, countStyle);
      // A pixel of slack: measured and laid-out widths round differently.
      var room = constraints.maxWidth - nameSize.width - 1;
      // The bell comes before the count: it is the only sign on screen that
      // the list has a reminder, and the way to move it. The count moves
      // under the name, or out, when both do not fit beside it.
      final bell = reminderTooltip != null && room >= kMinInteractiveDimension;
      if (bell) room -= kMinInteractiveDimension;
      final beside =
          count != null && room >= MitlistSpacing.sm + countSize.width;
      final under = count != null &&
          !beside &&
          // The household's name holds the line under the title.
          household == null &&
          nameSize.height + countSize.height <=
              math.min(constraints.maxHeight, kToolbarHeight);

      final countText = count == null
          ? null
          : Text(
              count,
              key: const ValueKey('list-progress'),
              semanticsLabel: l10n.listDetailProgress(done, total),
              maxLines: 1,
              softWrap: false,
              style: countStyle,
            );
      final nameText = household == null
          ? Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child:
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                Flexible(
                  child: Text(
                    household,
                    key: const ValueKey('list-household-name'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ),
              ],
            );
      final onEditName = this.onEditName;
      final title = Semantics(
        button: onEditName != null,
        label: [
          if (onEditName != null) l10n.listDetailEditName(name) else name,
          if (household != null) household,
          if (under) l10n.listDetailProgress(done, total),
        ].join('. '),
        // The label already says the name (and, stacked, the count) once.
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onEditName,
          // A full 44 dp target, not just the line of text.
          child: Container(
            constraints:
                const BoxConstraints(minHeight: MitlistSpacing.space11),
            alignment: AlignmentDirectional.centerStart,
            child: under
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [nameText, countText!],
                  )
                : nameText,
          ),
        ),
      );
      return Row(
        children: [
          Flexible(child: title),
          if (beside)
            Padding(
              padding:
                  const EdgeInsetsDirectional.only(start: MitlistSpacing.sm),
              child: countText,
            ),
          if (bell)
            IconButton(
              key: const ValueKey('list-reminder'),
              icon: AppIcon(name: 'bellOutline', size: 18, color: muted),
              tooltip: reminderTooltip,
              onPressed: onReminder,
            ),
        ],
      );
    });
  }
}
