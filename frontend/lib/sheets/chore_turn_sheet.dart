import 'dart:async';

import 'package:collection/collection.dart';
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
import '../widgets/chores/chore_parts.dart';
import '../widgets/chores/person_chip.dart';
import '../widgets/member_search.dart';
import '../widgets/quiet_action_row.dart';
import 'chore_creation_sheet.dart';

/// Opens a chore's turn wherever a chore is shown: all of it is on the
/// device, so it opens at once and works offline, and it follows the
/// household while it is open. [onDone] and [beforeChange], called right
/// before the turn moves, are for a screen that shows it happen;
/// [afterChange] is called once anything is written.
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
  if (!context.mounted) return;
  final rows = repo.watchCurrentChores(groupId);
  if (!turn.current.sharesSubtasks) {
    // An older server is asked for them chore by chore.
    unawaited(repo.readSubtasks(turn.chore).onError((_, __) {}));
  }

  void failed(String message) {
    if (context.mounted) AppToast.error(context, message);
  }

  final l10n = AppLocalizations.of(context)!;
  var over = false;
  await showAppBottomSheet<void>(
    context: context,
    title: turn.name,
    body: StreamBuilder<List<CurrentChore>>(
      stream: rows,
      builder: (sheet, read) {
        final row = read.data
            ?.firstWhereOrNull((c) => c.chore.id == repo.resolveId(turn.id));
        final now = row == null
            ? turn
            : ChoreTurn.of(row, me: people.me, now: DateTime.now());
        if (read.hasData && row == null && !over) {
          // A housemate deleted it meanwhile: there is nothing left to do.
          over = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (sheet.mounted) Navigator.of(sheet).pop();
          });
        }
        // Everything here is about this turn, and over once it is said.
        void then(Future<void> Function() act) {
          if (over) return;
          over = true;
          Navigator.of(sheet).pop();
          unawaited(act().then((_) => afterChange?.call()));
        }

        void change(Future<void> Function() act) => then(() {
              beforeChange?.call();
              return act();
            });
        return ChoreTurnSheet(
          turn: now,
          people: people,
          onDone: (by) => then(() =>
              onDone != null ? onDone(by: by) : actions.done(now, by: by)),
          onMove: (day) => change(() => actions.move(now, day)),
          onGive: (to) => change(() => actions.give(now, to)),
          onSupply: (supply) => actions.addSupply(now.chore, supply),
          onUndo: () => change(() => actions.undoLast(now,
              turnId: now.current.lastTurnId, announce: true)),
          onPlanned: (planned) =>
              then(() => actions.setPlanned(now.chore, planned: planned)),
          onEdit: () => then(() async {
            if (!context.mounted) return;
            await ChoreCreationSheet.show(context, existingChore: now.chore);
          }),
          onDelete: () => then(() => actions.delete(now.chore)),
          onTick: (part, ticked) => repo
              .tickSubtaskOfflineFirst(now.chore, part.id, ticked,
                  me: people.me)
              .onError((_, __) => failed(l10n.choreFailedUpdateSubtask)),
          onAddPart: (title) => repo
              .addSubtaskOfflineFirst(now.chore, title)
              .then<void>((_) {})
              .onError((_, __) => failed(l10n.choreFailedAddSubtask)),
          onDeletePart: (part) => repo
              .deleteSubtaskOfflineFirst(now.chore, part.id)
              .onError((Object e, _) => failed(friendlyErrorMessage(e, l10n))),
        );
      },
    ),
  );
}

/// One chore's turn: why it is whose and who did it last, done with one
/// press, and what is still missing for it. Then another day, another
/// person, somebody who did it already, and what the chore's plan is.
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
    required this.onTick,
    required this.onAddPart,
    required this.onDeletePart,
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
  final void Function(ChoreSubtask part, bool ticked) onTick;
  final ValueChanged<String> onAddPart;
  final ValueChanged<ChoreSubtask> onDeletePart;

  @override
  State<ChoreTurnSheet> createState() => _ChoreTurnSheetState();
}

