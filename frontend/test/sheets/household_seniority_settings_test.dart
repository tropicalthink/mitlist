import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/attachment_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/member_claim_models.dart';
import 'package:mitlist/providers/attachment_provider.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/router.dart' show currentGroupIdProvider;
import 'package:mitlist/screens/you/household_settings_screen.dart';
import 'package:mitlist/services/attachment_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/sheets/group_settings_sheet.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/memory_db.dart';
import 'package:mitlist/widgets/link_row.dart';

// Household settings without an admin (D-82): who moved in first decides.
// Each row offers only what the server says the reader may do.

const _groupId = '11111111-1111-1111-1111-111111111111';
const _mira = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const _sam = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
const _otter = 'cccccccc-cccc-cccc-cccc-cccccccccccc';

ServerFeatures features({bool seniority = true, bool merge = false}) => (
      email: true,
      pinwallReminderEdit: true,
      memberStay: true,
      mealPlanEntries: true,
      sections: false,
      expenseSplitEdit: true,
      recipeContentEdit: true,
      recurringAnchorDay: false,
      guestStart: false,
      spokenInvites: false,
      householdSeniority: seniority,
      memberMerge: merge,
    );

/// The roster as the server sends it to [reader]: Mira moved in first, Sam
/// after, and a guest nobody has seen for nine days.
List<GroupMemberProfile> roster(String reader, {DateTime? now}) {
  final today = now ?? DateTime.now();
  return [
    // Out of order on purpose: the page sorts by move-in.
    GroupMemberProfile(
      userId: _sam,
      displayName: 'Sam Rivera',
      role: 'member',
      firstJoinedAt: DateTime(2025, 6, 2),
      canRemove: reader == _mira,
      canAskMovedOut: false,
    ),
    GroupMemberProfile(
      userId: _mira,
      displayName: 'Mira Okafor',
      role: 'admin',
      firstJoinedAt: DateTime(2025, 3, 4),
      canAskMovedOut: reader == _sam,
    ),
    GroupMemberProfile(
      userId: _otter,
      displayName: 'Happy Otter',
      role: 'member',
      firstJoinedAt: DateTime(2026, 11, 20),
      lastSeenAt: today.subtract(const Duration(days: 9)),
      canRemove: true,
    ),
  ];
}

class FakeGroups implements GroupService {
  FakeGroups(this.members);

  List<GroupMemberProfile> members;
  final calls = <String>[];

  @override
  Future<Group> getGroup(String groupId) async => Group(
        id: groupId,
        name: 'Linden Street',
        memberCount: members.where((m) => m.isActive).length,
        createdAt: DateTime.utc(2025, 3, 4),
        updatedAt: DateTime.utc(2025, 3, 4),
      );

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      [await getGroup(_groupId)];

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async =>
      List.of(members);

  @override
  Future<void> removeMember(String groupId, String userId) async =>
      calls.add('remove $userId');

  @override
  Future<void> restoreMember(String groupId, String userId) async =>
      calls.add('restore $userId');

  @override
  Future<DateTime?> askMovedOut(String groupId, String userId) async {
    calls.add('moved-out $userId');
    return DateTime(2026, 12, 25);
  }

  @override
  Future<void> cancelMovedOut(String groupId, String userId) async =>
      calls.add('still-here $userId');

  @override
  Future<DateTime?> setMemberStay(
      String groupId, String userId, DateTime? leavesOn) async {
    calls.add('stay $userId ${leavesOn?.toIso8601String().substring(0, 10)}');
    return leavesOn;
  }

  /// "That was me" (D-83).
  MemberClaims claims = const MemberClaims();
  MemberClaimPreview? preview;

  @override
  Future<MemberClaims> memberClaims(String groupId) async => claims;

  @override
  Future<MemberClaimPreview> memberClaimPreview(
          String groupId, String guestId) async =>
      preview ?? MemberClaimPreview(guestId: guestId, claimerId: '');

  @override
  Future<MemberClaim> claimMember(String groupId, String guestId) async {
    calls.add('claim $guestId');
    return MemberClaim(
        guestId: guestId,
        claimerId: '',
        createdAt: DateTime.now(),
        lapsesAt: DateTime.now());
  }

  @override
  Future<void> confirmMemberClaim(String groupId, String guestId) async =>
      calls.add('confirm $guestId');

