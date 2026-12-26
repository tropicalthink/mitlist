// What the app feels like, measured on a real build: the whole app (router,
// shell, every tab) on a household two years in, driven with real pointer
// events, and for every step what a person waits for and how the frames
// went. The server is in the process (test/support's fake network, 50 ms
// away), the database a file on a background isolate as on a phone.
//
//   flutter build linux --profile -t tool/feel_bench.dart
//   MITLIST_WINDOW=390x844 build/linux/x64/profile/bundle/mitlist
//
// (Build notes: tool/tick_bench.dart.) Each step prints a FEEL line:
//   answer  frames and ms from the tap until the frame that shows what was
//           asked for has been drawn (1 frame = the next one)
//   frames  how many frames the step drew; build / raster / total are the
//           worst of them in ms, >16 and >32 how many took longer
//   stall   the longest stretch the UI isolate did not get a turn
// FEEL_BENCH_OUT=<file> writes all of it as JSON; FEEL_BENCH_ONLY=tabs,list
// runs only those parts (tabs, list, sheets, pinwall, calendar, money).
// FEEL_BENCH_STACKS=1 names Flutter's own functions under a slow frame too, and
// what each widget and render object cost (which itself costs: not for numbers).
// "work" and "ours" leave out what a build waited for the laptop (another
// program, a page of code from a busy disk: the kernel says how long the thread
// really ran), so a loaded laptop measures the app too; raster has no such
// figure. FEEL_BENCH_HOLD=1 ends with an error when a run is over [_limits]. Lower a
// limit when the app got better, never raise one to let a change through.
// Laptop numbers: compare builds with each other.
//
// ignore_for_file: avoid_print, invalid_use_of_visible_for_testing_member
// ignore_for_file: invalid_use_of_protected_member

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:developer' show Timeline;
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui';

import 'package:dio/dio.dart' show RequestOptions;
import 'package:drift/drift.dart'
    show
        ApplyInterceptor,
        BatchedStatements,
        QueryExecutor,
        QueryInterceptor,
        Value;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show OffsetLayer, debugProfileLayoutsEnabled;
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding, SemanticsHandle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mitlist/app.dart';
import 'package:mitlist/config/api_config.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/moments/ink_shaders.dart';
import 'package:mitlist/moments/pieces/ink_check.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/router.dart';
import 'package:mitlist/screens/calendar/calendar_screen.dart';
import 'package:mitlist/screens/chores/chores_screen.dart';
import 'package:mitlist/screens/home/household_hub_screen.dart';
import 'package:mitlist/screens/lists/list_detail_screen.dart';
import 'package:mitlist/screens/lists/lists_screen.dart';
import 'package:mitlist/screens/money/expenses_screen.dart';
import 'package:mitlist/screens/pinwall/pinwall_board_screen.dart';
import 'package:mitlist/screens/recipes/recipes_screen.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/loaded_prefs.dart';
import 'package:mitlist/widgets/item_icon.dart';
import 'package:mitlist/widgets/list/list_composer_bar.dart';
import 'package:mitlist/widgets/mitlist_bottom_nav.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:vm_service/vm_service.dart' as vms;
// ignore: depend_on_referenced_packages
import 'package:vm_service/vm_service_io.dart';

import '../test/perf/scale/two_year_household.dart';
import '../test/support/fake_network.dart';
import '../test/support/fakes.dart';
import '../test/support/offline_app.dart' show Household;

/// The weekly shop has this many lines in the bench (the scale household's
/// 300 and 200 more, all open).
const _lines = 500;
const _extraLines = _lines - H.bigListItems;

String _iso(DateTime t) => t.toUtc().toIso8601String();

String _id(String head, int i) =>
    '$head-0000-4000-8000-${i.toString().padLeft(12, '0')}';

/// The scale household with what its other tabs need to have weight too:
/// four people, chores, recipes and a full calendar.
class _Server extends ScaleServer {
  _Server() {
    for (var i = 0; i < _extraLines; i++) {
      final row = _extraLine(i);
      items[row['id'] as String] = row;
    }
  }

  static final _created = DateTime.utc(2026, 1, 1);

  static Map<String, dynamic> _extraLine(int i) => {
        'id': H.itemId(99, i),
        'list_id': H.bigListId,
        'name': 'Thing ${i + 1}',
        'quantity': 1,
        'unit': '',
        'checked': false,
        'position': H.bigListItems + i,
        'added_by': H.members[i % H.members.length],
        'created_at': _iso(H.now),
        'updated_at': _iso(H.now),
      };

  static const _names = ['Mira Kaya', 'Sam Berg', 'Aylin Demir', 'Jonas Weber'];

  List<Map<String, dynamic>> get _members => [
        for (final (i, id) in H.members.indexed)
          {
            'user_id': id,
            'display_name': _names[i],
            'role': 'member',
            'first_joined_at': _iso(_created),
            'last_seen_at': _iso(DateTime.now()),
            'can_remove': i > 0,
          },
      ];

  List<Map<String, dynamic>> get _chores => [
        for (var i = 0; i < 24; i++)
          {
            'chore': {
              ...chore,
              'id': _id('cccc0000', i),
              'name': 'Chore $i',
              'zone': const ['Kitchen', 'Bath', 'Hall', 'Garden'][i % 4],
            },
            'pending_assignment': {
              'id': _id('cccc1111', i),
              'chore_id': _id('cccc0000', i),
              'user_id': H.members[i % H.members.length],
              'status': 'pending',
              'due_date': _iso(DateTime.now().add(Duration(days: i % 7))),
              'assigned_at': _iso(_created),
            },
            'due_status': i % 7 == 0 ? 'due_today' : 'upcoming',
            'assigned_to_me': i % H.members.length == 0,
          },
      ];

  List<Map<String, dynamic>> get _recipes => [
        for (var i = 0; i < 150; i++)
          {...recipe, 'id': _id('eeee0000', i), 'title': 'Recipe $i'},
      ];

  List<Map<String, dynamic>> get _events {
    final today = DateTime.now();
    return [
      for (var i = 0; i < 120; i++)
        {
          'id': 'chore-ev-$i',
          'type': 'chore',
          'title': 'Chore ${i % 24}',
          'date': _iso(today.add(Duration(days: i ~/ 2 - 10, hours: i % 5))),
          'group_id': Household.groupId,
        },
    ];
  }

