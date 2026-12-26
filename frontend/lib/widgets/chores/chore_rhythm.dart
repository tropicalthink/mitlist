import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../moments/line_ink.dart';
import '../../utils/calendar_days.dart';
import '../../utils/chore_day.dart';
import '../../utils/chore_turn.dart';
import '../../utils/chore_words.dart';
import 'rhythm_strip.dart';

/// The ink and hand of [id] in the household: what they did is drawn in it.
LineInk choreInkOf(ChorePeople people, String? id, ThemeData theme) =>
    LineInk.of(
      makerId: id == null || id.isEmpty ? people.me : id,
      meId: people.me,
      roster: people.names.keys,
      theme: theme,
      former: people.former,
    );

/// [turn] on its line ([RhythmStrip]): the same on the tab and in its sheet.
class ChoreRhythm extends StatelessWidget {
  const ChoreRhythm({
    super.key,
    required this.turn,
    required this.people,
    required this.scale,
    required this.height,
    this.onDone,
    this.own = false,
    this.moves = true,
    this.onMoved,
  });

  final ChoreTurn turn;
  final ChorePeople people;
  final RhythmScale scale;
  final double height;
  final VoidCallback? onDone;
  final bool own;
  final bool moves;
  final VoidCallback? onMoved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = dateOnly(DateTime.now());
    final shut = turn.over || turn.place == ChorePlace.putAway;
    return RhythmStrip(
      scale: scale,
      marks: [
        for (final done in turn.times)
          (
            ago: daysBetween(done.on, today).clamp(0, 9999),
            by: done.by,
            ink: choreInkOf(people, done.by, theme),
          ),
      ],
      ahead: shut || turn.due == null
          ? null
          : turn.isNow
              ? 0
              : turn.ahead,
      holder: shut
          ? RhythmHolder.nobody
          : turn.place == ChorePlace.anyone || turn.holder == null && !turn.mine
              ? RhythmHolder.anyone
              : turn.mine
                  ? RhythmHolder.me
                  : RhythmHolder.someone,
      ring: choreInkOf(people, people.me, theme).ink,
      person: turn.holder,
      initials: people.initials(turn.holder),
      roster: people.names.keys,
      doneLabel:
          shut ? '' : AppLocalizations.of(context)!.choreMarkDone(turn.name),
      onDone: onDone,
      own: own,
      moves: moves,
      onMoved: onMoved,
      height: height,
    );
  }
}
