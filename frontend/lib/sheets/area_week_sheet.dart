import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/chore_models.dart';
import '../models/cleaning_models.dart';
import '../providers/chore_provider.dart';
import '../services/chore_actions.dart';
import '../theme/animations.dart';
import '../theme/spacing.dart';
import '../utils/area_week.dart';
import '../utils/calendar_days.dart';
import '../utils/chore_note.dart' show choreList;
import '../utils/chore_turn.dart';
import '../utils/chore_words.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/chores/chore_parts.dart';
import '../widgets/chores/person_chip.dart';
import '../widgets/day_heading.dart';
import '../widgets/link_row.dart';
import '../widgets/member_search.dart';

/// Opens one week of an area of the cleaning plan, the open one or, with
/// [on], the one that starts then: who has it, who gets it after them, and
/// whom to swap that week with. It follows the household while it is open.
/// [onDone], [onTick] and [onSwap] are for a screen that shows it happen;
/// [onChange] opens the plan, and [afterChange] is called once anything is
/// written.
Future<void> openAreaWeek(
  BuildContext context,
  WidgetRef ref, {
  required String groupId,
  required Chore area,
  required ChorePeople people,
  DateTime? on,
  Future<void> Function()? onDone,
  Future<void> Function(ChoreSubtask part, bool ticked, {required bool all})?
      onTick,
  Future<void> Function(CleaningPlan plan, DateTime week, String a, String b)?
      onSwap,
  VoidCallback? onChange,
  VoidCallback? afterChange,
}) async {
  final actions = ChoreActions(context, ref, groupId: groupId, people: people);
  final repo = await ref.read(choreRepositoryProvider.future);
  final chores = await repo.getCurrentChoresOnce(groupId);
  if (!context.mounted) return;
  final rows = repo.watchCurrentChores(groupId);
  var over = false;
  await showAppBottomSheet<void>(
    context: context,
    title: area.name,
    body: StreamBuilder<List<CurrentChore>>(
      stream: rows,
      builder: (sheet, read) {
        final week = AreaInWeek.of(
          read.data ?? chores,
          repo.resolveId(area.id),
          people: people,
          now: DateTime.now(),
          on: on,
        );
        // Everything here is about this week, and over once it is said.
        void then(Future<void> Function() act) {
          if (over) return;
          over = true;
          Navigator.of(sheet).pop();
          unawaited(act().then((_) => afterChange?.call()));
        }

        if (week == null) {
          // The plan was changed meanwhile and that week is no more.
          if (!over) {
            over = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (sheet.mounted) Navigator.of(sheet).pop();
            });
          }
          return const SizedBox(height: MitlistSpacing.space12);
        }
        final turn = week.turn;
        return AreaWeekSheet(
          week: week,
          people: people,
          onDone: () => then(onDone ?? () => actions.done(turn)),
          onTick: (part, ticked, {required all}) {
            final tick = onTick ??
                (ChoreSubtask part, bool ticked, {required bool all}) =>
                    actions.tick(turn, part, ticked);
            unawaited(tick(part, ticked, all: all));
            if (!all) return;
            // The last one drawn, then the area is done.
            Timer(MitlistAnimations.lastPart, () {
              if (!sheet.mounted) return;
              // A screen that shows it does it by itself.
              then(onTick != null ? () async {} : () => actions.done(turn));
            });
          },
          onSwap: (a, b) => then(() => onSwap != null
              ? onSwap(week.plan, week.week.on, a, b)
              : actions.swap(week.plan, week.week.on, a, b)),
          onUndo: () => then(() => actions.undoLast(turn,
              turnId: turn.current.lastTurnId, announce: true)),
          onChange:
              onChange == null ? null : () => then(() async => onChange()),
        );
      },
    ),
  );
}

/// An area in one week of the plan, as the device knows it.
@immutable
class AreaInWeek {
  const AreaInWeek._({
    required this.turn,
    required this.plan,
    required this.week,
    required this.next,
    required this.open,
    required this.names,
  });

  /// [area] in the week that starts [on], the open one when null; null when
  /// the plan has no such area or week.
  static AreaInWeek? of(
    List<CurrentChore> chores,
    String area, {
    required ChorePeople people,
    required DateTime now,
    DateTime? on,
  }) {
    final plan = cleaningPlanOf(chores);
    final row = chores.firstWhereOrNull((c) => c.chore.id == area);
    if (plan == null || row == null || plan.area(area) == null) return null;
    final start = on ?? plan.weekOn;
    final length = 7 * plan.everyWeeks;
    final open = start == plan.weekOn;
    final ahead = open ? 0 : daysBetween(plan.swapsOn, start) ~/ length + 1;
    if (!open && (ahead < 1 || plan.week(ahead).on != start)) return null;
    return AreaInWeek._(
      turn: ChoreTurn.of(row, me: people.me, now: now, plan: plan),
      plan: plan,
      week: open
          ? CleaningWeek(
              on: plan.weekOn,
              until: plan.swapsOn,
              holders: {
                for (final c in chores)
                  if (plan.area(c.chore.id) != null)
                    c.chore.id: AreaWeek.of(c, plan, me: people.me).holders,
              },
            )
          : plan.week(ahead),
      next: plan.week(ahead + 1).holders[area] ?? const [],
      open: open,
      names: {
        for (final c in chores)
          if (plan.area(c.chore.id) != null) c.chore.id: c.chore.name,
      },
    );
  }

