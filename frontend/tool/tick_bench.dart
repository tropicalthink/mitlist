// Plan 072, law 7: the list tick measured on a real build, not a widget
// test. Opens a 500-item list on a database in a background isolate (as
// the app's own `driftDatabase` does), ticks lines with real pointer
// events, and prints each tick's frame timings (FrameTiming) and the
// longest stretch the UI isolate was busy, then exits.
//
//   flutter build linux --profile -t tool/tick_bench.dart
//   build/linux/x64/profile/bundle/mitlist
//
// The Linux build needs libsecret-1 and libcurl headers (secure storage,
// Sentry) and a JDK with its include/ directory (the jni plugin): with no
// root, unpack the Debian -dev packages and point PKG_CONFIG_PATH,
// CMAKE_PREFIX_PATH and JAVA_HOME at them. TICK_BENCH_DB=memory keeps the
// database on the UI isolate, as widget tests do; TICK_BENCH_TRACE=1 names
// each widget build in the timeline.
//
// TICK_BENCH_OUT=<file> also writes the numbers there as JSON.

import 'dart:async';
import 'dart:convert';
import 'dart:developer' show Timeline;
import 'dart:io';
import 'dart:ui';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/moments/pieces/ink_check.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/lists/list_detail_screen.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/fakes.dart';

const _gid = '11111111-1111-1111-1111-111111111111';
const _lid = '22222222-2222-2222-2222-222222222222';
const _items = 500;

class _Remote extends FakeListService {
  @override
  Future<void> flushListNotifications(String listId) async {}
}

/// The longest gaps between 1 ms timer turns: how long the UI isolate was
/// busy without a break.
class _Stalls {
  final _watch = Stopwatch()..start();
  Timer? _timer;
  int _last = 0;
  final gaps = <({int at, int us})>[];

  void start() {
    _last = _watch.elapsedMicroseconds;
    _timer = Timer.periodic(const Duration(milliseconds: 1), (_) {
      final now = _watch.elapsedMicroseconds;
      final gap = now - _last;
      if (gap > 4000) gaps.add((at: now, us: gap));
      _last = now;
    });
  }

  int get now => _watch.elapsedMicroseconds;
  void stop() => _timer?.cancel();
}

Future<void> _seed(AppDatabase db) async {
  await db.upsertListsRows([
    ListsTableCompanion(
      id: const Value(_lid),
      groupId: const Value(_gid),
      name: const Value('Groceries'),
      type: const Value('shopping'),
      createdAt: Value(DateTime.utc(2026)),
      updatedAt: Value(DateTime.utc(2026)),
    ),
  ]);
  await db.upsertListItemsRows([
    for (var i = 0; i < _items; i++)
      ListItemsTableCompanion(
        id: Value('item-$i'),
        listId: const Value(_lid),
        name: Value('Item $i'),
        quantity: const Value(1.0),
        unit: const Value(''),
        checked: const Value(false),
        position: Value(i),
        createdAt: Value(DateTime.utc(2026)),
        updatedAt: Value(DateTime.utc(2026)),
      ),
  ]);
}

