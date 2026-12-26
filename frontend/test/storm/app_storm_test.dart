// The app in a storm: several phones, each the app's own repositories,
// outbox, API client, providers and database (no screen), live made-up days
// against the real server while the network fails, the app is killed and
// housemates change the same things. Then everything goes quiet and what
// must be true is checked (life.dart, "laws").
//
// Needs Go, and a Postgres whose user may create databases:
//
//   APP_STORM=1 TEST_DATABASE_URL=postgres://... \
//     flutter test --no-pub test/storm/app_storm_test.dart
//
// The mix "old" begins on the server of an older release (World.oldRelease,
// taken from its git tag) and is updated in the middle of its lives.
//
// More lives: APP_STORM_SEEDS=1-200 (or 7,12), APP_STORM_MIX=bad,
// APP_STORM_ROUNDS=8. A failure prints its seed and mix, and the line that
// lives it again alone. APP_STORM_WORLD names the file of a server kept
// standing between runs (backend/internal/storm, TestServe),
// APP_STORM_OLD_WORLD that of one on the older release.
@Timeout(Duration(hours: 12))
library;

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mitlist/config/api_config.dart';
import 'package:mitlist/storage/app_database.dart' show AppDatabase;
import 'package:shared_preferences/shared_preferences.dart';

import 'life.dart';
import 'world.dart';

final _env = Platform.environment;

List<int> _seeds() {
  final asked = _env['APP_STORM_SEEDS'];
  if (asked == null || asked.isEmpty) return const [1, 2];
  return [
    for (final part in asked.split(','))
      if (part.contains('-'))
        for (var s = int.parse(part.split('-')[0]);
            s <= int.parse(part.split('-')[1]);
            s++)
          s
      else
        int.parse(part)
  ];
}

void main() {
  final on = _env['APP_STORM'] == '1' ||
      _env['APP_STORM_WORLD'] != null ||
      _env['APP_STORM_OLD_WORLD'] != null;
  final mixes = [
    for (final mix in Mix.values)
      if ((_env['APP_STORM_MIX'] ?? mix.name).split(',').contains(mix.name)) mix
  ];
  final rounds = int.parse(_env['APP_STORM_ROUNDS'] ?? '3');
  const skip = 'set APP_STORM=1 (needs Go and TEST_DATABASE_URL)';
  final worlds = <bool, World>{};
  Future<World> stand({required bool old}) async {
    final world = worlds[old] ??= await World.open(old: old);
    // Whatever goes past a phone's own wire still ends at this world.
    ApiConfig.setRuntimeBaseUrl(world.nodes.first);
    return world;
  }

  setUpAll(() async {
    if (!on) return;
    // The real network, not the test binding's.
    HttpOverrides.global = null;
    Logger.level = Level.off;
    // Every run of an app opens the phone's one database anew.
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    SharedPreferences.setMockInitialValues({});
  });
  tearDownAll(() async {
    for (final world in worlds.values) {
      await world.close();
    }
  });

  /// A life that lives [part]. Where the server had no time to set its
  /// household up, nothing was lived yet: it starts over, twice at most.
  Future<Life> lived(World world, int seed, Mix mix,
      Future<void> Function(Life life) part) async {
    for (var tries = 1;; tries++) {
      final life = Life(world, seed, mix, rounds: rounds);
      await part(life);
      if (!life.neverBegan || tries == 3) return life;
      life.ends();
      // ignore: avoid_print
      print('${mix.name} $seed: the server had no time for it, starts over');
      await Future<void>.delayed(const Duration(seconds: 10));
    }
  }

  test('an app opened while a housemate changes things shows them', () async {
    final life = await lived(await stand(old: false), 1, Mix.calm,
        (life) => life.opensAmidChanges());
    if (life.faults.isNotEmpty || _env['APP_STORM_STORY'] == 'all') {
      // ignore: avoid_print
      print(life.story.join('\n'));
    }
    expect(life.faults, isEmpty);
  }, skip: on && mixes.any((mix) => mix != Mix.old) ? false : skip);

  for (final mix in mixes) {
    test('a household in a storm: ${mix.name}', () async {
      final seeds = _seeds();
      final failed = <int>[];
      final watch = Stopwatch()..start();
      // On in browsers, where tabs share the database.
      AppDatabase.tabsShareDatabase = mix == Mix.tabs;
      final world = await stand(old: mix == Mix.old);
      Stream<(Life, int)> lives() async* {
        if (mix != Mix.old) {
          for (final seed in seeds) {
            final took = Stopwatch()..start();
            final life = await lived(world, seed, mix, (life) => life.live());
            yield (life, took.elapsedMilliseconds);
          }
          return;
        }
        // The server is updated once for several households, whose apps
        // stay open over it.
        for (var at = 0; at < seeds.length; at += 8) {
          await world.renew();
          final street = <Life>[];
          try {
            for (final seed in seeds.skip(at).take(8)) {
              street.add(await lived(
                  world, seed, mix, (life) => life.livesOnTheOld()));
            }
            await world.upgrade();
            for (final life in street) {
              final took = Stopwatch()..start();
              await life.upgraded();
              yield (life, took.elapsedMilliseconds);
            }
          } finally {
            for (final life in street) {
              life.ends();
            }
          }
        }
      }

      await for (final (life, took) in lives()) {
        final seed = life.seed;
        if (_env['APP_STORM_STORY'] == 'all') {
          // ignore: avoid_print
          print(life.story.join('\n'));
        }
        if (life.faults.isEmpty) {
          // ignore: avoid_print
          print('${mix.name} $seed: fine, ${life.things.length} things, '
              '$took ms');
          continue;
        }
        failed.add(seed);
        final from = _env['APP_STORM_STORY'] == 'all'
            ? 0
            : (life.story.length - 120).clamp(0, life.story.length);
        // ignore: avoid_print
        print('\n==== ${mix.name}, seed $seed ====\n'
            '${life.story.skip(from).join('\n')}\n'
            '---- what is wrong ----\n${life.faults.join('\n')}\n'
            'live it again: APP_STORM=1 APP_STORM_MIX=${mix.name} '
            'APP_STORM_SEEDS=$seed APP_STORM_ROUNDS=$rounds flutter test '
            '--no-pub test/storm/app_storm_test.dart\n');
        if (failed.length >= int.parse(_env['APP_STORM_STOP_AFTER'] ?? '3')) {
          break;
        }
      }
      // ignore: avoid_print
      print('${mix.name}: ${seeds.length} lives asked, ${failed.length} '
          'failed $failed, ${watch.elapsed.inSeconds} s');
      expect(failed, isEmpty, reason: 'seeds that failed in ${mix.name}');
    }, skip: on ? false : skip);
  }
}