  final ChoreTurn turn;
  final CleaningPlan plan;
  final CleaningWeek week;

  /// Who has it in the week after.
  final List<String> next;

  /// It is the open week.
  final bool open;

  /// The areas' names.
  final Map<String, String> names;

  List<String> get holders => week.holders[turn.id] ?? const [];
}

class AreaWeekSheet extends StatelessWidget {
  const AreaWeekSheet({
    super.key,
    required this.week,
    required this.people,
    required this.onDone,
    required this.onTick,
    required this.onSwap,
    required this.onUndo,
    this.onChange,
  });

  final AreaInWeek week;
  final ChorePeople people;
  final VoidCallback onDone;
  final void Function(ChoreSubtask part, bool ticked, {required bool all})
      onTick;
  final void Function(String a, String b) onSwap;
  final VoidCallback onUndo;

  /// Opens the plan to change it; null where it cannot be.
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodyLarge
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final AreaInWeek(:plan, :holders, :turn, :open) = week;
    final area = turn.area!;
    final doing = open && area.open;
    final parts = turn.current.subtasks ?? const <ChoreSubtask>[];
    final notes = turn.chore.description?.trim() ?? '';
    final day = DateFormat.MMMd(l10n.localeName);
    final spoken = DateFormat.MMMMd(l10n.localeName);
    final last = addDays(week.week.until, -1);
    String names(List<String> ids) =>
        choreList(l10n, [for (final id in ids) people.called(l10n, id)]);
    final who = holders.isEmpty ? '' : '${names(holders)} · ';
    final then = [
      for (final id in week.next)
        if (!holders.contains(id)) id,
    ];
    final done = open ? area.done : null;
    final gone = plan.awayIn(week.week.on, week.week.until);
    // One's own week, else the one of whoever has it.
    final swaps = done != null || open && !area.open
        ? const <String>[]
        : holders.any(people.isMe)
            ? [holders.firstWhere(people.isMe)]
            : holders;
    final left = doing && area.undone ? areaLeftWords(l10n, area) : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          // A date is not broken over two lines.
          '$who${'${day.format(week.week.on)} –'.replaceAll(' ', '\u{A0}')} '
          '${day.format(last).replaceAll(' ', '\u{A0}')}',
          semanticsLabel:
              '$who${l10n.planDates(spoken.format(week.week.on), spoken.format(last))}',
          style: quiet,
        ),
        if (done != null)
          Text('${choreLastWords(l10n, done, people)}.', style: quiet)
        else if (doing)
          if (choreHandedLine(l10n, turn, people) case final handed?)
            Text(handed, style: quiet),
        if (then.isNotEmpty)
          Text(
            then.length == 1 && people.isMe(then.single)
                ? l10n.areaThenYou
                : l10n.areaThen(names(then)),
            style: quiet,
          ),
        if (left != null && parts.isEmpty) Text(left, style: quiet),
        if (notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: MitlistSpacing.sm),
            child: Text(notes, style: theme.textTheme.bodyLarge),
          ),
        if (doing) ...[
          if (parts.isNotEmpty) ...[
            const SizedBox(height: MitlistSpacing.sm),
            ChoreParts(
              parts: parts,
              people: people,
              onTick: onTick,
              noteOf: (part) =>
                  area.leftOver(part) ? areaLeftWords(l10n, area) : null,
            ),
          ],
          const SizedBox(height: MitlistSpacing.md),
          SizedBox(
            width: double.infinity,
            child: AppButton(
              size: AppButtonSize.lg,
              text: l10n.choreDetailMarkDone,
              onPressed: onDone,
            ),
          ),
        ],
        for (final id in swaps)
          if ([
            for (final other in people.living)
              if (plan.people.contains(other) &&
                  !holders.contains(other) &&
                  !gone.contains(other))
                other,
          ]
              case final others when others.isNotEmpty) ...[
            ListHeading(swaps.length == 1
                ? l10n.areaSwapTitle
                : l10n.areaSwapTitleOf(people.called(l10n, id))),
            // With a search where a dozen or more live.
            HouseholdPeopleList(
              wrap: true,
              spacing: MitlistSpacing.sm,
              people: [
                for (final other in others)
                  (id: other, name: people.fullNames[other] ?? ''),
              ],
              itemBuilder: (context, other) {
                final has = _has(l10n, other);
                return PersonChip(
                  id: other,
                  people: people,
                  detail: has,
                  semanticLabel:
                      '${people.isMe(other) ? l10n.areaSwapWithYou : l10n.areaSwapWith(people.called(l10n, other))}, $has',
                  onTap: () => onSwap(id, other),
                );
              },
            ),
          ],
        const SizedBox(height: MitlistSpacing.md),
        if (done != null)
          LinkRow(
            icon: 'arrowUturnLeft',
            label: l10n.choreDetailUndoLast,
            chevron: false,
            onTap: onUndo,
          ),
        if (onChange case final change?)
          LinkRow(
            icon: 'pencil',
            label: l10n.planChange,
            chevron: false,
            onTap: change,
          ),
      ],
    );
  }

  /// What [who] has that week.
  String _has(AppLocalizations l10n, String who) {
    final areas = [
      for (final id in week.week.of(who))
        if (week.names[id] case final name?) name,
    ];
    return areas.isEmpty ? l10n.planWeekOff : areas.join(', ');
  }
}