  @override
  Map<String, FakeRoute> routes() => {
        ...super.routes(),
        'GET /groups/${Household.groupId}/members': (_) =>
            FakeReply.ok(_members),
        'GET /chores/current': (_) => FakeReply.ok(_chores),
        'GET /chores': (_) => FakeReply.ok([
              for (final c in _chores) c['chore'],
            ]),
        'GET /recipes': (_) => FakeReply.ok(_recipes),
        'GET /calendar': (_) => FakeReply.ok({'events': _events}),
        'GET /recurring-expenses': (_) => const FakeReply.ok([]),
        'GET /recipes/cooks': (_) => const FakeReply.ok([]),
        'GET /lists/sync': _sync,
      };

  /// What this phone holds of a line, by the server's count of it.
  static int _tag(String id) =>
      id.codeUnits.fold(7, (sum, unit) => (sum * 31 + unit) & 0xffffff);

  FakeReply _sync(RequestOptions request) {
    final asked = request.uri.queryParameters;
    final held = (asked['held'] ?? '').split(',');
    return FakeReply.ok({
      'lists': [
        for (final list in H.listsJson)
          if (list['group_id'] == asked['group_id'])
            if ((list['id'] == H.bigListId
                    ? items.values.toList()
                    : (list['items'] as List).cast<Map<String, dynamic>>())
                case final lines)
              {
                ...{...list}..remove('items'),
                if (!held.contains(lines
                    .fold<int>(0, (sum, l) => sum + _tag(l['id'] as String))
                    .toRadixString(36)))
                  'items': [
                    for (final line in lines)
                      {...line, 'tag': _tag(line['id'] as String)},
                  ],
              },
      ],
    });
  }

  /// The extra lines as this phone holds them, and every line's mark: they
  /// are all as the server has them.
  static Future<void> seedExtra(AppDatabase db) async {
    await db.upsertListItemsRows([
      for (var i = 0; i < _extraLines; i++)
        ListItemsTableCompanion(
          id: Value(H.itemId(99, i)),
          listId: const Value(H.bigListId),
          name: Value('Thing ${i + 1}'),
          quantity: const Value(1.0),
          unit: const Value(''),
          checked: const Value(false),
          position: Value(H.bigListItems + i),
          addedBy: Value(H.members[i % H.members.length]),
          createdAt: Value(H.now),
          updatedAt: Value(H.now),
        ),
    ]);
    final rows = await db.select(db.listItemsTable).get();
    await db.batch((b) {
      for (final row in rows) {
        b.update(db.listItemsTable,
            ListItemsTableCompanion(serverTag: Value(_tag(row.id))),
            where: (t) => t.id.equals(row.id));
      }
    });
  }
}

class _Auth implements AuthService {
  static final _me = User(
    id: Household.me,
    email: 'mira@example.com',
    firstName: 'Mira',
    lastName: 'Kaya',
    isActive: true,
    isVerified: true,
    isGuest: false,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );

  @override
  Future<bool> bootstrapSession() async => true;

  @override
  Future<bool> isAuthenticated() async => true;

  @override
  User? get cachedMe => _me;

  @override
  Future<User> getMe() async => _me;

  @override
  String? get localDataOwner => Household.me;

  @override
  dynamic noSuchMethod(Invocation invocation) => invocation.isGetter
      ? null
      : Future<Never>.error(
          StateError('not in the bench: ${invocation.memberName}'));
}

class _NoSse extends SseService {
  final _c = StreamController<SseEvent>.broadcast();
  @override
  Future<void> connect(String groupId) async {}
  @override
  Stream<SseEvent> get events => _c.stream;
  @override
  void dispose() => _c.close();
}

/// The longest gaps between 1 ms timer turns: how long the UI isolate was
/// busy without a break.
class _Stalls {
  final _watch = Stopwatch()..start();

  /// What to add to this clock's time for the timeline's.
  late final int toTimeline = Timeline.now - _watch.elapsedMicroseconds;
  int _last = 0;
  final gaps = <({int at, int us})>[];

  void start() {
    toTimeline;
    _last = _watch.elapsedMicroseconds;
    Timer.periodic(const Duration(milliseconds: 1), (_) {
      final now = _watch.elapsedMicroseconds;
      final gap = now - _last;
      if (gap > 4000) gaps.add((at: now, us: gap));
      _last = now;
    });
  }

  int get now => _watch.elapsedMicroseconds;
}

void _say(String s) => stderr.writeln('feel_bench: $s');

// ---- finding and touching what is on screen --------------------------------

Iterable<Element> _elements() sync* {
  final stack = <Element>[];
  WidgetsBinding.instance.rootElement?.visitChildren(stack.add);
  while (stack.isNotEmpty) {
    final e = stack.removeLast();
    yield e;
    e.visitChildren(stack.add);
  }
}

Offset? _centre(Element e) {
  final box = e.renderObject;
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return box.localToGlobal(box.size.center(Offset.zero));
}

Size get _screen {
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  return view.physicalSize / view.devicePixelRatio;
}

/// Whether [e] is what the person looks at: on the screen, in no tab or
/// page that is put away, and on the page that is on top.
bool _reachable(Element e) {
  final at = _centre(e);
  if (at == null) return false;
  final size = _screen;
  if (at.dx < 0 || at.dy < 0 || at.dx > size.width || at.dy > size.height) {
    return false;
  }
  var shown = true;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Offstage && w.offstage) shown = false;
    if (w is Visibility && !w.visible) shown = false;
    return shown;
  });
  if (!shown) return false;
  BuildContext? context = e;
  while (context != null) {
    final route = ModalRoute.of(context);
    if (route == null) break;
    if (!route.isCurrent) return false;
    context = route.navigator?.context;
  }
  return true;
}

Element? _find(bool Function(Widget w) test,
    {bool last = false, bool Function(Offset centre)? where}) {
  Element? found;
  for (final e in _elements()) {
    if (test(e.widget) &&
        _reachable(e) &&
        (where == null || where(_centre(e)!))) {
      if (!last) return e;
      found = e;
    }
  }
  return found;
}

Element? _text(Pattern text, {bool last = false}) => _find(
    (w) =>
        w is Text &&
        w.data != null &&
        (text is String ? w.data == text : w.data!.contains(text)),
    last: last);

