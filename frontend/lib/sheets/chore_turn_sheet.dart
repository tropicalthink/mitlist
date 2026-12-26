import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/chore_models.dart';
import '../providers/chore_provider.dart';
import '../services/chore_actions.dart';
import '../theme/spacing.dart';
import '../utils/calendar_days.dart';
import '../utils/chore_day.dart';
import '../utils/chore_rhythm_label.dart';
import '../utils/chore_turn.dart';
import '../utils/chore_words.dart';
import '../utils/friendly_error.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_toast.dart';
import '../widgets/chip.dart';
import '../widgets/chores/person_chip.dart';
import '../widgets/chores/chore_rhythm.dart';
import '../widgets/chores/chore_subtasks.dart';
import '../widgets/chores/rhythm_strip.dart';
import '../widgets/member_search.dart';
import '../widgets/quiet_action_row.dart';
import 'chore_creation_sheet.dart';

/// Opens a chore's turn wherever a chore is shown: all of it is on the
/// device, so it opens at once and works offline. [onDone] and
/// [beforeChange], called right before the turn moves, are for a screen that
/// shows it happen; [afterChange] is called once anything is written.
Future<void> openChoreTurn(
  BuildContext context,
  WidgetRef ref, {
  required String groupId,
  required ChoreTurn turn,
  required ChorePeople people,
  Future<void> Function({String? by})? onDone,
  VoidCallback? beforeChange,
  VoidCallback? afterChange,
}) async {
  final actions = ChoreActions(context, ref, groupId: groupId, people: people);
  final repo = await ref.read(choreRepositoryProvider.future);
  final subtasks = turn.current.subtasks ?? const <ChoreSubtask>[];
  if (!context.mounted) return;

  void failed(String message) {
    if (context.mounted) AppToast.error(context, message);
  }

  final l10n = AppLocalizations.of(context)!;
  await showAppBottomSheet<void>(
    context: context,
    title: turn.name,
    body: Builder(builder: (sheet) {
      // Everything here is about this turn, and over once it is said.
      VoidCallback then(Future<void> Function() act) => () {
            Navigator.of(sheet).pop();
            unawaited(act().then((_) => afterChange?.call()));
          };
      return ChoreTurnSheet(
        turn: turn,
        people: people,
        onDone: (by) => then(() =>
            onDone != null ? onDone(by: by) : actions.done(turn, by: by))(),
        onMove: (day) => then(() {
          beforeChange?.call();
          return actions.move(turn, day);
        })(),
        onGive: (to) => then(() {
          beforeChange?.call();
          return actions.give(turn, to);
        })(),
        onSupply: (supply) => actions.addSupply(turn.chore, supply),
        onUndo: then(() {
          beforeChange?.call();
          return actions.undoLast(turn,
              turnId: turn.current.lastTurnId, announce: true);
        }),
        onPlanned: (planned) =>
            then(() => actions.setPlanned(turn.chore, planned: planned))(),
        onEdit: then(() async {
          if (context.mounted) {
            await ChoreCreationSheet.show(context, existingChore: turn.chore);
          }
        }),
        onDelete: then(() => actions.delete(turn.chore)),
        hasSubtasks: subtasks.isNotEmpty,
        subtasks: ChoreSubtasks(
          choreId: turn.id,
          subtasks: subtasks,
          later: turn.current.sharesSubtasks
              ? null
              : repo
                  .readSubtasks(turn.chore)
                  .then((_) => repo.getCachedChore(groupId, turn.id))
                  .then((c) => c?.subtasks)
                  .onError((_, __) => null),
          onToggle: (id, done) => repo
              .tickSubtaskOfflineFirst(turn.chore, id, done, me: people.me)
              .onError((_, __) => failed(l10n.choreFailedUpdateSubtask)),
          onAdd: (title) async {
            try {
              return await repo.addSubtaskOfflineFirst(turn.chore, title);
            } catch (_) {
              failed(l10n.choreFailedAddSubtask);
              return null;
            }
          },
          onDelete: (id) => repo
              .deleteSubtaskOfflineFirst(turn.chore, id)
              .onError((Object e, _) => failed(friendlyErrorMessage(e, l10n))),
        ),
      );
    }),
  );
}

