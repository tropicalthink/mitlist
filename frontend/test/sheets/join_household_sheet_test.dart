import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart'
    show listRepositoryProvider;
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/router.dart' show currentGroupIdProvider;
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/sheets/join_household_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/memory_db.dart';

const _home = '11111111-1111-1111-1111-111111111111';
const _joined = '22222222-2222-2222-2222-222222222222';

Group _group(String id, String name) => Group(
      id: id,
      name: name,
      memberCount: 2,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

class _Groups implements GroupService {
  bool joined = false;
  final previews = <String>[];

  @override
  Future<PublicInvitePreview> previewInvitePublic(String code) async {
    previews.add(code);
    return const PublicInvitePreview(
      householdName: 'Beach house',
      inviterName: 'Sam',
      memberCount: 3,
      status: InviteStatus.valid,
    );
  }

  @override
  Future<Group> joinGroup(JoinGroupRequest request) async {
    joined = true;
    return _group(_joined, 'Beach house');
  }

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async => [
        _group(_home, 'Flat'),
        if (joined) _group(_joined, 'Beach house'),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
      '${invocation.memberName} not implemented on _Groups');
}

class _Lists implements ListRepository {
  @override
  Future<int> refreshLists(String groupId,
          {int limit = 200, int offset = 0}) async =>
      0;

  @override
  Future<List<ItemList>> getListsByGroupOnce(String groupId) async => [
        if (groupId == _joined)
          ItemList(
            id: 'beach-groceries',
            groupId: _joined,
            name: 'Groceries',
            type: 'shopping',
            createdAt: DateTime.utc(2026, 1, 2),
            updatedAt: DateTime.utc(2026, 1, 2),
          ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Future<(ProviderContainer, _Groups)> _pump(WidgetTester tester,
    {bool signedIn = true}) async {
  SharedPreferences.setMockInitialValues({'current_group_id': _home});
  final db = memoryDb();
  addTearDown(db.close);
  final groups = _Groups();
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(
          body: TextButton(
            onPressed: () =>
                JoinHouseholdSheet.show(context, signedIn: signedIn),
            child: const Text('open'),
          ),
        ),
      ),
      GoRoute(
        path: '/lists/:id',
        builder: (c, s) =>
            Scaffold(body: Text('LIST ${s.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/join/:code',
        builder: (c, s) =>
            Scaffold(body: Text('JOIN ${s.pathParameters['code']}')),
      ),
      GoRoute(
          path: '/home', builder: (c, s) => const Scaffold(body: Text('HOME'))),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      groupServiceProviderAsync.overrideWith((ref) async => groups),
      groupRepositoryProvider
          .overrideWith((ref) async => GroupRepository(db: db, groups: groups)),
      listRepositoryProvider.overrideWith((ref) async => _Lists()),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  final container =
      ProviderScope.containerOf(tester.element(find.text('open')));
  await container.read(currentGroupIdProvider.notifier).ensureLoaded();
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return (container, groups);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('a code from their other device is not looked up as an invite',
      (tester) async {
    final (_, groups) = await _pump(tester);
    await tester.enterText(find.byType(TextField), 'k7pm-3xqd');
    await tester.pump(const Duration(milliseconds: 400));
    expect(groups.previews, isEmpty);
    await tester.tap(find.text('Join'));
    await _settle(tester);
    expect(groups.joined, isFalse);
    expect(find.text('JOIN K7PM-3XQD'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a typed code says whose household it is before Join',
      (tester) async {
    final (_, groups) = await _pump(tester);
    await tester.enterText(find.byType(TextField), 'mole');
    await _settle(tester);
    expect(groups.previews, ['MOLE']);
    expect(find.text("You're about to join Sam's household · 3 people"),
        findsOneWidget);
    expect(groups.joined, isFalse);
    await tester.pump(const Duration(seconds: 5));
    // Unmounted while the router is still alive.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('joining opens the household\'s newest list', (tester) async {
    final (container, groups) = await _pump(tester);
    await tester.enterText(find.byType(TextField), 'SUNNY-OTTER-ABC');
    await tester.pump();
    await tester.tap(find.text('Join'));
    await _settle(tester);
    expect(groups.joined, isTrue);
    expect(find.text('LIST beach-groceries'), findsOneWidget);
    expect(container.read(currentGroupIdProvider), _joined);
    await tester.pump(const Duration(seconds: 5));
    // Unmounted while the router is still alive.
    await tester.pumpWidget(const SizedBox());
  });

  // Someone who joins and then swipes the sheet away has still joined: the
  // app must be in the household they joined.
  testWidgets(
      'a household joined from the sheet is the current one, '
      'however the sheet closes', (tester) async {
    final (container, groups) = await _pump(tester);
    await tester.enterText(find.byType(TextField), 'SUNNY-OTTER-ABC');
    await tester.pump();
    await tester.tap(find.text('Join'));
    // Swiped away at once, before the join has answered.
    Navigator.of(tester.element(find.byType(JoinHouseholdSheet)),
            rootNavigator: true)
        .pop();
    await _settle(tester);
    expect(groups.joined, isTrue);
    expect(find.byType(JoinHouseholdSheet), findsNothing);
    expect(container.read(currentGroupIdProvider), _joined);
    await tester.pump(const Duration(seconds: 5));
    // Unmounted while the router is still alive.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('signed out, a code goes to the invite page', (tester) async {
    final (_, groups) = await _pump(tester, signedIn: false);
    expect(find.text('I have an invite'), findsOneWidget);
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasFocus, isTrue, reason: 'ready to type in');
    expect(field.autocorrect, isFalse);
    await tester.enterText(find.byType(TextField), 'mole');
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await _settle(tester);
    expect(find.text('JOIN MOLE'), findsOneWidget);
    expect(groups.joined, isFalse);
    await tester.pump(const Duration(seconds: 5));
    // Unmounted while the router is still alive.
    await tester.pumpWidget(const SizedBox());
  });
}
