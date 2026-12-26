import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/attachment_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/attachment_provider.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/providers/section_provider.dart';
import 'package:mitlist/models/section_models.dart';
import 'package:mitlist/services/section_service.dart';
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/router.dart' show currentGroupIdProvider;
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/services/attachment_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/screens/you/household_settings_screen.dart';
import 'package:mitlist/sheets/group_settings_sheet.dart';
import 'package:mitlist/widgets/app_currency_dropdown.dart';
import 'package:mitlist/widgets/member_search.dart';
import 'package:mitlist/widgets/app_input.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/memory_db.dart';
import 'package:mitlist/widgets/link_row.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _adminId = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const _memberId = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
const _otherGroupId = '22222222-2222-2222-2222-222222222222';

class _FakeGroupService implements GroupService {
  final List<GroupMemberProfile> members = [
    const GroupMemberProfile(
        userId: _adminId, displayName: 'Ada Admin', role: 'admin'),
    const GroupMemberProfile(
        userId: _memberId, displayName: 'Bob Member', role: 'member'),
  ];
  final List<(String, String)> removeCalls = [];
  int listGroupsCalls = 0;
  Exception? updateError;
  bool deleted = false;
  Exception? listGroupsError;
  final List<Group> otherHouseholds = [];

  Group _group(String groupId) => Group(
        id: groupId,
        name: 'Test Household',
        memberCount: members.where((m) => m.isActive).length,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );

  @override
  Future<Group> getGroup(String groupId) async => _group(groupId);

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async {
    listGroupsCalls++;
    final error = listGroupsError;
    if (error != null) throw error;
    // Someone who left a household no longer sees it, nor anyone a deleted
    // one.
    final me = members.where((m) => m.userId == _adminId);
    final left = me.isNotEmpty && !me.single.isActive;
    return [if (!left && !deleted) _group(_groupId), ...otherHouseholds];
  }

  @override
  Future<void> deleteGroup(String groupId) async => deleted = true;

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async =>
      List.of(members);

  final List<UpdateGroupRequest> updates = [];

  @override
  Future<Group> updateGroup(String groupId, UpdateGroupRequest request) async {
    final error = updateError;
    if (error != null) throw error;
    updates.add(request);
    final group = _group(groupId);
    return Group(
      id: group.id,
      name: request.name ?? group.name,
      description: request.description ?? group.description,
      memberCount: group.memberCount,
      currency: request.currency ?? group.currency,
      createdAt: group.createdAt,
      updatedAt: group.updatedAt,
    );
  }

  @override
  Future<void> removeMember(String groupId, String userId) async {
    removeCalls.add((groupId, userId));
    // Mirrors the server: removal retires the membership instead of
    // deleting it, so the roster keeps listing the person as former.
    for (var i = 0; i < members.length; i++) {
      if (members[i].userId == userId) {
        members[i] = members[i].copyWith(leftAt: DateTime.utc(2026, 9, 13));
      }
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
      '${invocation.memberName} not implemented on _FakeGroupService');
}

class _FakeAttachmentService implements AttachmentService {
  @override
  Future<StorageUsage> getStorageUsage({required String groupId}) async =>
      throw Exception('storage unavailable');

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
      '${invocation.memberName} not implemented on _FakeAttachmentService');
}

/// Household settings is a page (/you/household), as in the app's router.
GoRoute _householdRoute() => GoRoute(
      path: '/you/household',
      name: 'householdSettings',
      builder: (context, state) =>
          HouseholdSettingsScreen(groupId: state.uri.queryParameters['id']),
    );

GoRouter _router(GoRoute home) => GoRouter(routes: [home, _householdRoute()]);

/// Opens the household settings sheet as [me] ([_adminId] unless given),
/// from a plain screen.
Future<ProviderContainer> _openSheetAsAdmin(
    WidgetTester tester, _FakeGroupService groups,
    {String me = _adminId,
    Locale? locale,
    List<Override> extra = const []}) async {
  await tester.binding.setSurfaceSize(const Size(800, 1800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
  final db = memoryDb();
  addTearDown(db.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groups),
        groupRepositoryProvider.overrideWith(
            (ref) async => GroupRepository(db: db, groups: groups)),
        attachmentServiceProviderAsync
            .overrideWith((ref) async => _FakeAttachmentService()),
        currentUserIdProvider.overrideWith((ref) async => me),
        authStateProvider.overrideWith((ref) => true),
        ...extra,
      ],
      child: MaterialApp.router(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: _router(GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Builder(builder: (context) {
              return TextButton(
                onPressed: () =>
                    GroupSettingsSheet.show(context, groupId: _groupId),
                child: const Text('open'),
              );
            }),
          ),
        )),
      ),
    ),
  );
  final container =
      ProviderScope.containerOf(tester.element(find.text('open')));
  await container.read(currentGroupIdProvider.notifier).ensureLoaded();
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return container;
}

