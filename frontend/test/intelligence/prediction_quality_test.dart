@Timeout(Duration(minutes: 20))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/restock_model.dart';

import 'fast_replay.dart';
import 'household_replay.dart';
import 'household_sim.dart';

/// How good the running-low row and the next items are, on made-up
/// households (household_sim.dart says what they rest on). These floors only
/// go up; the ceilings only go down.
///
/// Measured on 36 household-years each, through the app's own database, on
/// the households the numbers were tuned on and on others:
///
/// |                              | before      | now         |
/// | right, of the three shown    | 63.2 / 63.2 | 68.0 / 67.4 |
/// | right, or needed a shop later| 83.7 / 83.4 | 89.7 / 89.2 |
/// | needed things offered        | 37.4 / 37.7 | 40.4 / 40.6 |
/// | days a dropped habit lingers | 37.1 / 40.0 | 4.2 / 3.1   |
/// | right, of three next items   | 44.8 / 45.1 | 49.9 / 49.6 |
/// | days to the first right offer| 10 / 11     | 26 / 26     |
///
/// Knowing how fast each household really uses a thing would not get far past
/// 70: when a pack runs out varies too much.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final shelfOf = {
    for (final item
        in (jsonDecode(File('assets/grocery/seed.json').readAsStringSync())
            as Map<String, dynamic>)['items'] as List)
      (item as Map)['id'] as String: item['category'] as String,
  };

  for (final (name, seeds, floor) in [
    ('tuned on', [1, 2, 3, 4, 5, 6], (right: 0.675, found: 0.40, next: 0.50)),
    (
      'never tuned on',
      [101, 102, 103, 104, 105, 106],
      (right: 0.665, found: 0.39, next: 0.50),
    ),
  ]) {
    test('72 household-years it was $name', () {
      final score = FastScore();
      for (final profile in simProfiles) {
        for (final seed in seeds) {
          fastReplay(
              SimHousehold.make(profile, seed), const RestockTuning(), score,
              shelfOf: shelfOf);
        }
      }
      expect(score.precision, greaterThan(floor.right), reason: '$score');
      expect(score.recall, greaterThan(floor.found), reason: '$score');
      expect(score.nextPrecision, greaterThan(floor.next), reason: '$score');
      expect(score.lingerMean, lessThan(5), reason: '$score');
      expect(score.firstMedian, lessThan(30), reason: '$score');
    });
  }

  test('three years through the app itself, never tuned on', () async {
    final brain = SimBrain.open();
    addTearDown(brain.close);
    final score = SimScore();
    for (final profile in simProfiles) {
      if (!const {'couple', 'family', 'changed habit'}.contains(profile.name)) {
        continue;
      }
      score.add(await replayHousehold(SimHousehold.make(profile, 101), brain));
    }
    final line = score.line('held out');
    expect(score.precision, greaterThan(0.65), reason: line);
    expect(score.recall, greaterThan(0.45), reason: line);
    expect(score.nextPrecision, greaterThan(0.47), reason: line);
    expect(score.tooSoonRate, lessThan(0.05), reason: line);
    expect(score.lingerMean, lessThan(8), reason: line);
  });
}
