import 'dart:async';

import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/member_claim_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/member_claims_provider.dart';
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/ripple_provider.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/list_share.dart';
import 'package:mitlist/utils/ripples.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/widgets/list/list_household_lines.dart';
import 'package:mitlist/widgets/list/save_account_line.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Sse implements SseService {
  final controller = StreamController<SseEvent>.broadcast();

  @override
  Stream<SseEvent> get events => controller.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

const _me =
    GroupMemberProfile(userId: 'me', displayName: 'Sam Guest', role: 'admin');
const _alex = GroupMemberProfile(
    userId: 'alex', displayName: 'Alex Moreau', role: 'member');

ListItem _item(String id, String name, String by, DateTime at) => ListItem(
      id: id,
      listId: 'l1',
      name: name,
      quantity: 1,
      unit: '',
      checked: false,
      position: 0,
      addedBy: by,
      createdAt: at,
      updatedAt: at,
    );

class _Household {
  _Household(this.container, this.sse, this.roster);
  final ProviderContainer container;
  final _Sse sse;
  final List<GroupMemberProfile> roster;
}

/// A guest made at the first launch, before they gave a name.
final _placeholder = User(
  id: 'me',
  email: 'guest_me@mitlist.local',
  firstName: 'Happy',
  lastName: 'Otter',
  isActive: true,
  isVerified: true,
  isGuest: true,
  hasName: false,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

class _Auth implements AuthService {
  _Auth(this.me);
  final User? me;
  @override
  User? get cachedMe => me;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

User _sam(DateTime since) => User(
      id: 'me',
      email: 'guest_me@mitlist.local',
      firstName: 'Sam',
      lastName: '',
      isActive: true,
      isVerified: true,
      isGuest: true,
      createdAt: since,
      updatedAt: since,
    );

Future<_Household> _pump(WidgetTester tester,
    {bool guest = true,
    User? me,
    AppDatabase? db,
    MemberClaims? claims}) async {
  await tester.binding.setSurfaceSize(const Size(360, 780));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final sse = _Sse();
  addTearDown(sse.controller.close);
  final roster = <GroupMemberProfile>[_me];
  late final ProviderContainer container;
  container = ProviderContainer(overrides: [
    sseServiceProvider.overrideWithValue(sse),
    authServiceProviderAsync.overrideWith((ref) async => _Auth(me)),
    if (db != null) appDatabaseProvider.overrideWithValue(db),
    memberClaimsProvider.overrideWith((ref, id) async => claims),
    boardMembersProvider.overrideWith((ref, id) async => List.of(roster)),
    cachedGroupsProvider.overrideWith((ref) async => [
          Group(
            id: 'g1',
            name: 'Home',
            memberCount: roster.length,
            createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
            updatedAt: DateTime.now(),
          ),
        ]),
    refreshCachedGroupsProvider
        .overrideWithValue(({Group? ensure, String? forget}) async {
      container.invalidate(cachedGroupsProvider);
    }),
  ]);
  addTearDown(container.dispose);
  container.read(isGuestProvider.notifier).state = guest;
  return _Household(container, sse, roster);
}

Future<void> _show(WidgetTester tester, _Household h, List<ListItem> items,
        {String meId = 'me'}) =>
    tester.pumpWidget(UncontrolledProviderScope(
      container: h.container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ListHouseholdLines(
              groupId: 'g1',
              listName: 'Groceries',
              items: items,
              meId: meId,
              currency: 'EUR',
            ),
          ),
        ),
      ),
    ));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'a second member joins: their line arrives with one haptic, then the '
      'save-account line', (tester) async {
    final haptics = <String>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        haptics.add('${call.arguments}');
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    final h = await _pump(tester);
    final before = DateTime.now().subtract(const Duration(minutes: 2));
    final mine = [
      _item('i1', 'Milk', 'me', before),
      _item('i2', 'Bread', 'me', before),
    ];
    await _show(tester, h, mine);
    await tester.pumpAndSettle();

    // On their own with two things on the list: who do you live with?
    expect(find.byKey(const ValueKey('share-list-line')), findsOneWidget);
    expect(find.text('Who do you live with? Share this list with them.'),
        findsOneWidget);
    expect(find.byKey(const ValueKey('save-account-line')), findsNothing);

    h.roster.add(_alex);
    h.sse.controller.add(const SseEvent(
        type: 'member:joined', groupId: 'g1', payload: {'user_id': 'alex'}));
    await tester.pumpAndSettle();

    expect(haptics, hasLength(1));
    expect(find.text('Alex joined'), findsOneWidget);
    expect(find.text('Keep Home safe: save your account'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-list-line')), findsNothing);

    // What they add shows on their line.
    await _show(
        tester, h, [...mine, _item('i3', 'Coffee', 'alex', DateTime.now())]);
    await tester.pumpAndSettle();
    expect(find.text('Alex joined · added Coffee'), findsOneWidget);
    expect(haptics, hasLength(1));
  });

  testWidgets(
      'a guest still under the placeholder name is asked for one once a '
      'housemate is there', (tester) async {
    final h = await _pump(tester, me: _placeholder);
    h.roster.add(_alex);
    await _show(tester, h, const []);
    await tester.pumpAndSettle();
    expect(
        find.text('Your housemates see you as Happy Otter.'), findsOneWidget);
    expect(find.text('Add your name'), findsOneWidget);
  });

  testWidgets('alone, nobody asks for a name yet', (tester) async {
    final h = await _pump(tester, me: _placeholder);
    await _show(tester, h, const []);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('name-ask-line')), findsNothing);
  });

  testWidgets('a saved account sees no save-account line', (tester) async {
    final h = await _pump(tester, guest: false);
    h.roster.add(_alex);
    await _show(tester, h, const []);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('save-account-line')), findsNothing);
  });

  testWidgets(
      '"Just me" puts the share line away for good, for that person and '
      'household only', (tester) async {
    final h = await _pump(tester, guest: false);
    final at = DateTime.now().subtract(const Duration(minutes: 2));
    final items = [
      _item('i1', 'Milk', 'me', at),
      _item('i2', 'Bread', 'me', at),
    ];
    await _show(tester, h, items);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('share-list-line')), findsOneWidget);

    await tester.tap(find.text('Just me'));
    await tester.pump();
    expect(find.text('Got it. To share it later, open the list menu.'),
        findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
    expect(find.byKey(const ValueKey('share-list-line')), findsNothing);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('list_share_alone:me:g1'), isTrue);
    // Not the household's "shared": someone else on this phone is asked.
    expect(prefs.getBool('list_share_done:g1'), isNull);

    // The next visit, and a third and fourth item, still ask nothing.
    await tester.pumpWidget(const SizedBox.shrink());
    await _show(tester, h, [...items, _item('i3', 'Eggs', 'me', at)]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('share-list-line')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await _show(tester, h, items, meId: 'someone-else');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('share-list-line')), findsOneWidget);
  });

  test('the save-account line is for a guest who lives with someone', () {
    bool shows(bool guest, int? members, {bool stake = true}) =>
        SaveAccountLine.shows(
            isGuest: guest, memberCount: members, hasStake: stake);
    expect(shows(true, 2), isTrue);
    expect(shows(true, 1), isFalse);
    expect(shows(true, null), isFalse);
    expect(shows(false, 3), isFalse);
    expect(shows(true, 2, stake: false), isFalse);
  });

  testWidgets(
      'someone who has just come in is asked to save nothing until they have '
      'put something here, or come back another day', (tester) async {
    final db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final h = await _pump(tester, me: _sam(DateTime.now()), db: db);
    h.roster.add(_alex);
    final at = DateTime.now();
    await db.into(db.listsTable).insert(ListsTableCompanion.insert(
        id: 'l1',
        groupId: 'g1',
        name: 'Groceries',
        type: 'shopping',
        createdAt: at,
        updatedAt: at));
    await _show(tester, h, [_item('1', 'Milk', 'alex', at)]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('save-account-line')), findsNothing);

    await db.into(db.listItemsTable).insert(ListItemsTableCompanion.insert(
        id: '2',
        listId: 'l1',
        name: 'Bread',
        quantity: 1,
        unit: '',
        checked: false,
        position: 1,
        addedBy: const Value('me'),
        createdAt: at,
        updatedAt: at));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('save-account-line')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    final later = await _pump(tester,
        me: _sam(DateTime.now().subtract(const Duration(days: 2))), db: db);
    later.roster.add(_alex);
    await _show(tester, later, [_item('1', 'Milk', 'alex', at)]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('save-account-line')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  group('someone comes back as a stranger', () {
    final now = DateTime.now();
    GroupMemberProfile member(String id, String name, Duration ago,
            {DateTime? seen}) =>
        GroupMemberProfile(
          userId: id,
          displayName: name,
          role: 'member',
          firstJoinedAt: now.subtract(ago),
          lastSeenAt: seen,
        );
    final newSam = member('me', 'Sam', const Duration(minutes: 5));
    final oldSam = member('old', 'sam', const Duration(days: 8),
        seen: now.subtract(const Duration(days: 3)));

    Future<_Household> pump(WidgetTester tester, GroupMemberProfile other,
        {Set<String> claimable = const {'old'}}) async {
      final h = await _pump(tester,
          guest: false, claims: MemberClaims(claimable: claimable));
      h.roster
        ..clear()
        ..addAll([newSam, other, _alex]);
      await _show(tester, h, [_item('1', 'Milk', 'alex', now)]);
      await tester.pumpAndSettle();
      return h;
    }

    final line = find.byKey(const ValueKey('earlier-self-line'));

    testWidgets('they are asked whether the guest of their name was them',
        (tester) async {
      final h = await pump(tester, oldSam);
      expect(line, findsOneWidget);
      expect(find.textContaining('already a sam here'), findsOneWidget);

      await tester.tap(find.text('No, someone else'));
      await tester.pumpAndSettle();
      expect(line, findsNothing);
      // And not on the next visit either.
      await tester.pumpWidget(const SizedBox.shrink());
      await _show(tester, h, [_item('1', 'Milk', 'alex', now)]);
      await tester.pumpAndSettle();
      expect(line, findsNothing);
    });

    testWidgets('nobody else is asked about', (tester) async {
      await pump(
          tester,
          member('old', 'Kim', const Duration(days: 8),
              seen: now.subtract(const Duration(days: 3))));
      expect(line, findsNothing);
    });

    testWidgets('nor about a guest who was just here', (tester) async {
      await pump(tester, oldSam, claimable: const {});
      expect(line, findsNothing);
    });
  });

  group('the invite is sent and nobody came', () {
    Future<void> sent(WidgetTester tester, Duration ago, Duration left,
        {int members = 1}) async {
      final now = DateTime.now();
      SharedPreferences.setMockInitialValues({
        ListShareStore.key('g1'): true,
        ListShareStore.sentKey('g1'): [
          now.subtract(ago).toIso8601String(),
          now.add(left).toIso8601String(),
        ],
      });
      final h = await _pump(tester, guest: false);
      if (members > 1) h.roster.add(_alex);
      await _show(tester, h, [_item('1', 'Milk', 'me', now)]);
      await tester.pumpAndSettle();
    }

    final line = find.byKey(const ValueKey('share-waiting-line'));

    testWidgets('nothing is said on the day it was sent', (tester) async {
      await sent(tester, const Duration(hours: 3), const Duration(days: 6));
      expect(line, findsNothing);
    });

    testWidgets('the day after: until when the link works, once put away gone',
        (tester) async {
      await sent(tester, const Duration(days: 1), const Duration(days: 6));
      expect(line, findsOneWidget);
      expect(find.textContaining('works until'), findsOneWidget);
      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();
      expect(line, findsNothing);
      expect(await ListShareStore.sent('g1'), isNull);
    });

    testWidgets('a link that ran out says so', (tester) async {
      await sent(tester, const Duration(days: 9), -const Duration(days: 2));
      expect(find.textContaining('has run out'), findsOneWidget);
    });

    testWidgets('nothing once someone lives there', (tester) async {
      await sent(tester, const Duration(days: 2), const Duration(days: 5),
          members: 2);
      expect(line, findsNothing);
    });
  });

  test('the share line waits for a second item and stops once shared', () {
    expect(
        ListHouseholdLines.showsShareLine(
            openItems: 1, memberCount: 1, shared: false),
        isFalse);
    expect(
        ListHouseholdLines.showsShareLine(
            openItems: 2, memberCount: 1, shared: false),
        isTrue);
    expect(
        ListHouseholdLines.showsShareLine(
            openItems: 2, memberCount: 2, shared: false),
        isFalse);
    expect(
        ListHouseholdLines.showsShareLine(
            openItems: 5, memberCount: 1, shared: true),
        isFalse);
  });

  test('one ask at a time: notifications, then the name, saving, sharing', () {
    HouseholdAsk? ask({
      bool notify = false,
      bool unnamed = false,
      bool guest = true,
      int? members = 2,
      int open = 3,
      bool shared = false,
    }) =>
        ListHouseholdLines.askFor(
          notifyAsk: notify,
          unnamed: unnamed,
          isGuest: guest,
          memberCount: members,
          openItems: open,
          shared: shared,
        );

    expect(ask(notify: true, unnamed: true), HouseholdAsk.notify);
    expect(ask(unnamed: true), HouseholdAsk.name);
    expect(ask(), HouseholdAsk.saveAccount);
    expect(ask(guest: false), isNull);
    // Alone: the placeholder name is nobody's business yet, and the share
    // line is the one ask.
    expect(ask(members: 1, unnamed: true), HouseholdAsk.share);
    expect(ask(members: 1, open: 1), isNull);
    expect(ask(members: 1, shared: true), isNull);
  });

  test('badges in these lines carry one letter, from the first name', () {
    expect(memberInitial('Sam Ortiz'), 'S');
    expect(memberInitial('alex'), 'A');
    expect(memberInitial('  Émile  Zola '), 'É');
    expect(memberInitial(''), '?');
  });

  testWidgets(
      'someone who moved in since the last visit: drawn into the roster '
      'with the one buzz, once (plan 072, thread 7)', (tester) async {
    SharedPreferences.setMockInitialValues({
      RippleLedger.prefKey('me', 'g1'):
          RippleLedger(since: DateTime.utc(2026, 1, 1)).encode(),
    });
    final haptics = <String>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        haptics.add('${call.arguments}');
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    final sse = _Sse();
    addTearDown(sse.controller.close);
    final joined = Ripple(
      id: 'j1',
      kind: RippleKind.join,
      at: DateTime.now().subtract(const Duration(hours: 2)),
      actorId: 'alex',
      personId: 'alex',
      personName: 'Alex',
    );
    final rejoined = Ripple(
      id: 'j2',
      kind: RippleKind.join,
      at: DateTime.now().subtract(const Duration(hours: 1)),
      actorId: 'kim',
      personId: 'kim',
      personName: 'Kim',
      rejoined: true,
    );
    final container = ProviderContainer(overrides: [
      sseServiceProvider.overrideWithValue(sse),
      authServiceProviderAsync.overrideWith((ref) async => _Auth(null)),
      currentUserIdProvider.overrideWith((ref) async => 'me'),
      householdRipplesProvider
          .overrideWith((ref, id) async => [joined, rejoined]),
      boardMembersProvider.overrideWith((ref, id) async => [
            _me,
            _alex,
            const GroupMemberProfile(
                userId: 'kim', displayName: 'Kim Lee', role: 'member'),
          ]),
      cachedGroupsProvider.overrideWith((ref) async => [
            Group(
              id: 'g1',
              name: 'Home',
              memberCount: 3,
              createdAt: DateTime.now().subtract(const Duration(days: 30)),
              updatedAt: DateTime.now(),
            ),
          ]),
    ]);
    addTearDown(container.dispose);
    final h = _Household(container, sse, const []);
    final items = [
      _item('i1', 'Milk', 'me', DateTime.now()),
    ];
    await _show(tester, h, items);
    await tester.pumpAndSettle();
    expect(haptics, hasLength(1), reason: 'someone moving in keeps its buzz');
    expect(find.text('Alex joined'), findsOneWidget);
    expect(find.text('Kim joined'), findsNothing,
        reason: 'a rejoin is no news');
    final ledger = container.read(rippleLedgerProvider('g1')).valueOrNull;
    expect(ledger?.seen[RippleFeature.lists], containsAll(['j1', 'j2']));

    // The next visit: told already, nothing again.
    await tester.pumpWidget(const SizedBox());
    await _show(tester, h, items);
    await tester.pumpAndSettle();
    expect(haptics, hasLength(1));
    expect(find.text('Alex joined'), findsNothing);
  });
}
