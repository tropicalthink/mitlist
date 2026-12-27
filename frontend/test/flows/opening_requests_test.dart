// What opening the app costs: the real app, router and API client over a fake
// network, counting its requests. Opened again an hour later, with nothing
// changed, it costs next to nothing.
//
// Prints them with --dart-define=OPENING=true.

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/app_running.dart' show AppFrame;
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/initial_sync_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart'
    show serverProvidersAnswerProvider;
import 'package:mitlist/router.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/gathered_reads.dart';
import 'package:mitlist/services/response_cache_interceptor.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/mitlist_bottom_nav.dart';

import '../support/fake_network.dart';
import '../support/offline_app.dart';

const _print = bool.fromEnvironment('OPENING');

/// A household with fifteen lists, on a server that reads many things in one
/// request ([gathers]) or on one that never heard of it.
class _Server extends HouseholdServer {
  _Server({required this.gathers}) {
    for (var l = 0; l < 15; l++) {
      final id = '22222222-2222-2222-2222-0000000000${l + 10}';
      lists[id] = {
        ...list,
        'id': id,
        'name': 'List $l',
        'item_count': 3,
        'item_preview': ['a', 'b', 'c'],
      };
      lines[id] = [
        for (final (i, name) in ['a', 'b', 'c'].indexed)
          {
            ...items[Household.itemId]!,
            'id': '33333333-3333-3333-$i${i}33-0000000000${l + 10}',
            'list_id': id,
            'name': name,
            'position': i,
            'tag': 1000 + l * 10 + i,
          }
      ];
    }
  }

  final bool gathers;
  final lists = <String, Map<String, dynamic>>{};
  final lines = <String, List<Map<String, dynamic>>>{};

  /// Every GET it answered, alone or among others.
  final answered = <String>[];

  @override
  Map<String, FakeRoute> routes() {
    final routes = super.routes()
      ..['GET /lists'] = (_) => FakeReply.ok(lists.values.toList());
    for (final id in lists.keys) {
      routes['GET /lists/$id/items'] = (_) => FakeReply.ok(lines[id]);
    }
    routes['GET /recurring-expenses'] = (_) => const FakeReply.ok([]);
    routes['GET /auth/me'] = (_) => FakeReply.ok(_SignedIn._me);
    if (gathers) routes['GET /lists/sync'] = _sync;
    final each =
        routes.map((key, route) => MapEntry<String, FakeRoute>(key, (request) {
              if (key.startsWith('GET')) answered.add(key);
              return route(request);
            }));
    if (gathers) {
      each['POST /reads'] = (request) => _reads(request.data as Map, each);
    }
    return each;
  }

  FakeReply _sync(RequestOptions request) {
    final held = (request.uri.queryParameters['held'] ?? '').split(',');
    return FakeReply.ok({
      'lists': [
        for (final list in lists.values)
          {
            ...list,
            if (!held.contains(lines[list['id']]!
                .fold<int>(0, (sum, line) => sum + (line['tag'] as int))
                .toRadixString(36)))
              'items': lines[list['id']],
          }
      ],
    });
  }

  Future<FakeReply> _reads(Map body, Map<String, FakeRoute> each) async {
    final answers = <Map<String, Object?>>[];
    for (final read in (body['reads'] as List).cast<Map>()) {
      final uri = Uri.parse(read['path'] as String);
      final route = each['GET ${uri.path}'];
      if (route == null) {
        answers.add({
          'status': 404,
          'body': {'error': 'not found'}
        });
        continue;
      }
      final reply = await route(RequestOptions(path: read['path'] as String));
      final etag = '"${jsonEncode(reply.body).hashCode}"';
      answers.add(reply.status == 200 && etag == read['etag']
          ? {'status': 304, 'etag': etag}
          : {'status': reply.status, 'etag': etag, 'body': reply.body});
    }
    return FakeReply.ok({'answers': answers});
  }
}

/// Someone signed in, whose profile is asked for once and kept a minute.
class _SignedIn implements AuthService {
  _SignedIn(this._dio);
  final Dio Function() _dio;

  static final _me = {
    'id': Household.me,
    'email': 'mira@example.com',
    'first_name': 'Mira',
    'last_name': 'Kaya',
    'is_active': true,
    'is_verified': true,
    'is_guest': false,
    'created_at': '2026-01-01T00:00:00Z',
    'updated_at': '2026-01-01T00:00:00Z',
  };

  Future<User>? _asked;

  @override
  Future<bool> bootstrapSession() async => true;
  @override
  Future<bool> isAuthenticated() async => true;
  @override
  User? get cachedMe => User.fromJson(_me);
  @override
  String? get localDataOwner => Household.me;
  @override
  Future<User> getMe() => _asked ??= _dio()
      .get<Map<String, dynamic>>('/auth/me')
      .then((answer) => User.fromJson(answer.data!));

  @override
  dynamic noSuchMethod(Invocation invocation) => invocation.isGetter
      ? null
      : Future<Never>.error(
          StateError('not in this test: ${invocation.memberName}'));
}

