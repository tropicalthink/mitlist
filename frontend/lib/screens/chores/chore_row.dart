import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../moments/pieces/ink_arrival.dart';
import '../../moments/pieces/ink_strike_text.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../utils/chore_day.dart';
import '../../utils/chore_rhythm_label.dart';
import '../../utils/chore_turn.dart';
import '../../utils/chore_words.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/chores/chore_rhythm.dart';
import '../../widgets/chores/rhythm_strip.dart';
import '../../widgets/list/list_settle_collapse.dart';

/// How the Chores tab lays its rows out: the words beside the line, or over
/// it where large text leaves the words too little room.
@immutable
class ChoreRowLayout {
  const ChoreRowLayout._(this.scale, this.stacked);

  factory ChoreRowLayout(double width, {required double textScale}) {
    final beside = (width * 0.46).clamp(RhythmScale.minWidth, 460.0).toDouble();
    final words = width - beside - MitlistSpacing.md - MitlistSpacing.sm;
    // About what the longest everyday word needs beside the line.
    if (words >= 130 * textScale) {
      return ChoreRowLayout._(RhythmScale(beside), false);
    }
    return ChoreRowLayout._(RhythmScale(width - MitlistSpacing.md), true);
  }

  final RhythmScale scale;
  final bool stacked;

  @override
  bool operator ==(Object other) =>
      other is ChoreRowLayout &&
      other.scale == scale &&
      other.stacked == stacked;

  @override
  int get hashCode => Object.hash(scale, stacked);
}

/// One chore on the tab: its name, one line about it, and its rhythm. The
/// words open the turn; the turn on the line is done with a press.
class ChoreRow extends StatefulWidget {
  const ChoreRow({
    super.key,
    required this.turn,
    required this.people,
    required this.layout,
    required this.onOpen,
    required this.onEdit,
    this.onDone,
    this.own = false,
    this.moves = true,
    this.arrivalOf,
    this.leaving = false,
    this.onMoved,
    this.onGone,
    this.suppliesIn = false,
  });

  final ChoreTurn turn;
  final ChorePeople people;
  final ChoreRowLayout layout;
  final VoidCallback onOpen;
  final VoidCallback onEdit;

  /// Null while the turn is just done and moving on.
  final VoidCallback? onDone;

  /// The change shown now is the reader's, made here.
  final bool own;

  /// Whether a change moves; false lands it.
  final bool moves;

  /// The housemate whose done turn arrives now: their name shows a moment.
  final String? arrivalOf;

  /// The row makes room; [onGone] once it has.
  final bool leaving;
  final VoidCallback? onMoved;
  final VoidCallback? onGone;

  /// Every supply on the lists for it is ticked (plan 072, thread 5).
  final bool suppliesIn;

  @override
  State<ChoreRow> createState() => _ChoreRowState();
}

class _ChoreRowState extends State<ChoreRow> {
  /// The turn the words tell: the one before, until the pen that did it
  /// lifts.
  late ChoreTurn _told = widget.turn;

  /// How tall the row was before its turn moved on. While that is shown it
  /// gets no lower (a shorter line of words would pull the rows below up,
  /// away from the finger on its way to one of them).
  double? _tall;

  bool get _held => widget.onDone == null || widget.arrivalOf != null;

  void _measure(Duration _) {
    if (mounted && !_held) _tall = context.size?.height;
  }

  static int _doneToday(ChoreTurn turn) {
    final today = dateOnly(DateTime.now());
    return turn.times.where((d) => !d.on.isBefore(today)).length;
  }

  @override
  void didUpdateWidget(ChoreRow old) {
    super.didUpdateWidget(old);
    final writes = widget.moves &&
        MitlistAnimations.enabled(context) &&
        _doneToday(widget.turn) > _doneToday(old.turn);
    // A pen already writing goes on: its row tells the rest as it lifts.
    if (!writes && !(_told != old.turn && widget.turn == old.turn)) {
      _told = widget.turn;
    }
  }