Element? _tooltip(String message) =>
    _find((w) => w is Tooltip && w.message == message);

bool _shows<T extends Widget>() => _find((w) => w is T) != null;

var _pointer = 1;

Duration _stamp() => Duration(microseconds: Timeline.now);

void _tapAt(Offset at) {
  final id = _pointer++;
  GestureBinding.instance
    ..handlePointerEvent(
        PointerDownEvent(pointer: id, position: at, timeStamp: _stamp()))
    ..handlePointerEvent(
        PointerUpEvent(pointer: id, position: at, timeStamp: _stamp()));
}

bool _tap(Element? e) {
  final at = e == null ? null : _centre(e);
  if (at == null) return false;
  _tapAt(at);
  return true;
}

/// A finger's swipe from [from] by [delta] over [ms], let go moving, so the
/// page flings on.
Future<void> _swipe(Offset from, Offset delta, {int ms = 120}) async {
  final id = _pointer++;
  final binding = GestureBinding.instance;
  binding.handlePointerEvent(
      PointerDownEvent(pointer: id, position: from, timeStamp: _stamp()));
  const steps = 10;
  for (var i = 1; i <= steps; i++) {
    await Future<void>.delayed(Duration(milliseconds: ms ~/ steps));
    binding.handlePointerEvent(PointerMoveEvent(
      pointer: id,
      position: from + delta * (i / steps),
      delta: delta / steps.toDouble(),
      timeStamp: _stamp(),
    ));
  }
  binding.handlePointerEvent(
      PointerUpEvent(pointer: id, position: from + delta, timeStamp: _stamp()));
}

// ---- measuring --------------------------------------------------------------

double _ms(int micros) => (micros / 100).round() / 10;

/// What the UI isolate ran in a stretch of time, from the VM's own samples.
class _Profiler {
  vms.VmService? _service;
  String? _isolate;

  Future<void> start() async {
    try {
      final info = await developer.Service.getInfo();
      final uri = info.serverWebSocketUri;
      if (uri == null) return;
      _service = await vmServiceConnectUri(uri.toString());
      _isolate = developer.Service.getIsolateId(Isolate.current);
      await _service!.setVMTimelineFlags(['Dart', 'Embedder', 'GC']);
    } catch (e) {
      _say('no profiler: $e');
    }
  }

  /// The first of [frames] over 32 ms: when after [t0], how long each waited
  /// for its turn, was built and drawn, and what it did.
  Future<List<String>> slowFrames(List<FrameTiming> frames, int t0) async {
    int us(Duration d) => d.inMicroseconds;
    return [
      for (final f in frames.where((f) => us(f.totalSpan) > 32000).take(6))
        '+${_ms(f.timestampInMicroseconds(FramePhase.vsyncStart) - t0)}: '
            'waited ${_ms(us(f.vsyncOverhead))}, built '
            '${_ms(us(f.buildDuration))}, drawn ${_ms(us(f.rasterDuration))}: '
            '${await why(f.timestampInMicroseconds(FramePhase.vsyncStart), us(f.totalSpan))}',
    ];
  }

  /// What the timeline has in [extentUs] from [fromUs]: the ms of each phase
  /// of the frame, and of the garbage collector, where it is one or more.
  Future<String> _phases(int fromUs, int extentUs) async {
    final timeline = await _service!
        .getVMTimeline(timeOriginMicros: fromUs, timeExtentMicros: extentUs);
    final took = <String, int>{};
    final open = <(Object?, String), int>{};
    for (final event in timeline.traceEvents ?? const <vms.TimelineEvent>[]) {
      final e = event.json ?? const {};
      final name = '${e['name']}', key = (e['tid'], name);
      final at = e['ts'] as int? ?? 0;
      void add(int us) => took[name] = (took[name] ?? 0) + us;
      switch (e['ph']) {
        case 'X':
          add(e['dur'] as int? ?? 0);
        case 'B':
          open[key] = at;
        case 'E':
          if (open.remove(key) case final from?) add(at - from);
      }
    }
    final long = took.entries.where((e) => e.value >= 1000).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return ' [${long.take(90).map((e) => '${e.key} ${_ms(e.value)}').join(', ')}]';
  }

  /// The app's functions that were on the stack most in [extentUs] from
  /// [fromUs], and the functions the time was spent in.
  Future<String?> why(int fromUs, int extentUs) async {
    final service = _service, isolate = _isolate;
    if (service == null || isolate == null) return null;
    try {
      final cpu = await service.getCpuSamples(isolate, fromUs, extentUs);
      final functions = cpu.functions ?? const [];
      final samples = cpu.samples ?? const [];
      if (samples.isEmpty) return null;
      if (Platform.environment['FEEL_BENCH_DEBUG'] != null) {
        for (final f in functions.skip(functions.length ~/ 2).take(6)) {
          _say('function ${jsonEncode(f.toJson())}');
        }
      }
      final on = <int, int>{};
      final self = <int, int>{};
      for (final s in samples) {
        final stack = s.stack ?? const [];
        if (stack.isEmpty) continue;
        self[stack.first] = (self[stack.first] ?? 0) + 1;
        for (final f in stack.toSet()) {
          on[f] = (on[f] ?? 0) + 1;
        }
      }
      String name(int i) {
        final f = functions[i].function;
        if (f is vms.FuncRef) {
          final owner = f.owner;
          final of = owner is vms.ClassRef ? '${owner.name}.' : '';
          return '$of${f.name}';
        }
        if (f is vms.NativeFunction) return '[${f.name}]';
        return '?';
      }

      String? library(Object? owner) => switch (owner) {
            vms.LibraryRef(:final uri) => uri,
            vms.ClassRef(library: final l) => l?.uri,
            vms.FuncRef(owner: final o) => library(o),
            _ => null,
          };
      bool ours(int i) {
        final f = functions[i].function;
        final uri = (f is vms.FuncRef ? library(f.owner) : null) ??
            functions[i].resolvedUrl ??
            '';
        return uri.startsWith('package:mitlist/');
      }

      String top(Map<int, int> counts, bool Function(int) keep, int n) {
        final entries = counts.entries.where((e) => keep(e.key)).toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        return entries
            .take(n)
            .map((e) => '${name(e.key)} ${e.value}')
            .join(', ');
      }

      final all = Platform.environment['FEEL_BENCH_STACKS'] == null
          ? ''
          : ' On the stack, all: ${top(on, (_) => true, 140)}.';
      return '${samples.length} samples${await _phases(fromUs, extentUs)}. '
          'On the stack, ours: ${top(on, ours, 28)}.$all '
          'Time spent in: ${top(self, (_) => true, 12)}';
    } catch (e) {
      return 'no samples: $e';
    }
  }
}