  @override
  Future<void> refuseMemberClaim(String groupId, String guestId) async =>
      calls.add('refuse $guestId');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _NoStorage implements AttachmentService {
  @override
  Future<StorageUsage> getStorageUsage({required String groupId}) async =>
      throw Exception('no storage');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// Opens household settings as [me] at [size] (a phone, 360 wide, unless
/// a test wants room).
Future<void> openSettings(
  WidgetTester tester,
  FakeGroups groups, {
  required String me,
  bool seniority = true,
  bool merge = false,
  Locale? locale,
  ThemeMode themeMode = ThemeMode.light,
  Size size = const Size(800, 1600),
  GlobalKey? boundary,
}) async {
  if (boundary == null) {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }
  SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
  final db = memoryDb();
  addTearDown(db.close);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      groupServiceProviderAsync.overrideWith((ref) async => groups),
      groupRepositoryProvider
          .overrideWith((ref) async => GroupRepository(db: db, groups: groups)),
      attachmentServiceProviderAsync.overrideWith((ref) async => _NoStorage()),
      currentUserIdProvider.overrideWith((ref) async => me),
      authStateProvider.overrideWith((ref) => true),
      serverFeaturesProvider.overrideWith(
          (ref) async => features(seniority: seniority, merge: merge)),
    ],
    child: RepaintBoundary(
      key: boundary,
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        locale: locale,
        themeMode: themeMode,
        theme: MitlistTheme.light,
        darkTheme: MitlistTheme.dark,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: GoRouter(
          initialLocation: '/you/household?id=$_groupId',
          routes: [
            GoRoute(
              path: '/you/household',
              name: 'householdSettings',
              builder: (context, state) => HouseholdSettingsScreen(
                  groupId: state.uri.queryParameters['id']),
            ),
            GoRoute(
              path: '/you',
              builder: (context, state) => const Scaffold(body: Text('You')),
            ),
          ],
        ),
      ),
    ),
  ));
  final container = ProviderScope.containerOf(
      tester.element(find.byType(GroupSettingsSheet)));
  await container.read(currentGroupIdProvider.notifier).ensureLoaded();
  await tester.pumpAndSettle();
}

Finder rowOf(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(ListTile));

/// Opens the menu of [name]'s row.
Future<void> openMenu(WidgetTester tester, String name) async {
  await tester.tap(find.byTooltip('More about $name'));
  await tester.pumpAndSettle();
}

Future<void> closeMenu(WidgetTester tester) async {
  await tester.tapAt(const Offset(2, 2));
  await tester.pumpAndSettle();
}