  void _moved() {
    if (!mounted) return;
    if (_told != widget.turn) setState(() => _told = widget.turn);
    widget.onMoved?.call();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final layout = widget.layout;
    final turn = widget.turn;
    final people = widget.people;
    final name =
        widget.arrivalOf == null ? null : people.names[widget.arrivalOf];
    Widget words = _Words(
      turn: _told,
      people: people,
      suppliesIn: widget.suppliesIn,
    );
    if (name != null) {
      words = InkArrival(
        name: name,
        ink: choreInkOf(people, widget.arrivalOf, Theme.of(context)).ink,
        show: true,
        announcement: l10n.momentChoreDoneBy(turn.name, name),
        child: words,
      );
    }
    final strip = ChoreRhythm(
      turn: turn,
      people: people,
      scale: layout.scale,
      height: layout.stacked ? MitlistSpacing.space12 : MitlistSpacing.space14,
      onDone: widget.onDone,
      own: widget.own,
      moves: widget.moves,
      onMoved: _moved,
    );
    const gap = EdgeInsets.only(
      left: MitlistSpacing.md,
      top: MitlistSpacing.sm,
      bottom: MitlistSpacing.sm,
    );
    if (!_held) WidgetsBinding.instance.addPostFrameCallback(_measure);
    return SettleCollapse(
      collapsed: widget.leaving,
      onCollapsed: () => widget.onGone?.call(),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: _held ? _tall ?? 0 : 0),
        child: AppTapAround(
          ink: true,
          onTap: widget.onOpen,
          onLongPress: widget.onEdit,
          longPressHint: l10n.choreEditTitle,
          child: layout.stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: gap.copyWith(
                        right: MitlistSpacing.md,
                        bottom: MitlistSpacing.space0,
                      ),
                      child: words,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: MitlistSpacing.md),
                      child: TodayLine(scale: layout.scale, child: strip),
                    ),
                  ],
                )
              : TodayLine(
                  scale: layout.scale,
                  child: Row(
                    children: [
                      Expanded(child: Padding(padding: gap, child: words)),
                      const SizedBox(width: MitlistSpacing.sm),
                      strip,
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// The name and the one line under it.
class _Words extends StatelessWidget {
  const _Words({
    required this.turn,
    required this.people,
    required this.suppliesIn,
  });

  final ChoreTurn turn;
  final ChorePeople people;
  final bool suppliesIn;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final lines = InkStrikeText.linesFor(context);
    final line = choreRowWords(l10n, turn, people);
    final handed = choreHandedLine(l10n, turn, people);
    final yours = turn.place == ChorePlace.yours;
    // Everything the picture says, in the order a person asks: what, whose,
    // when, who did it last.
    final said = [
      turn.name,
      if (yours)
        l10n.choreYourTurn
      else if (turn.place == ChorePlace.anyone)
        l10n.choreAnyoneTitle
      else if (turn.place == ChorePlace.putAway)
        l10n.chorePutAwayTitle
      else if (turn.holder != null || turn.mine)
        turn.mine
            ? l10n.choreYourTurn
            : l10n.choreSomeonesTurn(people.called(l10n, turn.holder)),
      if (turn.place == ChorePlace.later && turn.due == null)
        turn.over ? l10n.choreStatusDone : l10n.choreWhenNeeded
      else if (turn.due case final due? when turn.place != ChorePlace.putAway)
        choreDay(l10n, turn.isNow ? DateTime.now() : due),
      choreLastWords(l10n, turn.last, people),
      if (handed != null) handed,
      if (suppliesIn) l10n.momentSuppliesIn,
      choreRhythmLabel(l10n, turn.chore.frequency, turn.chore.periodInterval),
      if ((turn.chore.category ?? '').isNotEmpty) turn.chore.category!,
    ].join(', ');
    return TapWords(
      label: said,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            turn.name,
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: yours ? FontWeight.w600 : null,
            ),
          ),
          const SizedBox(height: MitlistSpacing.space0_5),
          AnimatedSwitcher(
            duration:
                MitlistAnimations.resolve(context, MitlistAnimations.fast),
            layoutBuilder: (current, previous) => Stack(
              children: [...previous, if (current != null) current],
            ),
            child: Text(
              line,
              key: ValueKey(line),
              maxLines: lines,
              overflow: TextOverflow.ellipsis,
              style: muted,
            ),
          ),
          if (handed != null)
            Text(
              handed,
              key: ValueKey('chore-handed-${turn.id}'),
              maxLines: lines + 1,
              overflow: TextOverflow.ellipsis,
              style: muted,
            ),
          if (suppliesIn)
            Text(
              l10n.momentSuppliesIn,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: muted,
            ),
        ],
      ),
    );
  }
}
