import 'dart:math';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/cleaning_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/utils/calendar_days.dart';
import 'package:mitlist/utils/chore_note.dart';
import 'package:mitlist/utils/chore_turn.dart';
import 'package:mitlist/utils/chore_words.dart';

// What the note says of a cleaning plan (plans/076), on a Wednesday afternoon
// in a week that began on Monday.
final _now = DateTime(2026, 3, 11, 15);
final _monday = DateTime(2026, 3, 9);

const _names = {
  'me': 'Bo Meyer',
  'ana': 'Ana Silva',
  'ben': 'Ben Okoro',
  'jonas': 'Jonas Weber',
  'mia': 'Mia Rossi',
  'lea': 'Lea Brandt',
  'tom': 'Tom Adler',
};

ChorePeople _people(List<String> ids) => ChorePeople.of([
      for (final id in ids)
        GroupMemberProfile(
            userId: id, displayName: _names[id] ?? id, role: 'member'),
    ], me: 'me');

/// An area: its name, who has it, who did it how many days ago, for whom it
/// is covered until when, and its parts by who ticked them.
typedef _Area = (
  String name,
  List<String> who, {
  (String, int)? done,
  (String, DateTime)? covers,
  List<String?> parts,
});

/// A chore: its name, whose, in how many days, and who did it today.
typedef _Chore = (String name, String? who, int due, {String? done});

Chore _chore(String name, {String? plan, String? who = 'x'}) => Chore(
      id: name.toLowerCase(),
      groupId: 'g1',
      name: name,
      rotationType: 'sequential',
      assignmentType: who == null ? 'no-assignment' : 'round-robin',
      assignmentConfig: const [],
      frequency: 'weekly',
      isActive: true,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      cleaningPlanId: plan,
    );

List<ChoreTurn> _home(
  List<String> people,
  List<_Area> areas, {
  List<_Chore> chores = const [],
  int weeks = 1,
  DateTime? on,
  DateTime? swaps,
}) {
  final plan = CleaningPlan(
    id: 'plan',
    groupId: 'g1',
    everyWeeks: weeks,
    people: people,
    weekOn: on ?? _monday,
    swapsOn: swaps ?? addDays(on ?? _monday, 7 * weeks),
    areas: [for (final a in areas) CleaningArea(id: a.$1.toLowerCase())],
  );
  return [
    for (final a in areas)
      ChoreTurn.of(
        CurrentChore(
          chore: _chore(a.$1, plan: 'plan'),
          pendingAssignment: a.done != null || a.$2.isEmpty
              ? null
              : ChoreAssignment(
                  id: 'a-${a.$1}',
                  choreId: a.$1.toLowerCase(),
                  userId: a.$2.first,
                  sharedWith: a.$2.sublist(1),
                  status: 'pending',
                  dueDate: addDays(plan.swapsOn, -1),
                  assignedAt: plan.weekOn,
                  completedAt: null,
                  weekOn: plan.weekOn,
                  handedFrom: a.covers?.$1,
                  handedReason: a.covers == null ? null : 'away',
                  awayEndsOn: a.covers?.$2,
                ),
          lastAssignment: switch (a.done) {
            (final by, final ago) => ChoreAssignment(
                id: 'a-${a.$1}',
                choreId: a.$1.toLowerCase(),
                userId: a.$2.first,
                sharedWith: a.$2.sublist(1),
                status: 'completed',
                dueDate: addDays(plan.swapsOn, -1),
                assignedAt: plan.weekOn,
                completedAt: addDays(_now, -ago),
                completedBy: by,
                weekOn: plan.weekOn,
              ),
            null => null,
          },
          marks: [
            if (a.done case (final by, final ago)?)
              TimeDone(by: by, on: addDays(_now, -ago), turnId: 'a-${a.$1}'),
          ],
          dueStatus: 'later',
          assignedToMe: a.$2.contains('me'),
          sharesSubtasks: true,
          subtasks: [
            for (final (i, by) in a.parts.indexed)
              ChoreSubtask(
                id: '${a.$1}-$i',
                choreId: a.$1.toLowerCase(),
                title: 'Part $i',
                position: i,
                completed: by != null,
                tickedBy: by,
                tickedAt: by == null
                    ? null
                    : _now.subtract(const Duration(minutes: 5)),
              ),
          ],
        ),
        me: 'me',
        now: _now,
        plan: plan,
      ),
    for (final c in chores)
      ChoreTurn.of(
        CurrentChore(
          chore: _chore(c.$1, who: c.$2),
          pendingAssignment: ChoreAssignment(
            id: 'c-${c.$1}',
            choreId: c.$1.toLowerCase(),
            userId: c.$2 ?? '',
            status: 'pending',
            dueDate: addDays(_now, c.done != null ? 7 : c.$3)
                .add(const Duration(hours: 20)),
            assignedAt: _monday,
            completedAt: null,
          ),
          marks: [
            if (c.done case final by?)
              TimeDone(by: by, on: addDays(_now, 0), turnId: 'd-${c.$1}'),
          ],
          dueStatus: 'due_today',
          assignedToMe: c.$2 == 'me',
        ),
        me: 'me',
        now: _now,
      ),
  ];
}