void main() {
  setUp(OfflineApp.setUpPlatform);

  Future<void> open(WidgetTester tester, OfflineApp app) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        ...app.overrides(),
        authServiceProviderAsync.overrideWith(
            (ref) async => _SignedIn(() => ref.read(dioProvider))),
        // What today's server says; asked by the real one once a run. (One
        // that did not name what a line may be for is asked for itself
        // before anything is withheld: `serverTakes`.)
        serverProvidersAnswerProvider.overrideWith((ref) async =>
            const {'guest': true, 'item_links': true, 'receipt_ink': true}),
        dioProvider.overrideWith((ref) {
          final dio = createApiClient(ref, app.tokens);
          final db = ref.read(appDatabaseProvider);
          dio.httpClientAdapter = GatheredReads(app.net,
              saved: db.getMarkedResponses, unchanged: db.touchResponses);
          return dio;
        }),
      ],
      child: Consumer(
        builder: (context, ref, _) => MaterialApp.router(
          theme: MitlistTheme.light,
          routerConfig: ref.watch(routerProvider),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => AppFrame(child: child!),
        ),
      ),
    ));
    final container =
        ProviderScope.containerOf(tester.element(find.byType(AppFrame)));
    // As the app does once it knows who is there (app.dart).
    container.read(initialSyncProvider.notifier).start().ignore();
    for (var i = 0; i < 150; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<(List<SeenRequest>, List<String>)> cost(
      WidgetTester tester, OfflineApp app) async {
    final server = app.server as _Server;
    app.net.requests.clear();
    server.answered.clear();
    await open(tester, app);
    final requests = List.of(app.net.requests);
    if (_print) {
      for (final r in requests) {
        final reads = r.path == 'POST /reads'
            ? ' ${[
                for (final read in (r.body as Map)['reads'] as List)
                  (read as Map)['path']
              ]}'
            : '';
        debugPrint('${r.path}$reads');
      }
      debugPrint(tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data)
          .take(30)
          .join(' | '));
      debugPrint('-- ${requests.length} requests, '
          '${server.answered.length} reads');
    }
    final answered = List.of(server.answered);
    await app.close(tester);
    return (requests, answered);
  }

  for (final gathers in [true, false]) {
    testWidgets(
        gathers
            ? 'opening asks a few times, and every thing once'
            : 'an older server is asked for each thing on its own',
        (tester) async {
      final app = OfflineApp(server: _Server(gathers: gathers));
      app.net.link = const Healthy(latency: Duration(milliseconds: 60));
      final (first, reads) = await cost(tester, app);
      final (again, readsAgain) = await cost(tester, app);
      if (gathers) {
        expect(first.length, lessThan(10));
        expect(again.length, lessThan(8));
        expect(reads.where((r) => r.contains('/items')), isEmpty);
        expect(readsAgain.toSet().length, readsAgain.length,
            reason: 'asked twice: $readsAgain');
      }
      expect(ResponseCacheInterceptor.inSavedOnly, isFalse);
      await app.dispose(tester);
    });
  }

  // Kitchen, Money and the calendar on a phone that never opened them: what
  // they open with is asked once the first screen is done, in one go, and a
  // tap shows it in its next frame without asking for it again.
  testWidgets('the other tabs are read ahead, once, after the first screen',
      (tester) async {
    final app = OfflineApp(server: _Server(gathers: true));
    app.net.link = const Healthy(latency: Duration(milliseconds: 60));
    List<String> readsOf(SeenRequest r) => r.path == 'POST /reads'
        ? [
            for (final read in (r.body as Map)['reads'] as List)
              (read as Map)['path'] as String
          ]
        : [r.path];
    bool isAhead(SeenRequest r) =>
        r.path == 'POST /reads' &&
        readsOf(r).any((path) => path.startsWith('/recipes?'));

    await open(tester, app);
    final opening = List.of(app.net.requests);
    final ahead = opening.indexWhere(isAhead);
    expect(ahead, opening.length - 1,
        reason: 'what the first screen needs comes before the other tabs');
    final reads = readsOf(opening[ahead]);
    expect(reads.toSet().length, reads.length, reason: 'twice in $reads');
    // Each counts against the person's rate limit.
    expect(reads.length, lessThanOrEqualTo(11));

    Future<void> opens(Future<void> Function() tap,
        {required String shows}) async {
      app.net.requests.clear();
      await tap();
      expect(find.textContaining(shows), findsWidgets,
          reason: 'in the first frame after the tap');
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.textContaining(shows), findsWidgets);
      final asked = app.net.requests.expand(readsOf).toList();
      expect(asked.toSet().length, asked.length, reason: 'twice in $asked');
      expect(asked.toSet().intersection(reads.toSet()), isEmpty,
          reason: 'it was read a moment ago');
    }

    Future<void> tap(int tab) async {
      final bar = tester.getRect(find.byType(MitlistBottomNav));
      await tester
          .tapAt(Offset(bar.left + bar.width * (tab + .5) / 5, bar.center.dy));
      await tester.pump();
    }

    await opens(() => tap(2), shows: 'Lentil soup');
    await opens(() => tap(3), shows: 'Market run');
    final router =
        ProviderScope.containerOf(tester.element(find.byType(AppFrame)))
            .read(routerProvider);
    await opens(() async {
      router.go('/calendar');
      await tester.pump();
      await tester.pump();
    }, shows: 'Take out the bins');
    await app.close(tester);

    // The next time it is all on the phone, and nothing is asked ahead.
    app.net.requests.clear();
    await open(tester, app);
    expect(app.net.requests.where(isAhead), isEmpty);
    await app.close(tester);
    await app.dispose(tester);
  });
}
