import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_localizations.dart';
import '../../models/cleaning_models.dart';
import '../../moments/line_ink.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../utils/calendar_days.dart';
import '../../utils/chore_note.dart' show choreList;
import '../../utils/chore_words.dart';
import '../app_tap.dart';
import '../member_badge.dart';
import '../whole_words.dart';
import 'chore_faces.dart' show DoneTick;

/// Who has an area in the open week, and whoever has done it.
typedef AreaNow = ({List<String> who, String? doneBy});

/// The cleaning plan as a table: its areas down, this week and the next three
/// across, whoever has an area as their badge, one's own ringed. Where the
/// names do not fit beside the weeks (a small phone, large text) they stand
/// over them.
class PlanTable extends StatefulWidget {
  const PlanTable({
    super.key,
    required this.plan,
    required this.now,
    required this.people,
    required this.names,
    this.name,
    this.nameStyle,
    this.corner,
    this.off,
    this.onCell,
  });

  final CleaningPlan plan;

  /// The open week, by area: what is, not what the order says.
  final Map<String, AreaNow> now;
  final ChorePeople people;

  /// What the areas are called; one without a name is left out.
  final Map<String, String> names;

  /// An area's name where it is more than words, and how its words are
  /// written there.
  final Widget Function(String area)? name;
  final TextStyle? nameStyle;

  /// Stands beside the weeks' dates ([PlanWord]).
  final Widget? corner;

  /// The last row's name where it is more than words: then the row is there
  /// also while nobody has a week off.
  final Widget? off;

  /// Somebody's badge was pressed: the area and how many weeks ahead.
  final void Function(String area, int ahead)? onCell;

  /// This week and how many after it.
  static const int weeks = 4;

  @override
  State<PlanTable> createState() => _PlanTableState();
}

/// A word that does something, in line with the words around it.
class PlanWord extends StatelessWidget {
  const PlanWord(this.word,
      {super.key, this.label, this.color, required this.onTap});

  final String word;

  /// What a screen reader calls it, where [word] alone does not say enough.
  final String? label;

  /// Of the word, else the app's accent.
  final Color? color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AppTap(
        onTap: onTap,
        label: label ?? word,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
              minWidth: MitlistSpacing.space11,
              minHeight: MitlistSpacing.space11),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              word,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: color ?? MitlistTones.of(context).primaryText,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ),
      );
}

