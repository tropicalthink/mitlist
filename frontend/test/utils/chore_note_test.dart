import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/utils/chore_day.dart';
import 'package:mitlist/utils/chore_note.dart';
import 'package:mitlist/utils/chore_turn.dart';
import 'package:mitlist/utils/chore_words.dart';

// Which sentences a household gets and how they read, on a Wednesday
// afternoon.
final _now = DateTime(2026, 3, 11, 15);
DateTime _day(int days) =>
    DateTime(_now.year, _now.month, _now.day + days, days < 0 ? 18 : 23);

const _names = {
  'me': 'Bo Meyer',
  'ana': 'Ana Silva',
  'ben': 'Ben Okoro',
  'jonas': 'Jonas Weber',
  'mia': 'Mia Rossi',
  'lea': 'Lea Brandt',
};

ChorePeople _people(List<String> ids, {String me = 'me'}) => ChorePeople.of([
      for (final id in ids)
        GroupMemberProfile(
            userId: id, displayName: _names[id] ?? id, role: 'member'),
    ], me: me);

final _couple = _people(['me', 'ana']);
final _flat = _people(['me', 'ana', 'ben', 'jonas']);

ChoreTurn _turn(
  String name, {
  String? who = 'me',
  int due = 0,
  String status = 'pending',
  List<(String, int, List<String>)> did = const [],
  List<(String?, int)>? parts,
  String? handedFrom,
  int awayFor = 0,
  String me = 'me',
  DateTime? now,
}) {
  final id = name.toLowerCase();
  final at = now ?? _now;
  return ChoreTurn.of(
    CurrentChore(
      chore: Chore(
        id: id,
        groupId: 'g1',
        name: name,
        rotationType: 'sequential',
        assignmentType: who == null ? 'no-assignment' : 'round-robin',
        assignmentConfig: const [],
        frequency: 'weekly',
        isActive: true,
        createdAt: _day(-60),
        updatedAt: _day(-60),
      ),
      pendingAssignment: ChoreAssignment(
        id: 'a-$id',
        choreId: id,
        userId: who ?? '',
        status: status,
        dueDate: _day(due),
        assignedAt: _day(due - 7),
        completedAt: null,
        handedFrom: handedFrom,
        handedReason: handedFrom == null ? null : 'away',
        awayEndsOn: handedFrom == null ? null : dateOnly(_day(awayFor)),
      ),
      dueStatus: 'due_today',
      assignedToMe: who == me,
      marks: [
        for (final (i, (by, ago, thanks)) in did.indexed)
          TimeDone(
            by: by,
            on: dateOnly(_day(-ago)),
            turnId: '$id-$i',
            thanks: thanks,
          ),
      ],
      sharesSubtasks: true,
      subtasks: [
        for (final (i, (by, minutes)) in (parts ?? const []).indexed)
          ChoreSubtask(
            id: '$id-part-$i',
            choreId: id,
            title: 'Step $i',
            position: i,
            completed: by != null,
            tickedBy: by,
            tickedAt:
                by == null ? null : _now.subtract(Duration(minutes: minutes)),
          ),
      ],
    ),
    me: me,
    now: at,
  );
}

