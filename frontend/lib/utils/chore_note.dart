import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/chore_models.dart';
import '../models/cleaning_models.dart';
import 'calendar_days.dart';
import 'chore_day.dart';
import 'chore_turn.dart';
import 'chore_words.dart';

// The note at the top of the Chores tab: which sentences a household gets
// today and what each one names. Pure: the same chores give the same note.

/// What a sentence of the note says.
enum NoteSays {
  /// No chores yet: what needs doing?
  empty,

  /// The reader's, before and after they have done something today.
  mine,
  still,
  just,
  finished,
  nothing,

  /// The reader's areas of the cleaning plan (plans/076): beside what is
  /// theirs today, or all they have; then all done, or a week without one.
  week,
  weekMine,
  weekDone,
  weekOff,

  /// Nobody has anything.
  calm,

  /// A housemate's while they are away, with the reader.
  away,

  /// A housemate's: to do, being done now, done, nothing.
  has,
  on,
  did,
  free,

  /// Housemates without an area this week.
  off,

  /// The housemates of a big household, together.
  others,

  /// Whoever gets to it.
  anyone,

  /// A housemate said thanks.
  thanks,
}

/// Which paragraph of the note a sentence stands in.
enum NotePart { mine, others, anyone, thanks }

/// A chore as the note names it.
@immutable
class NoteChore {
  const NoteChore({
    required this.id,
    required this.name,
    this.turn,
    this.holder,
    this.done,
    this.ticked = 0,
    this.parts = 0,
  });

  final String id;
  final String name;

  /// The turn that can be done, given and opened here; null for one already
  /// done and for the name in a thank you.
  final ChoreTurn? turn;

  /// In whose ink it is marked; null for anyone's.
  final String? holder;

  /// The time it was done, for one done today.
  final TimeDone? done;

  /// How many of its subtasks are ticked, of how many; 0 of 0 where the
  /// note does not say.
  final int ticked;
  final int parts;

  @override
  bool operator ==(Object other) =>
      other is NoteChore &&
      other.id == id &&
      other.name == name &&
      other.turn == turn &&
      other.holder == holder &&
      other.done == done &&
      other.ticked == ticked &&
      other.parts == parts;

  @override
  int get hashCode => Object.hash(id, name, turn, holder, done, ticked, parts);
}

@immutable
class NoteSentence {
  const NoteSentence(
    this.says, {
    this.who,
    this.people = const [],
    this.chores = const [],
    this.until,
    this.open = 0,
    this.done = 0,
  });

  final NoteSays says;

  /// The housemate it is about.
  final String? who;

  /// The housemates it is about, where they are several.
  final List<String> people;
  final List<NoteChore> chores;

  /// Their last day away; for an area the last day of its week, where that is
  /// not simply "this week".
  final DateTime? until;

  /// How many of everyone else's are to do and done.
  final int open;
  final int done;

  @override
  bool operator ==(Object other) =>
      other is NoteSentence &&
      other.says == says &&
      other.who == who &&
      listEquals(other.people, people) &&
      listEquals(other.chores, chores) &&
      other.until == until &&
      other.open == open &&
      other.done == done;

  @override
  int get hashCode => Object.hash(says, who, Object.hashAll(people),
      Object.hashAll(chores), until, open, done);
}

@immutable
class NoteParagraph {
  const NoteParagraph(this.part, this.sentences);

  final NotePart part;
  final List<NoteSentence> sentences;

  Iterable<NoteChore> get chores => sentences.expand((s) => s.chores);

  @override
  bool operator ==(Object other) =>
      other is NoteParagraph &&
      other.part == part &&
      listEquals(other.sentences, sentences);

  @override
  int get hashCode => Object.hash(part, Object.hashAll(sentences));
}

/// How somebody's day stands, for their badge.
enum PersonDay { toDo, done, free }

/// A thank you the reader has not been told of: who said it, for which of
/// the reader's turns.
@immutable
class NoteThanks {
  const NoteThanks({
    required this.from,
    required this.id,
    required this.turnId,
    required this.name,
  });

  final String from;

  /// The chore, and which time of it.
  final String id;
  final String turnId;
  final String name;

  /// What the ledger keeps once it was told.
  String get key => thanksKey(turnId, from);
}

@immutable
class ChoreNote {
  const ChoreNote({
    required this.paragraphs,
    required this.crowd,
    this.days = const {},
    this.busy = const {},
    this.told = const {},
  });