class _ChoreTurnSheetState extends State<ChoreTurnSheet> {
  final _added = <String>{};

  /// The first subtask is being written.
  bool _firstPart = false;
  Timer? _allTicked;

  @override
  void dispose() {
    _allTicked?.cancel();
    super.dispose();
  }

  void _tick(ChoreSubtask part, bool ticked, {required bool all}) {
    _allTicked?.cancel();
    widget.onTick(part, ticked);
    if (!all || widget.turn.place == ChorePlace.putAway) return;
    // The last one drawn, then the chore.
    _allTicked = Timer(const Duration(milliseconds: 420), () {
      if (mounted) widget.onDone(null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final turn = widget.turn;
    final people = widget.people;
    final putAway = turn.place == ChorePlace.putAway;
    final parts = turn.current.subtasks ?? const <ChoreSubtask>[];
    final notes = turn.chore.description?.trim() ?? '';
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
        Text(
          _whose(l10n),
          style: theme.textTheme.bodyLarge
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        if (notes.isNotEmpty) _Notes(notes),
        const SizedBox(height: MitlistSpacing.md),
        _wide(AppButton(
          size: AppButtonSize.lg,
          text: putAway ? l10n.choreTakeUpAction : l10n.choreDetailMarkDone,
          onPressed: () =>
              putAway ? widget.onPlanned(true) : widget.onDone(null),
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
        if (parts.isNotEmpty || _firstPart) ...[
          _Label(l10n.choreDetailSubtasks),
          ChoreParts(
            parts: parts,
            people: people,
            onTick: _tick,
            onDelete: widget.onDeletePart,
          ),
          ChorePartField(autofocus: _firstPart, onAdd: widget.onAddPart),
        ],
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
        _Label(l10n.choreTurnPlanLabel),
        Text(_plan(l10n), style: muted),
        const SizedBox(height: MitlistSpacing.xs),
        QuietActionRow(
          icon: 'editOutline',
          text: l10n.choreEditTitle,
          onTap: widget.onEdit,
        ),
        if (parts.isEmpty && !_firstPart)
          QuietActionRow(
            icon: 'plus',
            text: l10n.choreDetailNewSubtask,
            onTap: () => setState(() => _firstPart = true),
          ),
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

  /// "Your turn · Today. It goes round. Ana did it last time, so now it's
  /// you. Ana did it 7 days ago."
  String _whose(AppLocalizations l10n) {
    final turn = widget.turn;
    final people = widget.people;
    final due = turn.due;
    final whose = !people.together
        ? null
        : turn.place == ChorePlace.anyone || turn.holder == null && !turn.mine
            ? l10n.choreAnyoneTitle
            : turn.mine
                ? l10n.choreYourTurn
                : l10n.choreSomeonesTurn(people.called(l10n, turn.holder));
    final head = turn.place == ChorePlace.putAway || turn.over
        ? ''
        : [
            if (whose != null) whose,
            if (due != null) toBeginningOfSentenceCase(choreDay(l10n, due)),
          ].join(' · ');
    return [
      head,
      choreWhyWords(l10n, turn, people) ?? '',
      choreLastWords(l10n, turn.last, people),
    ]
        .where((s) => s.isNotEmpty)
        .map((s) => RegExp(r'[.!?]$').hasMatch(s) ? s : '$s.')
        .join(' ');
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

  /// "Every week · Take turns · Bathroom · Quick".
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
      switch (chore.effort) {
        1 => l10n.choreEffortQuick,
        2 => l10n.choreEffortMedium,
        3 => l10n.choreEffortBig,
        _ => '',
      },
    ].where((s) => s.isNotEmpty).join(' · ');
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

/// What the household wrote down about it, between two lines.
class _Notes extends StatelessWidget {
  const _Notes(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final line = BorderSide(color: theme.colorScheme.outlineVariant);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: MitlistSpacing.md),
      padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.space3),
      decoration: BoxDecoration(border: Border(top: line, bottom: line)),
      child: Text(text, style: theme.textTheme.bodyLarge),
    );
  }
}
