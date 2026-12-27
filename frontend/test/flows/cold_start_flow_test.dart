import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/app_running.dart' show AppFrame;
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/initial_sync_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart'
    show connectivityServiceProvider;
import 'package:mitlist/router.dart';
import 'package:mitlist/screens/auth/cold_start_screen.dart';
import 'package:mitlist/screens/auth/welcome_screen.dart';
import 'package:mitlist/screens/lists/list_detail_screen.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/list/list_detail_skeleton.dart';
import 'package:mitlist/widgets/list/staple_chips.dart';
import 'package:mitlist/screens/lists/lists_screen.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/first_home.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/sheets/join_household_sheet.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/utils/keeps_typing.dart';
import 'package:mitlist/widgets/mitlist_bottom_nav.dart';
import 'package:mitlist/widgets/offline_banner.dart';
import 'package:mitlist/widgets/brand/brand_spinner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../perf/perf_probe.dart';
import '../support/fake_network.dart';
import '../support/fakes.dart';

// The whole first run (D-79) over the app's own router, repositories and
// API client, with only the server faked: the cold start, the swap to the
// real list, and back to Lists.

const _gid = '11111111-1111-1111-1111-111111111111';
const _lid = '22222222-2222-2222-2222-222222222222';
const _me = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';

String _iso(DateTime t) => t.toUtc().toIso8601String();

final _guest = User(
  id: _me,
  email: 'guest_1@mitlist.local',
  firstName: 'Happy',
  lastName: 'Otter',
  isActive: true,
  isVerified: true,
  isGuest: true,
  hasName: false,
  createdAt: DateTime.utc(2026, 12, 1),
  updatedAt: DateTime.utc(2026, 12, 1),
);

/// The server: households, lists and items as the app makes them.
class _Server {
  final groups = <Map<String, dynamic>>[];
  final lists = <Map<String, dynamic>>[];
  final items = <String, Map<String, dynamic>>{};
  int _seq = 0;

  Map<String, dynamic>? get list => lists.firstOrNull;

  late final Map<String, FakeRoute> routes = {
    'GET /auth/me': (_) => FakeReply.ok(_guest.toJson()),
    'GET /groups': (_) => FakeReply.ok(groups),
    'POST /groups': (request) {
      final body = (request.data as Map).cast<String, dynamic>();
      final now = _iso(DateTime.now());
      final group = {
        'id': _gid,
        'name': body['name'],
        'currency': body['currency'] ?? 'EUR',
        'member_count': 1,
        'created_at': now,
        'updated_at': now,
      };
      groups.add(group);
      return FakeReply(201, group);
    },
    'GET /groups/$_gid': (_) => FakeReply.ok(groups.first),
    'GET /groups/$_gid/members': (_) => const FakeReply.ok([
          {'user_id': _me, 'display_name': 'Happy Otter', 'role': 'admin'},
        ]),
    'GET /lists': (_) => FakeReply.ok([
          for (final l in lists)
            {
              ...l,
              'item_count': items.length,
              'item_preview': [for (final i in items.values) i['name']],
            }
        ]),
    'POST /lists': (request) {
      final body = (request.data as Map).cast<String, dynamic>();
      final now = _iso(DateTime.now());
      final list = {
        'id': _lid,
        'group_id': body['group_id'],
        'name': body['name'],
        'type': body['type'] ?? 'shopping',
        'created_at': now,
        'updated_at': now,
      };
      lists.add(list);
      return FakeReply(201, list);
    },
    'GET /lists/$_lid': (_) => FakeReply.ok(list),
    'GET /lists/$_lid/items': (_) => FakeReply.ok(items.values.toList()),
    'GET /lists/$_lid/item-photos': (_) => const FakeReply.ok([]),
    'POST /lists/ops': _ops,
    // The rest of the launch's catch-up pull: a new household has nothing.
    'GET /chores/current': (_) => const FakeReply.ok([]),
    'GET /pinwall/posts': (_) => const FakeReply.ok([]),
    'GET /expenses': (_) => const FakeReply.ok([]),
    'GET /notifications/unread-count': (_) => const FakeReply.ok({'count': 0}),
    'GET /finance/summary': (_) => const FakeReply.ok({
          'balances': [
            {
              'user_id': _me,
              'display_name': 'Happy Otter',
              'paid': 0,
              'owed': 0,
              'total': 0,
            }
          ],
          'reimbursements': [],
        }),
    'GET /finance/settlements': (_) => const FakeReply.ok([]),
    'GET /recurring-expenses': (_) => const FakeReply.ok([]),
    'GET /meal-plans': (_) => const FakeReply.ok([]),
    'GET /activity': (_) => const FakeReply.ok({'events': []}),
    'GET /groups/$_gid/home': (_) => FakeReply.ok({
          'group': groups.first,
          'activities': [],
          'pinwall_posts': [],
          'today_meals': [],
        }),
    'GET /billing/status': (_) => const FakeReply(404),
    'GET /invites/MOLE/preview': (_) => const FakeReply.ok({
          'household_name': 'Beach house',
          'inviter_name': 'Sam',
          'member_count': 3,
          'status': 'valid',
        }),
  };

