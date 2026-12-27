import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart';

import '../../l10n/app_localizations.dart';
import '../../moments/line_ink.dart';
import '../../moments/moment_director.dart';
import '../../moments/pieces/given_acorn.dart';
import '../../moments/pieces/ink_marker.dart';
import '../../moments/pieces/marked_words.dart';
import '../../moments/pieces/word_flow.dart';
import '../../theme/animations.dart';
import '../../theme/shadows.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../theme/typography.dart';
import '../../utils/chore_note.dart';
import '../../utils/chore_words.dart';
import '../app_tap.dart';
import '../brand/brand_mark.dart';
import '../motion_size.dart';
import 'chore_faces.dart';

/// The note at the top of the Chores tab: "You've got Clean the kitchen and
/// Take out the bins today.", each chore marked in the colour of whoever has
/// it. A press crosses it off, a drag hands it over, a long press opens its
/// turn; when something changes the note rewrites itself, and the words that
/// stay glide to their new place.
///
/// It draws and it listens; what a press means is the screen's.
class ChoreNoteView extends StatefulWidget {
  const ChoreNoteView({
    super.key,
    required this.note,
    required this.people,
    required this.onPress,
    required this.onOpen,
    this.onGive,
    this.onThanks,
    this.crossed = const {},
    this.onCrossed,
    this.partsOf,
    this.parts,
    this.about,
    this.onAbout,
    this.onTouch,
    this.keyOf,
    this.under = const [],
  });

  final ChoreNote note;
  final ChorePeople people;

  /// Crosses it off, or opens its subtasks.
  final ValueChanged<NoteChore> onPress;

  /// Everything about its turn.
  final ValueChanged<NoteChore> onOpen;

  /// Null where there is nobody to give it to.
  final void Function(NoteChore chore, String to)? onGive;

  /// Thanks for what somebody did today; null on a server that cannot say
  /// it.
  final ValueChanged<List<NoteChore>>? onThanks;

  /// The chores just done, each with the pen that crosses it off: they stay
  /// where they stand until the note is written anew.
  final Map<String, LineInk> crossed;
  final ValueChanged<String>? onCrossed;

  /// The chore whose subtasks are open, and what stands under its sentence.
  final String? partsOf;
  final Widget? parts;

  /// The housemate whose badge is pressed.
  final String? about;
  final ValueChanged<String?>? onAbout;

  /// A finger is on the note, or has left it.
  final ValueChanged<bool>? onTouch;

  /// The name a chore keeps here when the server gives it another id.
  final String Function(String choreId)? keyOf;

  /// What stands under the sentences, over the badges.
  final List<Widget> under;

  @override
  State<ChoreNoteView> createState() => _ChoreNoteViewState();
}

/// A chore being carried to somebody.
class _Carried {
  _Carried({
    required this.chore,
    required this.key,
    required this.picture,
    required this.grip,
    required this.reach,
    required Offset at,
  }) : at = ValueNotifier(at);

  final NoteChore chore;
  final Key key;
  final OverlayEntry picture;

  /// Where the finger holds it, from its top left.
  final Offset grip;

  /// Its top left, in global coordinates.
  final ValueNotifier<Offset> at;

  /// From the top left of its place in the note, which a finger can press a
  /// little above and below the words, to its own.
  final Offset reach;
  String? over;
}