  final List<NoteParagraph> paragraphs;

  /// Too many people have something today to name them all: the others are
  /// told together, and everybody's badge stands under the note.
  final bool crowd;

  /// How each housemate's day stands, the reader's included.
  final Map<String, PersonDay> days;

  /// Who is doing something right now.
  final Set<String> busy;

  /// What there is to say about each housemate of a big household, whose
  /// badge is all the note shows of them.
  final Map<String, List<NoteSentence>> told;
}

/// How long after somebody's last tick they still count as being on a chore.
///
/// A tick says a step is finished, not that they have gone, so this has to
/// outlast the longest single step (scrubbing the shower, waiting for the
/// floor to dry) and still be over once they have plainly stopped: half an
/// hour is longer than any one step in the app's own list of subtasks, and
/// shorter than lunch.
const choreOnItFor = Duration(minutes: 30);

/// Who is doing [turn] right now: the housemate who ticked one of its
/// subtasks last, while some are left and for [choreOnItFor]. Never the
/// reader, who knows.
({String who, DateTime until})? onItNow(
  ChoreTurn turn,
  ChorePeople people,
  DateTime now,
) {
  if (!turn.current.turnOpen || turn.over) return null;
  final parts = turn.current.subtasks;
  if (parts == null || !turn.current.sharesSubtasks) return null;
  if (!parts.any((p) => !p.completed)) return null;
  ChoreSubtask? last;
  for (final part in parts) {
    if (!part.completed || part.tickedAt == null) continue;
    if (last == null || part.tickedAt!.isAfter(last.tickedAt!)) last = part;
  }
  final who = last?.tickedBy;
  if (who == null || people.isMe(who) || !people.living.contains(who)) {
    return null;
  }
  final until = last!.tickedAt!.add(choreOnItFor);
  return until.isAfter(now) ? (who: who, until: until) : null;
}

/// When the note says something else without anybody doing anything: at
/// midnight, once somebody has stopped halfway, or as a new week of the
/// cleaning plan begins.
DateTime nextNoteChange(
    Iterable<ChoreTurn> turns, ChorePeople people, DateTime now) {
  // A moment into the day, so that it has begun wherever it is asked.
  var next = addDays(now, 1).add(const Duration(seconds: 1));
  for (final turn in turns) {
    final until = onItNow(turn, people, now)?.until;
    if (until != null && until.isBefore(next)) next = until;
    final swaps = turn.area?.plan?.swapsAt;
    if (swaps != null && swaps.isAfter(now) && swaps.isBefore(next)) {
      next = swaps.add(const Duration(seconds: 1));
    }
  }
  return next;
}