  FakeReply _ops(RequestOptions request) {
    final results = <Map<String, dynamic>>[];
    for (final raw in ((request.data as Map)['ops'] as List).cast<Map>()) {
      final op = raw.cast<String, dynamic>();
      final path = op['path'] as String;
      final args = (op['body'] as Map?)?.cast<String, dynamic>() ?? const {};
      final now = _iso(DateTime.now());
      if (op['method'] == 'POST' && path == '/lists/$_lid/items') {
        final id = 'item-${++_seq}';
        items[id] = {
          'id': id,
          'list_id': _lid,
          'quantity': 1,
          'unit': '',
          'checked': false,
          'position': items.length,
          'added_by': _me,
          ...args,
          'created_at': now,
          'updated_at': now,
        }..remove('expected_updated_at');
        results.add({'status': 201, 'body': items[id]});
        continue;
      }
      results.add({
        'status': 404,
        'body': {'error': 'not found'}
      });
    }
    return FakeReply.ok({'results': results});
  }
}

/// A device with no account: the cold start makes a guest.
class _Auth implements AuthService {
  _Auth(this.tokens);
  final FakeTokenStore tokens;
  bool signedIn = false;
  int guestsMade = 0;

  /// Whose data this phone holds: whoever was signed in here last.
  String? owner;

  @override
  String? get localDataOwner => owner;

  /// The server answers the new guest once the test says so.
  final guestMade = Completer<void>();

  @override
  Future<bool> bootstrapSession() async => signedIn;

  @override
  Future<bool> isAuthenticated() async => signedIn;

  @override
  User? get cachedMe => signedIn ? _guest : null;

  @override
  Future<User> getMe() async => _guest;

  @override
  Future<TokenPair> createGuest({
    bool rememberMe = true,
    String? inviteCode,
    String? firstName,
    String? language,
    String? timeZone,
  }) async {
    guestsMade++;
    await guestMade.future;
    signedIn = true;
    owner = _me;
    await tokens.save(accessToken: 'access', refreshToken: 'refresh');
    return TokenPair(
        accessToken: 'access', refreshToken: 'refresh', user: _guest);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => invocation.isGetter
      ? null
      : Future<Never>.error(
          StateError('not in this flow: ${invocation.memberName}'));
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

/// Where screenshots of the flow go (`--dart-define=FLOW_SHOTS=<dir>`);
/// none without it.
const _shotsDir = String.fromEnvironment('FLOW_SHOTS');

Future<void> _loadFonts() async {
  for (final (family, asset) in [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ('Noto Emoji Items', 'assets/fonts/NotoEmoji-ItemIcons.ttf'),
  ]) {
    try {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    } catch (_) {}
  }
}

final _shotKey = GlobalKey();

class _Phone {
  _Phone({
    Duration latency = Duration.zero,
    this.lang = 'en',
    this.dark = false,
  }) {
    net = FakeNetwork(routes: server.routes, link: Healthy(latency: latency));
  }
  final String lang;
  final bool dark;
  final server = _Server();
  late final FakeNetwork net;
  final tokens = FakeTokenStore();
  late final auth = _Auth(tokens);
  final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
      closeStreamsSynchronously: true));
  late ProviderContainer container;