/// The server, 50 ms away and in an isolate of its own: packing 800 expenses
/// into JSON is not the app's work, and beside it it took frames from it.
class _FarServer {
  _FarServer._(this._port);

  static const latency = Duration(milliseconds: 50);

  final int _port;
  String get baseUrl => 'http://127.0.0.1:$_port${ApiConfig.apiPrefix}';

  /// What the app asked that the server has no answer for: a bench that
  /// leaves the app with a refused change measures an app with an error bar.
  final missed = <String, int>{};

  /// When the server answered what (after the line's latency).
  final served = <(int, String)>[];

  /// Requests that came over the line; many reads can be one.
  int requests = 0;

  static Future<_FarServer> start() async {
    final said = ReceivePort();
    await Isolate.spawn(_serve, said.sendPort);
    late final _FarServer server;
    final up = Completer<void>();
    said.listen((message) {
      switch (message) {
        case final int port:
          server = _FarServer._(port);
          up.complete();
        case (final int at, final String key, final bool known):
          server.served.add((at, key));
          if (!known) server.missed[key] = (server.missed[key] ?? 0) + 1;
        case null:
          server.requests++;
      }
    });
    await up.future;
    return server;
  }

  static Future<void> _serve(SendPort app) async {
    final routes = _Server().routes();
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    app.send(http.port);

    Future<FakeReply> answer(String method, Uri uri, Object? body) async {
      final key = '$method ${uri.path}';
      final route = routes[key];
      app.send((Timeline.now, key, route != null));
      if (route == null) {
        // A write this server does not know is taken, so nothing stays queued.
        return method == 'GET'
            ? const FakeReply(404, {'error': 'not found'})
            : const FakeReply.ok({});
      }
      return route(RequestOptions(path: '$uri', method: method, data: body));
    }

    String markOf(FakeReply reply) => '"${jsonEncode(reply.body).hashCode}"';

    await for (final request in http) {
      app.send(null);
      unawaited(() async {
        final text = await utf8.decodeStream(request);
        final body = text.isEmpty ? null : jsonDecode(text);
        final path = '${request.uri}'.substring(ApiConfig.apiPrefix.length);
        final read = path == '/reads' ? (body as Map)['reads'] as List : null;
        await Future<void>.delayed(latency);
        final FakeReply reply;
        if (read != null) {
          reply = FakeReply.ok({
            'answers': [
              for (final one in read.cast<Map>())
                switch (await answer(
                    'GET', Uri.parse(one['path'] as String), null)) {
                  final said when markOf(said) == one['etag'] => {
                      'status': 304,
                      'etag': one['etag'],
                    },
                  final said => {
                      'status': said.status,
                      if (said.status == 200) 'etag': markOf(said),
                      'body': said.body,
                    },
                },
            ],
          });
        } else {
          reply = await answer(request.method, Uri.parse(path), body);
        }
        request.response
          ..statusCode = reply.status
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(reply.body));
        await request.response.close();
      }());
    }
  }
}

/// What the screens asked the database, with how long each answer took to
/// come back to this isolate (waiting behind other statements included).
class _Sql extends QueryInterceptor {
  final log = <(int at, int us, String sql)>[];

  Future<T> _timed<T>(String sql, Future<T> Function() run) async {
    final at = Timeline.now;
    final result = await run();
    final short = sql.replaceAll(RegExp(r'\s+'), ' ').trim();
    log.add((
      at,
      Timeline.now - at,
      short.length > 110 ? short.substring(0, 110) : short
    ));
    return result;
  }

  /// The statements from [from] on that took over 20 ms: when (ms after
  /// [from]), how long, what.
  List<String> slow(int from, [int? until]) => [
        for (final (at, us, sql) in log)
          if (at >= from && (until == null || at <= until) && us > 20000)
            '${_ms(at - from)}+${_ms(us)} $sql'
      ];