class _PlanTableState extends State<PlanTable>
    with SingleTickerProviderStateMixin {
  static const double _row = MitlistSpacing.space14;

  /// How many badges one week has room for; more are counted.
  static const int _most = 4;

  final _places = _Places();

  /// How many areas somebody has had in a week so far, while it is built.
  final _had = <(int, String), int>{};
  late final _moves = AnimationController(
    vsync: this,
    duration: SpringCurve.settleTime(MitlistSprings.settle),
    value: 1,
  );

  @override
  void initState() {
    super.initState();
    _places.moved = CurvedAnimation(
        parent: _moves, curve: const SpringCurve(MitlistSprings.settle));
  }

  @override
  void didUpdateWidget(PlanTable old) {
    super.didUpdateWidget(old);
    if (old.plan == widget.plan && mapEquals(old.now, widget.now)) return;
    // Another week is another page, not a change of this one.
    if (old.plan.weekOn == widget.plan.weekOn &&
        MitlistAnimations.enabled(context)) {
      _places.leave();
      _moves.forward(from: 0);
    } else {
      _moves.value = 1;
    }
  }

  @override
  void dispose() {
    _places.moved.dispose();
    _moves.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _places.table = context;
    final theme = Theme.of(context);
    final style = widget.nameStyle ??
        theme.textTheme.bodyLarge!.copyWith(fontWeight: FontWeight.w500);
    return LayoutBuilder(
      builder: (context, room) {
        final width = room.maxWidth;
        final beside = (width * 0.14).clamp(MitlistSpacing.space11, 96.0);
        final over = MediaQuery.textScalerOf(context).scale(1) > 1.3 ||
            _longest(context, style) >
                width - PlanTable.weeks * beside - MitlistSpacing.sm;
        return _table(theme, style, over ? width / PlanTable.weeks : beside,
            over: over);
      },
    );
  }

  /// The width of the longest word in the areas' names.
  double _longest(BuildContext context, TextStyle style) {
    final words = {
      for (final area in widget.plan.areas)
        ...?widget.names[area.id]?.split(RegExp(r'[\s\-/]+')),
    };
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    var longest = 0.0;
    for (final word in words) {
      painter
        ..text = TextSpan(text: word, style: style)
        ..layout();
      longest = math.max(longest, painter.width);
    }
    painter.dispose();
    return longest;
  }

  /// The weeks' dates, all on two lines where one would run into the next.
  List<String> _heads(List<String> heads, TextStyle style, double cell) {
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    final fit = heads.every((head) {
      painter
        ..text = TextSpan(text: head, style: style)
        ..layout();
      return painter.width <= cell - MitlistSpacing.sm;
    });
    painter.dispose();
    return fit
        ? heads
        : [for (final head in heads) head.replaceFirst(' ', '\n')];
  }

  Widget _table(ThemeData theme, TextStyle style, double cell,
      {required bool over}) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = theme.colorScheme;
    final PlanTable(:plan, :now, :names) = widget;
    _had.clear();
    final coming = [
      for (var ahead = 1; ahead < PlanTable.weeks; ahead++) plan.week(ahead),
    ];
    final off = [
      plan.offIn(now.values.map((n) => n.who), plan.weekOn, plan.swapsOn),
      for (final week in coming)
        plan.offIn(week.holders.values, week.on, week.until),
    ];
    final small =
        theme.textTheme.bodySmall!.copyWith(color: scheme.onSurfaceVariant);
    final heads = _heads([
      l10n.planNow,
      for (final week in coming)
        DateFormat.MMMd(l10n.localeName).format(week.on)
    ], small, cell);
    final tint = ColoredBox(color: scheme.surfaceContainerLow);
    final line = BorderSide(color: scheme.outlineVariant);

    Widget row({Widget? name, required List<Widget> cells, Key? key}) {
      final weeks = [
        for (final (i, content) in cells.indexed)
          SizedBox(
            width: cell,
            child: over && i == 0
                ? Stack(children: [Positioned.fill(child: tint), content])
                : content,
          ),
      ];
      return DecoratedBox(
        key: key,
        // Over the tint of the open week.
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(border: Border(bottom: line)),
        child: over
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (name != null)
                    Padding(
                      padding: const EdgeInsets.only(top: MitlistSpacing.sm),
                      child: name,
                    ),
                  // The open week's tint is as tall as its row.
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: weeks,
                    ),
                  ),
                ],
              )
            : Row(children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(
                      top: MitlistSpacing.space1,
                      bottom: MitlistSpacing.space1,
                      right: MitlistSpacing.sm,
                    ),
                    child: name,
                  ),
                ),
                ...weeks,
              ]),
      );
    }

    Widget words(String text, TextStyle style) => ExcludeSemantics(
          child: WholeWords(text, maxLines: 4, style: style),
        );

    final table = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row(
          name: widget.corner == null
              ? null
              : Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: widget.corner),
          cells: [
            for (var i = 0; i < PlanTable.weeks; i++)
              ConstrainedBox(
                constraints:
                    const BoxConstraints(minHeight: MitlistSpacing.space11),
                child: Center(
                  child: ExcludeSemantics(
                    child: Text(
                      heads[i],
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: i == 0
                          ? small.copyWith(
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w600)
                          : small,
                    ),
                  ),
                ),
              ),
          ],
        ),
        for (final area in plan.areas)
          if (names[area.id] case final called?)
            row(
              key: ValueKey('plan-area-${area.id}'),
              name: widget.name?.call(area.id) ?? words(called, style),
              cells: [
                for (var i = 0; i < PlanTable.weeks; i++)
                  _cell(
                    l10n,
                    area.id,
                    called,
                    i,
                    cell,
                    who: i == 0
                        ? now[area.id]?.who ?? const []
                        : coming[i - 1].holders[area.id] ?? const [],
                    doneBy: i == 0 ? now[area.id]?.doneBy : null,
                    from: i == 0 ? plan.weekOn : coming[i - 1].on,
                    until: i == 0 ? plan.swapsOn : coming[i - 1].until,
                  ),
              ],
            ),
        if (widget.off != null || off.any((who) => who.isNotEmpty))
          row(
            key: const ValueKey('plan-off'),
            name: widget.off ??
                words(l10n.planWeekOff,
                    style.copyWith(color: scheme.onSurfaceVariant)),
            cells: [
              for (final (i, who) in off.indexed)
                Semantics(
                  container: true,
                  excludeSemantics: true,
                  label: who.isEmpty
                      ? null
                      : _said(
                          l10n,
                          l10n.planWeekOff,
                          i,
                          who,
                          i == 0 ? plan.weekOn : coming[i - 1].on,
                          i == 0 ? plan.swapsOn : coming[i - 1].until,
                        ),
                  child: _badges(who, i, cell, small: true),
                ),
            ],
          ),
      ],
    );
    return Stack(
      children: [
        if (!over)
          Positioned(
            top: 0,
            bottom: 0,
            right: cell * (PlanTable.weeks - 1),
            width: cell,
            child: tint,
          ),
        table,
      ],
    );
  }

  Widget _cell(
    AppLocalizations l10n,
    String area,
    String name,
    int ahead,
    double cell, {
    required List<String> who,
    required String? doneBy,
    required DateTime from,
    required DateTime until,
  }) {
    final said = _said(l10n, name, ahead, who, from, until, doneBy: doneBy);
    final badges = _badges(who, ahead, cell, doneBy: doneBy);
    if (widget.onCell case final press?) {
      return AppTap(
        key: ValueKey('plan-cell-$area-$ahead'),
        label: said,
        onTap: () => press(area, ahead),
        child: badges,
      );
    }
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: said,
      child: badges,
    );
  }

  /// "Bathroom, 11 January to 17 January: You".
  String _said(AppLocalizations l10n, String what, int ahead, List<String> who,
      DateTime from, DateTime until,
      {String? doneBy}) {
    final people = widget.people;
    final names = who.isEmpty
        ? l10n.planNobody
        : choreList(l10n, [for (final id in who) people.called(l10n, id)]);
    final day = DateFormat.MMMMd(l10n.localeName);
    return ahead == 0
        ? l10n.planCellNow(
            what,
            doneBy == null
                ? names
                : l10n.planCellDone(people.called(l10n, doneBy)))
        : l10n.planCell(
            what, day.format(from), day.format(addDays(until, -1)), names);
  }

  Widget _badges(List<String> who, int ahead, double cell,
      {String? doneBy, bool small = false}) {
    final people = widget.people;
    final theme = Theme.of(context);
    // One's own is never among those that are only counted.
    final sorted = [
      for (final id in who)
        if (people.isMe(id)) id,
      for (final id in who)
        if (!people.isMe(id)) id,
    ];
    // Beside each other they would run into the next week's: in a narrow
    // column they stand one over the other.
    final narrow = cell < 2 * MitlistSpacing.space11;
    final most = narrow ? _most - 1 : _most;
    final shown =
        sorted.length > most ? sorted.take(most - 1).toList() : sorted;
    final tiny = small || sorted.length > 1;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _row),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.space1),
          child: Wrap(
            direction: narrow ? Axis.vertical : Axis.horizontal,
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 2,
            runSpacing: 2,
            children: [
              for (final id in shown)
                _Glide(
                  key: ValueKey(id),
                  // The same person's badge in the same week, whatever it
                  // stands beside; the second area somebody has is its own.
                  id: (
                    ahead,
                    id,
                    _had.update((ahead, id), (n) => n + 1, ifAbsent: () => 0)
                  ),
                  places: _places,
                  child: _badge(theme, id,
                      tiny: tiny, done: id == shown.first ? doneBy : null),
                ),
              if (sorted.length > shown.length)
                Text(
                  '+${sorted.length - shown.length}',
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _badge(ThemeData theme, String id,
      {required bool tiny, String? done}) {
    final people = widget.people;
    final size = tiny ? MitlistSpacing.space6 : MitlistSpacing.space9;
    final mine = people.isMe(id);
    Widget badge = MemberBadge(
      userId: id,
      initials: people.initials(id),
      roster: people.names.keys,
      faded: people.former.contains(id),
      size: mine ? size - (tiny ? 3 : 5) : size - 2,
    );
    if (mine) {
      badge = Container(
        width: size + 2,
        height: size + 2,
        padding: EdgeInsets.all(tiny ? 1 : 2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: theme.colorScheme.onSurface, width: 1.5),
        ),
        child: badge,
      );
    }
    if (done == null) return badge;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        badge,
        Positioned(
          right: -4,
          bottom: -3,
          child: DoneTick(
            ink: LineInk.of(
              makerId: done.isEmpty ? people.me : done,
              meId: people.me,
              roster: people.names.keys,
              former: people.former,
              theme: theme,
            ),
          ),
        ),
      ],
    );
  }
}

