import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show grocerySeedProvider;
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/sheets/chore_creation_sheet.dart';

// A household of three: the order chores rotate in is one tap away, not four
// chips under the names on every new chore.

const _groupId = '11111111-1111-1111-1111-111111111111';

final _group = Group(
  id: _groupId,
  name: 'Flat',
  memberCount: 3,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

class _Members implements GroupService {
  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async => const [
        GroupMemberProfile(userId: 'u1', displayName: 'Ana', role: 'owner'),
        GroupMemberProfile(userId: 'u2', displayName: 'Sam', role: 'member'),
        GroupMemberProfile(userId: 'u3', displayName: 'Jo', role: 'member'),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Repo implements ChoreRepository {
  CreateChoreRequest? lastCreate;

  @override
  Future<ChoreCreateResult> createOfflineFirst(
    CreateChoreRequest req, {
    Duration syncWindow = Duration.zero,
  }) async {
    lastCreate = req;
    return ChoreCreateResult(
      chore: Chore(
        id: '22222222-2222-2222-2222-222222222222',
        groupId: req.groupId,
        name: req.name,
        rotationType: req.rotationType,
        frequency: req.frequency,
        isActive: true,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
      synced: true,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Future<_Repo> _pump(WidgetTester tester,
    {Locale? locale, double width = 800}) async {
  await tester.binding.setSurfaceSize(Size(width, 1800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final repo = _Repo();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        cachedGroupsProvider.overrideWith((ref) async => [_group]),
        groupServiceProviderAsync.overrideWith((ref) async => _Members()),
        choreRepositoryProvider.overrideWith((ref) async => repo),
        grocerySeedProvider.overrideWith((ref) async {}),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: SingleChildScrollView(child: ChoreCreationSheet()),
        ),
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return repo;
}

void main() {
  testWidgets('the order waits behind the sentence that states it',
      (tester) async {
    final repo = await _pump(tester);

    expect(find.text('Sam'), findsOneWidget);
    expect(find.text('Rotates to the next person each time.'), findsOneWidget);
    expect(find.text('Least done'), findsNothing);
    expect(find.text('Alphabetical'), findsNothing);

    await tester.tap(find.text('More options'));
    await tester.pumpAndSettle();
    expect(find.text('Alphabetical'), findsNothing);
    await tester.tap(find.text('Least done'));
    await tester.pumpAndSettle();
    expect(find.text('Goes to whoever has done it least.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Bins');
    await tester.ensureVisible(find.text('Add chore'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add chore'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(repo.lastCreate?.assignmentType, 'who-least-did-first');
  });

  testWidgets('one person owns it: no order to change', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Sam'));
    await tester.pumpAndSettle();
    expect(find.text('Sam always does this one.'), findsOneWidget);
    await tester.tap(find.text('More options'));
    await tester.pumpAndSettle();
    expect(find.text('Order'), findsNothing);
  });

  testWidgets('it can wait for whoever gets to it', (tester) async {
    final repo = await _pump(tester, locale: const Locale('de'), width: 360);
    await tester.tap(find.text('Wer dazu kommt'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Regal aufräumen');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Aufgabe hinzufügen'));
    await tester.tap(find.text('Aufgabe hinzufügen'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(repo.lastCreate?.assignmentType, 'no-assignment');
    expect(repo.lastCreate?.assignmentConfig, isEmpty);
  });
}
