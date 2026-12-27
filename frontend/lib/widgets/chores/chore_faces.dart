import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../moments/line_ink.dart';
import '../../moments/pen.dart';
import '../../moments/pieces/ink_stroke.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../utils/chore_note.dart';
import '../../utils/chore_words.dart';
import '../../utils/on_screen.dart';
import '../app_tap.dart';
import '../member_badge.dart';

/// Everybody's badge under the note of a big household: whoever has
/// something to do first, a small tick on whoever is done, faint whoever
/// has nothing today. Each keeps its place for as long as the tab is looked
/// at, however the day goes on. A press says that person's sentence. While a
/// chore is being dragged they are who it can be handed to.
class ChoreFaces extends StatefulWidget {
  const ChoreFaces({
    super.key,
    required this.people,
    required this.days,
    required this.keys,
    this.busy = const {},
    this.said = const {},
    this.about,
    this.onAbout,
    this.giving,
    this.over,
  });

  final ChorePeople people;
  final Map<String, PersonDay> days;

  /// Each badge's own key, for whoever drops a chore on it.
  final Map<String, GlobalKey> keys;

  /// Who is doing something right now.
  final Set<String> busy;

  /// What the note would say about each, for a screen reader.
  final Map<String, String> said;
  final String? about;
  final ValueChanged<String?>? onAbout;

  /// Who can take the chore that is being dragged; null while none is.
  final Set<String>? giving;

  /// Who it is held over.
  final String? over;

  @override
  State<ChoreFaces> createState() => _ChoreFacesState();
}

class _ChoreFacesState extends State<ChoreFaces> with OnScreen {
  static const double _badge = MitlistSpacing.space9;

  /// Where each stood when the tab was opened.
  List<String>? _stood;

  @override
  void leftScreen() {
    final stood = _stood;
    _stood = null;
    if (!listEquals(stood, _order())) setState(() {});
  }

  List<String> _order() {
    final ChoreFaces(:people, :days) = widget;
    final stood = _stood;
    if (stood != null &&
        stood.length == people.living.length &&
        people.living.every(stood.contains)) {
      return stood;
    }
    int rank(String id) =>
        people.isMe(id) ? -1 : (days[id] ?? PersonDay.free).index;
    return _stood = [...people.living]..sort((a, b) {
        final byDay = rank(a).compareTo(rank(b));
        return byDay != 0
            ? byDay
            : people.living.indexOf(a).compareTo(people.living.indexOf(b));
      });
  }

  @override
  Widget build(BuildContext context) {
    final ChoreFaces(
      :people,
      :days,
      :keys,
      :busy,
      :said,
      :about,
      :onAbout,
      :giving,
      :over,
    ) = widget;
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final order = [
      for (final id in _order())
        if (giving == null || giving.contains(id)) id,
    ];
    return Wrap(
      spacing: MitlistSpacing.space1 + MitlistSpacing.space0_5,
      runSpacing: MitlistSpacing.sm,
      children: [
        for (final id in order)
          Builder(
            key: ValueKey('chore-face-$id'),
            builder: (context) {
              final day = days[id] ?? PersonDay.free;
              final ringed = giving == null ? about == id : over == id;
              final ink = LineInk.of(
                makerId: id,
                meId: people.me,
                roster: people.names.keys,
                theme: theme,
              );
              Widget face = SizedBox.square(
                dimension: MitlistSpacing.space11,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: ringed
                        ? Border.all(color: scheme.onSurface, width: 2)
                        : null,
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      Opacity(
                        opacity:
                            giving == null && day == PersonDay.free && !ringed
                                ? _faint
                                : 1,
                        child: MemberBadge(
                          userId: id,
                          initials: people.initials(id),
                          roster: people.names.keys,
                          size: _badge,
                        ),
                      ),
                      if (giving == null && day == PersonDay.done)
                        Positioned(
                          right: -1,
                          bottom: -1,
                          child: DoneTick(ink: ink),
                        ),
                      if (busy.contains(id))
                        const Positioned(right: 2, top: 2, child: OnItDot()),
                    ],
                  ),
                ),
              );
              face = AnimatedScale(
                scale: over == id
                    ? 1.22
                    : giving != null
                        ? 1.06
                        : 1,
                duration: MitlistAnimations.resolve(
                    context, SpringCurve.settleTime(MitlistSprings.snap)),
                curve: const SpringCurve(MitlistSprings.snap),
                child: face,
              );
              return KeyedSubtree(
                key: keys.putIfAbsent(id, GlobalKey.new),
                child: AppTap(
                  label: said[id] ?? people.called(l10n, id),
                  tooltip: people.called(l10n, id),
                  selected: about == id,
                  onTap: onAbout == null || giving != null
                      ? null
                      : () => onAbout(about == id ? null : id),
                  child: face,
                ),
              );
            },
          ),
      ],
    );
  }

  static const double _faint = 0.38;
}

/// A small tick in somebody's own ink on a scrap of the page.
class DoneTick extends StatelessWidget {
  const DoneTick({super.key, required this.ink});

  final LineInk ink;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: MitlistSpacing.space4,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            shape: BoxShape.circle,
          ),
          child: InkStroke(
            kind: StrokeKind.tick,
            drawn: true,
            hand: ink.hand,
            ink: ink.ink,
            size: const Size.square(MitlistSpacing.space4),
          ),
        ),
      );
}

/// Someone is doing it right now: a dot that breathes a few times when it
/// comes and is then simply there, as a page left open would otherwise be
/// drawn all the time. Still with reduced motion.
class OnItDot extends StatefulWidget {
  const OnItDot({super.key, this.color});

  final Color? color;

  @override
  State<OnItDot> createState() => _OnItDotState();
}

class _OnItDotState extends State<OnItDot> with SingleTickerProviderStateMixin {
  static const _breaths = 4;

  late final _breath = AnimationController(
    vsync: this,
    duration: MitlistAnimations.livePulse,
  );
  bool _began = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MitlistAnimations.enabled(context)) {
      if (!_began) _breath.repeat(reverse: true, count: _breaths * 2);
      _began = true;
    } else {
      _breath
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: FadeTransition(
        opacity: _breath.drive(Tween(begin: 1, end: 0.35)),
        child: SizedBox.square(
          dimension: MitlistSpacing.space2 + MitlistSpacing.space0_5,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: widget.color ?? scheme.primary,
              shape: BoxShape.circle,
              border: Border.all(color: scheme.surface, width: 1.5),
            ),
          ),
        ),
      ),
    );
  }
}
