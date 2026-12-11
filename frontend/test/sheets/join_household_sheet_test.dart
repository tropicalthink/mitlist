import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/router.dart' show currentGroupIdProvider;
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/sheets/join_household_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/grocery_seed_test_helper.dart';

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

void main() {
  // Someone who joins and then swipes the sheet away instead of pressing
  // Enter has still joined: the app must be in the household they joined.
  testWidgets(
      'a household joined from the sheet is the current one, however the sheet closes',
      (tester) async {
    SharedPreferences.setMockInitialValues({'current_group_id': _home});
    final db = memoryDb();
    addTearDown(db.close);
    final groups = _Groups();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groups),
        groupRepositoryProvider.overrideWith(
            (ref) async => GroupRepository(db: db, groups: groups)),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => JoinHouseholdSheet.show(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    final container =
        ProviderScope.containerOf(tester.element(find.text('open')));
    await container.read(currentGroupIdProvider.notifier).ensureLoaded();
    expect(container.read(currentGroupIdProvider), _home);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'SUNNY-OTTER-ABC');
    await tester.pump();
    await tester.tap(find.text('Join'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(groups.joined, isTrue);
    expect(find.text('Beach house'), findsWidgets);

    // Dismissed, as a swipe down or a tap outside does: no household handed
    // back to the caller.
    Navigator.of(tester.element(find.byType(JoinHouseholdSheet))).pop();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byType(JoinHouseholdSheet), findsNothing);
    expect(container.read(currentGroupIdProvider), _joined);
    await tester.pump(const Duration(seconds: 5));
  });
}
