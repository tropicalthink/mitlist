import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/chore_models.dart';
import '../theme/spacing.dart';
import '../utils/calendar_days.dart';
import '../utils/chore_day.dart';
import '../utils/chore_words.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/member_badge.dart';

/// The last four weeks: every chore with who did it in which week, like the
/// plan on a kitchen wall that people sign. Nothing is added up.
class ChoreWeeksSheet extends StatelessWidget {
  const ChoreWeeksSheet({super.key, required this.rows, required this.people});

  final List<CurrentChore> rows;
  final ChorePeople people;

  static const _weeks = 4;

  static Future<void> show(
    BuildContext context, {
    required List<CurrentChore> rows,
    required ChorePeople people,
  }) =>
      showAppBottomSheet<void>(
        context: context,
        title: AppLocalizations.of(context)!.choreWeeksTitle,
        body: ChoreWeeksSheet(rows: rows, people: people),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final first = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final today = dateOnly(DateTime.now());
    // This week and the three before it, oldest first.
    final thisWeek = addDays(today, -((today.weekday % 7 - first) % 7));
    final starts = [
      for (var i = _weeks - 1; i >= 0; i--) addDays(thisWeek, -7 * i),
    ];
    final signed = <({String name, List<List<String>> weeks})>[
      for (final row in rows)
        (
          name: row.chore.name,
          weeks: [
            for (final start in starts)
              [
                for (final done in choreTimesDone(row, me: people.me ?? ''))
                  if (!done.on.isBefore(start) &&
                      done.on.isBefore(addDays(start, 7)))
                    done.by,
              ],
          ],
        ),
    ].where((row) => row.weeks.any((week) => week.isNotEmpty)).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (signed.isEmpty) return Text(l10n.choreWeeksEmpty, style: muted);
    final day = DateFormat.MMMd(l10n.localeName);
    String weekName(int i) =>
        i == _weeks - 1 ? l10n.choreWeeksThis : day.format(starts[i]);

    // Large text has no room for columns: the same as lines of words.
    if (MediaQuery.textScalerOf(context).scale(1) > 1.4) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final row in signed)
            Padding(
              padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(row.name, style: theme.textTheme.titleSmall),
                  for (final (i, week) in row.weeks.indexed)
                    if (week.isNotEmpty)
                      Text(
                        '${weekName(i)}: ${week.map((id) => people.called(l10n, id)).join(', ')}',
                        style: theme.textTheme.bodyMedium,
                      ),
                ],
              ),
            ),
        ],
      );
    }

    // A name has a line of its own over its weeks: beside them a long word
    // ("Staubsaugen") broke in two.
    return Column(
      children: [
        ExcludeSemantics(
          child: Row(
            children: [
              for (var i = 0; i < _weeks; i++)
                Expanded(
                  child: Text(
                    weekName(i),
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    style: muted,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: MitlistSpacing.xs),
        for (final row in signed)
          Semantics(
            container: true,
            excludeSemantics: true,
            label: [
              row.name,
              for (final (i, week) in row.weeks.indexed)
                if (week.isNotEmpty)
                  '${weekName(i)}: ${week.map((id) => people.called(l10n, id)).join(', ')}',
            ].join('. '),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: theme.colorScheme.outlineVariant),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: MitlistSpacing.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: MitlistSpacing.xs,
                  children: [
                    Text(
                      row.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                    Row(
                      children: [
                        for (final week in row.weeks)
                          Expanded(child: _Signed(week: week, people: people)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Who signed one week: up to three badges that overlap, then how many more.
class _Signed extends StatelessWidget {
  const _Signed({required this.week, required this.people});

  final List<String> week;
  final ChorePeople people;

  static const _shown = 3;
  static const _size = MitlistSpacing.space5;

  @override
  Widget build(BuildContext context) {
    if (week.isEmpty) return const SizedBox.shrink();
    // The same person several times is one badge with how often.
    final times = <String, int>{};
    for (final id in week) {
      times[id] = (times[id] ?? 0) + 1;
    }
    final theme = Theme.of(context);
    if (times.length == 1) {
      final (id, n) = (times.keys.single, times.values.single);
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _badge(id),
          if (n > 1)
            Text(' ×$n', maxLines: 1, style: theme.textTheme.labelSmall),
        ],
      );
    }
    final ids = times.keys.take(_shown).toList();
    return Center(
      child: SizedBox(
        width: _size + (ids.length - 1) * MitlistSpacing.space4,
        height: _size,
        child: Stack(
          children: [
            for (final (i, id) in ids.indexed)
              Positioned(left: i * MitlistSpacing.space4, child: _badge(id)),
          ],
        ),
      ),
    );
  }

  Widget _badge(String id) => MemberBadge(
        userId: id,
        initials: people.initials(id).characters.take(1).toString(),
        roster: people.names.keys,
        size: _size,
        faded: people.former.contains(id),
      );
}
