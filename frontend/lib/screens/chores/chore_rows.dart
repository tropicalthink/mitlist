import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_localizations.dart';
import '../../models/chore_models.dart';
import '../../moments/line_ink.dart';
import '../../moments/pieces/ink_heart.dart';
import '../../moments/pieces/ink_strike_text.dart';
import '../../theme/spacing.dart';
import '../../utils/calendar_days.dart';
import '../../utils/chore_turn.dart';
import '../../utils/chore_words.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/member_badge.dart';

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
    final day = putAway || due == null
        ? null
        : toBeginningOfSentenceCase(choreDay(l10n, due));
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
    final when = day == null
        ? null
        : Text(day, style: theme.textTheme.bodyMedium?.copyWith(color: muted));
    // Large text: the day goes under the name instead of squeezing it.
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.35;
    return _Row(
      label: [
        turn.name,
        if (small != null) small,
        if (day != null) day,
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
              if (stacked && when != null) when,
            ],
          ),
        ),
        if (!stacked && when != null) ...[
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
              inked: true,
              faded: people.former.contains(turn.holder),
            ),
        ],
      ],
    );
  }
}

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

/// Who did it, for whom, and a heart: given with a press on what somebody
/// else did, shown on what the reader did.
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
    final other = time.turnOf;
    final who = other == null
        ? by
        : people.isMe(other)
            ? l10n.choreDidForYou(by)
            : mine
                ? l10n.choreYouDidFor(people.called(l10n, other))
                : l10n.choreDidFor(by, people.called(l10n, other));
    final hearts = [
      for (final id in time.thanks)
        if (!people.isMe(id) && people.names[id] != null) id,
    ];
    final words = Padding(
      padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
      child: Row(
        children: [
          if (people.together) ...[
            MemberBadge(
              userId: time.by,
              initials: people.initials(time.by),
              roster: people.names.keys,
              size: MitlistSpacing.space9,
              inked: true,
              faded: people.former.contains(time.by),
            ),
            const SizedBox(width: MitlistSpacing.space3),
          ],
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
                if (people.together)
                  Text(
                    who,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return _Hairline(
      child: Row(
        children: [
          Expanded(
            child: AppTap(
              ink: true,
              label:
                  people.together ? '${done.turn.name}, $who' : done.turn.name,
              onTap: onOpen,
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(minHeight: MitlistSpacing.space14),
                child: words,
              ),
            ),
          ),
          if (mine && hearts.isNotEmpty)
            Semantics(
              label: l10n.choreThanksFrom([
                for (final id in hearts) people.called(l10n, id)
              ].join(', ')),
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.only(left: MitlistSpacing.sm),
                  child: Row(
                    children: [
                      for (final id in hearts.take(3))
                        InkHeart(
                          size: MitlistSpacing.space4 + MitlistSpacing.space0_5,
                          ink: _inkOf(theme, id),
                        ),
                      if (hearts.length > 3)
                        Text(
                          ' +${hearts.length - 3}',
                          style:
                              theme.textTheme.bodySmall?.copyWith(color: muted),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          if (onThanks case final thank? when !mine)
            _HeartButton(
              label: l10n.choreThanksFor(by, done.turn.name),
              given: time.thanks.any((id) => people.isMe(id)),
              ink: _inkOf(theme, people.me),
              onTap: thank,
            ),
        ],
      ),
    );
  }

  LineInk _inkOf(ThemeData theme, String? id) => LineInk.of(
        makerId: id,
        meId: people.me,
        roster: people.names.keys,
        former: people.former,
        theme: theme,
      );
}

/// The heart beside what somebody did: an outline, drawn over in the
/// reader's ink with a press.
class _HeartButton extends StatefulWidget {
  const _HeartButton({
    required this.label,
    required this.given,
    required this.ink,
    required this.onTap,
  });

  final String label;
  final bool given;
  final LineInk ink;
  final ValueChanged<bool> onTap;

  @override
  State<_HeartButton> createState() => _HeartButtonState();
}

class _HeartButtonState extends State<_HeartButton> {
  /// Given here: the pen draws it.
  bool _writes = false;

  @override
  Widget build(BuildContext context) {
    final empty = LineInk(
      hand: widget.ink.hand,
      ink: Theme.of(context).colorScheme.outline,
    );
    return AppTap(
      label: widget.label,
      checked: widget.given,
      onTap: () {
        setState(() => _writes = !widget.given);
        widget.onTap(!widget.given);
      },
      child: SizedBox.square(
        dimension: MitlistSpacing.space11,
        child: Stack(
          alignment: Alignment.center,
          children: [
            InkHeart(ink: empty),
            if (widget.given) InkHeart(ink: widget.ink, writes: _writes),
          ],
        ),
      ),
    );
  }
}

/// The day a group of what was done stands under.
class ChoreDayHead extends StatelessWidget {
  const ChoreDayHead({super.key, required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final ago = daysBetween(day, DateTime.now());
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MitlistSpacing.md,
        MitlistSpacing.space4,
        MitlistSpacing.md,
        MitlistSpacing.space1,
      ),
      child: Semantics(
        header: true,
        child: Text(
          toBeginningOfSentenceCase(ago <= 0
              ? l10n.momentDayToday
              : ago == 1
                  ? l10n.expenseYesterday
                  : ago < 7
                      ? DateFormat.EEEE(l10n.localeName).format(day)
                      : DateFormat.MMMd(l10n.localeName).format(day)),
          style: theme.textTheme.titleSmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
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
  Widget build(BuildContext context) => _Hairline(
        child: AppTap(
          ink: true,
          label: label,
          onTap: onTap,
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(minHeight: MitlistSpacing.space14),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
              child: Row(children: children),
            ),
          ),
        ),
      );
}

/// A row as wide as the words above it, on a line of its own.
class _Hairline extends StatelessWidget {
  const _Hairline({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
          child: child,
        ),
      );
}