  @override
  Future<List<Map<String, Object?>>> runSelect(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _timed(statement, () => super.runSelect(executor, statement, args));

  @override
  Future<int> runInsert(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _timed(statement, () => super.runInsert(executor, statement, args));

  @override
  Future<int> runUpdate(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _timed(statement, () => super.runUpdate(executor, statement, args));

  @override
  Future<int> runDelete(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _timed(statement, () => super.runDelete(executor, statement, args));

  @override
  Future<void> runCustom(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _timed(statement, () => super.runCustom(executor, statement, args));

  @override
  Future<void> runBatched(
          QueryExecutor executor, BatchedStatements statements) =>
      _timed(
          'batch of ${statements.arguments.length}: '
          '${statements.statements.firstOrNull}',
          () => super.runBatched(executor, statements));
}

class _Bench {
  /// What the server answered so far, and when: for what a step asked.
  _Bench(this.sql);

  List<(int, String)> Function() served = () => const [];
  final _Sql sql;

  final profiler = _Profiler();
  final timings = <FrameTiming>[];
  final stalls = _Stalls();
  final steps = <Map<String, Object?>>[];

  void start() {
    SchedulerBinding.instance.addTimingsCallback(timings.addAll);
    stalls.start();
  }

  /// Runs [act] and watches until [answered] (when given) and [settle] more.
  Future<Map<String, Object?>> step(
    String name,
    FutureOr<void> Function() act, {
    bool Function()? answered,
    Duration settle = const Duration(milliseconds: 700),
  }) async {
    // Whatever the step before left running is not this step's.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    timings.clear();
    final already = answered?.call() ?? false;
    final startGaps = stalls.gaps.length;
    final stallStart = stalls.now;
    final servedBefore = served().length;
    final t0 = Timeline.now;
    await act();
    int? answerUs;
    var answerFrames = 0;
    if (answered != null && !already) {
      final done = Completer<void>();
      void frame(Duration _) {
        answerFrames++;
        final at = Timeline.now;
        // Looked at after the frame, so the looking is not in its time.
        Timer.run(() {
          if (answered()) {
            answerUs = at - t0;
            done.complete();
          } else if (Timeline.now - t0 > 10000000) {
            done.complete();
          } else {
            SchedulerBinding.instance
              ..addPostFrameCallback(frame)
              ..scheduleFrame();
          }
        });
      }

      SchedulerBinding.instance
        ..addPostFrameCallback(frame)
        ..scheduleFrame();
      await done.future;
    }
    await Future<void>.delayed(settle);
    // FrameTiming arrives in batches.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    int us(Duration d) => d.inMicroseconds;
    final frames = [
      for (final f in timings)
        if (f.timestampInMicroseconds(FramePhase.vsyncStart) >= t0 - 1000) f
    ];
    // The frame that showed the answer, and when it was on the glass.
    int? shownUs;
    final answerAt = answerUs;
    if (answerAt != null) {
      for (final f in frames) {
        if (f.timestampInMicroseconds(FramePhase.buildFinish) >=
            t0 + answerAt - 2000) {
          shownUs = f.timestampInMicroseconds(FramePhase.rasterFinish) - t0;
          break;
        }
      }
    }
    int worst(int Function(FrameTiming f) of) =>
        frames.fold<int>(0, (a, f) => of(f) > a ? of(f) : a);
    final stalled = [
      for (final g in stalls.gaps.skip(startGaps))
        if (g.at >= stallStart) g
    ];
    final gaps = [for (final g in stalled) g.us];
    final result = <String, Object?>{
      'step': name,
      'answered':
          answered == null ? null : (already ? 'already' : answerAt != null),
      'answerFrames': answerAt == null ? null : answerFrames,
      'answerMs': answerAt == null ? null : _ms(shownUs ?? answerAt),
      'frames': frames.length,
      'buildMs': _ms(worst((f) => us(f.buildDuration))),
      'workMs': _ms(worst(_Ran.work)),
      'over32Ours': frames.where(_Ran.over32).length,
      'rasterMs': _ms(worst((f) => us(f.rasterDuration))),
      'totalMs': _ms(worst((f) => us(f.totalSpan))),
      'over16': frames.where((f) => us(f.totalSpan) > 16667).length,
      'over32': frames.where((f) => us(f.totalSpan) > 32000).length,
      'buildOver16': frames.where((f) => us(f.buildDuration) > 16667).length,
      'stallMs': _ms(gaps.fold<int>(0, (a, g) => g > a ? g : a)),
      // What the server answered meanwhile, at how many ms after the tap.
      'asked': [
        for (final (at, key) in served().skip(servedBefore))
          '${_ms(at - t0)} $key',
      ],
      'rssMb': ProcessInfo.currentRss ~/ (1024 * 1024),
    };
    // A slow frame says what it was doing.
    final slowFrames = await profiler.slowFrames(frames, t0);
    if (slowFrames.isNotEmpty) result['slowFrames'] = slowFrames;
    // So does a wait that was in no frame.
    String? whyStall;
    if (stalled.isNotEmpty) {
      final longest = stalled.reduce((a, b) => a.us >= b.us ? a : b);
      if (longest.us > 32000 &&
          longest.us > worst((f) => us(f.buildDuration)) + 10000) {
        whyStall = await profiler.why(
            longest.at - longest.us + stalls.toTimeline, longest.us);
        result['whyStall'] = whyStall;
      }
    }
    steps.add(result);
    final answer = answered == null
        ? ''
        : already
            ? 'answer already there; '
            : answerAt == null
                ? 'NO ANSWER in 10 s; '
                : 'answer $answerFrames frame${answerFrames == 1 ? '' : 's'} '
                    '${result['answerMs']} ms; ';
    print('FEEL $name: ${answer}frames ${frames.length}, '
        'build ${result['buildMs']} (work ${result['workMs']}) raster ${result['rasterMs']} '
        'total ${result['totalMs']} ms, >16: ${result['over16']}, '
        '>32: ${result['over32']} (ours ${result['over32Ours']}), stall ${result['stallMs']} ms');
    if (answerFrames > 2) {
      print('  answered meanwhile, at ms: ${result['asked']}');
      final slow = sql.slow(t0, t0 + (answerAt ?? 0) + 200000);
      if (slow.isNotEmpty) print('  the database, at+ms: $slow');
    }
    for (final f in slowFrames) {
      print('  slow frame $f');
    }
    if (whyStall != null) print('  its longest stall: $whyStall');
    await _shot(name);
    timings.clear();
    return result;
  }
}

var _shots = 0;

/// FEEL_BENCH_SHOTS=folder: a picture of the screen after each step.
Future<void> _shot(String name) async {
  final dir = Platform.environment['FEEL_BENCH_SHOTS'];
  if (dir == null) return;
  try {
    final view = WidgetsBinding.instance.renderViews.first;
    final image = await (view.layer! as OffsetLayer)
        .toImage(Offset.zero & view.size, pixelRatio: 1);
    final bytes = await image.toByteData(format: ImageByteFormat.png);
    final file = name.replaceAll(RegExp('[^a-zA-Z0-9]+'), '_');
    File('$dir/${(_shots++).toString().padLeft(2, '0')}_$file.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
  } catch (e) {
    _say('no picture: $e');
  }
}

/// The system's back: closes the sheet or page on top.
void _back() => unawaited(WidgetsBinding.instance.handlePopRoute());

Future<bool> _until(bool Function() test, {int ms = 8000}) async {
  final end = Timeline.now + ms * 1000;
  while (Timeline.now < end) {
    if (test()) return true;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  return test();
}

/// A tab of the bar. Its label is drawn twice (the ink copy is clipped to
/// the selection), so the last one that takes a tap.
Element? _navTab(String label) {
  Element? found;
  for (final e in _elements()) {
    if (e.widget is MitlistBottomNav) {
      void visit(Element c) {
        final w = c.widget;
        if (w is Text && w.data == label) found = c;
        c.visitChildren(visit);
      }

      e.visitChildren(visit);
    }
  }
  return found;
}

List<Element> _checks() => [
      for (final e in _elements())
        if (e.widget is InkCheck && _reachable(e)) e
    ];

EditableTextState? _addLine() {
  for (final e in _elements()) {
    if (e.widget is ListAddLine) {
      EditableTextState? field;
      void visit(Element c) {
        if (field != null) return;
        if (c is StatefulElement && c.state is EditableTextState) {
          field = c.state as EditableTextState;
          return;
        }
        c.visitChildren(visit);
      }

      e.visitChildren(visit);
      if (field != null) return field;
    }
  }
  return null;
}

void _type(EditableTextState field, String text) =>
    field.userUpdateTextEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
      SelectionChangedCause.keyboard,
    );

/// How long the UI thread ran in each build, as the kernel counts it.
class _Ran {
  static final _own = File('/proc/thread-self/schedstat').openSync();
  static final _builds = <({int from, int to, int away})>[];
  static int _from = 0, _ran = 0;

  static int _ranSoFar() {
    _own.setPositionSync(0);
    return int.parse(
            String.fromCharCodes(_own.readSync(64)).split(' ').first) ~/
        1000;
  }

  static void begins() {
    _from = Timeline.now;
    _ran = _ranSoFar();
  }

  static void ends() {
    final ran = _ranSoFar() - _ran, to = Timeline.now;
    _builds.add((from: _from, to: to, away: math.max(0, to - _from - ran)));
  }

  /// The part of [frame]'s build in which the thread did not run.
  static int away(FrameTiming frame) {
    final start = frame.timestampInMicroseconds(FramePhase.buildStart);
    for (final b in _builds.reversed) {
      if (start <= b.to && b.from <= start + 5000) return b.away;
      if (b.to < start) break;
    }
    return 0;
  }

  static int work(FrameTiming frame) =>
      frame.buildDuration.inMicroseconds - away(frame);

  /// Over 32 ms from the vsync to the glass, without what was waited.
  static bool over32(FrameTiming frame) =>
      frame.totalSpan.inMicroseconds - away(frame) > 32000;
}

/// A phone, not a desktop: a Linux window asks for the screen reader's view of
/// every page for good, a phone only while something reads it.
/// FEEL_BENCH_SEMANTICS=1 measures with it.
class _PhoneBinding extends WidgetsFlutterBinding {
  @override
  void handleBeginFrame(Duration? rawTimeStamp) {
    _Ran.begins();
    super.handleBeginFrame(rawTimeStamp);
  }

  @override
  void handleDrawFrame() {
    super.handleDrawFrame();
    _Ran.ends();
  }

  @override
  SemanticsHandle ensureSemantics() {
    final handle = super.ensureSemantics();
    if (Platform.environment['FEEL_BENCH_SEMANTICS'] == null) handle.dispose();
    return handle;
  }
}

Future<void> main() => runZonedGuarded(_main, (e, st) {
      _say('error $e\n$st');
    })!;

Future<void> _main() async {
  _PhoneBinding();
  if (Platform.environment['FEEL_BENCH_SEMANTICS'] == null) {
    PlatformDispatcher.instance.onSemanticsEnabledChanged = null;
  }
  if (Platform.environment['FEEL_BENCH_STACKS'] != null) {
    debugProfileBuildsEnabled = true;
    debugProfileLayoutsEnabled = true;
  }
  final only = Platform.environment['FEEL_BENCH_ONLY']?.split(',').toSet();
  bool runs(String part) => only == null || only.contains(part);
  _say('start');
  // Nothing of this build may reach a real server.
  ApiConfig.setRuntimeBaseUrl('http://127.0.0.1:9');
  SharedPreferences.setMockInitialValues({
    'current_group_id': Household.groupId,
    'app_locale': 'en',
    // Lists, the tab most launches open on.
    'nav_last_tab_index': 4,
  });
  // No keyring: the Linux secure storage would wait on it.
  FlutterSecureStorage.setMockInitialValues({});
  loadedPrefs = await SharedPreferences.getInstance();
  ItemIcon.prepare();
  InkShaders.warmWhenIdle();

  // FEEL_BENCH_DB: where the database goes. A disk whose every commit takes
  // 100 ms (a loop device, say) measures the disk, not the app.
  // FEEL_BENCH_KEEP: a database file that stays. The first run with it makes
  // it, the next ones open what that run left: a launch with everything the
  // device already has (run both with FEEL_BENCH_ONLY=tabs, which changes
  // nothing in the household).
  final home = Platform.environment['FEEL_BENCH_DB'];
  final keep = Platform.environment['FEEL_BENCH_KEEP'];
  final file = keep != null
      ? File(keep)
      : File(
          '${(await (home == null ? Directory.systemTemp : Directory(home)).createTemp('feel_bench')).path}/bench.db');
  final kept = file.existsSync();
  final sql = _Sql();
  final db =
      AppDatabase(NativeDatabase.createInBackground(file).interceptWith(sql));
  if (!kept) {
    await H.seed(db);
    await _Server.seedExtra(db);
  }
  _say(kept ? 'opened what an earlier run left' : 'seeded');

  final server = await _FarServer.start();
  final tokens = FakeTokenStore();
  await tokens.save(accessToken: 'access', refreshToken: 'refresh');

  final bench = _Bench(sql)
    ..served = (() => server.served)
    ..start();
  await bench.profiler.start();
  final launchAt = Timeline.now;
  int? shellAt;
  int? contentAt;
  void watchLaunch(Duration _) {
    final at = Timeline.now;
    Timer.run(() {
      if (shellAt == null && _shows<MitlistBottomNav>()) shellAt = at;
      if (contentAt == null && _text(Household.listName) != null) {
        contentAt = at;
      }
      if (contentAt == null && at - launchAt < 15000000) {
        SchedulerBinding.instance
          ..addPostFrameCallback(watchLaunch)
          ..scheduleFrame();
      }
    });
  }

  runApp(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      connectivityServiceProvider.overrideWithValue(FakeConnectivityService()),
      dioProvider.overrideWith((ref) =>
          createApiClient(ref, tokens)..options.baseUrl = server.baseUrl),
      authServiceProviderAsync.overrideWith((ref) async => _Auth()),
      sseServiceProvider.overrideWithValue(_NoSse()),
    ],
    child: const MitlistApp(),
  ));
  SchedulerBinding.instance.addPostFrameCallback(watchLaunch);

  await _until(() => contentAt != null, ms: 15000);
  await Future<void>.delayed(const Duration(milliseconds: 1500));
  {
    int us(Duration d) => d.inMicroseconds;
    final frames = List<FrameTiming>.of(bench.timings);
    final shell = shellAt, content = contentAt;
    final launch = <String, Object?>{
      'step': 'launch',
      'shellMs': shell == null ? null : _ms(shell - launchAt),
      'contentMs': content == null ? null : _ms(content - launchAt),
      'requestsBefore': [
        for (final (at, key) in server.served)
          if (content == null || at <= content) '${_ms(at - launchAt)} $key'
      ],
      'frames': frames.length,
      'buildMs': _ms(frames.fold<int>(
          0, (a, f) => us(f.buildDuration) > a ? us(f.buildDuration) : a)),
      'workMs': _ms(frames.fold<int>(0, (a, f) => math.max(a, _Ran.work(f)))),
      'over32Ours': frames.where(_Ran.over32).length,
      'rasterMs': _ms(frames.fold<int>(
          0, (a, f) => us(f.rasterDuration) > a ? us(f.rasterDuration) : a)),
      'over32': frames.where((f) => us(f.totalSpan) > 32000).length,
      'builds': [for (final f in frames) _ms(us(f.buildDuration))],
      'slowFrames': await bench.profiler.slowFrames(frames, launchAt),
    };
    final why = await bench.profiler
        .why(launchAt, (content ?? shell ?? launchAt + 3000000) - launchAt);
    launch['why'] = why;
    bench.steps.add(launch);
    print('FEEL launch: tabs on screen after ${launch['shellMs']} ms, the '
        'lists after ${launch['contentMs']} ms; frames ${frames.length}, '
        'build ${launch['buildMs']} (work ${launch['workMs']}) '
        'raster ${launch['rasterMs']} ms, '
        '>32: ${launch['over32']} (ours ${launch['over32Ours']})');
    if (why != null) print('  until then: $why');
    for (final f in launch['slowFrames']! as List<String>) {
      print('  slow frame $f');
    }
    print('  answered before the lists showed, at ms: '
        '${launch['requestsBefore']}');
    print('  the database, at+ms: ${sql.slow(launchAt, content)}');
    await _shot('launch');
    bench.timings.clear();
  }
  // The launch refresh and what the first screen starts when idle.
  await Future<void>.delayed(const Duration(seconds: 6));
  bench.timings.clear();

  Element? appElement;
  for (final e in _elements()) {
    if (e.widget is MitlistApp) appElement = e;
  }
  final router = ProviderScope.containerOf(appElement!).read(routerProvider);

  // ---- tabs: first open, then coming back ---------------------------------
  if (runs('tabs')) {
    final tabs = <(String, bool Function())>[
      (
        'Chores',
        () => _shows<ChoresScreen>() && _text(RegExp(r'^Chore \d')) != null
      ),
      (
        'Kitchen',
        () => _shows<RecipesScreen>() && _text(RegExp(r'^Recipe \d')) != null
      ),
      (
        'Money',
        () => _shows<ExpensesScreen>() && _text(RegExp(r'^Expense \d')) != null
      ),
      ('Home', () => _shows<HouseholdHubScreen>()),
      (
        'Lists',
        () => _shows<ListsScreen>() && _text(Household.listName) != null
      ),
    ];
    for (final round in const ['first open', 'again']) {
      for (final (label, shown) in tabs) {
        await bench.step('tab $label, $round', () => _tap(_navTab(label)),
            answered: shown, settle: const Duration(milliseconds: 1200));
      }
    }
  }

  // ---- the 500-line list --------------------------------------------------
  if (runs('list')) {
    if (!_shows<ListsScreen>()) {
      _tap(_navTab('Lists'));
      await _until(() => _text(Household.listName) != null);
    }
    await bench.step(
        'open the $_lines-line list', () => _tap(_text(Household.listName)),
        answered: () => _shows<ListDetailScreen>() && _checks().isNotEmpty,
        settle: const Duration(milliseconds: 2500));
    for (var i = 0; i < 8; i++) {
      final open =
          _checks().where((e) => !(e.widget as InkCheck).value).toList();
      if (open.length < 3) break;
      final at = _centre(open[2])!;
      await bench.step('tick ${i + 1}', () => _tapAt(at),
          answered: () => _checks().any((e) =>
              (e.widget as InkCheck).value &&
              ((_centre(e) ?? Offset.zero) - at).distance < 4),
          settle: const Duration(milliseconds: 1500));
    }
    final field = _addLine();
    if (field == null) {
      _say('no add line');
    } else {
      await bench.step('focus the add line', () {
        _tapAt(_centre(field.context as Element)!);
      }, settle: const Duration(milliseconds: 900));
      for (final word in const ['tomatoes', 'oat milk 2l', 'spülmittel']) {
        await bench.step('type "$word"', () async {
          for (var i = 1; i <= word.length; i++) {
            _type(field, word.substring(0, i));
            await Future<void>.delayed(const Duration(milliseconds: 90));
          }
        }, settle: const Duration(milliseconds: 500));
        final before = _checks().length;
        await bench.step(
            'add "$word"', () => field.performAction(TextInputAction.done),
            answered: () =>
                field.textEditingValue.text.isEmpty &&
                (_text(RegExp(word.split(' ').first, caseSensitive: false)) !=
                        null ||
                    _checks().length > before),
            settle: const Duration(milliseconds: 1200));
      }
      await bench.step('leave the add line', () {
        FocusManager.instance.primaryFocus?.unfocus();
      }, settle: const Duration(milliseconds: 600));
    }
    final mid = Offset(_screen.width / 2, _screen.height * 0.6);
    for (var i = 0; i < 6; i++) {
      await bench.step('fling the list down ${i + 1}',
          () => _swipe(mid, Offset(0, -_screen.height * 0.45)),
          settle: const Duration(milliseconds: 1400));
    }
    for (var i = 0; i < 3; i++) {
      await bench.step('fling the list up ${i + 1}',
          () => _swipe(mid, Offset(0, _screen.height * 0.45)),
          settle: const Duration(milliseconds: 1400));
    }
    await bench.step('back to Lists', _back,
        answered: () => _shows<ListsScreen>() && _text('New list') != null,
        settle: const Duration(milliseconds: 900));
  }

  // ---- sheets -------------------------------------------------------------
  if (runs('sheets')) {
    Future<void> sheet(String tab, String tooltip) async {
      _tap(_navTab(tab));
      if (!await _until(() => _tooltip(tooltip) != null)) {
        _say('no "$tooltip" on $tab');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await bench.step('open "$tooltip"', () => _tap(_tooltip(tooltip)),
          answered: () =>
              _tooltip(tooltip) == null &&
              _find((w) => w is EditableText) != null,
          settle: const Duration(milliseconds: 1000));
      await bench.step('close "$tooltip"', _back,
          answered: () => _tooltip(tooltip) != null,
          settle: const Duration(milliseconds: 900));
    }

    await sheet('Money', 'Add expense');
    await sheet('Chores', 'Add chore');
    await sheet('Lists', 'New list');
  }

  // ---- the pinwall board --------------------------------------------------
  if (runs('pinwall')) {
    _tap(_navTab('Home'));
    await _until(() => _shows<HouseholdHubScreen>());
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final button = _find((w) => w.key == const ValueKey('hub-pinwall-button'));
    await bench.step('open the pinwall board', () {
      if (!_tap(button)) unawaited(router.push('/home/pinwall'));
    },
        answered: () => _shows<PinwallBoardScreen>(),
        settle: const Duration(milliseconds: 2500));
    final mid = Offset(_screen.width / 2, _screen.height / 2);
    for (final (i, delta) in const [
      Offset(-220, -120),
      Offset(-220, 160),
      Offset(260, 140),
      Offset(200, -200),
    ].indexed) {
      await bench.step(
          'pan the board ${i + 1}', () => _swipe(mid, delta, ms: 260),
          settle: const Duration(milliseconds: 1200));
    }
    await bench.step('leave the board', _back,
        answered: () => _shows<HouseholdHubScreen>(),
        settle: const Duration(milliseconds: 900));
  }

  // ---- the calendar -------------------------------------------------------
  if (runs('calendar')) {
    _tap(_navTab('Home'));
    await _until(() => _shows<HouseholdHubScreen>());
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await bench.step('open the calendar', () {
      unawaited(router.push('/calendar'));
    },
        answered: () =>
            _shows<CalendarScreen>() && _text(RegExp(r'^Chore \d')) != null,
        settle: const Duration(milliseconds: 2000));
    final mid = Offset(_screen.width / 2, _screen.height * 0.66);
    for (var i = 0; i < 3; i++) {
      await bench.step(
          'next week ${i + 1}', () => _swipe(mid, const Offset(-240, 0)),
          settle: const Duration(milliseconds: 1200));
    }
    final low = Offset(_screen.width / 2, _screen.height * 0.7);
    for (var i = 0; i < 2; i++) {
      await bench.step('scroll the calendar ${i + 1}',
          () => _swipe(low, Offset(0, -_screen.height * 0.4)),
          settle: const Duration(milliseconds: 1200));
    }
    await bench.step('leave the calendar', _back,
        answered: () => _shows<HouseholdHubScreen>(),
        settle: const Duration(milliseconds: 900));
  }

  // ---- Money with 800 expenses --------------------------------------------
  if (runs('money')) {
    _tap(_navTab('Money'));
    await _until(() => _text(RegExp(r'^Expense \d')) != null);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final mid = Offset(_screen.width / 2, _screen.height * 0.6);
    for (var i = 0; i < 6; i++) {
      await bench.step('fling Money down ${i + 1}',
          () => _swipe(mid, Offset(0, -_screen.height * 0.45)),
          settle: const Duration(milliseconds: 1400));
    }
    // A row in the open, not one under the tab bar or the add button.
    final row = _find((w) {
      return w is Text && (w.data ?? '').startsWith('Expense ');
    },
        where: (at) =>
            at.dy > _screen.height * 0.3 && at.dy < _screen.height * 0.6);
    await bench.step('open an expense', () => _tap(row),
        answered: () => !_shows<ExpensesScreen>(),
        settle: const Duration(milliseconds: 1200));
    await bench.step('close the expense', _back,
        answered: () => _shows<ExpensesScreen>(),
        settle: const Duration(milliseconds: 900));
  }

  // ---- the whole run ------------------------------------------------------
  final measured = bench.steps.where((s) => s['step'] != 'launch').toList();
  num most(String key) => measured.fold<num>(
      0, (a, s) => ((s[key] as num?) ?? 0) > a ? s[key]! as num : a);
  int sum(String key) =>
      measured.fold<int>(0, (a, s) => a + ((s[key] as int?) ?? 0));
  final summary = {
    'steps': measured.length,
    'worstBuildMs': most('buildMs'),
    'worstWorkMs': most('workMs'),
    'worstRasterMs': most('rasterMs'),
    'worstTotalMs': most('totalMs'),
    'framesOver32': sum('over32'),
    'framesOver32Ours': sum('over32Ours'),
    'framesOver16': sum('over16'),
    'buildsOver16': sum('buildOver16'),
    'frames': sum('frames'),
    'worstStallMs': most('stallMs'),
    'unanswered': [
      for (final s in measured)
        if (s['answered'] == false) s['step']
    ],
    'answeredLaterThanNextFrame': [
      for (final s in measured)
        if (((s['answerFrames'] as int?) ?? 0) > 1)
          '${s['step']} (${s['answerFrames']})'
    ],
    'requests': server.requests,
    'notAnswered': server.missed,
    'rssMb': ProcessInfo.currentRss ~/ (1024 * 1024),
    'semantics': SemanticsBinding.instance.semanticsEnabled,
  };
  print('FEEL_BENCH ${jsonEncode(summary)}');
  final out = Platform.environment['FEEL_BENCH_OUT'];
  if (out != null) {
    File(out).writeAsStringSync(const JsonEncoder.withIndent(' ')
        .convert({'summary': summary, 'steps': bench.steps}));
  }
  await db.close();
  if (Platform.environment['FEEL_BENCH_HOLD'] != null) {
    final over = [
      for (final MapEntry(:key, :value) in _limits.entries)
        if ((summary[key]! as num) > value)
          '$key ${summary[key]}, at most $value',
      for (final step in summary['unanswered']! as List) 'no answer: $step',
    ];
    print(over.isEmpty ? 'HELD' : 'OVER THE LIMIT: ${over.join('; ')}');
    if (over.isNotEmpty) exit(1);
  }
  exit(0);
}

/// What a whole run may cost at most (all parts, the launch counted apart), on
/// a laptop with nothing else to do.
const _limits = <String, num>{
  'framesOver32Ours': 7,
  'worstWorkMs': 32,
};
