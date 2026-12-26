import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/spacing.dart';
import '../theme/theme.dart';
import 'app_icon.dart';
import 'app_tap.dart';

/// The head of a day in a week, in the calendar and the meal plan: its name,
/// its date in quieter type, a line about it, and a plus where something can
/// be added. Today's name is in the accent.
class WeekDayHead extends StatelessWidget {
  const WeekDayHead({
    super.key,
    required this.date,
    this.about,
    this.mark,
    this.selected,
    this.onSelect,
    this.selectHint,
    this.addKey,
    this.addLabel,
    this.onAdd,
    this.wholeLineAdds = false,
  });

  final DateTime date;
  final String? about;

  /// An [AppIcon] after the date.
  final String? mark;

  /// For days one of which is looked at ([onSelect]): whether this is it.
  final bool? selected;
  final VoidCallback? onSelect;
  final String? selectHint;

  final Key? addKey;
  final String? addLabel;
  final VoidCallback? onAdd;

  /// A day with nothing on it: a press anywhere on the line adds.
  final bool wholeLineAdds;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final small = theme.textTheme.bodySmall?.copyWith(color: muted);
    final locale = Localizations.localeOf(context).toString();
    final weekday =
        toBeginningOfSentenceCase(DateFormat.EEEE(locale).format(date), locale);
    final dayOfMonth = DateFormat.MMMd(locale).format(date);
    final isToday = DateUtils.isSameDay(date, DateTime.now());

    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: MitlistSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              header: !wholeLineAdds,
              child: Text(
                weekday,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: isToday ? MitlistTones.of(context).primaryText : null,
                ),
              ),
            ),
            Text(dayOfMonth, style: small),
            if (mark case final mark?)
              AppIcon(name: mark, size: MitlistSpacing.md, color: muted),
          ],
        ),
        if (about != null)
          Text(
            about!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: small,
          ),
      ],
    );
    final plus = AppIcon(
      name: 'plus',
      size: MitlistSpacing.space5,
      color: muted,
    );
    Widget line({required Widget words, Widget? end}) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: MitlistSpacing.space12),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: MitlistSpacing.xs),
                  child: words,
                ),
              ),
              if (end != null) end,
            ],
          ),
        );

    if (wholeLineAdds && onAdd != null) {
      return AppTap(
        key: addKey,
        ink: true,
        label: '${addLabel ?? ''}, $weekday, $dayOfMonth',
        hint: about,
        onTap: onAdd,
        child: line(
          words: words,
          end: SizedBox.square(
            dimension: MitlistSpacing.space10,
            child: Center(child: plus),
          ),
        ),
      );
    }
    return line(
      words: onSelect == null
          ? words
          : AppTap(
              selected: selected,
              hint: selectHint,
              onTap: onSelect,
              ink: true,
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(minHeight: MitlistSpacing.space12),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: 1,
                  child: words,
                ),
              ),
            ),
      end: onAdd == null
          ? null
          : IconButton(
              key: addKey,
              icon: plus,
              tooltip: addLabel,
              onPressed: onAdd,
            ),
    );
  }
}
