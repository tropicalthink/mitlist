import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/chore_catalog.dart';
import 'package:mitlist/utils/chore_starter.dart';

void main() {
  const groupId = 'g1';
  // A Thursday.
  final today = DateTime(2026, 12, 10);

  test('the chosen chores come back in the household language, filed by room',
      () {
    final plan = ChoreStarter.build(
      groupId: groupId,
      chosen: ['bins', 'bathroom', 'vacuum'],
      lang: 'de',
      existingZones: const [],
      today: today,
    );

    expect(plan.chores.map((c) => c.name),
        ['Müll rausbringen', 'Bad putzen', 'Staubsaugen']);
    expect(plan.chores.map((c) => c.category), ['Küche', 'Bad', 'Wohnzimmer']);
    expect(plan.zones, ['Küche', 'Bad', 'Wohnzimmer']);
    for (final chore in plan.chores) {
      expect(chore.groupId, groupId);
      expect(chore.frequency, isNot('none'), reason: chore.name);
      // Everyone takes turns.
      expect(chore.assignmentConfig, isEmpty);
      expect(chore.assignmentType, 'round-robin');
    }
  });

  test('a zone the household already has for a room is used, not a copy', () {
    final plan = ChoreStarter.build(
      groupId: groupId,
      chosen: ['dishes', 'bins'],
      lang: 'en',
      existingZones: const ['Küche', 'Garage'],
      today: today,
    );

    expect(plan.chores.map((c) => c.category), ['Küche', 'Küche']);
    expect(plan.zones, ['Küche', 'Garage']);
  });

  test('weekly chores are spread over the coming week, from tomorrow', () {
    final plan = ChoreStarter.build(
      groupId: groupId,
      chosen: const [
        ...ChoreStarter.preselected,
        'mop',
        'laundry',
        'towels',
        'recycling',
      ],
      lang: 'en',
      existingZones: const [],
      today: today,
    );
    final weekly = plan.chores.where((c) => c.frequency == 'weekly').toList();
    final days = [for (final c in weekly) ...c.periodConfig];

    expect(weekly.length, greaterThan(3));
    expect(days.first, 'friday');
    // No day carries two before every day carries one.
    expect(days.take(7).toSet().length, days.take(7).length);
  });

  test('rhythms come from the table: dishes daily, sheets every 2 weeks', () {
    final plan = ChoreStarter.build(
      groupId: groupId,
      chosen: ['dishes', 'sheets', 'oven'],
      lang: 'en',
      existingZones: const [],
      today: today,
    );
    final byName = {for (final c in plan.chores) c.name: c};

    expect(byName['Do the dishes']!.frequency, 'daily');
    expect(byName['Change the bed sheets']!.frequency, 'weekly');
    expect(byName['Change the bed sheets']!.periodInterval, 2);
    expect(byName['Clean the oven']!.frequency, 'monthly');
  });

  test('starter chores the household has are recognised in any language', () {
    expect(
      ChoreStarter.alreadyThere(['Müll rausbringen', 'Call the landlord']),
      {'bins'},
    );
  });

  test('every room offers chores with a name in every app language', () {
    for (final room in ChoreStarter.rooms) {
      final kinds = ChoreStarter.kindsIn(room);
      expect(kinds, isNotEmpty, reason: room.name);
      for (final kind in kinds) {
        for (final lang in ChoreCatalog.languages) {
          expect(kind.names[lang], isNotNull, reason: '${kind.id} $lang');
          // What a starter chore is called is read back as that chore.
          expect(ChoreCatalog.guess(kind.names[lang]!)?.kind?.id, kind.id,
              reason: '${kind.id} $lang "${kind.names[lang]}"');
        }
      }
    }
  });
}