/// The note [people.me] reads at [now].
///
/// [turns] are the household's; one just crossed off is passed as it was
/// before, and stays where it stands until the note is written anew.
/// [about] is the housemate whose badge is pressed in a big household.
/// That those who are [gone] for a while have nothing to do goes without
/// saying: another line tells that they are away.
ChoreNote writeChoreNote({
  required List<ChoreTurn> turns,
  required ChorePeople people,
  required DateTime now,
  String? about,
  NoteThanks? thanks,
  Set<String> gone = const {},
}) {
  final today = dateOnly(now);
  final mine = <NoteChore>[];
  final away = <(String, DateTime), List<NoteChore>>{};
  final theirs = <String, List<NoteChore>>{};
  final on = <String, List<NoteChore>>{};
  final anyone = <NoteChore>[];
  final did = <String, List<NoteChore>>{};
  var iDid = false;
  var iDidChore = false;
  var any = false;

  // The cleaning plan: the reader's areas that are to do, everybody else's,
  // who has or had one this week, and what was done of them before today.
  final plan = turns.map((t) => t.area?.plan).nonNulls.firstOrNull;
  final week = <NoteChore>[];
  final theirWeek = <String, List<NoteChore>>{};
  final having = <String>{};
  final covered = <String>{};
  final didBefore = <String, List<NoteChore>>{};

  final areas = {
    for (final (i, a) in (plan?.areas ?? const <CleaningArea>[]).indexed)
      a.id: i,
  };
  final order = turns.sorted((a, b) {
    final byDay = (a.ahead ?? 0).compareTo(b.ahead ?? 0);
    if (byDay != 0) return byDay;
    final byPlan = (areas[a.id] ?? -1).compareTo(areas[b.id] ?? -1);
    return byPlan != 0 ? byPlan : _compareNames(a.name, b.name);
  });
  for (final turn in order) {
    any = true;
    for (final time in turn.times) {
      if (time.on.isBefore(today)) continue;
      if (people.isMe(time.by)) {
        iDid = true;
        if (turn.area == null) iDidChore = true;
      } else {
        (did[time.by] ??= []).add(NoteChore(
          id: turn.id,
          name: turn.name,
          holder: time.by,
          done: time,
        ));
      }
    }
    final area = turn.area;
    if (turn.over || area == null && !turn.isNow) continue;
    final busy = onItNow(turn, people, now);
    final parts = turn.current.subtasks ?? const [];
    final ticked = parts.where((p) => p.completed).length;
    final shown = parts.isNotEmpty &&
        turn.current.sharesSubtasks &&
        (turn.mine || turn.place == ChorePlace.anyone || ticked > 0);
    NoteChore named(String? holder) => NoteChore(
          id: turn.id,
          name: turn.name,
          turn: turn,
          holder: holder,
          ticked: shown ? ticked : 0,
          parts: shown ? parts.length : 0,
        );
    if (area != null) {
      having.addAll(area.holders);
      if (area.coversFor case final from?) covered.add(from);
      if (area.done case final done?
          when done.on.isBefore(today) && !people.isMe(done.by)) {
        (didBefore[done.by] ??= []).add(NoteChore(
            id: turn.id, name: turn.name, holder: done.by, done: done));
      }
      if (!area.open) continue;
      if (busy != null) (on[busy.who] ??= []).add(named(busy.who));
      for (final who in area.holders) {
        // That they are on it says that it is theirs; somebody else who is
        // has it off the hands of whoever does.
        if (busy != null &&
            (busy.who == who || !area.holders.contains(busy.who))) {
          continue;
        }
        if (!people.isMe(who)) {
          (theirWeek[who] ??= []).add(named(who));
        } else if ((area.coversFor, area.coversUntil)
            case (final from?, final until?)
            when !until.isBefore(today) && people.names[from] != null) {
          (away[(from, until)] ??= []).add(named(people.me));
        } else {
          week.add(named(people.me));
        }
      }
    } else if (busy != null) {
      (on[busy.who] ??= []).add(named(busy.who));
    } else if (turn.place == ChorePlace.yours) {
      final handed = turn.current.pendingAssignment;
      final until = handed?.awayEndsOn;
      final from = handed?.handedFrom;
      if (handed != null &&
          handed.handedForAway &&
          until != null &&
          !until.isBefore(today) &&
          people.names[from] != null) {
        (away[(from!, until)] ??= []).add(named(people.me));
      } else {
        mine.add(named(people.me));
      }
    } else if (turn.holder == null || turn.place == ChorePlace.anyone) {
      anyone.add(named(null));
    } else {
      (theirs[turn.holder!] ??= []).add(named(turn.holder));
    }
  }

  if (!any) {
    return const ChoreNote(
      paragraphs: [
        NoteParagraph(NotePart.mine, [NoteSentence(NoteSays.empty)]),
      ],
      crowd: false,
    );
  }

  final others = [
    for (final id in people.living)
      if (!people.isMe(id)) id,
  ];
  // Somebody who has moved out may still hold a turn for a moment.
  final holders = {
    ...theirs.keys,
    ...theirWeek.keys,
    ...on.keys,
    ...did.keys,
  };
  final talking = holders.length;
  // One that two share is one thing to do.
  final open = {
    for (final chore in [
      ...theirs.values,
      ...theirWeek.values,
      ...on.values,
    ].flattened)
      chore.id,
  }.length;
  final crowd = others.length >= 5 || talking > 3 || open > 4;
  final nobody = mine.isEmpty &&
      week.isEmpty &&
      away.isEmpty &&
      anyone.isEmpty &&
      open == 0 &&
      did.isEmpty &&
      !iDid;

  // "This week" is one that is seven days long.
  final until = plan == null ||
          daysBetween(plan.weekOn, plan.swapsOn) <= DateTime.daysPerWeek
      ? null
      : addDays(plan.swapsOn, -1);
  // Said of a whole week, it has to hold for all of it: whoever takes out the
  // bins on Thursday is not done with it, nor off.
  bool clear(String who) => !turns.any((t) =>
      t.area == null &&
      !t.over &&
      t.place != ChorePlace.putAway &&
      (t.holder == who || people.isMe(who) && t.mine) &&
      t.due != null &&
      t.due!.isBefore(plan!.swapsOn));
  bool off(String who) =>
      plan != null &&
      plan.people.contains(who) &&
      !having.contains(who) &&
      !covered.contains(who) &&
      !gone.contains(who) &&
      clear(who);
  final me = people.me;

  final awayLines = [
    for (final MapEntry(key: (from, until), value: chores) in away.entries)
      NoteSentence(NoteSays.away, who: from, until: until, chores: chores),
  ];
  final finished = mine.isEmpty && iDidChore && awayLines.isEmpty;
  final ofMine = [
    if (mine.isNotEmpty)
      NoteSentence(
        !iDid
            ? NoteSays.mine
            // Not "just": the area of the week is left too.
            : mine.length == 1 && week.isEmpty
                ? NoteSays.just
                : NoteSays.still,
        chores: mine,
      )
    else if (week.isNotEmpty && finished)
      const NoteSentence(NoteSays.finished),
    if (week.isNotEmpty)
      NoteSentence(
        mine.isEmpty && !finished ? NoteSays.weekMine : NoteSays.week,
        chores: week,
        until: until,
      )
    else if (mine.isEmpty && awayLines.isEmpty)
      if (me != null && having.contains(me) && clear(me))
        NoteSentence(NoteSays.weekDone, until: until)
      else if (iDid)
        const NoteSentence(NoteSays.finished)
      else if (me != null && off(me))
        NoteSentence(NoteSays.weekOff, until: until)
      else
        NoteSentence(nobody ? NoteSays.calm : NoteSays.nothing),
  ];
  final paragraphs = <NoteParagraph>[
    if (ofMine.isNotEmpty) NoteParagraph(NotePart.mine, ofMine),
    // With nothing else to say to the reader it is the first thing said.
    if (awayLines.isNotEmpty)
      NoteParagraph(
          ofMine.isEmpty ? NotePart.mine : NotePart.others, awayLines),
  ];

  List<NoteChore>? has(String who) => switch ((theirs[who], theirWeek[who])) {
        (null, null) => null,
        (final today, final week) => [...?today, ...?week],
      };

  List<NoteSentence> told(String who) => [
        if (on[who] case final chores?)
          NoteSentence(NoteSays.on, who: who, chores: chores),
        if (has(who) case final chores?)
          NoteSentence(NoteSays.has, who: who, chores: chores),
        if (on[who] == null && has(who) == null)
          if ([...?did[who], if (crowd) ...?didBefore[who]] case final chores
              when chores.isNotEmpty)
            NoteSentence(NoteSays.did, who: who, chores: chores)
          else if (off(who))
            NoteSentence(NoteSays.off, people: [who], until: until)
          else
            NoteSentence(NoteSays.free, who: who),
      ];
  if (others.isNotEmpty && !nobody) {
    if (crowd) {
      paragraphs.add(NoteParagraph(NotePart.others, [
        if (about != null && !people.isMe(about))
          ...told(about)
        else
          NoteSentence(
            NoteSays.others,
            open: open,
            done: [...did.values, ...didBefore.values].flattened.length,
          ),
      ]));
    } else {
      final free = others.length == 1 &&
          !gone.contains(others.single) &&
          (mine.isNotEmpty || week.isNotEmpty || !iDid);
      final lines = [
        for (final who in {...others, ...holders})
          for (final line in told(who))
            if (line.says != NoteSays.free || free) line,
      ];
      if (lines.isNotEmpty) {
        // What is done is told after what is not, then who has the week off,
        // all of them in one breath.
        final resting = [for (final l in lines) ...l.people];
        paragraphs.add(NoteParagraph(NotePart.others, [
          ...lines
              .where((l) => l.says != NoteSays.did && l.says != NoteSays.off),
          ...lines.where((l) => l.says == NoteSays.did),
          if (resting.isNotEmpty)
            NoteSentence(NoteSays.off, people: resting, until: until),
        ]));
      }
    }
  }
  if (anyone.isNotEmpty) {
    paragraphs.add(NoteParagraph(NotePart.anyone, [
      NoteSentence(NoteSays.anyone, chores: anyone),
    ]));
  }
  if (thanks != null) {
    paragraphs.add(NoteParagraph(NotePart.thanks, [
      NoteSentence(NoteSays.thanks, who: thanks.from, chores: [
        NoteChore(id: thanks.id, name: thanks.name, holder: thanks.from),
      ]),
    ]));
  }

  return ChoreNote(
    paragraphs: paragraphs,
    crowd: crowd && others.length > 1,
    busy: on.keys.toSet(),
    told: {
      if (crowd)
        for (final who in others) who: told(who),
    },
    days: {
      for (final who in people.living)
        who: people.isMe(who)
            ? mine.isNotEmpty || week.isNotEmpty || away.isNotEmpty
                ? PersonDay.toDo
                : iDid || having.contains(who)
                    ? PersonDay.done
                    : PersonDay.free
            : has(who) != null || on[who] != null
                ? PersonDay.toDo
                : did[who] != null || didBefore[who] != null
                    ? PersonDay.done
                    : PersonDay.free,
    },
  );
}