class _ChoreNoteViewState extends State<ChoreNoteView>
    with SingleTickerProviderStateMixin {
  final _flow = GlobalKey<WordFlowState>();
  final _faces = <String, GlobalKey>{};
  final _facesBox = GlobalKey();

  /// Long lists shown whole.
  final _whole = <NotePart>{};

  _Carried? _carried;
  Map<Key, Offset> _from = const {};

  /// Its way back when it is let go over nobody.
  AnimationController? _back;

  @override
  void dispose() {
    _back?.dispose();
    _carried?.picture.remove();
    _carried?.at.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ChoreNoteView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Gone, or done by somebody else, while it was being carried.
    final carried = _carried;
    if (carried != null &&
        (widget.crossed.containsKey(carried.chore.id) ||
            !widget.note.paragraphs
                .any((p) => p.chores.any((c) => c.id == carried.chore.id)))) {
      _putDown();
    }
  }

  /// One of an area that several have for the week stands once for each.
  static String _copyOf(NoteChore chore) => switch (chore.turn?.area?.holders) {
        [final first, _, ...] when chore.holder != first => '-${chore.holder}',
        _ => '',
      };

  Key _keyOf(NoteChore chore) => ValueKey(chore.turn != null
      ? 'note-chore-${widget.keyOf?.call(chore.id) ?? chore.id}${_copyOf(chore)}'
      : chore.done != null
          ? 'note-done-${chore.done!.turnId ?? chore.id}'
          : 'note-thanks-${chore.holder}-${chore.id}');

  // ---- Handing over ----------------------------------------------------------

  /// Who [chore] can go to. An area of the cleaning plan changes places with
  /// what somebody else in the plan has.
  Set<String> _takers(NoteChore chore) {
    final area = chore.turn?.area;
    return {
      for (final id in widget.people.living)
        if (area == null
            ? id != chore.holder
            : (area.plan?.people.contains(id) ?? false) &&
                !area.holders.contains(id))
          id,
    };
  }

  /// Where [chore] can be put down now: into the reader's own sentence, into
  /// the other's in a household of two, or onto somebody's badge.
  List<({Rect room, String to, int? paragraph})> _targets(NoteChore chore) {
    final people = widget.people;
    final paragraphs = widget.note.paragraphs;
    final rooms = _flow.currentState?.paragraphs ?? const [];
    final takers = _takers(chore);
    ({Rect room, String to, int? paragraph})? into(
        String to, bool Function(NoteParagraph p) says) {
      final i = paragraphs.indexWhere(says);
      return i < 0 || i >= rooms.length
          ? null
          : (
              room: rooms[i].inflate(MitlistSpacing.space3),
              to: to,
              paragraph: i
            );
    }

    final me = people.me;
    return [
      if (me != null && takers.contains(me))
        if (into(me, (p) => p.part == NotePart.mine) case final mine?) mine,
      if (people.living.length == 2)
        for (final to in people.living)
          if (!people.isMe(to) && takers.contains(to))
            if (into(
                    to,
                    (p) =>
                        p.part == NotePart.others &&
                        p.sentences.any((s) =>
                            (s.who == to || s.people.contains(to)) &&
                            s.says != NoteSays.away))
                case final o?)
              o,
      for (final MapEntry(key: id, value: key) in _faces.entries)
        if (takers.contains(id))
          if (key.currentContext?.findRenderObject() case final RenderBox box
              when box.attached && box.hasSize)
            (
              room: (box.localToGlobal(Offset.zero) & box.size)
                  .inflate(MitlistSpacing.space1 + MitlistSpacing.space0_5),
              to: id,
              paragraph: null,
            ),
    ];
  }

  void _pickUp(NoteChore chore, Offset finger, BuildContext from) {
    if (_carried != null || widget.onGive == null) return;
    if (widget.crossed.containsKey(chore.id)) return;
    final box = from.findRenderObject();
    final overlay = Overlay.maybeOf(context);
    if (box is! RenderBox || !box.hasSize || overlay == null) return;
    final mark = _mark(chore, box.size.width + 1, _styleOf(chore));
    final reach = Offset(0, _reachOf(mark.at));
    final at = box.localToGlobal(reach);
    final theme = Theme.of(context);
    late final _Carried carried;
    final picture = OverlayEntry(builder: (context) {
      final page = overlay.context.findRenderObject();
      final origin =
          page is RenderBox ? page.localToGlobal(Offset.zero) : Offset.zero;
      return Positioned(
        left: 0,
        top: 0,
        child: IgnorePointer(
          child: ValueListenableBuilder(
            valueListenable: carried.at,
            builder: (context, at, child) =>
                Transform.translate(offset: at - origin, child: child),
            child: Transform.rotate(
              angle: -2 * math.pi / 180,
              child: Theme(
                data: theme,
                child: Material(
                  type: MaterialType.transparency,
                  child: MarkedWords(
                    words: mark.words,
                    at: mark.at,
                    marker: mark.marker,
                    seed: mark.seed,
                    lifted: MitlistShadows.lifted.single,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    });
    carried = _Carried(
      chore: chore,
      key: _keyOf(chore),
      picture: picture,
      grip: finger - at,
      at: at,
      reach: reach,
    );
    overlay.insert(picture);
    MomentDirector.of(context).press();
    setState(() => _carried = carried);
    // The badges come up under the note; below the fold they are no use.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final faces = _facesBox.currentContext;
      if (!mounted || _carried != carried || faces == null) return;
      unawaited(Scrollable.ensureVisible(
        faces,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: MitlistAnimations.resolve(context, MitlistAnimations.medium),
      ));
    });
  }

  void _carry(Offset finger) {
    final carried = _carried;
    if (carried == null) return;
    carried.at.value = finger - carried.grip;
    final over = _targets(carried.chore)
        .firstWhereOrNull((t) => t.room.contains(finger))
        ?.to;
    if (over == carried.over) return;
    if (over != null) MomentDirector.of(context).touch();
    setState(() => carried.over = over);
  }

  void _letGo() {
    final carried = _carried;
    if (carried == null) return;
    final to = carried.over;
    if (to != null) {
      _from = {carried.key: carried.at.value - carried.reach};
      _putDown();
      widget.onGive!(carried.chore, to);
      return;
    }
    // Back where it was.
    final home = _homeOf(carried);
    if (home == null || !MitlistAnimations.enabled(context)) return _putDown();
    final start = carried.at.value;
    final back = _back ??= AnimationController.unbounded(vsync: this);
    back.value = 0;
    void move() => carried.at.value = start + (home - start) * back.value;
    back.addListener(move);
    back
        .animateWith(SpringSimulation(MitlistSprings.settle, 0, 1, 0,
            tolerance: MitlistSprings.progress))
        .whenCompleteOrCancel(() {
      back.removeListener(move);
      if (mounted && _carried == carried) _putDown();
    });
  }

  Offset? _homeOf(_Carried carried) {
    Offset? found;
    void visit(Element element) {
      if (found != null) return;
      if (element.widget.key == carried.key) {
        final box = element.findRenderObject();
        if (box is RenderBox && box.attached) {
          found = box.localToGlobal(carried.reach);
        }
        return;
      }
      element.visitChildren(visit);
    }

    (_flow.currentContext as Element?)?.visitChildren(visit);
    return found;
  }

  void _putDown() {
    final carried = _carried;
    if (carried == null) return;
    carried.picture.remove();
    WidgetsBinding.instance.addPostFrameCallback((_) => carried.at.dispose());
    if (mounted) setState(() => _carried = null);
  }

  // ---- The look --------------------------------------------------------------

  static bool _bold(ThemeData theme) =>
      theme.textTheme.bodyMedium!.fontWeight!.value >= FontWeight.w600.value;

  /// The sentence somebody reads first is written larger; with a lot to do
  /// it makes room. Where it would start with a line of "You’ve got" and
  /// nothing else, and a little smaller it does not, it is a little smaller.
  ({TextStyle style, FlowLine line}) _set(
      BuildContext context, NoteParagraph paragraph, double width) {
    final sizes = switch (paragraph.part) {
      NotePart.mine when _long(paragraph) => const [_less],
      NotePart.mine => const [(24.0, 42.0, 0.0), (22.0, 39.0, 0.0), _less],
      NotePart.others || NotePart.anyone => const [
          (19.0, 38.0, 10.0),
          (18.0, 37.0, 10.0),
          (17.0, 36.0, 10.0)
        ],
      NotePart.thanks => const [(16.0, 30.0, 6.0)],
    };
    var at = 0;
    if (sizes.length > 1 && MediaQuery.textScalerOf(context).scale(1) <= 1.3) {
      // What is written in one size stays in one size.
      for (final other in widget.note.paragraphs) {
        if (_larger(other) != _larger(paragraph) ||
            other.part == NotePart.thanks) {
          continue;
        }
        final fits = sizes.indexWhere((size) => _starts(
            context, other, width, _setAt(context, other, width, size)));
        at = math.max(at, fits);
      }
    }
    return _setAt(context, paragraph, width, sizes[at]);
  }

  static bool _larger(NoteParagraph paragraph) =>
      paragraph.part == NotePart.mine;

  static const _less = (20.0, 36.0, 0.0);

  /// Whether the first name stands in the first line, or is too long to
  /// stand in one.
  bool _starts(BuildContext context, NoteParagraph paragraph, double width,
      ({TextStyle style, FlowLine line}) set) {
    final sentence = paragraph.sentences.firstOrNull;
    if (sentence == null) return true;
    var room = width;
    final pieces = notePieces(
        AppLocalizations.of(context)!, sentence, widget.people,
        whole: _whole.contains(paragraph.part));
    for (final piece in pieces) {
      switch (piece) {
        case NoteWord(:final text):
          room -= MarkedLines.of(TextSpan(text: text, style: set.style),
                      maxWidth: double.infinity,
                      scaler: MediaQuery.textScalerOf(context))
                  .size
                  .width +
              set.line.space;
        case NoteName(:final chore):
          final at = _mark(chore, width, set.style).at;
          // The comma or full stop behind it.
          return at.lines.length > 1 || at.box.width + set.line.space <= room;
        case NoteTail() || NoteMore():
          return true;
      }
    }
    return true;
  }

  ({TextStyle style, FlowLine line}) _setAt(
      BuildContext context,
      NoteParagraph paragraph,
      double width,
      (double size, double height, double before) set) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final bold = _bold(theme);
    final (size, height, before) = set;
    var style = paragraph.part == NotePart.thanks
        ? theme.textTheme.bodyLarge!
        : theme.textTheme.headlineSmall!.copyWith(
            fontWeight: bold ? FontWeight.w600 : FontWeight.w500,
          );
    style = style.copyWith(
      fontSize: size,
      height: height / size,
      color: theme.colorScheme.onSurfaceVariant,
    );
    style =
        style.copyWith(fontSize: MitlistTypography.headingSize(scaler, size));
    // No word is broken: one wider than the page makes its sentence smaller.
    final fit = _fit(paragraph, style, scaler, width);
    if (fit < 1) style = style.copyWith(fontSize: style.fontSize! * fit);
    final written = scaler.scale(style.fontSize!);
    return (
      style: style,
      line: FlowLine(
        height: written * height / size,
        space: written * 0.27,
        before: before,
      ),
    );
  }

  static bool _long(NoteParagraph paragraph) {
    final names = paragraph.chores.toList();
    return names.length > 3 ||
        names.fold(0, (sum, c) => sum + c.name.length) > 58;
  }

  double _fit(NoteParagraph paragraph, TextStyle style, TextScaler scaler,
      double width) {
    final size = scaler.scale(style.fontSize!);
    final room = width - 2 * MarkedLines.pad(size) - size * 0.3;
    var widest = 0.0;
    for (final chore in paragraph.chores) {
      for (final word in chore.name.split(RegExp(r'\s+'))) {
        // Most words are plainly short enough: only a long one is measured.
        if (word.length * size * 0.72 <= room) continue;
        final painter = TextPainter(
          text: TextSpan(text: word, style: _named(style)),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        widest = math.max(widest, painter.width);
        painter.dispose();
      }
    }
    return widest <= room ? 1 : math.max(0.4, room / widest);
  }

  TextStyle _named(TextStyle style) => style.copyWith(
        color: Theme.of(context).colorScheme.onSurface,
        fontWeight:
            _bold(Theme.of(context)) ? FontWeight.w700 : FontWeight.w600,
      );

  TextStyle _styleOf(NoteChore chore) {
    final width = _flow.currentContext?.size?.width ?? 320;
    final paragraph = widget.note.paragraphs.firstWhere((p) =>
        p.chores.any((c) => c.id == chore.id && c.holder == chore.holder));
    return _set(context, paragraph, width).style;
  }

  ({TextSpan words, MarkedLines at, MarkerInk marker, int seed}) _mark(
      NoteChore chore, double width, TextStyle style) {
    final theme = Theme.of(context);
    final people = widget.people;
    final words = TextSpan(
      style: _named(style),
      children: [
        TextSpan(text: chore.name),
        if (chore.parts > 0)
          TextSpan(
            text: '\u{2007}${chore.ticked}/${chore.parts}',
            style: theme.textTheme.labelLarge!.copyWith(
              fontSize: style.fontSize! * 0.6,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
    var marker = MarkerInk.of(
      chore.holder,
      theme: theme,
      roster: people.names.keys,
      former: people.former,
    );
    if (chore.done != null) marker = marker.faded(theme);
    return (
      words: words,
      at: MarkedLines.of(
        words,
        maxWidth: width,
        scaler: MediaQuery.textScalerOf(context),
      ),
      marker: marker,
      seed: InkMarkerPainter.seedOf(chore.name),
    );
  }

  String _saidOf(AppLocalizations l10n, NoteChore chore) => [
        chore.name,
        if (widget.people.together)
          chore.holder == null
              ? l10n.choreAnyoneTitle
              : widget.people.isMe(chore.holder)
                  ? l10n.choreYourTurn
                  : l10n.choreSomeonesTurn(
                      widget.people.called(l10n, chore.holder)),
        if (chore.parts > 0) l10n.choreNoteParts(chore.ticked, chore.parts),
        if (widget.crossed.containsKey(chore.id)) l10n.choreStatusDone,
      ].join(', ');

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final carried = _carried;
    final giving = carried != null &&
        !widget.note.crowd &&
        widget.people.living.length > 2;
    final from = _from;
    if (from.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _from = const {});
    }
    return Listener(
      onPointerDown: (_) => widget.onTouch?.call(true),
      onPointerUp: (_) => widget.onTouch?.call(false),
      onPointerCancel: (_) => widget.onTouch?.call(false),
      child: MotionSize(
        // With the words: they glide on the same spring.
        duration: SpringCurve.settleTime(MitlistSprings.settle),
        curve: const SpringCurve(MitlistSprings.settle),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
              builder: (context, box) =>
                  _sentences(context, l10n, box.maxWidth, from),
            ),
            // Out of the way of the badges, and back as it was.
            Offstage(
              offstage: giving,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.under,
              ),
            ),
            if (widget.note.crowd || giving)
              Padding(
                key: _facesBox,
                padding: const EdgeInsets.only(top: MitlistSpacing.space3),
                child: ChoreFaces(
                  people: widget.people,
                  days: widget.note.days,
                  busy: widget.note.busy,
                  said: {
                    for (final MapEntry(key: who, value: told)
                        in widget.note.told.entries)
                      who: [
                        for (final s in told)
                          noteSentenceText(l10n, s, widget.people, whole: true),
                      ].join(' '),
                  },
                  keys: _faces,
                  about: widget.about,
                  onAbout: widget.onAbout,
                  giving: carried == null ? null : _takers(carried.chore),
                  over: carried?.over,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sentences(BuildContext context, AppLocalizations l10n, double width,
      Map<Key, Offset> from) {
    final theme = Theme.of(context);
    final people = widget.people;
    final paragraphs = widget.note.paragraphs;
    final lines = <FlowLine>[];
    final bits = <Widget>[];
    final said = StringBuffer(l10n.localeName);
    final seen = <String, int>{};
    var opened = false;
    // Each on its own, in the order it is read.
    var turn = 0.0;
    OrdinalSortKey next() => OrdinalSortKey(turn++);

    for (final (i, paragraph) in paragraphs.indexed) {
      final (:style, :line) = _set(context, paragraph, width);
      lines.add(line);
      final whole = _whole.contains(paragraph.part);
      final text = [
        for (final s in paragraph.sentences)
          noteSentenceText(l10n, s, people, whole: true),
      ].join(' ');
      bits.add(FlowBit(
        key: ValueKey('note-said-${paragraph.part.name}-$i'),
        paragraph: i,
        place: FlowPlace.behind,
        child: Semantics(
          container: true,
          sortKey: next(),
          header: i == 0,
          label: text,
          child: const SizedBox.expand(),
        ),
      ));
      final group = paragraph.part.name;
      Key word(String text) {
        final id = '$group-$text';
        final n = seen[id] = (seen[id] ?? 0) + 1;
        return ValueKey('note-word-$id-$n');
      }

      said.write('\n$group ');
      if (paragraph.part == NotePart.thanks) {
        said.write(text);
        bits.add(FlowBit(
          key: ValueKey('note-$text'),
          paragraph: i,
          child: ExcludeSemantics(
            child: _Thanked(
              pieces: notePieces(l10n, paragraph.sentences.single, people),
              style: style,
              name: _named(style),
            ),
          ),
        ));
        continue;
      }
      var open = false;
      for (final sentence in paragraph.sentences) {
        final pieces =
            notePieces(l10n, sentence, people, whole: whole).toList();
        for (final (at, piece) in pieces.indexed) {
          final closed = pieces.elementAtOrNull(at + 1) is NoteTail;
          said.write('$piece ');
          switch (piece) {
            case NoteWord(:final text):
              bits.add(FlowBit(
                key: word(text),
                paragraph: i,
                child: _Plain(text, style),
              ));
            case NoteTail(:final text):
              bits.add(FlowBit(
                key: word(text),
                paragraph: i,
                place: FlowPlace.tail,
                gap: at > 0 && pieces[at - 1] is NoteName
                    ? MarkedLines.tail(
                        MediaQuery.textScalerOf(context).scale(style.fontSize!))
                    : 1,
                child: _Plain(text, style),
              ));
            case NoteMore(:final text):
              bits.add(FlowBit(
                key: ValueKey('note-more-$group'),
                paragraph: i,
                child: Semantics(
                  sortKey: next(),
                  child: _More(
                    text: text,
                    style: style,
                    height: line.height,
                    onTap: () => setState(() => _whole.add(paragraph.part)),
                  ),
                ),
              ));
            case NoteName(:final chore):
              said.write('${chore.ticked}/${chore.parts} ');
              open = open || chore.turn != null && chore.id == widget.partsOf;
              final mark = _mark(chore, width, style);
              final key = _keyOf(chore);
              bits.add(FlowBit(
                key: key,
                paragraph: i,
                lines: mark.at.lines.length,
                lastEnd: mark.at.lastEnd,
                shown: _carried?.key != key,
                child: chore.turn == null
                    ? ExcludeSemantics(
                        child: MarkedWords(
                          words: mark.words,
                          at: mark.at,
                          marker: mark.marker,
                          seed: mark.seed,
                          closed: closed,
                        ),
                      )
                    : Semantics(
                        sortKey: next(),
                        child: _live(l10n, chore, mark, closed: closed),
                      ),
              ));
          }
        }
        if (sentence.says == NoteSays.did && widget.onThanks != null) {
          final open = [
            for (final chore in sentence.chores)
              if (chore.done?.turnId != null) chore,
          ];
          if (open.isEmpty) continue;
          final thanked = open
              .every((c) => c.done!.thanks.any((id) => widget.people.isMe(id)));
          said.write('thanked:$thanked ');
          bits.add(FlowBit(
            key: ValueKey('note-thank-${sentence.who}'),
            paragraph: i,
            child: Semantics(
              sortKey: next(),
              child: _Thanks(
                name: people.called(l10n, sentence.who),
                thanked: thanked,
                size: MediaQuery.textScalerOf(context).scale(style.fontSize!),
                onTap: () => widget.onThanks!(open),
              ),
            ),
          ));
        }
      }
      if (open && !opened && widget.parts != null) {
        opened = true;
        said.write('open:${widget.partsOf}');
        bits.add(FlowBit(
          key: ValueKey('note-parts-${widget.partsOf}'),
          paragraph: i,
          place: FlowPlace.under,
          gap: MitlistSpacing.space1,
          child: Semantics(sortKey: next(), child: widget.parts),
        ));
      }
    }
    final over = _carried?.over;
    final target = over == null || _faces[over]?.currentContext != null
        ? null
        : _targets(_carried!.chore)
            .firstWhereOrNull((t) => t.to == over && t.paragraph != null);
    return WordFlow(
      key: _flow,
      version: said.toString(),
      lines: lines,
      from: from,
      over: target?.paragraph,
      overColor: over == null
          ? null
          : LineInk.of(
              makerId: over,
              meId: people.me,
              roster: people.names.keys,
              theme: theme,
            ).ink,
      children: bits,
    );
  }

  /// How far above and below its line a name can be pressed: a finger's
  /// height, where the lines stand closer than that.
  static double _reachOf(MarkedLines at) =>
      math.max(0, (MitlistSpacing.space11 - at.box.height) / 2);

  /// A chore that can be done here.
  Widget _live(
    AppLocalizations l10n,
    NoteChore chore,
    ({TextSpan words, MarkedLines at, MarkerInk marker, int seed}) mark, {
    required bool closed,
  }) {
    final people = widget.people;
    final pen = widget.crossed[chore.id];
    final takers = widget.onGive == null ? const <String>{} : _takers(chore);
    final give = takers.isEmpty ? null : widget.onGive;
    final area = chore.turn!.area;
    String giving(String to) => area != null
        ? l10n.areaSwapWith(
            people.called(l10n, people.isMe(to) ? chore.holder : to))
        : people.isMe(to)
            ? l10n.choreTurnTake
            : l10n.choreNoteGive(people.called(l10n, to));
    final hasParts = chore.turn!.current.sharesSubtasks &&
        (chore.turn!.current.subtasks?.isNotEmpty ?? false);
    return Builder(builder: (context) {
      Widget name = AppTap(
        key: ValueKey('note-mark-${chore.id}'),
        label: _saidOf(l10n, chore),
        hint: hasParts ? null : l10n.choreDetailMarkDone,
        expanded: hasParts ? widget.partsOf == chore.id : null,
        onTap: pen != null ? null : () => widget.onPress(chore),
        onLongPress: pen != null ? null : () => widget.onOpen(chore),
        longPressHint: l10n.choreNoteOpen,
        actions: pen != null
            ? null
            : {
                CustomSemanticsAction(label: l10n.choreNoteOpen): () =>
                    widget.onOpen(chore),
                if (give != null)
                  for (final to in takers)
                    CustomSemanticsAction(label: giving(to)): () =>
                        give(chore, to),
              },
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: _reachOf(mark.at)),
          child: MarkedWords(
            words: mark.words,
            at: mark.at,
            marker: mark.marker,
            seed: mark.seed,
            closed: closed,
            crossed: pen != null,
            pen: pen,
            onCrossed: () => widget.onCrossed?.call(chore.id),
          ),
        ),
      );
      if (give != null && people.together) {
        name = RawGestureDetector(
          gestures: {
            _HandOver: GestureRecognizerFactoryWithHandlers<_HandOver>(
              _HandOver.new,
              (drag) => drag
                ..onStart = ((d) => _pickUp(chore, d.globalPosition, context))
                ..onUpdate = ((d) => _carry(d.globalPosition))
                ..onEnd = ((_) => _letGo())
                ..onCancel = _letGo
                ..dragStartBehavior = DragStartBehavior.down,
            ),
          },
          child: name,
        );
      }
      return name;
    });
  }
}

/// Picks a chore up in any direction, before the page scrolls: except for a
/// quick flick up or down, which is somebody scrolling whose thumb happened
/// to land on a name.
class _HandOver extends PanGestureRecognizer {
  _HandOver()
      : super(supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
          PointerDeviceKind.mouse,
        });

  static const _slop = 9.0;
  static const _flick = Duration(milliseconds: 130);

  Offset? _down;
  Duration? _since;
  Offset _moved = Offset.zero;
  bool _carries = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _down = event.position;
    _since = event.timeStamp;
    _moved = Offset.zero;
    _carries = false;
    super.addAllowedPointer(event);
  }

  @override
  void acceptGesture(int pointer) {
    _carries = true;
    super.acceptGesture(pointer);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent && _down != null) {
      _moved = event.position - _down!;
      final quick = !_carries &&
          event.kind == PointerDeviceKind.touch &&
          event.timeStamp - _since! < _flick;
      if (quick &&
          _moved.distance > _slop &&
          _moved.dy.abs() > _moved.dx.abs() * 1.5) {
        resolve(GestureDisposition.rejected);
        return;
      }
    }
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
          PointerDeviceKind pointerDeviceKind, double? deviceTouchSlop) =>
      _moved.distance > _slop;
}

/// A word of the sentence; the paragraph says it all to a screen reader.
class _Plain extends StatelessWidget {
  const _Plain(this.text, this.style);

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) =>
      ExcludeSemantics(child: Text(text, style: style));
}

/// "Ana says thanks for Water the plants", and the acorn it comes with.
/// Nothing in it can be pressed, so nothing is marked.
class _Thanked extends StatelessWidget {
  const _Thanked({
    required this.pieces,
    required this.style,
    required this.name,
  });

  final List<NotePiece> pieces;
  final TextStyle style;
  final TextStyle name;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          for (final (i, piece) in pieces.indexed)
            TextSpan(
              text: '${i == 0 || piece is NoteTail ? '' : ' '}'
                  '${switch (piece) {
                NoteWord(:final text) ||
                NoteMore(:final text) ||
                NoteTail(:final text) =>
                  text,
                NoteName(:final chore) => chore.name,
              }}',
              style: piece is NoteName ? name : null,
            ),
          // Never alone on a line.
          const TextSpan(text: '\u00a0'),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            // What stands in a text grows with the text by itself.
            child: GivenAcorn.dropped(size: style.fontSize! * 1.15),
          ),
        ]),
        style: style,
      );
}