List<Element> _checks() {
  final found = <Element>[];
  void visit(Element e) {
    if (e.widget is InkCheck) found.add(e);
    e.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return found;
}

var _pointer = 1;

/// Taps the third open box with real pointer events; answers how long the
/// tap's own handling held the UI isolate, in microseconds.
int _tapThirdOpenBox() {
  final open = _checks().where((e) => !(e.widget as InkCheck).value).toList();
  final box = open[2].renderObject! as RenderBox;
  final at = box.localToGlobal(box.size.center(Offset.zero));
  final watch = Stopwatch()..start();
  final id = _pointer++;
  GestureBinding.instance
    ..handlePointerEvent(PointerDownEvent(pointer: id, position: at))
    ..handlePointerEvent(PointerUpEvent(pointer: id, position: at));
  return watch.elapsedMicroseconds;
}

void _say(String s) => stderr.writeln('tick_bench: $s');

Future<void> main() => runZonedGuarded(_main, (e, st) {
      _say('error $e\n$st');
      exit(1);
    })!;

Future<void> _main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // TICK_BENCH_TRACE=1: name each widget build in the timeline.
  debugProfileBuildsEnabled = Platform.environment['TICK_BENCH_TRACE'] == '1';
  _say('start');
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({});
  // No keyring: the Linux secure storage would wait on it.
  // ignore: invalid_use_of_visible_for_testing_member
  FlutterSecureStorage.setMockInitialValues({});
  final dir = await Directory.systemTemp.createTemp('tick_bench');
  final memory = Platform.environment['TICK_BENCH_DB'] == 'memory';
  final db = AppDatabase(memory
      ? NativeDatabase.memory()
      : NativeDatabase.createInBackground(File('${dir.path}/bench.db')));
  await _seed(db);
  _say('seeded');
  final remote = _Remote();
  final repo = ListRepository(db: db, remote: remote, autoSync: false);

  final timings = <FrameTiming>[];
  SchedulerBinding.instance.addTimingsCallback(timings.addAll);

  runApp(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      grocerySeedProvider.overrideWith((ref) async {}),
      listServiceProviderAsync.overrideWith((ref) async => remote),
      listRepositoryProvider.overrideWith((ref) async => repo),
      cachedGroupsProvider.overrideWith((ref) async => const []),
      runningLowProvider
          .overrideWith((ref, id) async => const <RestockSuggestion>[]),
    ],
    child: MaterialApp(
      theme: MitlistTheme.light,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: const ListDetailScreen(listId: _lid, initialListName: 'Groceries'),
    ),
  ));

  // Load, warm up (shaders, first strokes), then rest.
  await Future<void>.delayed(const Duration(seconds: 3));
  _say('loaded: ${_checks().length} boxes');
  for (var i = 0; i < 3; i++) {
    _tapThirdOpenBox();
    await Future<void>.delayed(const Duration(milliseconds: 1500));
  }
  await Future<void>.delayed(const Duration(seconds: 1));

  _say('warmed up');
  final stalls = _Stalls()..start();
  // The detector's own noise: a second of nothing.
  await Future<void>.delayed(const Duration(seconds: 1));
  final idle = [for (final g in stalls.gaps) g.us]..sort();
  stalls.gaps.clear();
  final ticks = <Map<String, Object>>[];
  Future<void> tick(Duration gap) async {
    await SchedulerBinding.instance.endOfFrame;
    _say('tick ${ticks.length}');
    timings.clear();
    final start = stalls.now;
    final startGaps = stalls.gaps.length;
    final tapAt = Timeline.now;
    final handler = _tapThirdOpenBox();
    await Future<void>.delayed(gap);
    // FrameTiming arrives in batches; wait for this tick's.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final frames = List<FrameTiming>.of(timings);
    int us(Duration d) => d.inMicroseconds;
    ticks.add({
      'gapMs': gap.inMilliseconds,
      'handlerUs': handler,
      'frames': frames.length,
      'worstBuildUs': frames.fold<int>(
          0, (a, f) => us(f.buildDuration) > a ? us(f.buildDuration) : a),
      'worstRasterUs': frames.fold<int>(
          0, (a, f) => us(f.rasterDuration) > a ? us(f.rasterDuration) : a),
      'worstTotalUs': frames.fold<int>(
          0, (a, f) => us(f.totalSpan) > a ? us(f.totalSpan) : a),
      'over16': frames.where((f) => us(f.totalSpan) > 16667).length,
      'over8': frames.where((f) => us(f.totalSpan) > 8333).length,
      'builds': [for (final f in frames) us(f.buildDuration)],
      // Where each frame began, in ms after the tap, and its UI time.
      'frameAt': [
        for (final f in frames)
          '${((f.timestampInMicroseconds(FramePhase.vsyncStart) - tapAt) / 1000).toStringAsFixed(0)}:'
              '${(f.buildDuration.inMicroseconds / 1000).toStringAsFixed(1)}'
      ],
      'stallsUs': [
        for (final g in stalls.gaps.skip(startGaps))
          if (g.at >= start) g.us
      ],
    });
  }

  // Ticks a person makes one by one, then a quick run (tempo).
  for (var i = 0; i < 15; i++) {
    await tick(const Duration(milliseconds: 1500));
  }
  for (var i = 0; i < 10; i++) {
    await tick(const Duration(milliseconds: 250));
  }
  stalls.stop();

  int worst(String key) =>
      ticks.fold<int>(0, (a, t) => (t[key]! as int) > a ? t[key]! as int : a);
  final allStalls = [for (final t in ticks) ...(t['stallsUs']! as List<int>)]
    ..sort();
  final summary = {
    'db': memory ? 'memory, UI isolate' : 'file, background isolate',
    'ticks': ticks.length,
    'worstHandlerMs': worst('handlerUs') / 1000,
    'worstBuildMs': worst('worstBuildUs') / 1000,
    'worstRasterMs': worst('worstRasterUs') / 1000,
    'worstTotalMs': worst('worstTotalUs') / 1000,
    'framesOver16': ticks.fold<int>(0, (a, t) => a + (t['over16']! as int)),
    'framesOver8': ticks.fold<int>(0, (a, t) => a + (t['over8']! as int)),
    'framesTotal': ticks.fold<int>(0, (a, t) => a + (t['frames']! as int)),
    'worstStallMs': allStalls.isEmpty ? 0 : allStalls.last / 1000,
    'stallsOver16': allStalls.where((s) => s > 16667).length,
    'idleStallsOver16': idle.where((s) => s > 16667).length,
    'idleWorstStallMs': idle.isEmpty ? 0 : idle.last / 1000,
  };
  final out = const JsonEncoder.withIndent(' ')
      .convert({'summary': summary, 'ticks': ticks});
  // ignore: avoid_print
  print('TICK_BENCH ${jsonEncode(summary)}');
  final path = Platform.environment['TICK_BENCH_OUT'];
  if (path != null) File(path).writeAsStringSync(out);
  await db.close();
  exit(0);
}