int _compareNames(String a, String b) =>
    a.toLowerCase().compareTo(b.toLowerCase());

/// The thanks for the reader's turns that [told] does not hold yet, newest
/// first. The note says the first; all of them stand under Done lately.
List<NoteThanks> unseenThanks(
  Iterable<ChoreTurn> turns,
  ChorePeople people, {
  required bool Function(String key) told,
}) {
  final unseen = [
    for (final turn in turns)
      for (final time in turn.times)
        if (time.turnId case final turnId? when people.isMe(time.by))
          for (final who in time.thanks.reversed)
            if (!people.isMe(who) &&
                people.names[who] != null &&
                !told(thanksKey(turnId, who)))
              (
                on: time.on,
                said: NoteThanks(
                  from: who,
                  id: turn.id,
                  turnId: turnId,
                  name: turn.name,
                ),
              ),
  ];
  mergeSort(unseen, compare: (a, b) => b.on.compareTo(a.on));
  return [for (final one in unseen) one.said];
}

/// What the ledger keeps once a thank you was told.
String thanksKey(String turnId, String from) => 'chore_thanks:$turnId:$from';

// ---- In words ---------------------------------------------------------------

/// A piece of a sentence as it is laid out: words are kept apart so that the
/// ones that stay can glide to their new place.
sealed class NotePiece {
  const NotePiece();
}

