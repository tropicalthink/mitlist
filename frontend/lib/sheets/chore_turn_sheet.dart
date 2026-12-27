import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/chore_models.dart';
import '../providers/chore_provider.dart';
import '../services/chore_actions.dart';
import '../theme/animations.dart';
import '../theme/spacing.dart';
import '../utils/calendar_days.dart';
import '../utils/chore_day.dart';
import '../utils/chore_rhythm_label.dart';
import '../utils/chore_turn.dart';
import '../utils/chore_words.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_button_pair.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_icon.dart';
import '../widgets/app_toast.dart';
import '../widgets/chip.dart';
import '../widgets/day_heading.dart';
import '../widgets/link_row.dart';
import '../widgets/chores/chore_parts.dart';
import '../widgets/chores/person_chip.dart';
import '../widgets/chores/plan_table.dart' show PlanWord;
import '../widgets/member_search.dart';
import '../widgets/whole_words.dart';
import 'area_week_sheet.dart';
import 'chore_creation_sheet.dart';

/// Opens a chore's turn wherever a chore is shown: all of it is on the
/// device, so it opens at once and works offline, and it follows the
/// household while it is open. [onDone] and [beforeChange], called right
/// before the turn moves, are for a screen that shows it happen;
/// [afterChange] is called once anything is written. An area of the cleaning
/// plan opens as its week.
Future<void> openChoreTurn(
  BuildContext context,
  WidgetRef ref, {
  required String groupId,
  required ChoreTurn turn,
  required ChorePeople people,
  Future<void> Function({String? by})? onDone,
  VoidCallback? beforeChange,
  VoidCallback? afterChange,
  bool canDrag = false,
}) async {
  if (turn.current.isArea) {
    return openAreaWeek(
      context,
      ref,
      groupId: groupId,
      area: turn.chore,
      people: people,
      onDone: onDone,
      afterChange: afterChange,
    );
  }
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
          onGive: (to) => change(() => actions.give(now, to, canDrag: canDrag)),
          onSupply: (supply) => actions.addSupply(now.chore, supply),
          onUndo: () => change(() => actions.undoLast(now,
              turnId: now.current.lastTurnId, announce: true)),
          onPlanned: (planned) =>
              then(() => actions.setPlanned(now.chore, planned: planned)),
          onEdit: () => then(() async {
            if (!context.mounted) return;
            await ChoreCreationSheet.show(
              context,
              current: now.current,
              people: people,
            );
          }),
          onDelete: () => then(() => actions.delete(now.chore)),
          onTick: (part, ticked) => repo
              .tickSubtaskOfflineFirst(now.chore, part.id, ticked,
                  me: people.me)
              .onError((_, __) => failed(l10n.choreFailedUpdateSubtask)),
        );
      },
    ),
  );
}

/// One chore's turn: why it is whose and who did it last, its subtasks, and
/// done with one press. Then another day, another person, and what has run
/// out. What the chore is made of is changed in its form; the rare rest is
/// one menu.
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

  @override
  State<ChoreTurnSheet> createState() => _ChoreTurnSheetState();
}

class _ChoreTurnSheetState extends State<ChoreTurnSheet> {
  final _added = <String>{};