/// The server's answer to a currency change once money is recorded.
Exception _currencyRefusal() {
  final options = RequestOptions(path: '/groups/$_groupId');
  return apiException(DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response(requestOptions: options, statusCode: 400, data: {
      'error': 'validation_error',
      'message':
          'validation error on currency: the household currency can only change before any expense, settlement or recurring expense is recorded',
      'field': 'currency',
    }),
  ));
}

/// The settings row named [label].
Finder _row(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(LinkRow));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'a big household gets a member search, a short list and folded former members',
      (tester) async {
    final groups = _FakeGroupService();
    const names = ['Ines', 'Jonas', 'Kaito', 'Lea', 'Mira', 'Nils'];
    for (var i = 0; i < 28; i++) {
      groups.members.add(GroupMemberProfile(
        userId: '00000000-0000-4000-8000-${i.toString().padLeft(12, '0')}',
        displayName: '${names[i % names.length]} ${i ~/ names.length + 1}',
        role: 'member',
      ));
    }
    for (var i = 0; i < 40; i++) {
      groups.members.add(GroupMemberProfile(
        userId: '00000000-0000-4000-9000-${i.toString().padLeft(12, '0')}',
        displayName: 'Former ${i + 1}',
        role: 'member',
        leftAt: DateTime.utc(2026, 3, 1),
      ));
    }
    await _openSheetAsAdmin(tester, groups);

    // Six people, you first, then "Show all 30"; former members folded.
    expect(find.text('Ada Admin'), findsOneWidget);
    expect(find.text('Lea 4'), findsNothing);
    expect(find.text('Show all 30'), findsOneWidget);
    expect(
        find.descendant(of: _row('Former members'), matching: find.text('40')),
        findsOneWidget);
    expect(find.text('Former 1'), findsNothing);
    expect(find.textContaining('about 300'), findsNothing);

    await tester.enterText(find.byType(MemberSearchField), 'lea');
    await tester.pumpAndSettle();
    expect(find.text('Lea 4'), findsOneWidget);
    expect(find.text('Ada Admin'), findsNothing);

    await tester.enterText(find.byType(MemberSearchField), 'former 12');
    await tester.pumpAndSettle();
    expect(find.text('Former 12'), findsOneWidget,
        reason: 'a search also finds a former member');

    await tester.enterText(find.byType(MemberSearchField), 'zz');
    await tester.pumpAndSettle();
    expect(find.text('No one by that name'), findsOneWidget);

    await tester.enterText(find.byType(MemberSearchField), '');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Show all 30'));
    await tester.tap(find.text('Show all 30'));
    await tester.pumpAndSettle();
    expect(find.text('Lea 4'), findsOneWidget);
  });

  testWidgets('a household past about 300 people gets a quiet note, no cap',
      (tester) async {
    final groups = _FakeGroupService();
    for (var i = 0; i < 300; i++) {
      groups.members.add(GroupMemberProfile(
        userId: '00000000-0000-4000-8000-${i.toString().padLeft(12, '0')}',
        displayName: 'Resident ${i + 1}',
        role: 'member',
      ));
    }
    await _openSheetAsAdmin(tester, groups);

    expect(find.textContaining('built for households up to about 300'),
        findsOneWidget);
    expect(find.text('Invite'), findsWidgets,
        reason: 'inviting still works: the note is not a cap');
  });

  testWidgets('a big household has sections: anyone joins, an admin adds',
      (tester) async {
    final groups = _FakeGroupService();
    for (var i = 0; i < 20; i++) {
      groups.members.add(GroupMemberProfile(
        userId: '00000000-0000-4000-8000-${i.toString().padLeft(12, '0')}',
        displayName: 'Resident ${i + 1}',
        role: 'member',
      ));
    }
    final sections = _FakeSectionService();
    await _openSheetAsAdmin(tester, groups, extra: [
      serverFeaturesProvider.overrideWith((ref) async => (
            email: true,
            pinwallReminderEdit: true,
            memberStay: false,
            mealPlanEntries: true,
            sections: true,
            expenseSplitEdit: true,
            recipeContentEdit: true,
            recurringAnchorDay: false,
            guestStart: false,
            spokenInvites: false,
            householdSeniority: false,
            memberMerge: false,
          )),
      sectionServiceProvider.overrideWith((ref) async => sections),
    ]);

    // One row on the page, the sections themselves in its sheet.
    expect(find.text('Kitchen 2'), findsNothing);
    await tester.ensureVisible(find.text('Sections'));
    await tester.tap(find.text('Sections'));
    await tester.pumpAndSettle();
    expect(find.text('Kitchen 2'), findsOneWidget);
    expect(find.text('3 people'), findsOneWidget);
    await tester.ensureVisible(find.text('Join'));
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    expect(sections.calls, ['join s1']);

    await tester.ensureVisible(find.text('Add a section'));
    await tester.tap(find.text('Add a section'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(AppInput).last, 'Kitchen 3');
    await tester.tap(find.text('Add').last);
    await tester.pumpAndSettle();
    expect(sections.calls.last, 'create Kitchen 3');
  });

  testWidgets('a small household sees no sections', (tester) async {
    await _openSheetAsAdmin(tester, _FakeGroupService(), extra: [
      serverFeaturesProvider.overrideWith((ref) async => (
            email: true,
            pinwallReminderEdit: true,
            memberStay: false,
            mealPlanEntries: true,
            sections: true,
            expenseSplitEdit: true,
            recipeContentEdit: true,
            recurringAnchorDay: false,
            guestStart: false,
            spokenInvites: false,
            householdSeniority: false,
            memberMerge: false,
          )),
      sectionServiceProvider
          .overrideWith((ref) async => _FakeSectionService(none: true)),
    ]);
    expect(find.text('Sections'), findsNothing);
  });

  testWidgets('a small household lists everyone with no search',
      (tester) async {
    await _openSheetAsAdmin(tester, _FakeGroupService());
    expect(find.byType(MemberSearchField), findsNothing);
    expect(find.text('Ada Admin'), findsOneWidget);
    expect(find.text('Bob Member'), findsOneWidget);
  });

  testWidgets(
      'a refused currency change says the currency is fixed once money is recorded',
      (tester) async {
    final groups = _FakeGroupService()..updateError = _currencyRefusal();
    await _openSheetAsAdmin(tester, groups);

    await tester.tap(find.text('Currency'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AppCurrencyDropdown));
    await tester.pumpAndSettle();
    await tester.tap(find.text('EUR - Euro').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(
        find.text(
            "The currency can't change once the household has recorded an expense, a payment or a repeating expense."),
        findsOneWidget);
    expect(find.textContaining('alidation error'), findsNothing);
    // The refused currency is not left showing as if it were saved.
    expect(find.text('Save'), findsNothing);
    expect(find.descendant(of: _row('Currency'), matching: find.text('EUR')),
        findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets(
      'deleting a household moves the app off it and keeps the screen below',
      (tester) async {
    final groups = _FakeGroupService();
    final container = await _openSheetAsAdmin(tester, groups);
    // The list cannot be fetched again right after: the household is gone
    // from the app all the same.
    groups.listGroupsError = Exception('offline');

    await tester.ensureVisible(find.text('Delete household'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete household'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(groups.deleted, isTrue);
    expect(find.byType(GroupSettingsSheet), findsNothing);
    // Only the sheet closed: the screen it was opened from is still there.
    expect(find.text('open'), findsOneWidget);
    expect(container.read(currentGroupIdProvider), isNull);
    final cached = await container.read(cachedGroupsProvider.future);
    expect(cached.map((g) => g.id), isNot(contains(_groupId)));
  });

  testWidgets('the last admin can leave a household that has other members',
      (tester) async {
    final groups = _FakeGroupService();
    final container = await _openSheetAsAdmin(tester, groups);

    // Leaving is its own action; your own row offers no "remove".
    expect(find.byTooltip('More about Ada Admin'), findsNothing);
    await tester.ensureVisible(find.text('Leave household'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave household'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(groups.removeCalls, [(_groupId, _adminId)]);
    expect(find.byType(GroupSettingsSheet), findsNothing);
    // The household is gone from this person's app.
    expect(container.read(currentGroupIdProvider), isNull);
  });

  Future<ProviderContainer> deleteHousehold(
      WidgetTester tester, _FakeGroupService groups) async {
    final container = await _openSheetAsAdmin(tester, groups);
    await tester.ensureVisible(find.text('Delete household'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete household'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets(
      'deleting a household moves the app to another one and closes only the sheet',
      (tester) async {
    final groups = _FakeGroupService()
      ..members.removeWhere((m) => m.userId == _memberId)
      ..otherHouseholds.add(Group(
        id: _otherGroupId,
        name: 'Holiday flat',
        memberCount: 1,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ));
    final container = await deleteHousehold(tester, groups);

    expect(tester.takeException(), isNull);
    expect(groups.deleted, isTrue);
    expect(find.byType(GroupSettingsSheet), findsNothing);
    // The screen the sheet was opened from is still there.
    expect(find.text('open'), findsOneWidget);
    expect(container.read(currentGroupIdProvider), _otherGroupId);
    final cached = await container.read(cachedGroupsProvider.future);
    expect(cached.map((g) => g.id), [_otherGroupId]);
  });

  testWidgets('deleting the only household leaves the app on none',
      (tester) async {
    final groups = _FakeGroupService()
      ..members.removeWhere((m) => m.userId == _memberId);
    final container = await deleteHousehold(tester, groups);

    expect(tester.takeException(), isNull);
    expect(find.byType(GroupSettingsSheet), findsNothing);
    expect(container.read(currentGroupIdProvider), isNull);
  });

  testWidgets('only an admin is offered to remove a member; anyone can leave',
      (tester) async {
    final groups = _FakeGroupService();
    await _openSheetAsAdmin(tester, groups, me: _memberId);

    expect(find.byTooltip('More about Ada Admin'), findsNothing);
    expect(find.byTooltip('More about Bob Member'), findsNothing);
    await tester.ensureVisible(find.text('Leave household'));
    expect(find.text('Leave household'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  // The server keeps the household's details and its deletion to admins;
  // offering them to a member only ended in "Permission denied".
  testWidgets(
      'a member sees the details but is offered no admin change, only zones and leaving',
      (tester) async {
    final groups = _FakeGroupService();
    await _openSheetAsAdmin(tester, groups, me: _memberId);

    // The name shows, but neither it nor the currency opens an editor.
    expect(
        find.descendant(
            of: _row('Name'), matching: find.text('Test Household')),
        findsOneWidget);
    expect(tester.widget<LinkRow>(_row('Name')).onTap, isNull);
    expect(tester.widget<LinkRow>(_row('Currency')).onTap, isNull);
    expect(find.text('Delete household'), findsNothing);
    expect(tester.widget<LinkRow>(_row('Chore zones')).onTap, isNotNull);
    await tester.ensureVisible(find.text('Leave household'));
    expect(find.text('Leave household'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('an admin may change the details and delete the household',
      (tester) async {
    final groups = _FakeGroupService();
    await _openSheetAsAdmin(tester, groups);

    expect(find.byType(AppInput), findsNothing,
        reason: 'the details are rows; each opens its own sheet');
    await tester.tap(find.text('Name'));
    await tester.pumpAndSettle();
    final name = tester.widget<TextField>(find.descendant(
        of: find.byType(AppInput).first, matching: find.byType(TextField)));
    expect(name.controller?.text, 'Test Household');
    await tester.enterText(find.byType(AppInput).first, 'Linden Street');
    await tester.enterText(find.byType(AppInput).last, 'Top floor');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(groups.updates.single.name, 'Linden Street');
    expect(groups.updates.single.description, 'Top floor');
    expect(
        find.descendant(of: _row('Name'), matching: find.text('Linden Street')),
        findsOneWidget);
    expect(find.text('Top floor'), findsOneWidget);
    await tester.ensureVisible(find.text('Delete household'));
    expect(find.text('Delete household'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the details read as one row each with their value',
      (tester) async {
    await _openSheetAsAdmin(tester, _FakeGroupService());
    for (final label in ['Name', 'Currency', 'Chore zones']) {
      expect(_row(label), findsOneWidget, reason: label);
    }
    expect(find.descendant(of: _row('Currency'), matching: find.text('USD')),
        findsOneWidget);
    expect(
        find.descendant(
            of: _row('Chore zones'), matching: find.text('None yet')),
        findsOneWidget);
    // Members come first: what people open household settings for.
    expect(tester.getTopLeft(find.text('2 members')).dy,
        lessThan(tester.getTopLeft(find.text('Name')).dy));
  });

  testWidgets('member roles read in the app language', (tester) async {
    final groups = _FakeGroupService();
    await _openSheetAsAdmin(tester, groups, locale: const Locale('de'));

    expect(find.text('Mitglied'), findsOneWidget);
    expect(find.text('member'), findsNothing);
    expect(find.text('admin'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the members header counts only people still in the household',
      (tester) async {
    final groups = _FakeGroupService();
    groups.members[1] =
        groups.members[1].copyWith(leftAt: DateTime.utc(2026, 9, 13));
    await _openSheetAsAdmin(tester, groups);

    expect(find.text('1 member'), findsOneWidget);
    expect(
        find.descendant(of: _row('Former members'), matching: find.text('1')),
        findsOneWidget);
  });

  testWidgets('a sole member is not offered to leave', (tester) async {
    final groups = _FakeGroupService()
      ..members.removeWhere((m) => m.userId == _memberId);
    await _openSheetAsAdmin(tester, groups);

    expect(find.text('Ada Admin'), findsOneWidget);
    expect(find.text('Leave household'), findsNothing);
    expect(find.text('Delete household'), findsOneWidget);
  });

  testWidgets(
      'remove member from the settings sheet inside a shell branch calls the API',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final groups = _FakeGroupService();
    final db = memoryDb();
    addTearDown(db.close);

    // Mirror production: the hub lives in a StatefulShellRoute branch and
    // opens the settings sheet on that branch navigator.
    final router = GoRouter(routes: [
      _householdRoute(),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => shell,
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => Scaffold(
                body: Builder(builder: (context) {
                  return TextButton(
                    onPressed: () =>
                        GroupSettingsSheet.show(context, groupId: _groupId),
                    child: const Text('open'),
                  );
                }),
              ),
            ),
          ]),
        ],
      ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          groupServiceProviderAsync.overrideWith((ref) async => groups),
          groupRepositoryProvider.overrideWith(
              (ref) async => GroupRepository(db: db, groups: groups)),
          attachmentServiceProviderAsync
              .overrideWith((ref) async => _FakeAttachmentService()),
          currentUserIdProvider.overrideWith((ref) async => _adminId),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Bob Member'), findsOneWidget);
    expect(find.text('Former members'), findsNothing);

    await tester.ensureVisible(find.byTooltip('More about Bob Member'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More about Bob Member'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Remove member'), findsOneWidget);

    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(groups.removeCalls, [(_groupId, _memberId)]);
    // Removal is soft: Bob moves to the former members section, keeps his
    // name for the history that mentions him, and cannot be removed twice.
    expect(find.text('Bob Member'), findsNothing);
    await tester.tap(find.text('Former members'));
    await tester.pumpAndSettle();
    expect(find.text('Bob Member'), findsOneWidget);
    expect(find.byTooltip('More about Bob Member'), findsNothing);
    expect(find.text('Ada Admin'), findsOneWidget);
    // The hub's household card reads the cached member count, so a removal
    // must refetch the household list rather than leave the stale count.
    expect(groups.listGroupsCalls, greaterThanOrEqualTo(1));
    final cached =
        await GroupRepository(db: db, groups: groups).getGroupsOnce();
    expect(cached.single.memberCount, 1);
  });
}

class _FakeSectionService extends SectionService {
  _FakeSectionService({this.none = false}) : super(Dio());

  final bool none;
  final calls = <String>[];

  @override
  Future<List<HouseholdSection>> list(String groupId) async => none
      ? const []
      : const [
          HouseholdSection(
              id: 's1',
              name: 'Kitchen 2',
              memberIds: ['a', 'b', 'c'],
              listIds: [])
        ];

  @override
  Future<void> join(String groupId, String sectionId) async =>
      calls.add('join $sectionId');

  @override
  Future<void> create(String groupId, String name) async =>
      calls.add('create $name');
}
