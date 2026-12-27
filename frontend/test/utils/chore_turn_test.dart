import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/utils/chore_day.dart';
import 'package:mitlist/utils/chore_turn.dart';
import 'package:mitlist/utils/chore_words.dart';

// Whose turn it is, where it stands and what the line under it says: a
// Wednesday evening in a household of three.
final _now = DateTime(2026, 3, 11, 19);
DateTime _day(int days, [int hour = 12]) =>
    DateTime(_now.year, _now.month, _now.day + days, hour);

CurrentChore _chore({
  String id = 'c1',
  String name = 'Bathroom',
  String? who = 'me',
  int? due = 0,
  List<(String, int)>? did = const [],
  String frequency = 'weekly',
  int interval = 1,
  List<String> days = const [],
  List<String> people = const ['me', 'ana', 'ben'],
  String? type,
  String? next = 'ana',
  int? effort,
  bool active = true,
  String status = 'pending',
  String? doneBy,
  String? handedFrom,
  String? handedReason,
}) =>
    CurrentChore(
      chore: Chore(
        id: id,
        groupId: 'g1',
        name: name,
        rotationType: 'sequential',
        assignmentType: type ?? (who == null ? 'no-assignment' : 'round-robin'),
        assignmentConfig: people,
        frequency: frequency,
        periodInterval: interval,
        periodConfig: days,
        effort: effort,
        isActive: active,
        createdAt: _day(-60),
        updatedAt: _day(-60),
      ),
      pendingAssignment: due == null
          ? null
          : ChoreAssignment(
              id: 'a-$id',
              choreId: id,
              userId: who ?? '',
              status: status,
              dueDate: _day(due),
              assignedAt: _day(due - 7),
              completedAt: status == 'completed' ? _now : null,
              completedBy: status == 'completed' ? doneBy ?? '' : null,
              handedFrom: handedFrom,
              handedReason: handedReason,
            ),
      dueStatus: 'due_soon',
      assignedToMe: who == 'me',
      nextAssigneeUserId: next,
      marks: did == null
          ? null
          : [
              for (final (by, ago) in did)
                TimeDone(by: by, on: dateOnly(_day(-ago)))
            ],
    );

ChoreTurn _turn(CurrentChore c) => ChoreTurn.of(c, me: 'me', now: _now);

ChorePeople _people([List<String> living = const ['me', 'ana', 'ben']]) =>
    ChorePeople(
      me: 'me',
      fullNames: const {'me': 'Max', 'ana': 'Ana Silva', 'ben': 'Ben'},
      living: living,
    );