  Future<void> open(WidgetTester tester,
      {Map<String, Object> prefs = const {}}) async {
    SharedPreferences.setMockInitialValues(prefs);
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.localeTestValue = Locale(lang);
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    // The app's own fonts: whether the bar has room for the doors depends
    // on the words' real widths.
    await _loadFonts();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        connectivityServiceProvider
            .overrideWithValue(FakeConnectivityService()),
        dioProvider.overrideWith((ref) {
          final dio = createApiClient(ref, tokens)..httpClientAdapter = net;
          return dio;
        }),
        authServiceProviderAsync.overrideWith((ref) async => auth),
        serverProvidersAnswerProvider
            .overrideWith((ref) async => {'guest_start': true, 'guest': true}),
        sseServiceProvider.overrideWithValue(_NoSse()),
        grocerySeedProvider.overrideWith((ref) async {}),
      ],
      child: Consumer(builder: (context, ref, _) {
        container = ProviderScope.containerOf(context);
        // As the app does once someone is signed in (app.dart).
        ref.listen<bool>(authStateProvider, (previous, next) {
          if (next) unawaited(ref.read(initialSyncProvider.notifier).start());
        });
        return RepaintBoundary(
            key: _shotKey,
            child: MaterialApp.router(
              debugShowCheckedModeBanner: false,
              locale: Locale(lang),
              theme: MitlistTheme.light,
              darkTheme: MitlistTheme.dark,
              themeMode: dark ? ThemeMode.dark : ThemeMode.light,
              routerConfig: ref.watch(routerProvider),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => AppFrame(child: child!),
            ));
      }),
    ));
    await settle(tester);
  }

  /// The tallest the sync bar over the pages has been on any frame.
  double tallestBar = 0;

  Future<void> settle(WidgetTester tester, [int frames = 12]) async {
    for (var i = 0; i < frames; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 250));
      tallestBar = math.max(tallestBar, _barHeight(tester));
    }
  }

  /// Settles until [finder] finds something (at most [frames] frames), so a
  /// busy machine does not fail a step that is only slower.
  Future<void> settleUntil(WidgetTester tester, Finder finder,
      {int frames = 120}) async {
    for (var i = 0; i < frames && !tester.any(finder); i++) {
      await settle(tester, 1);
    }
    await settle(tester, 4);
  }

  static double _barHeight(WidgetTester tester) {
    final frame = find.byType(OfflineBanner);
    if (!tester.any(frame)) return 0;
    final page = find.descendant(of: frame, matching: find.byType(Expanded));
    if (!tester.any(page)) return 0;
    return tester.getSize(frame).height - tester.getSize(page.first).height;
  }

  /// A picture of the screen as it is, when the run asks for them.
  Future<void> shoot(WidgetTester tester, String name) async {
    if (_shotsDir.isEmpty) return;
    final boundary =
        _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_shotsDir/$name-$lang-${dark ? 'dark' : 'light'}.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  Future<void> close(WidgetTester tester) async {
    final unserved = {
      for (final r in net.requests)
        if (!server.routes.containsKey(r.path)) r.path
    };
    if (unserved.isNotEmpty) debugPrint('UNSERVED: ${unserved.join(', ')}');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 31));
    await db.close();
  }
}

