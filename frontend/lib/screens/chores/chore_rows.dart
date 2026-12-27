import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_localizations.dart';
import '../../models/chore_models.dart';
import '../../moments/line_ink.dart';
import '../../moments/pieces/given_acorn.dart';
import '../../moments/pieces/ink_strike_text.dart';
import '../../theme/spacing.dart';
import '../../utils/calendar_days.dart';
import '../../utils/chore_turn.dart';
import '../../utils/chore_words.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/brand/brand_mark.dart';
import '../../widgets/member_badge.dart';
import 'chore_lines.dart';

// The rows under the note: what comes up, and what was done.

/// A chore on another day: its name, when, and whose turn it is.
class ChoreComingRow extends StatelessWidget {
  const ChoreComingRow({
    super.key,
    required this.turn,
    required this.people,
    required this.onOpen,
    this.suppliesIn = false,
    this.crossed,
  });

  final ChoreTurn turn;
  final ChorePeople people;
  final VoidCallback onOpen;

  /// Everything it needs is off the shopping list.
  final bool suppliesIn;

  /// Done ahead of its day, by whose pen.
  final LineInk? crossed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final due = turn.due;
    final putAway = !turn.chore.isActive;
    final day = putAway
        ? l10n.chorePutAwayTitle
        : due == null
            ? l10n.choreWhenNeeded
            : toBeginningOfSentenceCase(choreDay(l10n, due), l10n.localeName);
    final small = suppliesIn
        ? l10n.momentSuppliesIn
        : choreHandedLine(l10n, turn, people);
    final whose = !people.together || putAway || due == null
        ? null
        : turn.holder == null
            ? l10n.choreAnyoneTitle
            : turn.mine
                ? l10n.choreYourTurn
                : l10n.choreSomeonesTurn(people.called(l10n, turn.holder));
    final pen = crossed;
    final name = InkStrikeText(
      text: turn.name,
      struck: pen != null,
      style: theme.textTheme.bodyLarge,
      hand: pen?.hand ?? LineInk.plain(theme.colorScheme).hand,
      ink: pen?.ink ?? muted,
      maxLines: InkStrikeText.linesFor(context),
    );
    final when =
        Text(day, style: theme.textTheme.bodyMedium?.copyWith(color: muted));
    final stacked = _stacked(context);
    return _Row(
      label: [
        turn.name,
        if (small != null) small,
        day,
        if (whose != null) whose
      ].join(', '),
      onTap: onOpen,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              name,
              if (small != null)
                Text(small,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted)),
              if (stacked) when,
            ],
          ),
        ),
        if (!stacked) ...[
          const SizedBox(width: MitlistSpacing.space3),
          when,
        ],
        if (whose != null) ...[
          const SizedBox(width: MitlistSpacing.space3),
          if (turn.holder == null && !turn.mine)
            const _AnyoneBadge()
          else
            MemberBadge(
              userId: turn.holder ?? people.me ?? '',
              initials: people.initials(turn.holder ?? people.me),
              roster: people.names.keys,
              size: MitlistSpacing.space7,
              faded: people.former.contains(turn.holder),
            ),
        ],
      ],
    );
  }
}

/// Large text: the day goes under the name instead of squeezing it. On the
/// narrowest phones too, where an acorn stands in the row as well.
bool _stacked(BuildContext context, {bool acorn = false}) =>
    MediaQuery.textScalerOf(context).scale(1) > 1.35 ||
    acorn && MediaQuery.sizeOf(context).width < 340;

/// Nobody's in particular: the room a badge would have, empty.
class _AnyoneBadge extends StatelessWidget {
  const _AnyoneBadge();

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: MitlistSpacing.space7,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: Theme.of(context).colorScheme.outline,
              width: 1.5,
            ),
          ),
        ),
      );
}

/// One time a chore was done, with the thanks for it.
typedef DoneTurn = ({ChoreTurn turn, TimeDone time});

/// What was done in the last [days] days, what is newest first.
List<DoneTurn> doneLately(
  Iterable<ChoreTurn> turns, {
  required DateTime now,
  int days = 28,
}) {
  return <DoneTurn>[
    for (final turn in turns)
      for (final time in turn.times)
        if (daysBetween(time.on, now) < days) (turn: turn, time: time),
  ]..sort((a, b) {
      final byDay = b.time.on.compareTo(a.time.on);
      return byDay != 0
          ? byDay
          : a.turn.name.toLowerCase().compareTo(b.turn.name.toLowerCase());
    });
}