  /// What a name in the row of people means: they did it, or they take it.
  /// Until somebody says, a housemate's turn is asked who did it, one's own
  /// who takes it.
  bool? _did;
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
    _allTicked = Timer(MitlistAnimations.lastPart, () {
      if (mounted) widget.onDone(null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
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
    // Done just now, or yesterday, perhaps by mistake: that is taken back in
    // sight. Later it is one of the rare things.
    final last = turn.last;
    final fresh = last != null &&
        !turn.isNow &&
        daysBetween(last.on, DateTime.now()) <= 1;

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
        if (parts.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.sm),
          ChoreParts(parts: parts, people: people, onTick: _tick),
        ],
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
        if (!putAway && turn.canMove) ..._otherDays(l10n),
        if (!putAway)
          ..._somebodyElse(
            l10n,
            takers: [
              if (turn.canMove)
                for (final id in others)
                  if (id != turn.holder) id,
            ],
            doers: turn.knowsPlan ? others : const [],
          ),
        if (turn.chore.supplies.isNotEmpty) ...[
          ListHeading(l10n.choreSuppliesRunOut),
          Wrap(
            spacing: MitlistSpacing.sm,
            runSpacing: MitlistSpacing.sm,
            children: [
              for (final supply in turn.chore.supplies)
                AppChip(
                  label: supply,
                  leading: _added.contains(supply)
                      ? null
                      : const AppIcon(name: 'plus', size: 16),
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
        const SizedBox(height: MitlistSpacing.md),
        if (fresh)
          LinkRow(
            icon: 'arrowUturnLeft',
            label: l10n.choreDetailUndoLast,
            chevron: false,
            onTap: widget.onUndo,
          ),
        LinkRow(
          icon: 'pencil',
          label: l10n.choreEditTitle,
          subtitle: _plan(l10n),
          onTap: widget.onEdit,
          button: PopupMenuButton<VoidCallback>(
            key: const ValueKey('chore-turn-menu'),
            tooltip: l10n.commonOptions,
            icon: AppIcon(
              name: 'ellipsisVertical',
              color: theme.colorScheme.onSurfaceVariant,
            ),
            // Its dots end where everything else in the sheet does; at large
            // text they stand under the words.
            padding: EdgeInsets.zero,
            style: IconButton.styleFrom(
              alignment: AppButtonPair.stacks(context)
                  ? Alignment.centerLeft
                  : Alignment.centerRight,
            ),
            onSelected: (run) => run(),
            itemBuilder: (_) => [
              if (last != null && !fresh)
                PopupMenuItem(
                  value: widget.onUndo,
                  child: Text(l10n.choreDetailUndoLast),
                ),
              if (!putAway && turn.chore.frequency != 'none')
                PopupMenuItem(
                  value: () => widget.onPlanned(false),
                  child: Text(l10n.chorePutAwayAction),
                ),
              PopupMenuItem(
                value: _confirmDelete,
                child: Text(
                  l10n.choreDetailDeleteTitleDialog,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Who takes it, or has done it already. With one other person both are
  /// said outright; with more there is one row of names, under what pressing
  /// a name means and the word that makes it mean the other.
  List<Widget> _somebodyElse(
    AppLocalizations l10n, {
    required List<String> takers,
    required List<String> doers,
  }) {
    final people = widget.people;
    if (takers.isEmpty && doers.isEmpty) return const [];
    if (takers.length == 1 && doers.length == 1) {
      final name = people.called(l10n, takers.single);
      return [
        ListHeading(l10n.choreTurnSomebodyElse),
        Wrap(
          spacing: MitlistSpacing.sm,
          runSpacing: MitlistSpacing.sm,
          children: [
            AppChip(
              label: l10n.choreTurnTakesBy(name),
              onSelected: (_) => widget.onGive(takers.single),
            ),
            AppChip(
              label: l10n.choreTurnDidItBy(name),
              onSelected: (_) => widget.onDone(doers.single),
            ),
          ],
        ),
      ];
    }
    final both = takers.isNotEmpty && doers.isNotEmpty;
    final did = both ? _did ?? !widget.turn.mine : doers.isNotEmpty;
    final ids = did ? doers : takers;
    final title = did ? l10n.choreDoneByOther : l10n.choreGiveTo;
    return [
      if (!both)
        ListHeading(title)
      else
        // As high as what is pressed in it, and its words where every other
        // heading has them.
        Padding(
          padding: const EdgeInsets.only(top: MitlistSpacing.space3),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: MitlistSpacing.md,
              children: [
                Semantics(
                  header: true,
                  child: WholeWords(title,
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                PlanWord(
                  did ? l10n.choreGiveTo : l10n.choreDoneByOther,
                  key: const ValueKey('chore-turn-other-way'),
                  onTap: () => setState(() => _did = !did),
                ),
              ],
            ),
          ),
        ),
      // With a search where a dozen or more live.
      HouseholdPeopleList(
        wrap: true,
        spacing: MitlistSpacing.sm,
        people: [
          for (final id in ids) (id: id, name: people.fullNames[id] ?? ''),
        ],
        first: ids.take(1),
        itemBuilder: (context, id) {
          final name = people.called(l10n, id);
          return PersonChip(
            id: id,
            people: people,
            semanticLabel:
                did ? l10n.choreTurnDidItBy(name) : l10n.choreTurnTakesBy(name),
            onTap: () => did ? widget.onDone(id) : widget.onGive(id),
          );
        },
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
      ListHeading(turn.isNow ? l10n.choreTurnNotToday : l10n.choreTurnOtherDay),
      Wrap(
        spacing: MitlistSpacing.sm,
        runSpacing: MitlistSpacing.sm,
        children: [
          for (final (label, day) in days)
            AppChip(
              label: label,
              onSelected: (_) => widget.onMove(day),
            ),
        ],
      ),
    ];
  }

  /// "Every week · Take turns · Bathroom · Quick".
  String _plan(AppLocalizations l10n) {
    final chore = widget.turn.chore;
    final who = chore.assignmentType == 'no-assignment'
        ? l10n.choreAnyoneTitle
        : chore.assignmentConfig.length == 1
            ? choreAlwaysLabel(
                l10n, widget.people, chore.assignmentConfig.single)
            : choreOrderLabel(l10n, chore.assignmentType);
    return [
      choreRhythmLabel(l10n, chore.frequency, chore.periodInterval),
      if (widget.people.together) who,
      if ((chore.category ?? '').isNotEmpty) chore.category!,
      if (chore.effort case final effort?) choreEffortLabel(l10n, effort),
    ].where((s) => s.isNotEmpty).join(' · ');
  }

  void _confirmDelete() => unawaited(_askDelete());

  Future<void> _askDelete() async {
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