void main() {
  /// Types a line on the cold start and lets the account, household and list
  /// be made behind it; the real list then takes over.
  Future<Rect> addThenSwap(WidgetTester tester, _Phone phone,
      {String inAddLine = ''}) async {
    await tester.enterText(find.byType(EditableText).first, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    if (inAddLine.isNotEmpty) {
      await tester.enterText(find.byType(EditableText).first, inAddLine);
      await tester.pump();
    }
    await phone.shoot(tester, 'cold-start');
    final line = tester.getRect(find.text('Oat milk'));
    // The very field goes on into the list: a new one would open its own
    // connection to the keyboard, and what is typed meanwhile would be lost.
    final field = tester.state(find.byType(EditableText).first);
    tester.testTextInput.log.clear();
    phone.auth.guestMade.complete();
    await phone.settleUntil(tester, find.byType(ListDetailScreen));
    expect(tester.state(find.byType(EditableText).first), same(field));
    await phone.settle(tester, 8);
    expect(find.byType(ListDetailScreen), findsOneWidget);
    expect(tester.state(find.byType(EditableText).first), same(field));
    // Its keyboard connection stays open the whole way.
    expect(
      [
        for (final call in tester.testTextInput.log)
          if (call.method == 'TextInput.clearClient' ||
              call.method == 'TextInput.setClient' ||
              call.method == 'TextInput.hide')
            call.method,
      ],
      isEmpty,
    );
    await phone.shoot(tester, 'list-after-swap');
    return line;
  }

  final looks = _shotsDir.isEmpty
      ? [('en', false)]
      : [('en', false), ('en', true), ('de', false), ('de', true)];
  for (final (lang, dark) in looks) {
    testWidgets(
        'lines added on the cold start are on the list, and back on Lists, '
        'with no reload ($lang${dark ? ', dark' : ''})', (tester) async {
      final phone = _Phone(lang: lang, dark: dark);
      await phone.open(tester);
      expect(find.byType(ColdStartScreen), findsOneWidget);
      final line = await addThenSwap(tester, phone);
      // The line stays where it was: the staples stay under the add line.
      expect(tester.getRect(find.text('Oat milk')), line);

      await tester.tap(find.byTooltip(lang == 'de' ? 'Zurück' : 'Back'));
      await phone.settleUntil(tester, find.byType(ListsScreen));
      expect(find.byType(ListsScreen), findsOneWidget);
      expect(find.text(lang == 'de' ? 'Einkäufe' : 'Groceries'), findsWidgets);
      expect(find.text('Oat milk'), findsWidgets);
      // And the server has both, sent once the person left the list.
      expect(phone.server.lists, hasLength(1));
      expect(phone.server.items.values.map((i) => i['name']), ['Oat milk']);
      await phone.close(tester);
    });
  }

  testWidgets(
      'the browser back (an installed web app) after the swap still finds the '
      'list on Lists, with no reload', (tester) async {
    final phone = _Phone(latency: const Duration(milliseconds: 600));
    await phone.open(tester);
    await addThenSwap(tester, phone);

    // The browser goes back to the page before: the cold start's address.
    final router = phone.container.read(routerProvider);
    // ignore: invalid_use_of_protected_member
    await router.routeInformationProvider
        .didPushRouteInformation(RouteInformation(uri: Uri.parse('/welcome')));
    await phone.settle(tester, 20);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/home');
    expect(find.text('Groceries'), findsWidgets);
    router.go('/lists');
    await phone.settle(tester, 20);
    expect(find.byType(ListsScreen), findsOneWidget);
    expect(find.text('Groceries'), findsWidgets);
    expect(find.text('Oat milk'), findsWidgets);
    await phone.close(tester);
  });

  testWidgets(
      'the app bar is the same across the swap: back, the title, Invite code '
      'and Sign in, the menu; nothing jumps', (tester) async {
    final phone = _Phone();
    await phone.open(tester);
    Rect at(Finder f) => tester.getRect(f);
    final appBar = find.byType(AppBar);
    Finder inBar(Finder f) => find.descendant(of: appBar, matching: f);

    await tester.enterText(find.byType(EditableText).first, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.enterText(find.byType(EditableText).first, 'Bre');
    await tester.pump();
    final before = (
      back: at(inBar(find.byTooltip('Back'))),
      title: at(inBar(find.text('Groceries'))),
      household: at(inBar(find.text('Home'))),
      invite: at(find.byKey(const ValueKey('cold-start-invite'))),
      signIn: at(find.byKey(const ValueKey('cold-start-sign-in'))),
      menu: at(inBar(find.byTooltip('List options'))),
      line: at(find.text('Oat milk')),
    );

    phone.auth.guestMade.complete();
    // Every frame of the swap: one screen or the other, never a spinner.
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(BrandSpinner), findsNothing);
    }
    await phone.settleUntil(tester, find.byType(ListDetailScreen));
    expect(find.byType(ColdStartScreen), findsNothing);
    expect(find.byType(ListDetailScreen), findsOneWidget);

    expect(at(inBar(find.byTooltip('Back'))), before.back);
    expect(at(inBar(find.text('Groceries'))), before.title);
    expect(at(inBar(find.text('Home'))), before.household);
    expect(at(find.byKey(const ValueKey('list-invite'))), before.invite);
    expect(at(find.byKey(const ValueKey('list-sign-in'))), before.signIn);
    expect(at(inBar(find.byTooltip('List options'))), before.menu);
    // The lines came over written, not added again: nothing to undo.
    expect(find.byKey(const ValueKey('list-undo')), findsNothing);
    expect(find.text('Oat milk'), findsOneWidget);
    expect(at(find.text('Oat milk')).left, before.line.left);
    // What was still in the add line is still there, and still being typed.
    final addLine =
        tester.widget<EditableText>(find.byType(EditableText).first);
    expect(addLine.controller.text, 'Bre');
    expect(addLine.focusNode.hasFocus, isTrue);
    await phone.close(tester);
  });

  testWidgets(
      'in a browser with a screen reader the list waits until the add line is '
      'left: it would be a new, deaf field there', (tester) async {
    debugReconnectLosesTyping = true;
    addTearDown(() => debugReconnectLosesTyping = null);
    final phone = _Phone();
    await phone.open(tester);
    await tester.enterText(find.byType(EditableText).first, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.none);
    tester
        .widget<EditableText>(find.byType(EditableText).first)
        .onSubmitted!('Oat milk');
    await tester.pump();
    phone.auth.guestMade.complete();
    await phone.settle(tester, 40);
    expect(find.byType(ColdStartScreen), findsOneWidget);
    // The server has it all the same: they may close the tab now.
    Iterable<Object?> onServer() =>
        phone.server.items.values.map((i) => i['name']);
    expect(onServer(), ['Oat milk']);
    // Still typing: the next thing is taken like the first.
    await tester.enterText(find.byType(EditableText).first, 'Bread');
    tester
        .widget<EditableText>(find.byType(EditableText).first)
        .onSubmitted!('Bread');
    await phone.settle(tester, 10);
    expect(find.text('Bread'), findsWidgets);
    expect(onServer(), ['Oat milk', 'Bread']);

    FocusManager.instance.primaryFocus!.unfocus();
    await phone.settleUntil(tester, find.byType(ListDetailScreen));
    expect(find.byType(ListDetailScreen), findsOneWidget);
    expect(find.text('Oat milk'), findsOneWidget);
    expect(find.text('Bread'), findsOneWidget);
    await phone.settle(tester, 10);
    expect(onServer(), ['Oat milk', 'Bread']);
    await phone.close(tester);
  });

  testWidgets(
      'a line tapped before the list takes over opens for editing on it: the '
      'tap is not lost', (tester) async {
    final phone = _Phone();
    await phone.open(tester);
    await tester.enterText(find.byType(EditableText).first, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.tap(find.text('Oat milk'));
    await tester.pump();
    phone.auth.guestMade.complete();
    await phone.settleUntil(tester, find.byType(ListDetailScreen));
    await phone.settle(tester, 10);
    final accessory = find.byKey(const ValueKey('list-edit-accessory'));
    expect(accessory, findsOneWidget);
    // The line has the keyboard, not the add line.
    final focused = tester
        .widgetList<EditableText>(find.byType(EditableText))
        .singleWhere((e) => e.focusNode.hasFocus);
    expect(focused.controller.text, 'Oat milk');
    await phone.close(tester);
  });

  testWidgets('the list waits for an open menu, whose actions still work',
      (tester) async {
    final phone = _Phone();
    await phone.open(tester);
    await tester.enterText(find.byType(EditableText).first, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('cold-start-menu')));
    await phone.settle(tester, 5);
    phone.auth.guestMade.complete();
    await phone.settle(tester, 40);
    expect(find.byType(ColdStartScreen), findsOneWidget);

    await tester.tap(find.text('Clear list'));
    await phone.settleUntil(tester, find.byType(ListDetailScreen));
    expect(find.text('Check all'), findsNothing);
    expect(find.text('Oat milk'), findsNothing);
    await phone.close(tester);
  });

  testWidgets(
      'on a narrow German phone the undo arrow takes the place of "Invite '
      'code", never of the name of the list', (tester) async {
    final phone = _Phone(lang: 'de');
    await phone.open(tester);
    tester.view.physicalSize = Size(
        360 * tester.view.devicePixelRatio, tester.view.physicalSize.height);
    await tester.pump();
    expect(find.byKey(const ValueKey('cold-start-invite')), findsOneWidget);
    phone.auth.guestMade.complete();
    await phone.settleUntil(tester, find.byType(ListDetailScreen));
    await tester.enterText(find.byType(EditableText).first, 'Brot');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await phone.settle(tester, 10);
    expect(find.byKey(const ValueKey('list-undo')), findsOneWidget);
    expect(find.byKey(const ValueKey('list-sign-in')), findsOneWidget);
    expect(find.byKey(const ValueKey('list-invite')), findsNothing);
    final title = tester.renderObject<RenderParagraph>(find.descendant(
        of: find.byType(AppBar), matching: find.text('Einkäufe')));
    expect(title.didExceedMaxLines, isFalse);
    // It waits in the menu.
    await tester.tap(find.byTooltip('Listenoptionen'));
    await phone.settle(tester, 10);
    expect(find.text('Einladung'), findsOneWidget);
    await phone.close(tester);
  });

  testWidgets(
      'back on the cold start waits for the household, then opens Lists with '
      'what was typed', (tester) async {
    final phone = _Phone();
    await phone.open(tester);
    await tester.enterText(find.byType(EditableText).first, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('cold-start-back')));
    await tester.pump();
    // Held, and shown to be: the arrow waits.
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('cold-start-back')),
            matching: find.byType(BrandSpinner)),
        findsOneWidget);
    expect(find.byType(ColdStartScreen), findsOneWidget);

    phone.auth.guestMade.complete();
    await phone.settleUntil(tester, find.byType(ListsScreen));
    expect(find.byType(ListsScreen), findsOneWidget);
    expect(find.text('Groceries'), findsWidgets);
    expect(find.text('Oat milk'), findsWidgets);
    await phone.close(tester);
  });

  testWidgets(
      'the cold start left while the household is being made still ends '
      'signed in, with the list on Lists (no reload)', (tester) async {
    final phone = _Phone();
    await phone.open(tester);
    await tester.enterText(find.byType(EditableText).first, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    // Away from the cold start while the guest is still being made (the
    // web's back, or any route change that is not Invite code or Sign in).
    phone.container.read(routerProvider).go('/login');
    await phone.settle(tester, 4);
    expect(find.byType(ColdStartScreen), findsNothing);

    phone.auth.guestMade.complete();
    await phone.settleUntil(tester, find.byType(ListsScreen));
    expect(phone.container.read(authStateProvider), isTrue);
    expect(find.byType(ListsScreen), findsOneWidget);
    expect(find.text('Groceries'), findsWidgets);
    expect(find.text('Oat milk'), findsWidgets);
    await phone.close(tester);
  });

  for (final lost in [false, true]) {
    testWidgets(
        lost
            ? 'a session the server ended goes on where it was after sign-in'
            : 'Sign in on the first list goes to the account, not back to the '
                'list left behind', (tester) async {
      final phone = _Phone();
      await phone.open(tester);
      await addThenSwap(tester, phone);
      final app = phone.container;
      if (lost) {
        phone.auth.signedIn = false;
        app.read(sessionLostProvider.notifier).state = true;
        app.read(authStateProvider.notifier).state = false;
      } else {
        await tester.tap(find.byKey(const ValueKey('list-sign-in')));
        await phone.settle(tester, 4);
        await tester.tap(find.widgetWithText(AppButton, 'Sign in').last);
      }
      await phone.settle(tester, 8);
      expect(app.read(authStateProvider), isFalse);

      app.read(authStateProvider.notifier).state = true;
      await tester.pump();
      expect(app.read(routerProvider).state.uri.path,
          lost ? startsWith('/lists/') : '/home');
      await phone.settle(tester, 8);
      await phone.close(tester);
    });
  }

  testWidgets('a second tap on the waiting back arrow takes it back',
      (tester) async {
    final phone = _Phone();
    await phone.open(tester);
    await tester.tap(find.byKey(const ValueKey('cold-start-back')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('cold-start-back')));
    await tester.pump();
    expect(find.byType(BrandSpinner), findsNothing);
    phone.auth.guestMade.complete();
    await phone.settleUntil(tester, find.byType(ListDetailScreen));
    expect(find.byType(ListDetailScreen), findsOneWidget);
    await phone.close(tester);
  });

  testWidgets('the first run puts up no sync bar while it sets itself up',
      (tester) async {
    final phone = _Phone(latency: const Duration(milliseconds: 400));
    await phone.open(tester);
    await addThenSwap(tester, phone);
    // A visit's worth: the idle window passes, ops go out.
    await phone.settle(tester, 100);
    await tester.tap(find.byTooltip('Back'));
    await phone.settleUntil(tester, find.byType(ListsScreen));
    expect(phone.server.items, hasLength(1));
    expect(phone.tallestBar, 0);
    expect(find.textContaining('Syncing'), findsNothing);
    await phone.close(tester);
  });

  testWidgets(
      'the list shows the lines, its title and the add line on its first '
      'frame: nothing flashes as it takes over', (tester) async {
    final phone = _Phone();
    await phone.open(tester);
    await tester.enterText(find.byType(EditableText).first, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.enterText(find.byType(EditableText).first, 'Bre');
    await tester.pump();
    phone.auth.guestMade.complete();
    final list = find.byType(ListDetailScreen);
    for (var i = 0; i < 2000 && !tester.any(list); i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // The first frame of the list: no read of its own has answered yet.
    expect(list, findsOneWidget);
    Finder onList(Finder f) => find.descendant(of: list, matching: f);
    expect(onList(find.text('Oat milk')), findsOneWidget);
    expect(onList(find.text('Groceries')), findsWidgets);
    expect(onList(find.byType(ListDetailSkeleton)), findsNothing);
    final field =
        tester.widget<EditableText>(onList(find.byType(EditableText)).first);
    expect(field.controller.text, 'Bre');
    await phone.settle(tester, 8);
    await phone.close(tester);
  });

  testWidgets(
      'nothing added around the swap is lost: a line typed on every frame '
      'while the list takes over is on it', (tester) async {
    final phone = _Phone(latency: const Duration(milliseconds: 300));
    await phone.open(tester);
    final typed = <String>[];
    var n = 0;
    String name() {
      final k = n++;
      final word = String.fromCharCodes(
          [97 + k ~/ 676 % 26, 97 + k ~/ 26 % 26, 97 + k % 26]);
      return 'Thing $word';
    }

    Future<void> addLine() async {
      final line = name();
      await tester.enterText(find.byType(EditableText).first, line);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      typed.add(line);
    }

    await addLine();
    await tester.pump();
    phone.auth.guestMade.complete();
    final list = find.byType(ListDetailScreen);
    for (var i = 0; i < 400 && !tester.any(list); i++) {
      await addLine();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(list, findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await addLine();
      await tester.pump(const Duration(milliseconds: 16));
    }
    await phone.settle(tester, 8);
    final listId = phone.container
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration
        .uri
        .pathSegments
        .last;
    final repo = await tester
        .runAsync(() => phone.container.read(listRepositoryProvider.future));
    final saved =
        await tester.runAsync(() => repo!.getListWithItemsOnce(listId));
    expect(saved!.items.map((i) => i.name).toSet(), typed.toSet());
    await phone.close(tester);
  });

  testWidgets('words entered as the list takes over do not come back',
      (tester) async {
    final phone = _Phone();
    await phone.open(tester);
    final field = find.byType(EditableText);
    await tester.enterText(field.first, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.enterText(field.first, 'Honey');
    await tester.pump();
    // Once the list is on its way, before it is there.
    phone.container.listen(coldStartHandoffProvider, (_, handed) {
      if (handed == null) return;
      expect(handed.composerText, 'Honey');
      unawaited(tester.testTextInput.receiveAction(TextInputAction.done));
    });
    phone.auth.guestMade.complete();
    await phone.settleUntil(tester, find.byType(ListDetailScreen));
    await phone.settle(tester, 8);
    expect(find.text('Honey'), findsOneWidget);
    expect(tester.widget<EditableText>(field.first).controller.text, '');
    await phone.close(tester);
  });

  testWidgets(
      'the staples under the add line are there on the list\'s first '
      'frame, as they were on the cold start', (tester) async {
    final phone = _Phone();
    await phone.open(tester);
    await tester.enterText(find.byType(EditableText).first, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.byType(StapleChips), findsOneWidget);
    phone.auth.guestMade.complete();
    final list = find.byType(ListDetailScreen);
    for (var i = 0; i < 2000 && !tester.any(list); i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.descendant(of: list, matching: find.byType(StapleChips)),
        findsOneWidget);
    await phone.settle(tester, 8);
    expect(find.descendant(of: list, matching: find.byType(StapleChips)),
        findsOneWidget);
    await phone.close(tester);
  });

  testWidgets(
      'Invite code opened while the household is being made, then closed '
      'again: the list still takes over', (tester) async {
    final phone = _Phone(latency: const Duration(milliseconds: 800));
    await phone.open(tester);
    await tester.enterText(find.byType(EditableText).first, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    phone.auth.guestMade.complete();
    // The guest exists; the household is still on its way.
    for (var i = 0; i < 60 && !phone.auth.signedIn; i++) {
      await phone.settle(tester, 1);
    }
    expect(phone.server.lists, isEmpty);
    await tester.tap(find.byKey(const ValueKey('cold-start-invite')));
    await phone.settle(tester, 40);
    expect(find.byType(JoinHouseholdSheet), findsOneWidget);
    expect(find.byType(ColdStartScreen), findsOneWidget);
    Navigator.of(tester.element(find.byType(JoinHouseholdSheet)),
            rootNavigator: true)
        .pop();
    await phone.settleUntil(tester, find.byType(ListDetailScreen));
    expect(find.byType(ListDetailScreen), findsOneWidget);
    expect(find.text('Oat milk'), findsOneWidget);
    expect(phone.server.groups, hasLength(1));
    await phone.close(tester);
  });

  testWidgets(
      'a code typed on the first screen opens the invite, with no sheet left '
      'over it', (tester) async {
    final phone = _Phone();
    await phone.open(tester);
    await tester.tap(find.byKey(const ValueKey('cold-start-invite')));
    await phone.settle(tester, 4);
    await tester.enterText(
        find.descendant(
            of: find.byType(JoinHouseholdSheet),
            matching: find.byType(EditableText)),
        'mole');
    await phone.settle(tester, 4);
    await tester.tap(find.text('Continue'));
    await phone.settle(tester, 12);
    expect(find.byType(JoinHouseholdSheet), findsNothing);
    expect(find.byType(ColdStartScreen), findsNothing);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    await phone.close(tester);
  });

  // The cold start signs a new guest in by itself, and a sign-in by anyone
  // else wipes what this phone still holds for the last account.
  testWidgets(
      'someone whose session ended is not signed in as a new guest: the '
      'welcome page offers their account', (tester) async {
    final phone = _Phone();
    phone.auth.owner = 'cccccccc-cccc-cccc-cccc-cccccccccccc';
    phone.auth.guestMade.complete();
    await phone.open(tester);
    await phone.settle(tester, 20);
    expect(phone.auth.guestsMade, 0);
    expect(find.byType(ColdStartScreen), findsNothing);
    expect(find.text('I have an account'), findsOneWidget);
    await phone.close(tester);
  });

  testWidgets(
      'the answer to making the household is lost, and the next read fails '
      'too: still one household', (tester) async {
    final phone = _Phone();
    final routes = phone.server.routes;
    final read = routes['GET /groups']!, make = routes['POST /groups']!;
    var reads = 0, makes = 0;
    Never lost(RequestOptions o) => throw DioException.connectionError(
        requestOptions: o,
        reason: 'gone',
        error: const SocketException('Connection closed'));
    routes['GET /groups'] = (o) => ++reads == 2 ? lost(o) : read(o);
    routes['POST /groups'] = (o) async {
      final answer = await make(o);
      return ++makes == 1 ? lost(o) : answer;
    };
    await phone.open(tester);
    await tester.enterText(find.byType(EditableText).first, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    phone.auth.guestMade.complete();
    await phone.settleUntil(tester, find.byType(ListDetailScreen));
    expect(find.byType(ListDetailScreen), findsOneWidget);
    expect(find.text('Oat milk'), findsOneWidget);
    expect(phone.server.groups, hasLength(1));
    await phone.close(tester);
  });

  /// The app killed while the cold start wrote its lines: the guest, the
  /// household and its list exist, 'Oat milk' is on it, the rest is only in
  /// the lines kept on the device.
  Future<List<String>> relaunch(WidgetTester tester, _Phone phone,
      {required String linesOf}) async {
    final now = _iso(DateTime.now());
    phone.auth.signedIn = true;
    phone.auth.owner = _me;
    final group = {
      'id': _gid,
      'name': 'Home',
      'currency': 'EUR',
      'member_count': 1,
      'created_at': now,
      'updated_at': now,
    };
    phone.server.groups.add(group);
    phone.server.lists.add({
      'id': _lid,
      'group_id': _gid,
      'name': 'Groceries',
      'type': 'shopping',
      'created_at': now,
      'updated_at': now,
    });
    // Its own writes, still queued as the kill left them.
    final repo = ListRepository(
        db: phone.db, remote: FakeListService(), onLocalWrite: () {});
    await tester.runAsync(() async {
      await phone.db.upsertListsRows([
        ListsTableCompanion(
          id: const Value(_lid),
          groupId: const Value(_gid),
          name: const Value('Groceries'),
          type: const Value('shopping'),
          createdAt: Value(DateTime.now()),
          updatedAt: Value(DateTime.now()),
        ),
      ]);
      await writeFirstLine(repo, _lid, 'Oat milk', addedBy: _me);
    });
    await phone.open(tester, prefs: {
      'current_group_id': _gid,
      ColdStartLines.key: ['Oat milk', '2 kg rice', 'Eggs'],
      ColdStartLines.ownerKey: linesOf,
    });
    await phone.settle(tester, 40);
    final saved = await tester.runAsync(() => repo.getListWithItemsOnce(_lid));
    return [for (final i in saved!.items) i.name]..sort();
  }

  testWidgets(
      'killed before the typed lines were all written: the next launch puts '
      'the rest on the first list, once each', (tester) async {
    final phone = _Phone();
    expect(await relaunch(tester, phone, linesOf: _me),
        ['Eggs', 'Oat milk', 'rice']);
    expect(await ColdStartLines.read(), isEmpty);
    expect(phone.server.groups, hasLength(1));
    expect(phone.server.lists, hasLength(1));
    await phone.close(tester);
  });

  testWidgets(
      'once the guest exists the typed lines are kept as theirs, until the '
      'list has them', (tester) async {
    final phone = _Phone();
    final make = phone.server.routes['POST /groups']!;
    final held = Completer<void>();
    phone.server.routes['POST /groups'] = (o) async {
      await held.future;
      return make(o);
    };
    await phone.open(tester);
    await tester.enterText(find.byType(EditableText).first, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(await ColdStartLines.owner(), isNull);
    phone.auth.guestMade.complete();
    await phone.settle(tester, 10);
    // A kill here leaves a guest signed in and these for the next launch.
    expect(await ColdStartLines.owner(), _me);
    expect(await ColdStartLines.read(), ['Oat milk']);
    held.complete();
    await phone.settleUntil(tester, find.byType(ListDetailScreen));
    expect(await ColdStartLines.owner(), isNull);
    expect(await ColdStartLines.read(), isEmpty);
    await phone.close(tester);
  });

  testWidgets('lines typed for another account never reach this one\'s list',
      (tester) async {
    final phone = _Phone();
    expect(
        await relaunch(tester, phone,
            linesOf: 'dddddddd-dddd-dddd-dddd-dddddddddddd'),
        ['Oat milk']);
    await phone.close(tester);
  });

  // A tap on a tab once built every tab again, twice, and the bar again in
  // each frame of the slide: 1,847 widgets, 134 a frame, then 1,747 more. And
  // the tab being left and the one arrived at were built whole in the frame of
  // the tap, for asking in `build` whether they are on screen (OnScreen).
  testWidgets('a tap back to a tab builds no tab, and the slide nothing',
      (tester) async {
    final phone = _Phone();
    await phone.open(tester);
    await addThenSwap(tester, phone);
    await tester.tap(find.byTooltip('Back'));
    await phone.settleUntil(tester, find.byType(ListsScreen));
    Future<void> tap(String tab) => tester.tap(find
        .descendant(of: find.byType(MitlistBottomNav), matching: find.text(tab))
        .last);
    const tabs = ['Home', 'Chores', 'Kitchen', 'Money', 'Lists'];
    for (final tab in tabs) {
      await tap(tab);
      await phone.settle(tester);
    }
    const screens = {
      'Home': 'HouseholdHubScreen',
      'Chores': 'ChoresScreen',
      'Kitchen': 'RecipesScreen',
      'Money': 'ExpensesScreen',
      'Lists': 'ListsScreen',
    };
    for (final tab in tabs) {
      final builds = BuildCounter()..start();
      await tap(tab);
      await tester.pump();
      expect(builds.total, lessThan(400), reason: '$tab: ${builds.top()}');
      expect({
        for (final name in screens.values) name: builds.of(name)
      }, {
        for (final name in screens.values) name: 0
      }, reason: 'every tab is still as it was left');
      for (var frame = 1; frame < 16; frame++) {
        builds.start();
        await tester.pump(const Duration(milliseconds: 16));
        expect(builds.total, lessThan(60),
            reason: '$tab, frame $frame: ${builds.top()}');
      }
      builds.stop();
      await phone.settle(tester);
      expect(
          find
              .byWidgetPredicate((w) => '${w.runtimeType}' == screens[tab])
              .hitTestable(),
          findsOneWidget);
    }
    await phone.close(tester);
  });
}