/// One word, with its own punctuation.
class NoteWord extends NotePiece {
  const NoteWord(this.text);
  final String text;

  @override
  String toString() => text;
}

/// A chore's name.
class NoteName extends NotePiece {
  const NoteName(this.chore);
  final NoteChore chore;

  @override
  String toString() => '[${chore.name}]';
}

/// "4 more", pressed to see them.
class NoteMore extends NotePiece {
  const NoteMore(this.text);
  final String text;

  @override
  String toString() => '<$text>';
}

/// What follows a name without a space: "," or ".".
class NoteTail extends NotePiece {
  const NoteTail(this.text);
  final String text;

  @override
  String toString() => '~$text';
}

/// How many chores a sentence names before it is cut to the first three.
const kNoteChoresNamed = 4;

/// Characters no name contains (Unicode's private use area), standing for
/// the names while a sentence is put together.
const _firstMark = 0xE000;

/// Chores as a sentence lists them: "A, B and C". Each is any text.
String choreList(AppLocalizations l10n, List<String> names,
    {String? lastSounds}) {
  if (names.isEmpty) return '';
  if (names.length == 1) return names.single;
  return l10n.choreNoteAnd(
    names.sublist(0, names.length - 1).join(', '),
    names.last,
    _startsWithI(lastSounds ?? names.last) ? 'i' : 'other',
  );
}

/// Whether a Spanish "y" before [word] would be two i sounds in a row: "y"
/// becomes "e" before "Ir" and "Higiene", not before "Hielo".
bool _startsWithI(String word) {
  final w = word.trimLeft().toLowerCase();
  return RegExp('^(h?[ií])(?![aeo])').hasMatch(w);
}

/// [sentence] as one string, for a screen reader.
String noteSentenceText(
  AppLocalizations l10n,
  NoteSentence sentence,
  ChorePeople people, {
  bool whole = false,
  DateTime? now,
}) =>
    notePieces(l10n, sentence, people, whole: whole, now: now)
        .fold(StringBuffer(), (StringBuffer out, piece) {
      if (out.isNotEmpty && piece is! NoteTail) out.write(' ');
      out.write(switch (piece) {
        NoteWord(:final text) => text,
        NoteMore(:final text) => text,
        NoteTail(:final text) => text,
        NoteName(:final chore) => chore.name,
      });
      return out;
    }).toString();