/// The household detail row labelled [label].
LinkRow _settingsRow(WidgetTester tester, String label) =>
    tester.widget<LinkRow>(
        find.ancestor(of: find.text(label), matching: find.byType(LinkRow)));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'the longest-standing member: move-in order, Remove on later rows, '
      'the quiet guest faded', (tester) async {
    final groups = FakeGroups(roster(_mira));
    await openSettings(tester, groups, me: _mira);

    // Move-in order: Mira, Sam, then the guest.
    final names = ['Mira Okafor', 'Sam Rivera', 'Happy Otter'];
    final ys = [for (final n in names) tester.getTopLeft(find.text(n)).dy];
    expect(ys, orderedEquals([...ys]..sort()));
    expect(find.text('Moved in March 2025'), findsOneWidget);
    expect(find.text('Moved in June 2025'), findsOneWidget);
    expect(find.text('Last here 9 days ago'), findsOneWidget);
    expect(find.text('Admin'), findsNothing, reason: 'no roles any more');

    // Remove for the two who came later, nothing on the reader's own row.
    expect(find.text('Remove'), findsNothing, reason: 'it is in the menu');
    await openMenu(tester, 'Mira Okafor');
    expect(find.text('Set last day'), findsOneWidget);
    expect(find.text('Remove'), findsNothing);
    await closeMenu(tester);
    await openMenu(tester, 'Happy Otter');
    expect(find.text('Remove'), findsOneWidget);
    await closeMenu(tester);
    await openMenu(tester, 'Sam Rivera');
    expect(find.text('Moved out'), findsNothing);

    // Remove is at once, with Undo in the toast; Undo puts them back.
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(groups.calls, ['remove $_sam']);
    expect(find.text('Sam Rivera removed'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(groups.calls, ['remove $_sam', 'restore $_sam']);
  });

  testWidgets('Undo still puts them back once the settings were left',
      (tester) async {
    final groups = FakeGroups(roster(_mira));
    await openSettings(tester, groups, me: _mira);
    await openMenu(tester, 'Sam Rivera');
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    GoRouter.of(tester.element(find.byType(GroupSettingsSheet))).go('/you');
    await tester.pumpAndSettle();
    expect(find.byType(GroupSettingsSheet), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(groups.calls, ['remove $_sam', 'restore $_sam']);
  });

  testWidgets(
      'the newest member: "Moved out" on an earlier row opens a sheet naming '
      'the week; anyone edits the name', (tester) async {
    final groups = FakeGroups(roster(_sam));
    await openSettings(tester, groups, me: _sam);

    // The guest unseen for a week: anyone may remove them.
    await openMenu(tester, 'Happy Otter');
    expect(find.text('Remove'), findsOneWidget);
    await closeMenu(tester);

    // Name, description and currency are open to everyone; deleting is for
    // the last member only.
    expect(_settingsRow(tester, 'Name').onTap, isNotNull);
    expect(_settingsRow(tester, 'Currency').onTap, isNotNull);
    expect(find.text('Delete household'), findsNothing);

    await openMenu(tester, 'Mira Okafor');
    expect(find.text('Remove'), findsNothing);
    await tester.tap(find.text('Moved out'));
    await tester.pumpAndSettle();
    expect(find.text('Did Mira Okafor move out?'), findsOneWidget);
    expect(find.textContaining('has 7 days to answer'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('moved-out-sheet-confirm')));
    await tester.pumpAndSettle();
    expect(groups.calls, ['moved-out $_mira']);
    expect(find.text('Moved in March 2025 · Moved out? Leaves on Dec 25'),
        findsOneWidget);
    // The one who asked can take it back.
    await tester.tap(find.descendant(
        of: rowOf('Mira Okafor'), matching: find.text('Take back')));
    await tester.pumpAndSettle();
    expect(groups.calls.last, 'still-here $_mira');
  });

  testWidgets('the person asked about sees the line and can stay',
      (tester) async {
    final members = roster(_mira);
    final i = members.indexWhere((m) => m.userId == _mira);
    members[i] = GroupMemberProfile(
      userId: _mira,
      displayName: 'Mira Okafor',
      role: 'admin',
      firstJoinedAt: DateTime(2025, 3, 4),
      leavesOn: DateTime(2026, 12, 25),
      leaveRequestedBy: _sam,
      leaveRequestedAt: DateTime(2026, 12, 18),
    );
    final groups = FakeGroups(members);
    await openSettings(tester, groups, me: _mira);

    expect(find.text('Sam says you moved out. You leave on Dec 25'),
        findsOneWidget);
    await tester.tap(find.text('I still live here'));
    await tester.pumpAndSettle();
    expect(groups.calls, ['still-here $_mira']);
  });

  testWidgets('"That\'s right" keeps the day as the person\'s own',
      (tester) async {
    final members = roster(_mira);
    final i = members.indexWhere((m) => m.userId == _mira);
    members[i] = GroupMemberProfile(
      userId: _mira,
      displayName: 'Mira Okafor',
      role: 'admin',
      firstJoinedAt: DateTime(2025, 3, 4),
      leavesOn: DateTime(2026, 12, 25),
      leaveRequestedBy: _sam,
    );
    final groups = FakeGroups(members);
    await openSettings(tester, groups, me: _mira);
    await tester.tap(find.text("That's right"));
    await tester.pumpAndSettle();
    expect(groups.calls, ['stay $_mira 2026-12-25']);
  });

  testWidgets('an older server keeps the admin screens as they were',
      (tester) async {
    // No household_seniority: roles, the admin's remove icon, a member's
    // read-only name, no "Moved out", no move-in days.
    final groups = FakeGroups(roster(_sam));
    await openSettings(tester, groups, me: _sam, seniority: false);
    expect(find.text('Admin'), findsOneWidget);
    expect(find.byTooltip('More about Mira Okafor'), findsNothing);
    expect(find.textContaining('Moved in'), findsNothing);
    expect(_settingsRow(tester, 'Name').onTap, isNull);
    expect(_settingsRow(tester, 'Currency').onTap, isNull);
  });

  testWidgets('an older server: the admin may still remove someone',
      (tester) async {
    final admin = FakeGroups(roster(_mira));
    await openSettings(tester, admin, me: _mira, seniority: false);
    await openMenu(tester, 'Sam Rivera');
    expect(find.text('Remove'), findsOneWidget);
  });

  // "That was me" (D-83, plans/071).
  group('That was me', () {
    testWidgets(
        'on a quiet guest: the review shows what moves, the balance and the '
        'move-in day before anything happens', (tester) async {
      final groups = FakeGroups(roster(_sam))
        ..claims = const MemberClaims(claimable: {_otter})
        ..preview = MemberClaimPreview(
          guestId: _otter,
          claimerId: _sam,
          items: 3,
          expenses: 1,
          balance: -1250,
          currency: 'EUR',
          movedInAt: DateTime(2025, 1, 15),
        );
      await openSettings(tester, groups, me: _sam, merge: true);

      final claim = find.descendant(
          of: rowOf('Happy Otter'), matching: find.text('That was me'));
      expect(claim, findsOneWidget);
      await openMenu(tester, 'Happy Otter');
      expect(find.text('Remove'), findsOneWidget,
          reason: 'removing the guest stays offered beside it');
      await closeMenu(tester);
      expect(find.text('That was me'), findsOneWidget,
          reason: 'only on a guest the reader may claim');

      await tester.tap(claim);
      await tester.pumpAndSettle();
      expect(find.text('Was Happy Otter you?'), findsOneWidget);
      expect(find.text('3 things on lists · 1 expense'), findsOneWidget);
      expect(find.text('Happy Otter owes €12.50'), findsOneWidget);
      expect(find.text('You count as moved in since January 2025.'),
          findsOneWidget);
      expect(find.text('This can’t be undone.'), findsOneWidget);
      expect(groups.calls, isEmpty, reason: 'nothing before the yes');

      await tester.tap(find.text('Yes, that was me'));
      await tester.pumpAndSettle();
      expect(groups.calls, ['claim $_otter']);
      expect(find.text('Your housemates are asked'), findsOneWidget);
    });

    testWidgets('a housemate is asked on the page and says yes',
        (tester) async {
      final groups = FakeGroups(roster(_mira))
        ..claims = MemberClaims(claims: [
          MemberClaim(
            guestId: _otter,
            claimerId: _sam,
            createdAt: DateTime.now(),
            lapsesAt: DateTime.now().add(const Duration(days: 14)),
            canConfirm: true,
            canRefuse: true,
          ),
        ]);
      await openSettings(tester, groups, me: _mira, merge: true);

      expect(
          find.text(
              'Sam says the guest account Happy Otter was theirs, on another phone.'),
          findsOneWidget);
      expect(
          find.textContaining('Sam Rivera says this was them'), findsOneWidget);
      expect(find.text('That was me'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('member-claim-review')));
      await tester.pumpAndSettle();
      expect(find.text('Is Sam here twice?'), findsOneWidget);
      await tester.tap(find.text('Yes, it was Sam'));
      await tester.pumpAndSettle();
      expect(groups.calls, ['confirm $_otter']);
      expect(find.text('Now one account: Sam'), findsOneWidget);
    });

    testWidgets('a housemate says no', (tester) async {
      final groups = FakeGroups(roster(_mira))
        ..claims = MemberClaims(claims: [
          MemberClaim(
            guestId: _otter,
            claimerId: _sam,
            createdAt: DateTime.now(),
            lapsesAt: DateTime.now().add(const Duration(days: 14)),
            canConfirm: true,
            canRefuse: true,
          ),
        ]);
      await openSettings(tester, groups, me: _mira, merge: true);
      await tester.tap(find.descendant(
          of: rowOf('Happy Otter'), matching: find.text('Review')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('No'));
      await tester.pumpAndSettle();
      expect(groups.calls, ['refuse $_otter']);
      expect(find.text('Nothing changes'), findsOneWidget);
    });

    testWidgets('the claimer sees it waiting and can take it back',
        (tester) async {
      final groups = FakeGroups(roster(_sam))
        ..claims = MemberClaims(claims: [
          MemberClaim(
            guestId: _otter,
            claimerId: _sam,
            createdAt: DateTime.now(),
            lapsesAt: DateTime.now().add(const Duration(days: 14)),
            canWithdraw: true,
          ),
        ]);
      await openSettings(tester, groups, me: _sam, merge: true);
      expect(
          find.textContaining('You said this was you, a housemate confirms it'),
          findsOneWidget);
      expect(find.byKey(const ValueKey('member-claim-line')), findsNothing,
          reason: 'nobody asks the claimer to confirm their own word');
      await tester.tap(find.text('Take back'));
      await tester.pumpAndSettle();
      expect(groups.calls, ['refuse $_otter']);
      expect(find.text('Taken back'), findsOneWidget);
    });

    testWidgets('a server without member_merge offers none of it',
        (tester) async {
      final groups = FakeGroups(roster(_sam))
        ..claims = const MemberClaims(claimable: {_otter});
      await openSettings(tester, groups, me: _sam);
      expect(find.text('That was me'), findsNothing);
    });
  });
}