void main() {
  late AppLocalizations en;
  setUpAll(() async {
    await initializeDateFormatting();
    en = lookupAppLocalizations(const Locale('en'));
  });

  group('where a turn stands', () {
    ChorePlace place(CurrentChore c) => _turn(c).place;

    test('mine once its day has come, nobody in particular\'s when free', () {
      expect(place(_chore()), ChorePlace.yours);
      expect(place(_chore(due: 1)), ChorePlace.coming);
      expect(place(_chore(who: 'ana')), ChorePlace.coming);
      expect(place(_chore(who: null)), ChorePlace.anyone);
      expect(place(_chore(who: null, due: 2)), ChorePlace.coming);
      expect(place(_chore(due: 8)), ChorePlace.later);
      expect(place(_chore(active: false)), ChorePlace.putAway);
      expect(place(_chore(frequency: 'adaptive', due: null)), ChorePlace.later);
    });

    test('a turn waits once round, then it is whoever gets to it', () {
      expect(place(_chore(due: -7)), ChorePlace.yours);
      expect(place(_chore(due: -8)), ChorePlace.anyone);
      expect(place(_chore(who: 'ana', due: -7)), ChorePlace.coming);
      expect(place(_chore(who: 'ana', due: -8)), ChorePlace.anyone);
      // A daily one is not the house's after a day away.
      expect(place(_chore(frequency: 'daily', due: -3)), ChorePlace.yours);
      expect(place(_chore(frequency: 'daily', due: -4)), ChorePlace.anyone);
      // Nor does a yearly one stay on somebody for a year.
      expect(place(_chore(frequency: 'yearly', due: -15)), ChorePlace.anyone);
    });
  });

  group('done here, before the server says so', () {
    test('it is the next person\'s, a round on', () {
      final done = _turn(_chore(status: 'completed'));
      expect(done.holder, 'ana');
      expect(done.mine, isFalse);
      expect(done.ahead, 7);
      expect((done.last!.by, done.last!.on), ('me', dateOnly(_now)));
    });

    test('covering a housemate is not a turn on top of one\'s own', () {
      // Ana's turn, and mine would come next: hers comes in its place.
      final done = _turn(_chore(who: 'ana', next: 'me', status: 'completed'));
      expect(done.holder, 'ana');
      expect(done.mine, isFalse);
      // Ben next: he has not done it, so his stays.
      final other = _turn(_chore(who: 'ana', next: 'ben', status: 'completed'));
      expect(other.holder, 'ben');
    });

    test('done by a housemate, their stroke is the last one', () {
      final done = _turn(doneNow(_chore(), by: 'ben', now: _now));
      expect(done.last?.by, 'ben');
    });

    test('a chore of one person comes back to them', () {
      final done =
          _turn(_chore(people: const ['me'], next: null, status: 'completed'));
      expect(done.mine, isTrue);
      expect(done.place, ChorePlace.coming);
    });

    test('a one-off is over', () {
      final done = _turn(_chore(frequency: 'none', status: 'completed'));
      expect(done.over, isTrue);
      expect(choreLastWords(en, done.last, _people(), now: _now),
          'You did it today');
    });
  });

  test('who did it last, never how late it is', () {
    String words(CurrentChore c) =>
        choreLastWords(en, _turn(c).last, _people(), now: _now);
    expect(words(_chore(due: -5, did: const [('ana', 12)])),
        'Ana did it 12 days ago');
    expect(
        words(_chore(due: -5, did: const [('me', 1)])), 'You did it yesterday');
    expect(words(_chore(due: -90, did: const [('ana', 97)])),
        'Ana did it a while ago');
    expect(words(_chore(due: -5)), 'Not done yet');
  });

  test('a turn says why it is whose it is', () {
    String? why(CurrentChore c) => choreWhyWords(en, _turn(c), _people());
    // Going round, or always one person's: the plan says that itself.
    expect(why(_chore(did: const [('ana', 7)])), isNull);
    expect(why(_chore(who: 'ana', people: const ['ana'])), isNull);
    expect(why(_chore(type: 'who-least-did-first')), en.choreWhyLeastYou);
    expect(why(_chore(handedFrom: 'ana', handedReason: 'taken')),
        en.choreWhyTakenYou('Ana'));
    expect(why(_chore(who: 'ben', handedFrom: 'me', handedReason: 'given')),
        en.choreWhyGivenAway('Ben'));
    expect(why(_chore(who: null)), en.choreWhyNobody);
    // Waited longer than a round: that is the reason, not whose turn it was.
    expect(why(_chore(due: -10)), en.choreWhyWaiting);
  });

  group('starting again', () {
    test('counts what waited three days, the reader\'s and anyone\'s', () {
      final waiting = waitedAWhile([
        _turn(_chore(id: 'mine', due: -4)),
        _turn(_chore(id: 'yesterday', due: -1)),
        _turn(_chore(id: 'hers', who: 'ana', due: -4)),
        _turn(_chore(id: 'house', who: 'ana', due: -20)),
      ]);
      expect([for (final t in waiting) t.id], ['house', 'mine']);
    });

    test('spreads them over the week, a little each day', () {
      final waiting = [
        for (final (i, effort) in const [2, 2, 1, 3, 2].indexed)
          (chore: _chore(id: 'c$i', effort: effort).chore, due: _day(-20 + i)),
        (
          chore: _chore(id: 'dishes', frequency: 'daily', effort: 1).chore,
          due: _day(-5)
        ),
      ];
      final days = spreadFromToday(waiting, _now);
      final perDay = <int, int>{};
      for (final w in waiting) {
        final day =
            dateOnly(days[w.chore.id]!).difference(dateOnly(_now)).inDays;
        expect(day, inInclusiveRange(0, 6));
        perDay[day] = (perDay[day] ?? 0) + w.chore.effort!;
      }
      expect(dateOnly(days['dishes']!), dateOnly(_now),
          reason: 'what comes round fastest is first');
      expect(perDay.values, everyElement(lessThanOrEqualTo(3)));
    });

    test('the bins stay on the day they are fetched', () {
      final bins = _chore(id: 'bins', name: 'Take out the bins', days: const [
        'friday',
      ]).chore;
      final days = spreadFromToday([(chore: bins, due: _day(-12))], _now);
      expect(days['bins']!.weekday, DateTime.friday);
    });
  });

  test('a new weekly chore goes on the day with the least on it', () {
    final chores = [
      _chore(id: 'a', days: const ['thursday']).chore,
      _chore(id: 'b', days: const ['friday'], effort: 3).chore,
      _chore(id: 'c', days: const ['saturday'], active: false).chore,
    ];
    // Tomorrow is Thursday; the put-away one on Saturday does not count.
    expect(lightestWeekday(const [], _now), 'thursday');
    expect(lightestWeekday(chores, _now), 'saturday');
  });

  test('an older server without the days still says who did it last', () {
    final c = CurrentChore(
      chore: _chore().chore,
      lastAssignment: ChoreAssignment(
        id: 'l',
        choreId: 'c1',
        userId: 'ana',
        status: 'completed',
        dueDate: _day(-8),
        assignedAt: _day(-15),
        completedAt: _day(-8),
        completedBy: 'ben',
      ),
      dueStatus: 'due_today',
      assignedToMe: true,
    );
    final last = choreLastDone(c, me: 'me')!;
    expect((last.by, last.on), ('ben', dateOnly(_day(-8))));
  });

  group('who a new chore starts with', () {
    // As the server decides it (lightestStart in chore_service.go).
    String? who(List<CurrentChore> rows, {List<MemberAway> away = const []}) =>
        whoStarts(rows, order: ['me', 'ana', 'ben'], due: _day(2), away: away);
    MemberAway gone(String id, int from, int to) => MemberAway(
          userId: id,
          startsOn: dateOnly(_day(from)),
          endsOn: dateOnly(_day(to)),
        );

    test('is whoever has the least on, by its effort', () {
      expect(who([]), 'me');
      expect(who([_chore()]), 'ana');
      expect(who([_chore(), _chore(id: 'c2', who: 'ana')]), 'ben');
      expect(
          who([
            _chore(effort: 3),
            _chore(id: 'c2', who: 'ana'),
            _chore(id: 'c3', who: 'ben'),
          ]),
          'ana');
    });

    test('is nobody who is away on its first day', () {
      expect(who([], away: [gone('me', 1, 3)]), 'ana');
      expect(who([], away: [gone('me', 3, 9)]), 'me');
      expect(
          who([], away: [
            for (final id in ['me', 'ana', 'ben']) gone(id, 0, 9)
          ]),
          'me');
    });
  });
}
