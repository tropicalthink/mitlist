import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/invite_door.dart';
import 'package:mitlist/services/invite_door_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// web/invite_page.js, played by the test.
class _Page implements InvitePage {
  void Function(InviteAction, String)? act;
  final failures = <String>[];
  bool gone = false;

  @override
  String get code => 'SUNNY-TACO';
  @override
  bool get open => !gone;
  @override
  void listen(void Function(InviteAction action, String name) act) =>
      this.act = act;
  @override
  void failed(String message) => failures.add(message);
  @override
  void leave() => gone = true;
}

class _Auth implements AuthService {
  final guests = <({String? invite, String? name, String? language})>[];
  final named = <UpdateUserRequest>[];
  StateError? refuseGuest;

  /// The browser's cookie still stands for someone.
  bool knowsSomeone = false;

  @override
  Future<TokenPair> createGuest({
    bool rememberMe = true,
    String? inviteCode,
    String? firstName,
    String? language,
    String? timeZone,
  }) async {
    if (refuseGuest != null) throw refuseGuest!;
    guests.add((invite: inviteCode, name: firstName, language: language));
    return TokenPair(
        accessToken: 'a', refreshToken: 'r', cameBack: knowsSomeone);
  }

  @override
  Future<User> updateMe(UpdateUserRequest request) async {
    named.add(request);
    throw StateError('the name did not go through');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Groups implements GroupService {
  bool refuse = false;
  final joined = <String>[];

  @override
  Future<Group> joinGroup(JoinGroupRequest request) async {
    if (refuse) throw StateError('no network');
    joined.add(request.code);
    return Group.fromJson({
      'id': 'home-1',
      'name': 'Flat 3B',
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
      'open_list_id': 'list-1',
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late ProviderContainer app;

  Future<void> open(
    WidgetTester tester, {
    required _Page page,
    _Auth? auth,
    _Groups? groups,
    bool signedIn = false,
    bool guestStart = true,
  }) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authBootstrapProvider.overrideWith((ref) async => signedIn),
        authServiceProviderAsync.overrideWith((ref) async => auth ?? _Auth()),
        groupServiceProviderAsync
            .overrideWith((ref) async => groups ?? _Groups()),
        serverProvidersAnswerProvider.overrideWith(
            (ref) async => {'guest': true, 'guest_start': guestStart}),
        refreshCachedGroupsProvider
            .overrideWithValue(({Group? ensure, String? forget}) async {}),
        listRepositoryProvider
            .overrideWith((ref) async => throw StateError('no database')),
      ],
      child: MaterialApp(
        home: Consumer(builder: (context, ref, _) {
          app = ProviderScope.containerOf(context);
          return TextButton(
            onPressed: () => InviteDoor(ref, page: page).open(),
            child: const Text('start'),
          );
        }),
      ),
    ));
    await tester.tap(find.text('start'));
    await tester.pump();
  }

  Future<void> press(WidgetTester tester, _Page page, String name) async {
    page.act!(InviteAction.join, name);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('Join makes a named guest, joins and opens the list',
      (tester) async {
    final page = _Page(), auth = _Auth(), groups = _Groups();
    await open(tester, page: page, auth: auth, groups: groups);
    expect(page.gone, isFalse);
    await press(tester, page, 'Alex');

    // The name goes with the guest, so nobody meets "Brave Otter" first.
    expect(auth.guests, [(invite: 'SUNNY-TACO', name: 'Alex', language: 'en')]);
    expect(auth.named, isEmpty);
    expect(groups.joined, ['SUNNY-TACO']);
    expect(app.read(authStateProvider), isTrue);
    expect(app.read(isGuestProvider), isTrue);
    expect(app.read(pendingAuthNavigationProvider), '/lists/list-1');
    expect(page.gone, isTrue);
    expect(page.failures, isEmpty);
  });

  testWidgets('a second word is the last name, and may fail', (tester) async {
    final page = _Page(), auth = _Auth();
    await open(tester, page: page, auth: auth);
    await press(tester, page, ' Ada  Lovelace ');
    expect(auth.guests.single.name, 'Ada');
    expect(auth.named.single.lastName, 'Lovelace');
    expect(page.gone, isTrue);
  });

  testWidgets('someone the browser still knows keeps their own name',
      (tester) async {
    final page = _Page(), groups = _Groups();
    final auth = _Auth()..knowsSomeone = true;
    await open(tester, page: page, auth: auth, groups: groups);
    await press(tester, page, 'Tom Berg');
    expect(auth.named, isEmpty);
    expect(groups.joined, hasLength(1));
  });

  testWidgets('an older server is told the name after', (tester) async {
    final page = _Page(), auth = _Auth();
    await open(tester, page: page, auth: auth, guestStart: false);
    await press(tester, page, 'Ada');
    expect(
        auth.guests.single, (invite: 'SUNNY-TACO', name: null, language: null));
    expect(auth.named.single.firstName, 'Ada');
    expect(auth.named.single.lastName, '');
  });

  testWidgets('no guest: the page says why and Join works again',
      (tester) async {
    final page = _Page(), auth = _Auth()..refuseGuest = StateError('offline');
    await open(tester, page: page, auth: auth);
    await press(tester, page, 'Alex');
    expect(page.failures.single, isNotEmpty);
    expect(page.failures.single, isNot(contains('offline')));
    expect(page.gone, isFalse);
    expect(app.read(authStateProvider), isFalse);

    auth.refuseGuest = null;
    await press(tester, page, 'Alex');
    expect(page.gone, isTrue);
  });

  testWidgets('a join that fails goes on at the app\'s join page',
      (tester) async {
    final page = _Page(), groups = _Groups()..refuse = true;
    await open(tester, page: page, groups: groups);
    await press(tester, page, 'Alex');
    expect(
        app.read(pendingAuthNavigationProvider), '/join/SUNNY-TACO?accept=1');
    expect(app.read(authStateProvider), isTrue);
    expect(page.gone, isTrue);
  });

  testWidgets('someone signed in gets the app\'s own page', (tester) async {
    final page = _Page();
    await open(tester, page: page, signedIn: true);
    await tester.pump();
    expect(page.gone, isTrue);
    expect(page.act, isNull);
  });
}
