import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/auth/cold_start_draft.dart';
import 'package:mitlist/screens/auth/cold_start_household.dart';
import 'package:mitlist/screens/auth/cold_start_screen.dart';
import 'package:mitlist/screens/auth/welcome_screen.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/first_home.dart';
import 'package:mitlist/services/first_list_page.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/guest_check.dart';
import 'package:mitlist/sheets/join_household_sheet.dart';
import 'package:mitlist/utils/loaded_prefs.dart';
import 'package:mitlist/widgets/list/list_line.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A device with no account yet: [createGuest] waits for the test.
class _Auth implements AuthService {
  final guestMade = Completer<void>();
  String? guestLanguage;
  bool signedIn = false;
  int guestsAsked = 0;

  /// What the server, or this device's own check, says instead of a guest.
  Exception? refusal;

  @override
  Future<bool> isAuthenticated() async => signedIn;

  @override
  Future<TokenPair> createGuest({
    bool rememberMe = true,
    String? inviteCode,
    String? firstName,
    String? language,
    String? timeZone,
  }) async {
    guestsAsked++;
    guestLanguage = language;
    if (refusal case final refusal?) throw refusal;
    await guestMade.future;
    signedIn = true;
    return TokenPair(
      accessToken: 'a',
      refreshToken: 'r',
      user: User(
        id: 'guest-1',
        email: 'guest_1@mitlist.local',
        firstName: '',
        lastName: '',
        isActive: true,
        isVerified: true,
        isGuest: true,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
    );
  }

  /// Whether the browser holds someone's session, once the server says so.
  final cookie = Completer<User?>();

  @override
  Future<User?> whoseBrowser() async {
    final who = await cookie.future;
    signedIn = who != null;
    return who;
  }

  @override
  User? get cachedMe => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Groups implements GroupService {
  CreateGroupRequest? created;

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      const [];

  @override
  Future<Group> createGroup(CreateGroupRequest request) async {
    created = request;
    return Group(
      id: 'g1',
      name: request.name,
      memberCount: 1,
      currency: request.currency,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Lists implements ListRepository {
  CreateListRequest? created;
  final items = <CreateListItemRequest>[];

  @override
  Future<ListItem> createItemOfflineFirst(
    String listId,
    CreateListItemRequest req, {
    bool deferImmediateSync = false,
    String? addedBy,
  }) async {
    items.add(req);
    return ListItem(
      id: 'item-${items.length}',
      listId: listId,
      name: req.name,
      quantity: req.quantity,
      unit: req.unit,
      checked: false,
      position: items.length,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  String resolveListId(String listId) => listId;

  @override
  String resolveItemId(String itemId) => itemId;

  @override
  Future<List<ItemList>> getListsByGroupOnce(String groupId) async => const [];

  @override
  Future<ItemList> createListOfflineFirst(CreateListRequest request) async {
    created = request;
    return ItemList(
      id: 'local-l1',
      groupId: request.groupId,
      name: request.name,
      type: 'shopping',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// The list drawn in HTML before the app was there (web/first_list.js).
class _Page implements FirstListPage {
  _Page(this.state);

  @override
  FirstListState? state;
  void Function(FirstListState)? _heard;
  bool isReady = false;
  int left = 0;

  /// What was typed on it after it said the last word, before it was gone.
  FirstListState? late;

  void say(FirstListState now) => _heard!(state = now);

  @override
  void listen(void Function(FirstListState state) changed) => _heard = changed;

  @override
  void ready() => isReady = true;

  @override
  Future<void> leave() async {
    left++;
    if (late case final late?) say(late);
    state = null;
  }
}

typedef _Setup = ({
  ProviderContainer container,
  _Auth auth,
  _Groups groups,
  _Lists lists,
});

Future<_Setup> _pump(
  WidgetTester tester, {
  required Map<String, dynamic>? server,
  Locale locale = const Locale('en'),
  bool inBrowser = false,
  Exception? refusal,
  FirstListPage? page,
  Future<void>? answers,
}) async {
  // Before the server answered, the welcome shows nothing yet: the list drawn
  // before the app had its pages stands on its own.
  final first = answers == null ? const WelcomeScreen() : ColdStartScreen();
  await tester.binding.setSurfaceSize(const Size(360, 780));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final auth = _Auth()..refusal = refusal;
  final groups = _Groups();
  final lists = _Lists();
  final container = ProviderContainer(overrides: [
    coldStartWaitsProvider.overrideWithValue(inBrowser),
    firstListPageProvider.overrideWithValue(page),
    serverProvidersAnswerProvider.overrideWith((ref) async {
      await answers;
      return server;
    }),
    authServiceProviderAsync.overrideWith((ref) async => auth),
    groupServiceProviderAsync.overrideWith((ref) async => groups),
    listRepositoryProvider.overrideWith((ref) async => lists),
    refreshCachedGroupsProvider
        .overrideWithValue(({Group? ensure, String? forget}) async {}),
  ]);
  addTearDown(container.dispose);
  final router = GoRouter(
    initialLocation: '/welcome',
    routes: [
      GoRoute(
        path: '/welcome',
        name: 'welcome',
        builder: (c, s) => first,
      ),
      for (final name in ['signup', 'login'])
        GoRoute(
          path: '/$name',
          name: name,
          builder: (c, s) => Scaffold(body: Text(name.toUpperCase())),
        ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      routerConfig: router,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  return (container: container, auth: auth, groups: groups, lists: lists);
}

/// Unmounts and lets any retry wait run out, so no timer outlives the test.
Future<void> _end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 31));
}

EditableText _composer(WidgetTester tester) =>
    tester.widget<EditableText>(find.byType(EditableText).first);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'a first launch on a guest_start server is the list, add line focused',
      (tester) async {
    await _pump(tester, server: {'guest_start': true, 'guest': true});

    expect(find.byType(ColdStartScreen), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);
    // Whose list it is, under its name: the household being made.
    expect(find.byKey(const ValueKey('list-household-name')), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('What do you need?'), findsOneWidget);
    expect(_composer(tester).focusNode.hasFocus, isTrue);
    // Nothing to read first: no welcome, slides or tour.
    expect(find.text('Get started'), findsNothing);
    // The staples, and the two quiet doors in the corner.
    for (final staple in ['Milk', 'Bread', 'Eggs']) {
      expect(find.byKey(ValueKey('staple-$staple')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('cold-start-invite')), findsOneWidget);
    expect(find.byKey(const ValueKey('cold-start-sign-in')), findsOneWidget);
    await _end(tester);
  });

  testWidgets('what is typed before the account exists goes to the real list',
      (tester) async {
    final s = await _pump(tester, server: {'guest_start': true, 'guest': true});

    await tester.enterText(find.byType(EditableText).first, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('staple-Bread')));
    await tester.pump();
    // The row keeps its three: the next staple takes Bread's place.
    for (final staple in ['Milk', 'Eggs', 'Butter']) {
      expect(find.byKey(ValueKey('staple-$staple')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('staple-Bread')), findsNothing);
    expect(find.text('Oat milk'), findsOneWidget);
    expect(find.text('Bread'), findsWidgets);
    await tester.enterText(find.byType(EditableText).first, 'cof');
    await tester.pump();

    // Kept on the device meanwhile: a killed app still has them.
    expect(await ColdStartLines.read(), ['Oat milk', 'Bread']);

    s.auth.guestMade.complete();
    // The device's zone is asked for first (none in a test: a second).
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 50));

    expect(s.groups.created?.name, 'Home');
    expect(s.lists.created?.name, 'Groceries');
    final handoff = s.container.read(coldStartHandoffProvider);
    expect(handoff?.listId, 'local-l1');
    // Written to the list before it opens, so it shows them at once.
    expect(s.lists.items.map((i) => i.name), ['Oat milk', 'Bread']);
    expect(handoff?.itemIds, ['item-1', 'item-2']);
    expect(handoff?.lines, isEmpty);
    expect(handoff?.composerText, 'cof');
    expect(s.container.read(pendingAuthNavigationProvider),
        '/lists/local-l1?add=1&start=1');
    expect(s.container.read(isGuestProvider), isTrue);
    expect(s.container.read(authStateProvider), isTrue);
    expect(await ColdStartLines.read(), isEmpty);
    await _end(tester);
  });

  group('in a browser', () {
    const server = {'guest_start': true, 'guest': true};

    testWidgets('a visit makes no account, household or list', (tester) async {
      final s = await _pump(tester, server: server, inBrowser: true);
      expect(find.byType(ColdStartScreen), findsOneWidget);
      expect(_composer(tester).focusNode.hasFocus, isTrue);
      await tester.enterText(find.byType(EditableText).first, 'oat');
      await tester.pump(const Duration(minutes: 5));
      expect(s.auth.guestsAsked, 0);
      expect(s.groups.created, isNull);
      expect(s.lists.created, isNull);
      await _end(tester);
      expect(s.auth.guestsAsked, 0);
    });

    testWidgets(
        'whoever its cookie still stands for, once a slow server says so, is '
        'taken in without a word typed', (tester) async {
      final s = await _pump(tester, server: server, inBrowser: true);
      await tester.pump(const Duration(seconds: 5));
      expect(s.auth.guestsAsked, 0);
      final now = DateTime.now();
      s.auth.cookie.complete(User(
        id: 'sam',
        email: 'sam@example.com',
        firstName: 'Sam',
        lastName: '',
        isActive: true,
        isVerified: true,
        isGuest: false,
        createdAt: now,
        updatedAt: now,
      ));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(s.auth.guestsAsked, 0);
      expect(s.container.read(authStateProvider), isTrue);
      expect(s.container.read(isGuestProvider), isFalse);
      await _end(tester);
    });

    testWidgets('the first line added makes them, once', (tester) async {
      final s = await _pump(tester, server: server, inBrowser: true);
      await tester.tap(find.byKey(const ValueKey('staple-Bread')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('staple-Milk')));
      await tester.pump(const Duration(seconds: 1));
      expect(s.auth.guestsAsked, 1);
      s.auth.guestMade.complete();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
      expect(s.groups.created?.name, 'Home');
      expect(s.lists.items.map((i) => i.name), ['Bread', 'Milk']);
      expect(s.auth.guestsAsked, 1);
      await _end(tester);
    });

    testWidgets('lines kept from an earlier visit get their list',
        (tester) async {
      await ColdStartLines.write(['Eggs']);
      final s = await _pump(tester, server: server, inBrowser: true);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Eggs'), findsWidgets);
      expect(s.auth.guestsAsked, 1);
      await _end(tester);
    });

    testWidgets('with the settings read at launch, they are there at once',
        (tester) async {
      await ColdStartLines.write(['Eggs']);
      loadedPrefs = await SharedPreferences.getInstance();
      addTearDown(() => loadedPrefs = null);
      final s = await _pump(tester, server: server, inBrowser: true);
      expect(find.byKey(const ValueKey('staple-Eggs')), findsNothing);
      expect(find.text('Eggs'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Eggs'), findsOneWidget);
      expect(s.auth.guestsAsked, 1);
      await _end(tester);
    });
  });

  group('typing', () {
    const server = {'guest_start': true, 'guest': true};
    Future<void> type(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(EditableText).first, text);
      await tester.pump();
    }

    testWidgets('suggests from the first letter, and a tap adds it',
        (tester) async {
      final s = await _pump(tester, server: server, inBrowser: true);
      await type(tester, 'che');
      expect(find.byKey(const ValueKey('suggestion-cheese')), findsOneWidget);
      expect(s.auth.guestsAsked, 0);
      await tester.tap(find.byKey(const ValueKey('suggestion-cheese')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Cheese'), findsOneWidget);
      expect(_composer(tester).controller.text, isEmpty);
      expect(_composer(tester).focusNode.hasFocus, isTrue);
      await _end(tester);
    });

    testWidgets('the amount stays with the pick', (tester) async {
      await _pump(tester, server: server, inBrowser: true);
      await type(tester, '2 mil');
      await tester.tap(find.byKey(const ValueKey('suggestion-milk')));
      await tester.pump(const Duration(milliseconds: 300));
      // As the list will have it: Milk, two of it.
      final line = find.byKey(const ValueKey('cold-start-line-0'));
      expect(find.descendant(of: line, matching: find.text('Milk')),
          findsOneWidget);
      expect(tester.widget<ListLine>(line).item.quantity, 2);
      await _end(tester);
    });

    testWidgets('a German word offers the English one, and stays addable',
        (tester) async {
      await _pump(tester, server: server, inBrowser: true);
      await type(tester, '2 kartoffeln');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 300));
      ListItem line(int i) => tester
          .widget<ListLine>(find.byKey(ValueKey('cold-start-line-$i')))
          .item;
      expect(line(0).name.toLowerCase(), 'kartoffeln');
      await type(tester, '2 fromage');
      await tester.tap(find.byKey(const ValueKey('suggestion-cheese')));
      await tester.pump(const Duration(milliseconds: 300));
      final cheese = [line(0), line(1)].where((l) => l.name == 'Cheese');
      expect(cheese.single.quantity, 2);
      await _end(tester);
    });

    testWidgets('the same thing twice is one line', (tester) async {
      await _pump(tester, server: server, inBrowser: true);
      for (var i = 0; i < 2; i++) {
        await type(tester, 'Saffron');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.byKey(const ValueKey('cold-start-line-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('cold-start-line-1')), findsNothing);
      await _end(tester);
    });
  });

  group('the list drawn before the app was there', () {
    const server = {'guest_start': true, 'guest': true};
    TextEditingValue typed(WidgetTester tester) =>
        _composer(tester).controller.value;

    List<bool> ticks(WidgetTester tester) => [
          for (final line in tester.widgetList<ListLine>(find.byType(ListLine)))
            line.item.checked,
        ];

    testWidgets('goes on as it was left, moving nothing', (tester) async {
      final page = _Page(const FirstListState(
        lines: ['Milk', '2 kg potatoes'],
        ticked: {0},
      ));
      final setup =
          await _pump(tester, server: server, inBrowser: true, page: page);

      // The same behind it, without taking the keyboard from it.
      expect(find.byType(ListLine), findsNWidgets(2));
      expect(ticks(tester), [true, false]);
      expect(page.isReady, isTrue);
      expect(_composer(tester).focusNode.hasFocus, isFalse);
      expect(setup.auth.guestsAsked, 0);

      // Written on meanwhile.
      page.say(const FirstListState(
          lines: ['Milk', '2 kg potatoes', 'Eggs'], text: 'tom'));
      await tester.pump();
      expect(find.byType(ListLine), findsNWidgets(3));
      expect(ticks(tester), [false, false, false]);
      expect(find.text('Tomatoes'), findsOneWidget);
      expect(page.left, 0);

      page.late = const FirstListState(
          lines: ['Milk', '2 kg potatoes', 'Eggs'],
          text: 'toma',
          selection: TextSelection.collapsed(offset: 2),
          focused: true,
          last: true);
      page.say(const FirstListState(
          lines: ['Milk', '2 kg potatoes', 'Eggs'],
          text: 'tom',
          selection: TextSelection.collapsed(offset: 3),
          focused: true,
          last: true));
      await tester.pump();
      await tester.pump();
      expect(page.left, 1);
      expect(_composer(tester).focusNode.hasFocus, isTrue);
      expect(typed(tester).text, 'toma');
      expect(typed(tester).selection.baseOffset, 2);
      // Now the account and the list are made, and the lines kept till then.
      await tester.pump(const Duration(seconds: 1));
      expect(setup.auth.guestsAsked, 1);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(ColdStartLines.key),
          ['Milk', '2 kg potatoes', 'Eggs']);
      await _end(tester);
    });

    testWidgets('reads what the page only kept', (tester) async {
      final page = _Page(const FirstListState(
        lines: ['milk, 2 eggs and bread', 'Tomato', '1 onion, chopped'],
        ticked: {1},
        edit: 1,
      ));
      await _pump(tester, server: server, inBrowser: true, page: page);
      List<String> names() => [
            for (final line in tester.widgetList<ListLine>(
                find.byType(ListLine, skipOffstage: false)))
              line.item.name,
          ];
      expect(names(), ['milk', 'eggs', 'bread', 'Tomato', 'onion']);
      expect(ticks(tester), [false, false, false, true, false]);

      // The same thing in other words is the line that is there.
      page.say(const FirstListState(
        lines: ['milk, 2 eggs and bread', 'Tomato', '1 onion, chopped', 'eggs'],
        ticked: {1},
        focused: true,
        last: true,
      ));
      await tester.pump();
      expect(names(), ['milk', 'eggs', 'bread', 'Tomato', 'onion']);
      await _end(tester);
    });

    testWidgets('a last word from the page takes no letter typed here',
        (tester) async {
      final page = _Page(const FirstListState(text: 'Hon', focused: true));
      await _pump(tester, server: server, inBrowser: true, page: page);
      page.say(
          const FirstListState(lines: ['Honey'], focused: true, last: true));
      expect(typed(tester).text, isEmpty);
      await tester.pump();
      await tester.enterText(find.byType(EditableText).first, 'S');
      // A tap on the page's list, still on top.
      page.late =
          const FirstListState(lines: ['Honey'], ticked: {0}, last: true);
      await page.leave();
      await tester.pump();
      expect(typed(tester).text, 'S');
      expect(ticks(tester), [true]);
      await _end(tester);
    });

    testWidgets('a look alone still makes nothing', (tester) async {
      final page = _Page(const FirstListState(focused: true));
      final setup =
          await _pump(tester, server: server, inBrowser: true, page: page);
      page.say(const FirstListState(focused: true, last: true));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(page.left, 1);
      expect(_composer(tester).focusNode.hasFocus, isTrue);
      expect(setup.auth.guestsAsked, 0);
      await _end(tester);
    });

    testWidgets('Sign in asked for there opens here', (tester) async {
      final page = _Page(const FirstListState());
      final setup =
          await _pump(tester, server: server, inBrowser: true, page: page);
      page.say(const FirstListState(
          lines: ['Milk'], act: FirstListAct.signIn, last: true));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('LOGIN'), findsOneWidget);
      expect(setup.auth.guestsAsked, 0);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(ColdStartLines.key), ['Milk']);
      await _end(tester);
    });

    testWidgets('gives way where the app opens on something else',
        (tester) async {
      final page = _Page(const FirstListState());
      await _pump(tester, server: {'guest': true}, inBrowser: true, page: page);
      expect(find.byType(ColdStartScreen), findsNothing);
      expect(page.left, greaterThan(0));
      await _end(tester);
    });
  });

  // A router made after the sign-in opens Home: it has no page yet that the
  // list could take over from.
  testWidgets('the list waits for the pages it is one of', (tester) async {
    final s = await _pump(tester,
        server: {'guest_start': true, 'guest': true}, inBrowser: true);
    final draft = ColdStartDraft()..lines.add('Milk');
    ColdStartHousehold(draft, s.container).begin();
    s.auth.guestMade.complete();
    await tester.pump(const Duration(seconds: 2));
    // Made and written to meanwhile, so nothing is lost if the tab closes.
    expect([for (final item in s.lists.items) item.name], ['Milk']);
    expect(s.container.read(authStateProvider), isFalse);
    expect(s.container.read(coldStartHandoffProvider), isNull);

    draft.pagesThere = true;
    await tester.pump(const Duration(seconds: 1));
    expect(s.container.read(coldStartHandoffProvider)?.listId, 'local-l1');
    expect(s.container.read(authStateProvider), isTrue);
    draft.dispose();
    await _end(tester);
  });

  testWidgets('the household and list are named in the device language',
      (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('de', 'DE')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final s = await _pump(tester,
        server: {'guest_start': true, 'guest': true},
        locale: const Locale('de'));
    expect(find.text('Einkäufe'), findsOneWidget);
    expect(find.text('Was brauchst du?'), findsOneWidget);
    s.auth.guestMade.complete();
    // The device's zone is asked for first (none in a test: a second).
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 50));
    expect(s.auth.guestLanguage, 'de');
    expect(s.groups.created?.name, 'Zuhause');
    expect(s.groups.created?.currency, 'EUR');
    expect(s.lists.created?.name, 'Einkäufe');
    await _end(tester);
  });

  testWidgets('offline, the list still opens and says it is kept here',
      (tester) async {
    await _pump(tester, server: null);
    expect(find.byType(ColdStartScreen), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('cold-start-offline')), findsOneWidget);
    await tester.enterText(find.byType(EditableText).first, 'Eggs');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(await ColdStartLines.read(), ['Eggs']);
    await _end(tester);
  });

  // The staples were cut to slivers and the note filled what was left, so
  // nothing that was added could be seen.
  testWidgets('offline on a small phone, a line just added is in view',
      (tester) async {
    await _pump(tester, server: null);
    // What the keyboard and the offline bar leave of a 533 high screen.
    await tester.binding.setSurfaceSize(const Size(360, 165));
    await tester.pump(const Duration(milliseconds: 100));
    for (final word in ['Eggs', 'Milk', 'Rice', 'Tea']) {
      await tester.enterText(find.byType(EditableText).first, word);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(find.byKey(const ValueKey('staple-Bread')), findsNothing);
      final line = find.widgetWithText(ListLine, word);
      expect(line, findsOneWidget);
      expect(tester.getBottomLeft(line).dy, lessThan(168));
    }
    await _end(tester);
  });

  // A phone that cannot prove it is a real one was told, for good, that its
  // list would reach the household once it was online.
  for (final (name, refusal) in [
    (
      'the server refuses this device',
      ApiException('refused',
          cause: DioException(
            requestOptions: RequestOptions(path: '/auth/guest'),
            response: Response(
                requestOptions: RequestOptions(path: '/auth/guest'),
                statusCode: 401),
          )),
    ),
    (
      'this device has no proof to give',
      const GuestCheckException(GuestCheckFailure.failed, 'no Google services'),
    ),
  ]) {
    testWidgets('$name: an account is offered, and the lines are kept',
        (tester) async {
      final s = await _pump(tester,
          server: {'guest_start': true, 'guest': true}, refusal: refusal);
      await tester.enterText(find.byType(EditableText).first, 'Eggs');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(find.byKey(const ValueKey('cold-start-account')), findsNothing,
          reason: 'once may be bad luck');
      // The wait between two goes, and what each asks the device first.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(s.auth.guestsAsked, greaterThanOrEqualTo(2));
      expect(find.byKey(const ValueKey('cold-start-refused')), findsOneWidget);
      expect(find.byKey(const ValueKey('cold-start-offline')), findsNothing);

      // The new account's first list takes them.
      await tester.tap(find.byKey(const ValueKey('cold-start-account')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('SIGNUP'), findsOneWidget);
      expect(await ColdStartLines.readFor('someone-new'), ['Eggs']);
      await _end(tester);
    });
  }

  testWidgets(
      'Invite code pressed before the server answered says once what a code '
      'looks like', (tester) async {
    final answers = Completer<void>();
    await _pump(tester,
        server: {'guest_start': true, 'guest': true, 'spoken_invites': true},
        answers: answers.future);
    expect(find.byType(ColdStartScreen), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cold-start-invite')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('cold-start-invite')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(JoinHouseholdSheet), findsNothing);

    answers.complete();
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.textContaining('Codes look like'), findsNothing);
    }
    expect(find.byType(JoinHouseholdSheet), findsOneWidget);
    expect(find.textContaining('The four letters'), findsOneWidget);
    await _end(tester);
  });

  testWidgets('a server that never answers does not hold the invite sheet',
      (tester) async {
    await _pump(tester,
        server: {'guest_start': true}, answers: Completer<void>().future);
    await tester.tap(find.byKey(const ValueKey('cold-start-invite')));
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(JoinHouseholdSheet), findsOneWidget);
    await _end(tester);
  });

  testWidgets('a server without guest_start keeps the account-first welcome',
      (tester) async {
    final s = await _pump(tester, server: {'guest': true, 'password': true});
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(ColdStartScreen), findsNothing);
    expect(find.text('Get started'), findsOneWidget);
    expect(find.text('I have an account'), findsOneWidget);
    expect(s.auth.signedIn, isFalse);
    expect(s.groups.created, isNull);
    await _end(tester);
  });
}