void main() {
  late Map<String, AppLocalizations> l10n;

  setUpAll(() async {
    await initializeDateFormatting();
    l10n = {
      for (final code in const ['en', 'de', 'fr', 'es', 'nl'])
        code: await AppLocalizations.delegate.load(Locale(code)),
    };
  });

  ChoreNote write(
    List<ChoreTurn> turns, {
    ChorePeople? people,
    String? about,
    NoteThanks? thanks,
    Set<String> gone = const {},
    DateTime? now,
  }) =>
      writeChoreNote(
        turns: turns,
        people: people ?? _couple,
        now: now ?? _now,
        about: about,
        thanks: thanks,
        gone: gone,
      );

  List<String> read(ChoreNote note,
          {ChorePeople? people, String lang = 'en', bool whole = false}) =>
      [
        for (final paragraph in note.paragraphs)
          [
            for (final s in paragraph.sentences)
              noteSentenceText(l10n[lang]!, s, people ?? _couple,
                  whole: whole, now: _now),
          ].join(' '),
      ];

  group('the reader', () {
    test('one, two and three chores', () {
      expect(read(write([_turn('Bins'), _turn('Floors', who: 'ana')])), [
        'You’ve got Bins today.',
        'Ana’s got Floors.',
      ]);
      expect(read(write([_turn('Hall'), _turn('Bins')])).first,
          'You’ve got Bins and Hall today.');
      expect(
          read(write([_turn('Hall'), _turn('Bins'), _turn('Oven', due: -4)]))
              .first,
          'You’ve got Oven, Bins and Hall today.',
          reason: 'what has waited longest is named first, and only named');
    });

    test('once something is done, what is left, and then that that was it', () {
      final did = _turn('Dishes', due: 1, did: const [('me', 0, [])]);
      expect(read(write([did, _turn('Bins'), _turn('Hall')])).first,
          'You’ve still got Bins and Hall.');
      expect(read(write([did, _turn('Bins')])).first, 'Just Bins left.');
      expect(read(write([did])).first, 'That’s you done for today.');
    });

    test('nothing for the reader, or for anybody, or no chores at all', () {
      expect(read(write([_turn('Bins', who: 'ana')])),
          ['Nothing for you today.', 'Ana’s got Bins.']);
      expect(read(write([_turn('Bins', due: 2)])), ['Nothing to do today.']);
      expect(read(write(const [])), ['What needs doing at your place?']);
    });

    test('alone, nobody else is spoken of', () {
      expect(read(write([_turn('Bins')], people: _people(['me']))),
          ['You’ve got Bins today.']);
    });

    test('more than four are cut to three, and all named when asked', () {
      final note = write([
        for (final n in ['A', 'B', 'C', 'D', 'E', 'F']) _turn(n),
      ]);
      expect(read(note).first, 'You’ve got A, B, C and 3 more today.');
      expect(read(note, whole: true).first,
          'You’ve got A, B, C, D, E and F today.');
      final four = write([
        for (final n in ['A', 'B', 'C', 'D']) _turn(n),
      ]);
      expect(read(four).first, 'You’ve got A, B, C and D today.');
    });
  });

  group('the others', () {
    test('what is done is told after what is not', () {
      final note = write([
        _turn('Bins'),
        _turn('Dishes', due: 1, did: const [('ana', 0, [])]),
        _turn('Floors', who: 'ben'),
      ], people: _flat);
      expect(read(note, people: _flat),
          ['You’ve got Bins today.', 'Ben’s got Floors. Ana did Dishes.']);
    });

    test('in a household of two, that the other has nothing is said', () {
      expect(read(write([_turn('Bins')])),
          ['You’ve got Bins today.', 'Ana’s got nothing today.']);
      // Not while they are away, which another line says.
      expect(read(write([_turn('Bins')], gone: const {'ana'})),
          ['You’ve got Bins today.']);
      expect(read(write([_turn('Bins')], people: _flat), people: _flat),
          ['You’ve got Bins today.']);
    });

    test('whoever gets to it', () {
      expect(read(write([_turn('Bins'), _turn('Plants', who: null)])).last,
          'Anyone can take Plants.');
    });

    test('taken over for somebody away', () {
      final note = write([
        _turn('Bins'),
        _turn('Floors', handedFrom: 'ana', awayFor: 2),
        _turn('Oven', handedFrom: 'ana', awayFor: 2),
      ], gone: const {
        'ana'
      });
      expect(read(note), [
        'You’ve got Bins today.',
        'Ana’s away till Friday, so Floors and Oven are with you.',
      ]);
      final far = write([_turn('Floors', handedFrom: 'ana', awayFor: 20)]);
      expect(read(far).first,
          'Ana’s away till Mar\u{A0}31, so Floors is with you.');
    });
  });

  group('on it now', () {
    test('from the first tick until nothing was ticked for half an hour', () {
      ChoreTurn bathroom(int minutes) => _turn('Bathroom',
          who: 'ana', parts: [('ana', minutes), (null, 0), (null, 0)]);
      expect(read(write([bathroom(3)])).last, 'Ana’s on Bathroom now.');
      expect(read(write([bathroom(29)])).last, 'Ana’s on Bathroom now.');
      expect(read(write([bathroom(31)])).last, 'Ana’s got Bathroom.');
      // The note writes itself anew when she has stopped, not before.
      expect(nextNoteChange([bathroom(10)], _couple, _now),
          _now.add(const Duration(minutes: 20)));
      expect(nextNoteChange([_turn('Bins')], _couple, _now),
          DateTime(2026, 3, 12, 0, 0, 1));
    });

    test('whoever ticked last, also on somebody else’s; never the reader', () {
      final helped = _turn('Bathroom',
          who: 'me', parts: const [('ana', 2), ('me', 9), (null, 0)]);
      expect(read(write([helped])), [
        'Nothing for you today.',
        'Ana’s on Bathroom now.',
      ]);
      final mine = _turn('Bathroom',
          who: 'me', parts: const [('ana', 9), ('me', 2), (null, 0)]);
      expect(read(write([mine])).first, 'You’ve got Bathroom today.');
    });
  });

  group('many people', () {
    final house = _people(['me', 'ana', 'ben', 'jonas', 'mia', 'lea']);
    final turns = [
      _turn('Bins'),
      _turn('Floors', who: 'ana'),
      _turn('Oven', who: 'ben'),
      _turn('Dishes', due: 1, did: const [('mia', 0, [])]),
    ];

    test('the others are told together, one at a time on request', () {
      final note = write(turns, people: house);
      expect(note.crowd, isTrue);
      expect(read(note, people: house),
          ['You’ve got Bins today.', 'Everyone else: 2 to do, 1 done.']);
      expect(note.days, {
        'me': PersonDay.toDo,
        'ana': PersonDay.toDo,
        'ben': PersonDay.toDo,
        'jonas': PersonDay.free,
        'mia': PersonDay.done,
        'lea': PersonDay.free,
      });
      expect(
          read(write(turns, people: house, about: 'mia'), people: house).last,
          'Mia did Dishes.');
      expect(
          read(write(turns, people: house, about: 'lea'), people: house).last,
          'Lea’s got nothing today.');
    });

    test('all done, and nothing at all', () {
      expect(
          read(write([_turn('Bins'), turns.last], people: house), people: house)
              .last,
          'Everyone else is done.');
      expect(read(write([_turn('Bins')], people: house), people: house).last,
          'Everyone else has nothing today.');
    });
  });

  group('thanks', () {
    final thanked = [
      _turn('Bins', due: 3, did: const [
        ('me', 9, ['ana']),
        ('me', 2, ['ben', 'ana']),
      ]),
      _turn('Oven', due: 5, did: const [
        ('me', 1, ['ben']),
        ('ana', 0, ['me']),
      ]),
    ];

    test('newest first, each once, only for what the reader did', () {
      final unseen = unseenThanks(thanked, _flat, told: (_) => false);
      expect(
        [for (final t in unseen) (t.from, t.name, t.turnId)],
        [
          ('ben', 'Oven', 'oven-0'),
          ('ana', 'Bins', 'bins-1'),
          ('ben', 'Bins', 'bins-1'),
          ('ana', 'Bins', 'bins-0'),
        ],
      );
      final told = {for (final t in unseen.skip(1)) t.key};
      expect(unseenThanks(thanked, _flat, told: told.contains).single.name,
          'Oven');
    });

    test('one line of the note, whatever there is', () {
      final note = write(thanked,
          people: _flat,
          thanks: unseenThanks(thanked, _flat, told: (_) => false).first);
      expect(read(note, people: _flat).last, 'Ben says thanks for Oven');
      expect(note.paragraphs.where((p) => p.part == NotePart.thanks),
          hasLength(1));
    });
  });

  test('midnight moves what was tomorrow into the note', () {
    final bins = _turn('Bins', due: 1);
    expect(read(write([bins])), ['Nothing to do today.']);
    final next = DateTime(2026, 3, 12, 0, 0, 1);
    final later = ChoreTurn.of(bins.current, me: 'me', now: next);
    expect(read(write([later], now: next)).first, 'You’ve got Bins today.');
  });

  group('in five languages', () {
    test('a name is never touched, whatever it holds', () {
      const odd = [
        'Dad’s shed',
        'Bins, paper & glass.',
        'Wipe "the" {hob}',
        'Les fenêtres',
        'Jonas’ Fenster',
      ];
      for (final code in l10n.keys) {
        final note = write([for (final n in odd) _turn(n)]);
        final text = read(note, lang: code, whole: true).first;
        for (final name in odd) {
          expect(text, contains(name), reason: code);
        }
        final pieces = notePieces(
            l10n[code]!, note.paragraphs.first.sentences.first, _couple,
            whole: true);
        expect(pieces.whereType<NoteName>(), hasLength(odd.length));
        expect(pieces.first, isA<NoteWord>(), reason: code);
      }
    });

    test('Spanish: y becomes e before an i, not before ie', () {
      String two(String last) =>
          read(write([_turn('Aaa'), _turn(last)], people: _people(['me'])),
                  lang: 'es')
              .first;
      expect(two('Ir a por pan'), 'Hoy te toca: Aaa e Ir a por pan.');
      expect(two('Higiene'), 'Hoy te toca: Aaa e Higiene.');
      expect(two('Hielo'), 'Hoy te toca: Aaa y Hielo.');
      expect(two('Baño'), 'Hoy te toca: Aaa y Baño.');
    });

    test('every sentence there is reads as one', () {
      final chore = NoteChore(id: 'x', name: 'Bad', turn: _turn('Bad'));
      final two = [chore, const NoteChore(id: 'y', name: 'Flur')];
      for (final code in l10n.keys) {
        for (final says in NoteSays.values) {
          for (final chores in [
            [chore],
            two
          ]) {
            final text = noteSentenceText(
              l10n[code]!,
              NoteSentence(says,
                  who: 'ana',
                  chores: chores,
                  until: dateOnly(_day(3)),
                  open: 1,
                  done: 1),
              _couple,
              now: _now,
            );
            expect(text.trim(), text, reason: '$code $says');
            expect(text, isNot(contains('  ')), reason: '$code $says');
            expect(text, isNot(contains(RegExp('[{}]'))),
                reason: '$code $says');
            expect(text, matches(RegExp(r'[.?]$|Bad$|Flur$')),
                reason: '$code $says: $text');
          }
        }
      }
    });
  });
}