/// [sentence] in the reader's language, in pieces. More than
/// [kNoteChoresNamed] chores are cut to three unless [whole].
List<NotePiece> notePieces(
  AppLocalizations l10n,
  NoteSentence sentence,
  ChorePeople people, {
  bool whole = false,
  DateTime? now,
}) {
  final chores = sentence.chores;
  final cut = !whole && chores.length > kNoteChoresNamed;
  final named = cut ? chores.sublist(0, 3) : chores;
  final marks = [
    for (var i = 0; i < named.length + (cut ? 1 : 0); i++)
      String.fromCharCode(_firstMark + i),
  ];
  final more = cut ? l10n.choreNoteMore(chores.length - 3) : null;
  final x =
      choreList(l10n, marks, lastSounds: cut ? more : named.lastOrNull?.name);
  final name = people.called(l10n, sentence.who);
  final (length, day) = _weekWords(l10n, sentence.until, now ?? DateTime.now());
  final words = switch (sentence.says) {
    NoteSays.empty => l10n.choreNoteEmpty,
    NoteSays.mine => l10n.choreNoteMine(x),
    NoteSays.still => l10n.choreNoteStill(x),
    NoteSays.just => l10n.choreNoteJust(x),
    NoteSays.finished => l10n.choreNoteFinished,
    NoteSays.nothing => l10n.choreNoteNothing,
    NoteSays.week => l10n.choreNoteWeek(length, day, x),
    NoteSays.weekMine => l10n.choreNoteWeekMine(length, day, x),
    NoteSays.weekDone => l10n.choreNoteWeekDone(length, day),
    NoteSays.weekOff => l10n.choreNoteWeekOff(length, day),
    NoteSays.off => l10n.choreNoteOff(
        sentence.people.length,
        choreList(l10n, [
          for (final id in sentence.people) people.called(l10n, id),
        ]),
        length,
        day),
    NoteSays.calm => l10n.choreNoteCalm,
    NoteSays.has => l10n.choreNoteHas(name, x),
    NoteSays.on => l10n.choreNoteOn(name, x),
    NoteSays.did => l10n.choreNoteDid(name, x),
    NoteSays.free => l10n.choreNoteFree(name),
    NoteSays.anyone => l10n.choreNoteAnyone(x),
    NoteSays.thanks => l10n.choreNoteThanks(name, x),
    NoteSays.others => sentence.open == 0
        ? sentence.done == 0
            ? l10n.choreNoteOthersFree
            : l10n.choreNoteOthersDone
        : sentence.done == 0
            ? l10n.choreNoteOthersOpen(sentence.open)
            : l10n.choreNoteOthers(sentence.open, sentence.done),
    NoteSays.away => _awayWords(l10n, sentence, name, x, now ?? DateTime.now()),
  };
  final pieces = <NotePiece>[];
  for (final word in words.split(' ')) {
    var from = 0;
    var glued = false;
    void plain(String text) {
      if (text.isEmpty) return;
      pieces.add(glued ? NoteTail(text) : NoteWord(text));
    }

    for (var i = 0; i < word.length; i++) {
      final mark = word.codeUnitAt(i) - _firstMark;
      if (mark < 0 || mark >= marks.length) continue;
      plain(word.substring(from, i));
      pieces.add(mark < named.length ? NoteName(named[mark]) : NoteMore(more!));
      from = i + 1;
      glued = true;
    }
    plain(word.substring(from));
  }
  return pieces;
}

/// Until when a week of the cleaning plan goes, as its sentences choose
/// between: "week" says "this week", "day" a weekday, "month" a date.
(String, String) _weekWords(
        AppLocalizations l10n, DateTime? until, DateTime now) =>
    until == null
        ? ('week', '')
        : daysBetween(now, until) < 7
            ? ('day', DateFormat.EEEE(l10n.localeName).format(until))
            : (
                'month',
                _together(DateFormat.MMMMd(l10n.localeName).format(until)),
              );

/// A date whose number does not stand on a line of its own.
String _together(String date) => date.replaceFirst(' ', '\u{A0}');

String _awayWords(AppLocalizations l10n, NoteSentence sentence, String name,
    String x, DateTime now) {
  final until = sentence.until!;
  final count = sentence.chores.length;
  return daysBetween(now, until) < 7
      ? l10n.choreNoteAwayDay(
          count, name, DateFormat.EEEE(l10n.localeName).format(until), x)
      : l10n.choreNoteAwayDate(count, name,
          _together(DateFormat.MMMd(l10n.localeName).format(until)), x);
}