/// What was done, when and by whom, as [ChoreComingRow] says what comes, and
/// an acorn: given with a press for what somebody else did, shown on what
/// the reader was thanked for. A second line only where there is more to
/// say: whose turn it was, and who says thanks.
class ChoreDoneRow extends StatelessWidget {
  const ChoreDoneRow({
    super.key,
    required this.done,
    required this.people,
    required this.onOpen,
    this.onThanks,
  });

  final DoneTurn done;
  final ChorePeople people;
  final VoidCallback onOpen;

  /// Says thanks, or takes it back; null where nobody can.
  final ValueChanged<bool>? onThanks;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final time = done.time;
    final mine = people.isMe(time.by);
    final by = people.called(l10n, time.by);
    final day = choreDayBack(l10n, time.on);
    final whose = switch (time.turnOf) {
      null => null,
      final other when people.isMe(other) => l10n.choreDidForYou(by),
      final other when mine => l10n.choreYouDidFor(people.called(l10n, other)),
      final other => l10n.choreDidFor(by, people.called(l10n, other)),
    };
    final thankful = [
      if (mine)
        for (final id in time.thanks)
          if (!people.isMe(id) && people.names[id] != null)
            people.called(l10n, id),
    ];
    final thanks =
        thankful.isEmpty ? null : l10n.choreThanksFrom(thankful.join(', '));
    final small = [
      if (people.together && whose != null) whose,
      if (thanks != null) thanks,
    ];
    final when =
        Text(day, style: theme.textTheme.bodyMedium?.copyWith(color: muted));
    final acorns = people.together && done.turn.current.sharesSubtasks;
    final stacked = _stacked(context, acorn: acorns);
    return RuledRow(
      child: Row(
        children: [
          Expanded(
            child: AppTap(
              ink: true,
              label: [
                done.turn.name,
                day,
                if (people.together) whose ?? by,
                if (thanks != null) thanks,
              ].join(', '),
              onTap: onOpen,
              child: _RowRoom(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          done.turn.name,
                          maxLines: InkStrikeText.linesFor(context),
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge,
                        ),
                        for (final line in small)
                          Text(
                            line,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: muted),
                          ),
                        if (stacked) when,
                      ],
                    ),
                  ),
                  if (!stacked) ...[
                    const SizedBox(width: MitlistSpacing.space3),
                    when,
                  ],
                  if (people.together) ...[
                    const SizedBox(width: MitlistSpacing.space3),
                    MemberBadge(
                      userId: time.by,
                      initials: people.initials(time.by),
                      roster: people.names.keys,
                      size: MitlistSpacing.space7,
                      faded: people.former.contains(time.by),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (onThanks case final thank? when !mine)
            _AcornButton(
              label: l10n.choreThanksFor(by, done.turn.name),
              given: time.thanks.any((id) => people.isMe(id)),
              onTap: thank,
            )
          // Where others can be thanked the badges stay in one column.
          else if (acorns)
            SizedBox.square(
              dimension: MitlistSpacing.space11,
              child: thankful.isEmpty
                  ? null
                  : const ExcludeSemantics(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: GivenAcorn(),
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}

/// The acorn beside what somebody did: pale until a press gives it, and a
/// second one takes it back.
class _AcornButton extends StatefulWidget {
  const _AcornButton({
    required this.label,
    required this.given,
    required this.onTap,
  });

  final String label;
  final bool given;
  final ValueChanged<bool> onTap;

  @override
  State<_AcornButton> createState() => _AcornButtonState();
}

class _AcornButtonState extends State<_AcornButton> {
  /// Given here: it hops. One given before is simply there.
  bool _hops = false;

  @override
  Widget build(BuildContext context) => AppTap(
        label: widget.label,
        checked: widget.given,
        onTap: () {
          setState(() => _hops = !widget.given);
          widget.onTap(!widget.given);
        },
        child: SizedBox.square(
          dimension: MitlistSpacing.space11,
          child: Align(
            // Its edge on the line's, as the badges of other rows.
            alignment: Alignment.centerRight,
            child: !widget.given
                ? BrandAcorn(
                    size: GivenAcorn.side,
                    ink: Theme.of(context).colorScheme.outline,
                  )
                : _hops
                    ? const GivenAcorn.thrown()
                    : const GivenAcorn(),
          ),
        ),
      );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.label,
    required this.onTap,
    required this.children,
  });

  final String label;
  final VoidCallback onTap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => RuledRow(
        child: AppTap(
          ink: true,
          label: label,
          onTap: onTap,
          child: _RowRoom(children: children),
        ),
      );
}

/// The height every row has, whatever is in it.
class _RowRoom extends StatelessWidget {
  const _RowRoom({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: MitlistSpacing.space14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
          child: Row(children: children),
        ),
      );
}