_Area _a(String name, List<String> who,
        {(String, int)? done,
        (String, DateTime)? covers,
        List<String?> parts = const []}) =>
    (name, who, done: done, covers: covers, parts: parts);

void main() {
  late Map<String, AppLocalizations> l10n;

  setUpAll(() async {
    await initializeDateFormatting();
    l10n = {
      for (final lang in ['en', 'de', 'fr', 'es', 'nl'])
        lang: await AppLocalizations.delegate.load(Locale(lang)),
    };
  });

  List<String> read(List<ChoreTurn> turns, ChorePeople people,
      {String lang = 'en', Set<String> gone = const {}, String? about}) {
    final note = writeChoreNote(
        turns: turns, people: people, now: _now, gone: gone, about: about);
    return [
      for (final p in note.paragraphs)
        [
          for (final s in p.sentences)
            noteSentenceText(l10n[lang]!, s, people, now: _now),
        ].join(' '),
    ];
  }

  final couple = _people(['me', 'ana']);
  final flat = _people(['me', 'ana', 'jonas']);

  group('the reader', () {
    test('today’s chores come first, then the area', () {
      expect(
        read(
          _home([
            'me',
            'ana'
          ], [
            _a('Kitchen', ['me']),
            _a('Bathroom', ['ana']),
          ], chores: [
            ('Bins', 'me', 0, done: null),
          ]),
          couple,
        ),
        [
          'You’ve got Bins today. This week it’s Kitchen.',
          'Ana’s got Bathroom.',
        ],
      );
    });

    test('nothing today: only the area', () {
      expect(
        read(
                _home([
                  'me',
                  'ana'
                ], [
                  _a('Kitchen', ['me'])
                ]),
                couple)
            .first,
        'You’ve got Kitchen this week.',
      );
    });

    test('with the area left it is never “just” nor all done', () {
      final areas = [
        _a('Kitchen', ['me'])
      ];
      expect(
        read(
          _home(['me', 'ana'], areas,
              chores: [
                ('Bins', 'me', 0, done: null),
                ('Dishes', 'ana', 7, done: 'me'),
              ]),
          couple,
        ).first,
        'You’ve still got Bins. This week it’s Kitchen.',
      );
      expect(
        read(
          _home(['me', 'ana'], areas,
              chores: [
                ('Dishes', 'ana', 7, done: 'me'),
              ]),
          couple,
        ).first,
        'That’s you done for today. This week it’s Kitchen.',
      );
    });

    test('one of two areas done leaves the other', () {
      expect(
        read(
          _home([
            'me',
            'ana'
          ], [
            _a('Kitchen', ['me'], done: ('me', 0)),
            _a('Hall', ['me']),
          ]),
          couple,
        ).first,
        'You’ve got Hall this week.',
      );
    });

    test('the week is done only when nothing else comes before it ends', () {
      final areas = [
        _a('Kitchen', ['me'], done: ('me', 1)),
        _a('Bathroom', ['ana']),
      ];
      expect(read(_home(['me', 'ana'], areas), couple).first,
          'That’s your week done.');
      expect(
        read(
          _home(['me', 'ana'], areas, chores: [('Bins', 'me', 0, done: null)]),
          couple,
        ).first,
        'You’ve got Bins today.',
      );
      expect(
        read(
          _home(['me', 'ana'], areas, chores: [('Bins', 'me', 1, done: null)]),
          couple,
        ).first,
        'Nothing for you today.',
      );
      expect(
        read(
          _home(['me', 'ana'], areas, chores: [('Bins', 'me', 6, done: null)]),
          couple,
        ).first,
        'That’s your week done.',
      );
    });

    test('a week off, and beside a chore of the week it is not said', () {
      final areas = [
        _a('Kitchen', ['ana']),
        _a('Bathroom', ['jonas']),
      ];
      final all = ['me', 'ana', 'jonas'];
      expect(read(_home(all, areas), flat).first, 'You’ve got the week off.');
      expect(
        read(_home(all, areas, chores: [('Bins', 'me', 2, done: null)]), flat)
            .first,
        'Nothing for you today.',
      );
      expect(
        read(
          _home(all, areas, chores: [('Bins', 'ana', 7, done: 'me')]),
          flat,
        ).first,
        'That’s you done for today.',
      );
      // Not in the plan at all.
      expect(read(_home(['ana', 'jonas'], areas), flat).first,
          'Nothing for you today.');
    });

    test('an area taken over from somebody away', () {
      final friday = DateTime(2026, 3, 13);
      expect(
        read(
          _home([
            'me',
            'ana',
            'jonas'
          ], [
            _a('Kitchen', ['me']),
            _a('Bathroom', ['me'], covers: ('ana', friday)),
            _a('Hall', ['jonas']),
          ]),
          flat,
          gone: {'ana'},
        ),
        [
          'You’ve got Kitchen this week.',
          'Ana’s away till Friday, so Bathroom is with you.',
          'Jonas’s got Hall.',
        ],
      );
    });

    test('a swap every four weeks, and a longer first week, say until when',
        () {
      final areas = [
        _a('Kitchen', ['me']),
        _a('Bathroom', ['ana']),
      ];
      expect(
        read(_home(['me', 'ana', 'jonas'], areas, weeks: 4), flat),
        [
          'You’ve got Kitchen until April\u{A0}5.',
          'Ana’s got Bathroom. Jonas’s off until April\u{A0}5.',
        ],
      );
      expect(
        read(
          _home(['me', 'ana'], areas,
              on: DateTime(2026, 3, 7), swaps: DateTime(2026, 3, 16)),
          couple,
        ).first,
        'You’ve got Kitchen until Sunday.',
      );
    });
  });

  group('the others', () {
    test('who is off, in one breath; nobody who is away', () {
      final areas = [
        _a('Kitchen', ['me'])
      ];
      final people = _people(['me', 'ana', 'jonas', 'mia']);
      final all = ['me', 'ana', 'jonas', 'mia'];
      expect(read(_home(all, areas), people).last,
          'Ana, Jonas and Mia have got the week off.');
      expect(read(_home(all, areas), people, gone: {'mia'}).last,
          'Ana and Jonas have got the week off.');
      expect(
        read(
          _home(all, areas, chores: [
            ('Bins', 'ana', 0, done: null),
            ('Dishes', 'me', 7, done: 'jonas'),
          ]),
          people,
        ).last,
        'Ana’s got Bins. Jonas did Dishes. Mia’s got the week off.',
      );
    });

    test('one that two share is with both, and on it now is not said twice',
        () {
      final areas = [
        _a('Kitchen', ['me', 'ana'], parts: ['ana', null]),
      ];
      expect(
        read(_home(['me', 'ana', 'jonas'], areas), flat),
        [
          'You’ve got Kitchen this week.',
          'Ana’s on Kitchen now. Jonas’s got the week off.',
        ],
      );
    });

    test('a big household is summed up, areas and all', () {
      final all = ['me', 'ana', 'ben', 'jonas', 'mia', 'lea', 'tom'];
      final turns = _home(all, [
        _a('Kitchen', ['me']),
        _a('Bathroom', ['ana'], done: ('ana', 1)),
        _a('Hall', ['ben']),
        _a('Stairs', ['jonas']),
      ], chores: [
        ('Bins', 'ben', 0, done: null),
        ('Dishes', 'me', 7, done: 'mia'),
      ]);
      final people = _people(all);
      expect(read(turns, people),
          ['You’ve got Kitchen this week.', 'Everyone else: 3 to do, 2 done.']);
      expect(
          read(turns, people, about: 'ben').last, 'Ben’s got Bins and Hall.');
      expect(read(turns, people, about: 'ana').last, 'Ana did Bathroom.');
      expect(read(turns, people, about: 'lea').last, 'Lea’s got the week off.');
      final note = writeChoreNote(turns: turns, people: people, now: _now);
      expect(note.days, {
        'me': PersonDay.toDo,
        'ana': PersonDay.done,
        'ben': PersonDay.toDo,
        'jonas': PersonDay.toDo,
        'mia': PersonDay.done,
        'lea': PersonDay.free,
        'tom': PersonDay.free,
      });
    });

    test('one nobody has yet is not spoken of', () {
      expect(
        read(
          _home([
            'me',
            'ana'
          ], [
            _a('Kitchen', ['me']),
            _a('Bathroom', ['ana']),
            _a('Garden', []),
          ]),
          couple,
        ),
        ['You’ve got Kitchen this week.', 'Ana’s got Bathroom.'],
      );
    });
  });

  test('the note says something new the moment the week swaps', () {
    final turns = _home([
      'me',
      'ana'
    ], [
      _a('Kitchen', ['me'])
    ]);
    final plan = turns.first.area!.plan!
        .copyWith(swapsAt: _now.add(const Duration(hours: 2)));
    expect(
      nextNoteChange([
        ChoreTurn.of(turns.first.current, me: 'me', now: _now, plan: plan),
      ], couple, _now),
      _now.add(const Duration(hours: 2, seconds: 1)),
    );
  });

  test('no two sentences ever contradict each other', () {
    const about = {
      NoteSays.finished,
      NoteSays.nothing,
      NoteSays.weekDone,
      NoteSays.weekOff,
      NoteSays.calm,
    };
    final r = Random(76);
    for (var round = 0; round < 4000; round++) {
      final all = ['me', 'ana', 'ben', 'jonas', 'mia', 'lea', 'tom']
          .sublist(0, 2 + r.nextInt(6));
      final inPlan = [
        for (final id in all)
          if (r.nextInt(8) > 0) id,
      ];
      String one() => all[r.nextInt(all.length)];
      final turns = _home(
          inPlan,
          [
            for (var i = 0; i < r.nextInt(6); i++)
              _a(
                'Area$i',
                {if (r.nextInt(9) > 0) one(), if (r.nextInt(6) == 0) one()}
                    .toList(),
              ),
          ].map((a) {
            if (a.$2.isEmpty) return a;
            return switch (r.nextInt(5)) {
              0 => _a(a.$1, a.$2, done: (one(), r.nextInt(3))),
              1 => _a(a.$1, a.$2, parts: [one(), null]),
              2 => _a(a.$1, a.$2, covers: (one(), DateTime(2026, 3, 12))),
              _ => a,
            };
          }).toList(),
          chores: [
            for (var i = 0; i < r.nextInt(4); i++)
              (
                'Chore$i',
                r.nextInt(6) == 0 ? null : one(),
                r.nextInt(9) - 1,
                done: r.nextInt(4) == 0 ? one() : null,
              ),
          ]);
      if (turns.isEmpty) continue;
      final people = _people(all);
      final note = writeChoreNote(turns: turns, people: people, now: _now);
      final sentences = note.paragraphs.expand((p) => p.sentences).toList();
      final says = sentences.map((s) => s.says).toList();
      final text = [
        for (final s in sentences)
          noteSentenceText(l10n['en']!, s, people, now: _now),
      ].join(' ');

      // At most one sentence says that the reader has nothing (more), and
      // then nothing of theirs is named: only their day may be done while
      // their week is not.
      final none = says.where(about.contains).toList();
      expect(none.length, lessThanOrEqualTo(1), reason: text);
      const open = {
        NoteSays.mine,
        NoteSays.still,
        NoteSays.just,
        NoteSays.weekMine,
        NoteSays.away,
      };
      if (none.isNotEmpty) {
        expect(says.any(open.contains), isFalse, reason: text);
        if (says.contains(NoteSays.week)) {
          expect(none.single, NoteSays.finished, reason: text);
        }
      }
      if (says.contains(NoteSays.just)) {
        expect(says, isNot(contains(NoteSays.week)), reason: text);
      }
      // Somebody who is off has nothing else said of them.
      final off = {
        for (final s in sentences)
          if (s.says == NoteSays.off) ...s.people,
      };
      for (final s in sentences) {
        if (s.says != NoteSays.off && s.says != NoteSays.thanks) {
          expect(off, isNot(contains(s.who)), reason: text);
        }
      }
      // What is the reader's is named once.
      final mine = [
        for (final s in sentences)
          if (s.who == null || s.says == NoteSays.away)
            for (final c in s.chores)
              if (c.holder == 'me') c.id,
      ];
      expect(mine.toSet().length, mine.length, reason: text);
    }
  });

  test('every sentence of the plan in five languages', () {
    final turns = _home([
      'me',
      'ana',
      'jonas'
    ], [
      _a('Kitchen', ['me']),
      _a('Bathroom', ['ana']),
    ]);
    final long = _home([
      'me',
      'ana',
      'jonas'
    ], [
      _a('Kitchen', ['me']),
      _a('Bathroom', ['ana']),
    ], weeks: 4);
    expect(
      {for (final l in l10n.keys) l: read(turns, flat, lang: l).join(' ')},
      {
        'en': 'You’ve got Kitchen this week. Ana’s got Bathroom. '
            'Jonas’s got the week off.',
        'de': 'Diese Woche bist du dran: Kitchen. Ana ist dran: Bathroom. '
            'Jonas hat diese Woche frei.',
        'fr': 'Pour toi cette semaine : Kitchen. Pour Ana : Bathroom. '
            'Jonas est de repos cette semaine.',
        'es': 'Esta semana te toca: Kitchen. A Ana le toca: Bathroom. '
            'Jonas descansa esta semana.',
        'nl': 'Deze week voor jou: Kitchen. Voor Ana: Bathroom. '
            'Jonas is deze week vrij.',
      },
    );
    expect(
      {for (final l in l10n.keys) l: read(long, flat, lang: l).join(' ')},
      {
        'en': 'You’ve got Kitchen until April\u{A0}5. Ana’s got Bathroom. '
            'Jonas’s off until April\u{A0}5.',
        'de':
            'Bis 5.\u{A0}April bist du dran: Kitchen. Ana ist dran: Bathroom. '
                'Jonas hat bis 5.\u{A0}April frei.',
        'fr': 'Pour toi jusqu’au 5\u{A0}avril : Kitchen. Pour Ana : Bathroom. '
            'Jonas est de repos jusqu’au 5\u{A0}avril.',
        'es':
            'Hasta el 5\u{A0}de abril te toca: Kitchen. A Ana le toca: Bathroom. '
                'Jonas descansa hasta el 5\u{A0}de abril.',
        'nl': 'Tot en met 5\u{A0}april voor jou: Kitchen. Voor Ana: Bathroom. '
            'Jonas is vrij tot en met 5\u{A0}april.',
      },
    );
  });
}
