import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/attachment_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/attachment_provider.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/router.dart' show currentGroupIdProvider;
import 'package:mitlist/services/attachment_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/screens/you/household_settings_screen.dart';
import 'package:mitlist/sheets/group_settings_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/grocery_seed_test_helper.dart';

// D-62: a temporary member's last day, set in household settings.
const _groupId = '11111111-1111-1111-1111-111111111111';
const _adminId = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const _memberId = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';

class _FakeGroupService implements GroupService {
  _FakeGroupService({DateTime? bobLeavesOn})
      : members = [
          const GroupMemberProfile(
              userId: _adminId, displayName: 'Ada Admin', role: 'admin'),
          GroupMemberProfile(
              userId: _memberId,
              displayName: 'Bob Member',
              role: 'member',
              leavesOn: bobLeavesOn),
        ];

  final List<GroupMemberProfile> members;
  final List<(String, DateTime?)> stayCalls = [];

  Group _group(String groupId) => Group(
        id: groupId,
        name: 'Test Household',
        memberCount: members.length,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );

  @override
  Future<Group> getGroup(String groupId) async => _group(groupId);

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      [_group(_groupId)];

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async =>
      List.of(members);

  @override
  Future<DateTime?> setMemberStay(
      String groupId, String userId, DateTime? leavesOn) async {
    stayCalls.add((userId, leavesOn));
    return leavesOn;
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

Future<void> _open(
  WidgetTester tester,
  _FakeGroupService groups, {
  required String me,
  bool serverHasStays = true,
}) async {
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
        serverProvidersAnswerProvider.overrideWith(
            (ref) async => serverHasStays ? {'member_stay': true} : {}),
      ],
      child: MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: GoRouter(routes: [
          GoRoute(
            path: '/you/household',
            name: 'householdSettings',
            builder: (context, state) => HouseholdSettingsScreen(
                groupId: state.uri.queryParameters['id']),
          ),
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      GroupSettingsSheet.show(context, groupId: _groupId),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ]),
      ),
    ),
  );
  final container =
      ProviderScope.containerOf(tester.element(find.text('open')));
  await container.read(currentGroupIdProvider.notifier).ensureLoaded();
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String day(DateTime d) => DateFormat.MMMd('en').format(d);

  testWidgets('a member sets their own last day; only an admin anyone\'s',
      (tester) async {
    await _open(tester, _FakeGroupService(), me: _memberId);
    expect(find.byTooltip('Staying until'), findsOneWidget);
    // Not an admin: tapping a housemate's row opens nothing.
    await tester.tap(find.text('Ada Admin'));
    await tester.pumpAndSettle();
    expect(find.text('For a guest or someone subletting'), findsNothing);
    expect(find.textContaining('For a guest'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('an admin may set anyone\'s last day', (tester) async {
    await _open(tester, _FakeGroupService(), me: _adminId);
    expect(find.byTooltip('Staying until'), findsOneWidget);
    // Someone else's: their row, so a big house is not a column of icons.
    await tester.tap(find.text('Bob Member'));
    await tester.pumpAndSettle();
    expect(find.textContaining('For a guest or someone subletting'),
        findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('an older server is not offered a last day', (tester) async {
    await _open(tester, _FakeGroupService(),
        me: _adminId, serverHasStays: false);
    expect(find.byTooltip('Staying until'), findsNothing);
    await tester.tap(find.text('Bob Member'));
    await tester.pumpAndSettle();
    expect(find.textContaining('For a guest'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('picking a day saves it and says so', (tester) async {
    final groups = _FakeGroupService();
    await _open(tester, groups, me: _memberId);

    await tester.tap(find.byTooltip('Staying until'));
    await tester.pumpAndSettle();
    expect(find.textContaining('For a guest or someone subletting'),
        findsOneWidget);
    await tester.tap(find.text('Pick a day'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final picked =
        DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 7));
    expect(groups.stayCalls, [(_memberId, picked)]);
    expect(find.text('Member · Leaves on ${day(picked)}'), findsOneWidget);
    expect(find.text('You leave on ${day(picked)}'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a set last day shows on the row and can be taken back',
      (tester) async {
    final last =
        DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 5));
    final groups = _FakeGroupService(bobLeavesOn: last);
    await _open(tester, groups, me: _adminId);
    expect(find.text('Member · Leaves on ${day(last)}'), findsOneWidget);

    await tester.tap(find.text('Bob Member'));
    await tester.pumpAndSettle();
    expect(find.text('Bob Member leaves on ${day(last)}'), findsOneWidget);
    await tester.tap(find.text('Not leaving'));
    await tester.pumpAndSettle();

    expect(groups.stayCalls, [(_memberId, null)]);
    expect(find.text('Member · Leaves on ${day(last)}'), findsNothing);
    expect(find.text('Bob Member is staying'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });
}
