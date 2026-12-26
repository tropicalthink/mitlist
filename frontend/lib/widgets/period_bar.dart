import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/spacing.dart';
import 'app_icon.dart';

/// The week or month a page shows, with the one before and after it (the
/// calendar, the meal plan, a month's spending).
class PeriodBar extends StatelessWidget {
  const PeriodBar({
    super.key,
    required this.label,
    required this.previousTooltip,
    required this.nextTooltip,
    required this.onPrevious,
    required this.onNext,
  });

  final String label;
  final String previousTooltip;
  final String nextTooltip;
  final VoidCallback? onPrevious;

  /// Null where there is nothing after it yet.
  final VoidCallback? onNext;

  /// "21 Dec – 27 Dec"; the year only when no day of it is in this one.
  static String week(DateTime start, DateTime end, String locale) {
    final year = DateTime.now().year;
    final format = start.year == year || end.year == year
        ? DateFormat.MMMd(locale)
        : DateFormat.yMMMd(locale);
    return '${format.format(start)} – ${format.format(end)}';
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(MitlistSpacing.xs),
        child: Row(
          children: [
            IconButton(
              icon: const AppIcon(name: 'chevronLeft'),
              tooltip: previousTooltip,
              onPressed: onPrevious,
            ),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  toBeginningOfSentenceCase(
                      label, Localizations.localeOf(context).toString()),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            IconButton(
              icon: const AppIcon(name: 'chevronRight'),
              tooltip: nextTooltip,
              onPressed: onNext,
            ),
          ],
        ),
      );
}