/// One chore's turn: why it is whose, done with one press, and right beside
/// it another day, another person, or somebody who did it already. What the
/// chore is (its steps, supplies and plan) comes after.
class ChoreTurnSheet extends StatefulWidget {
  const ChoreTurnSheet({
    super.key,
    required this.turn,
    required this.people,
    required this.onDone,
    required this.onMove,
    required this.onGive,
    required this.onSupply,
    required this.onUndo,
    required this.onPlanned,
    required this.onEdit,
    required this.onDelete,
    this.subtasks,
    this.hasSubtasks = false,
  });

  final ChoreTurn turn;
  final ChorePeople people;

  /// Done, by the reader (null) or by a housemate.
  final ValueChanged<String?> onDone;
  final ValueChanged<DateTime> onMove;
  final ValueChanged<String> onGive;
  final Future<void> Function(String supply) onSupply;
  final VoidCallback onUndo;

  /// Put away (false) or taken up again (true).
  final ValueChanged<bool> onPlanned;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final Widget? subtasks;

  /// Whether there are any yet.
  final bool hasSubtasks;

  @override
  State<ChoreTurnSheet> createState() => _ChoreTurnSheetState();
}

class _ChoreTurnSheetState extends State<ChoreTurnSheet> {
  final _added = <String>{};

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final turn = widget.turn;
    final people = widget.people;
    final putAway = turn.place == ChorePlace.putAway;
    final why = choreWhyWords(l10n, turn, people);
    final head = _head(l10n);
    final others = [
      for (final id in people.living)
        if (!people.isMe(id)) id,
    ];
    // Whose turn it is stands first among them.
    if (turn.holder case final holder? when others.remove(holder)) {
      others.insert(0, holder);
    }
    final takers = [
      for (final id in others)
        if (id != turn.holder) id,
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (head != null) Text(head, style: theme.textTheme.titleSmall),
        if (why != null)
          Padding(
            padding: const EdgeInsets.only(top: MitlistSpacing.xs),
            child: Text(why, style: muted),
          ),
        const SizedBox(height: MitlistSpacing.sm),
        // As on the tab and as wide as the sheet: more of the past. The words
        // under it say all of it.
        ExcludeSemantics(
          child: LayoutBuilder(builder: (context, box) {
            final scale = RhythmScale(box.maxWidth);
            return TodayLine(
              scale: scale,
              child: ChoreRhythm(
                turn: turn,
                people: people,
                scale: scale,
                height: MitlistSpacing.space12,
              ),
            );
          }),
        ),
        Text(_lastTimes(l10n), style: muted),
        const SizedBox(height: MitlistSpacing.md),
        if (putAway)
          _wide(AppButton(
            size: AppButtonSize.lg,
            text: l10n.choreTakeUpAction,
            onPressed: () => widget.onPlanned(true),
          ))
        else
          _wide(AppButton(
            size: AppButtonSize.lg,
            text: l10n.choreDetailMarkDone,
            onPressed: () => widget.onDone(null),
          )),
        // Doing it, or making it one's own: the two things to do with a
        // turn that is somebody else's.
        if (!putAway && turn.canMove && !turn.mine && people.me != null)
          Padding(
            padding: const EdgeInsets.only(top: MitlistSpacing.sm),
            child: _wide(AppButton(
              size: AppButtonSize.lg,
              variant: AppButtonVariant.outline,
              color: AppButtonColor.neutral,
              text: l10n.choreTurnTake,
              onPressed: () => widget.onGive(people.me!),
            )),
          ),
        if (!putAway && turn.canMove) ..._otherDays(l10n),
        if (!putAway && turn.canMove && takers.isNotEmpty)
          ..._people(
            l10n.choreGiveTo,
            takers,
            said: l10n.choreTurnTakesBy,
            onTap: widget.onGive,
          ),
        if (!putAway && turn.knowsPlan && others.isNotEmpty)
          ..._people(
            l10n.choreDoneByOther,
            others,
            said: l10n.choreTurnDidItBy,
            onTap: widget.onDone,
          ),
        // Steps to tick stand with the turn; the way to add a first one is
        // about the plan.
        if (widget.hasSubtasks) widget.subtasks!,
        if (turn.chore.supplies.isNotEmpty) ...[
          _Label(l10n.choreDetailSupplies),
          Text(l10n.choreSuppliesRunOut, style: muted),
          const SizedBox(height: MitlistSpacing.sm),
          Wrap(
            spacing: MitlistSpacing.sm,
            runSpacing: MitlistSpacing.sm,
            children: [
              for (final supply in turn.chore.supplies)
                AppChip(
                  label: supply,
                  selected: _added.contains(supply),
                  onSelected: _added.contains(supply)
                      ? null
                      : (_) {
                          setState(() => _added.add(supply));
                          unawaited(widget.onSupply(supply));
                        },
                ),
            ],
          ),
        ],
        _Label(l10n.choreTurnPlanLabel),
        Text(_plan(l10n), style: muted),
        const SizedBox(height: MitlistSpacing.xs),
        QuietActionRow(
          icon: 'editOutline',
          text: l10n.choreEditTitle,
          onTap: widget.onEdit,
        ),
        if (!widget.hasSubtasks && widget.subtasks != null) widget.subtasks!,
        if (!putAway && turn.chore.frequency != 'none')
          QuietActionRow(
            icon: 'archiveBox',
            text: l10n.chorePutAwayAction,
            onTap: () => widget.onPlanned(false),
          ),
        if (turn.last != null)
          QuietActionRow(
            icon: 'arrowUturnLeft',
            text: l10n.choreDetailUndoLast,
            onTap: widget.onUndo,
          ),
        QuietActionRow(
          icon: 'trashOutline',
          text: l10n.choreDetailDeleteTitleDialog,
          destructive: true,
          onTap: _confirmDelete,
        ),
      ],
    );
  }

  /// One button per person, under what pressing a name says.
  List<Widget> _people(
    String label,
    List<String> ids, {
    required String Function(String name) said,
    required ValueChanged<String> onTap,
  }) {
    final l10n = AppLocalizations.of(context)!;
    final people = widget.people;
    return [
      _Label(label),
      // With a search where a dozen or more live.
      HouseholdPeopleList(
        wrap: true,
        spacing: MitlistSpacing.sm,
        people: [
          for (final id in ids) (id: id, name: people.fullNames[id] ?? ''),
        ],
        first: ids.take(1),
        itemBuilder: (context, id) => PersonChip(
          id: id,
          people: people,
          semanticLabel: said(people.called(l10n, id)),
          onTap: () => onTap(id),
        ),
      ),
    ];
  }

  static Widget _wide(Widget child) =>
      SizedBox(width: double.infinity, child: child);

  /// "Your turn, Thursday": whose, and the day unless it has come.
  String? _head(AppLocalizations l10n) {
    final turn = widget.turn;
    if (turn.place == ChorePlace.putAway) return null;
    final who = turn.place == ChorePlace.anyone ||
            turn.holder == null && !turn.mine
        ? l10n.choreAnyoneTitle
        : turn.mine
            ? l10n.choreYourTurn
            : l10n.choreSomeonesTurn(widget.people.called(l10n, turn.holder));
    final due = turn.due;
    if (due == null) return who;
    return turn.isNow ? who : '$who · ${choreDay(l10n, due)}';
  }

  /// The last few times in words, newest first: "Ana did it 4 days ago.
  /// Before that: you on 1 Dec, Ben on 24 Nov."
  String _lastTimes(AppLocalizations l10n) {
    final times = widget.turn.times.reversed.toList();
    final words = choreLastWords(l10n, times.firstOrNull, widget.people);
    if (times.length < 2) return words;
    final day = DateFormat.MMMd(l10n.localeName);
    return [
      words,
      for (final t in times.skip(1).take(3))
        // A name and its day stay on one line.
        '${widget.people.called(l10n, t.by)} ${day.format(t.on)}'
            .replaceAll(' ', '\xa0'),
    ].join('\xa0· ');
  }

  List<Widget> _otherDays(AppLocalizations l10n) {
    final turn = widget.turn;
    final now = DateTime.now();
    final next = ChoreActions.nextTime(turn, now);
    // Same time on another calendar day (24 hours drifts by one where
    // clocks change).
    DateTime inDays(int days) =>
        DateTime(now.year, now.month, now.day + days, now.hour, now.minute);
    final saturday = (DateTime.saturday - now.weekday) % 7;
    final days = <(String, DateTime)>[
      if (turn.isNow) ...[
        (l10n.choreTurnTomorrow, inDays(1)),
        // Only while it is a day of its own: not today, tomorrow or later
        // than the chore comes round anyway.
        if (saturday > 1 && (next == null || daysBetween(now, next) > saturday))
          (
            toBeginningOfSentenceCase(
                DateFormat.EEEE(l10n.localeName).format(inDays(saturday))),
            inDays(saturday)
          ),
      ],
      if (next != null && (!turn.isNow || daysBetween(now, next) > 1))
        (l10n.choreTurnNextTime, next),
    ];
    if (days.isEmpty) return const [];
    return [
      _Label(turn.isNow ? l10n.choreTurnNotToday : l10n.choreTurnOtherDay),
      Wrap(
        spacing: MitlistSpacing.sm,
        runSpacing: MitlistSpacing.sm,
        children: [
          for (final (label, day) in days)
            AppButton(
              variant: AppButtonVariant.outline,
              color: AppButtonColor.neutral,
              text: label,
              onPressed: () => widget.onMove(day),
            ),
        ],
      ),
    ];
  }

  /// "Every week · Take turns · Bathroom".
  String _plan(AppLocalizations l10n) {
    final chore = widget.turn.chore;
    final who = chore.assignmentConfig.length == 1
        ? l10n.choreWhoAlways(
            widget.people.called(l10n, chore.assignmentConfig.single))
        : switch (chore.assignmentType) {
            'no-assignment' => l10n.choreAnyoneTitle,
            'who-least-did-first' => l10n.choreCreationAssignLeastDone,
            'random' => l10n.choreCreationAssignRandom,
            _ => l10n.choreCreationAssignTakeTurns,
          };
    return [
      choreRhythmLabel(l10n, chore.frequency, chore.periodInterval),
      if (widget.people.together) who,
      if ((chore.category ?? '').isNotEmpty) chore.category!,
    ].join(' · ');
  }

  Future<void> _confirmDelete() async {
    final l10n = AppLocalizations.of(context)!;
    // The sheet lives in its tab's navigator, the dialog in the root one.
    void close(bool yes) => Navigator.of(context, rootNavigator: true).pop(yes);
    final yes = await showAppDialog<bool>(
      context: context,
      title: l10n.choreDetailDeleteTitleDialog,
      body: Text(l10n.choreDetailDeleteBody),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          onPressed: () => close(false),
        ),
        AppButton(
          text: l10n.commonDelete,
          color: AppButtonColor.error,
          onPressed: () => close(true),
        ),
      ],
    );
    if (yes == true && mounted) widget.onDelete();
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(
          top: MitlistSpacing.lg,
          bottom: MitlistSpacing.sm,
        ),
        child: Semantics(
          header: true,
          child: Text(text, style: Theme.of(context).textTheme.titleSmall),
        ),
      );
}