/// "4 more".
class _More extends StatelessWidget {
  const _More({
    required this.text,
    required this.style,
    required this.height,
    required this.onTap,
  });

  final String text;
  final TextStyle style;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = MitlistTones.of(context).primaryText;
    return AppTap(
      label: text,
      onTap: onTap,
      child: SizedBox(
        height: math.max(height, MitlistSpacing.space11),
        child: Center(
          widthFactor: 1,
          child: Text(
            text,
            style: theme.textTheme.labelLarge!.copyWith(
              fontSize: style.fontSize! * 0.8,
              color: color,
              decoration: TextDecoration.underline,
              decorationColor: color,
            ),
          ),
        ),
      ),
    );
  }
}

/// "Thanks" after what somebody did, with an acorn to give: pressed, the
/// acorn goes over and stays behind what they did.
class _Thanks extends StatefulWidget {
  const _Thanks({
    required this.name,
    required this.thanked,
    required this.size,
    required this.onTap,
  });

  final String name;
  final bool thanked;

  /// How large the sentence is written.
  final double size;
  final VoidCallback onTap;

  @override
  State<_Thanks> createState() => _ThanksState();
}

class _ThanksState extends State<_Thanks> {
  final _acorn = GlobalKey();

  /// Where the acorn left the button when it was given here; one given
  /// before is simply there.
  Offset? _from;

  void _hand() {
    if (_acorn.currentContext?.findRenderObject() case final RenderBox box) {
      _from = box.localToGlobal(Offset.zero);
    }
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    if (widget.thanked) {
      return Semantics(
        label: l10n.choreThanks,
        child: switch (_from) {
          final from? => GivenAcorn.thrown(size: widget.size * 1.1, from: from),
          null => GivenAcorn(size: widget.size * 1.1),
        },
      );
    }
    return AppTap(
      label: '${l10n.choreThanks}, ${widget.name}',
      onTap: _hand,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: MitlistSpacing.space11),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: theme.colorScheme.outline),
              borderRadius: const BorderRadius.all(
                  Radius.circular(MitlistTheme.radiusFull)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MitlistSpacing.space3,
                vertical: MitlistSpacing.space1 + MitlistSpacing.space0_5,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: MitlistSpacing.space1 + MitlistSpacing.space0_5,
                children: [
                  BrandAcorn(key: _acorn, size: widget.size * 0.9),
                  Text(
                    l10n.choreThanks,
                    style: theme.textTheme.labelLarge!
                        .copyWith(color: MitlistTones.of(context).primaryText),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
