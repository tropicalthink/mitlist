@Timeout(Duration(minutes: 60))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/restock_model.dart';
import 'package:mitlist/services/restock_service.dart';

import 'household_replay.dart';
import 'household_sim.dart';
import 'zz_old_restock.dart' as old;

/// The whole table, for a person: every kind of household, on the seeds asked
/// for. Skipped unless asked:
///
///     SIM_SEEDS=1,2,3 flutter test test/intelligence/sim_report_test.dart
///
/// SIM_ONLY="new baby" picks one kind; SIM_TRACE=1 prints every offer;
/// SIM_FROM=0.4,0.5 compares how sure it must be to offer something.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final seeds = env['SIM_SEEDS'];
  test('report', skip: seeds == null, () async {
    final brain = SimBrain.open();
    addTearDown(brain.close);
    final only = env['SIM_ONLY'];
    final from = [
      for (final v in (env['SIM_FROM'] ?? '').split(','))
        if (double.tryParse(v) case final v?) v,
    ];
    final all = <String, SimScore>{};
    final lines = <String, List<String>>{};
    for (final profile in simProfiles) {
      if (only != null && profile.name != only) continue;
      final sums = <String, SimScore>{};
      for (final seed in seeds!.split(',').map(int.parse)) {
        final scores = await replayWith(
          SimHousehold.make(profile, seed),
          brain,
          (db, prior) => {
            if (env['SIM_OLD'] != null)
              'old': SimPredictor(
                due: (g) async => [
                  for (final o in await old.RestockService(db, prior: prior)
                      .due(groupId: g))
                    (
                      id: o.canonicalItemId,
                      since: o.daysSince,
                      every: o.intervalDays
                    ),
                ],
                next: (g, ids, names) async => [
                  for (final o in await old.RestockService(db, prior: prior)
                      .due(
                          groupId: g,
                          currentItemNames: names,
                          currentCanonicalIds: ids,
                          listContextIds: ids.toList(),
                          limit: 5))
                    (
                      id: o.canonicalItemId,
                      since: o.daysSince,
                      every: o.intervalDays
                    ),
                ],
              ),
            if (from.isEmpty)
              'now': SimPredictor.of(RestockService(db, prior: prior)),
            for (final v in from)
              '$v': SimPredictor.of(RestockService(db,
                  prior: prior, tuning: RestockTuning(offerFrom: v))),
          },
          trace: env['SIM_TRACE'] != null ? stdout.writeln : null,
        );
        for (final MapEntry(key: name, value: score) in scores.entries) {
          (sums[name] ??= SimScore()).add(score);
          (all[name] ??= SimScore()).add(score);
        }
      }
      for (final MapEntry(key: name, value: sum) in sums.entries) {
        (lines[name] ??= []).add(sum.line('$name ${profile.name}'));
      }
    }
    for (final MapEntry(key: name, value: sum) in all.entries) {
      lines[name]!.forEach(stdout.writeln);
      stdout.writeln(sum.line('$name ALL'));
    }
  });
}