/// Where each badge of a table stands, so that one that changes its place
/// goes there instead of being there.
class _Places {
  late BuildContext table;
  late CurvedAnimation moved;

  /// Where they came from, and where they are drawn now.
  Map<Object, Offset> _from = const {};
  final Map<Object, Offset> _shown = {};

  void leave() => _from = Map.of(_shown);

  /// How far from its place [id], laid out at [at], is drawn.
  Offset away(Object id, Offset at) {
    final from = _from[id];
    final off = from == null || moved.isCompleted
        ? Offset.zero
        : (from - at) * (1 - moved.value);
    _shown[id] = at + off;
    return off;
  }
}

class _Glide extends SingleChildRenderObjectWidget {
  const _Glide(
      {super.key, required this.id, required this.places, super.child});

  final Object id;
  final _Places places;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlide(id, places);

  @override
  void updateRenderObject(BuildContext context, _RenderGlide renderObject) =>
      renderObject.id = id;
}

class _RenderGlide extends RenderProxyBox {
  _RenderGlide(this._id, this._places);

  final _Places _places;
  Object _id;
  set id(Object value) {
    if (value == _id) return;
    _id = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _places.moved.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _places.moved.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final table = _places.table.findRenderObject();
    final at = localToGlobal(Offset.zero, ancestor: table);
    super.paint(context, offset + _places.away(_id, at));
  }
}
