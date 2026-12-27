// Sections of a big household on the lists overview (plans/064).

import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/section_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/section_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/lists/lists_screen.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fakes.dart';

const _gid = '11111111-1111-1111-1111-111111111111';
const _me = 'me';

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _open(
  WidgetTester tester,
  List<HouseholdSection> sections, {
  List<String> names = const [
    'Kitchen 2 shop',
    'Hall cleaning',
    'Kitchen 3 shop'
  ],
  double width = 390,
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({'current_group_id': _gid});
  await tester.binding.setSurfaceSize(Size(width, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
      closeStreamsSynchronously: true));
  addTearDown(db.close);
  await db.upsertListsRows([
    for (final name in names)
      ListsTableCompanion(
        id: Value(name),
        groupId: const Value(_gid),
        name: Value(name),
        type: const Value('shopping'),
        itemCount: const Value(0),
        createdAt: Value(DateTime.utc(2026)),
        updatedAt: Value(DateTime.utc(2026)),
      ),
  ]);
  final group = Group(
    id: _gid,
    name: 'Hall',
    description: '',
    memberCount: 120,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );
  final repo =
      ListRepository(db: db, remote: FakeListService(), autoSync: false);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authStateProvider.overrideWith((ref) => true),
      appDatabaseProvider.overrideWithValue(db),
      grocerySeedProvider.overrideWith((ref) async {}),
      groupServiceProviderAsync.overrideWith((ref) async => FakeGroupService()),
      cachedGroupsProvider.overrideWith((ref) async => [group]),
      listRepositoryProvider.overrideWith((ref) async => repo),
      currentUserIdProvider.overrideWith((ref) async => _me),
      householdSectionsProvider.overrideWith((ref, _) async => sections),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const ListsScreen(),
    ),
  ));
  await _frames(tester);
}

void main() {
  // The test font is square: these words are as wide as "Weekboodschappen"
  // and larger text make them on a phone.
  testWidgets('a word wider than its card is written smaller, not broken',
      (tester) async {
    // The first list leads as wide as the page; the second is a card.
    await _open(tester, const [], names: ['Food', 'Boodschappen'], width: 360);
    final title = tester.renderObject<RenderParagraph>(find.descendant(
        of: find.text('Boodschappen'), matching: find.byType(RichText)));
    expect(title.size.height, lessThan(24), reason: 'one line');
  });

  testWidgets('with large text on a phone a list takes the whole width',
      (tester) async {
    await _open(tester, const [],
        names: ['Food', 'Home'], width: 360, textScale: 2);
    final a = tester.getTopLeft(find.text('Food'));
    final b = tester.getTopLeft(find.text('Home'));
    expect(a.dx, b.dx);
    expect(a.dy, isNot(b.dy));
  });

  testWidgets('my kitchen is a chip that shows its lists', (tester) async {
    await _open(tester, const [
      HouseholdSection(
          id: 'k2',
          name: 'Kitchen 2',
          memberIds: [_me],
          listIds: ['Kitchen 2 shop']),
      HouseholdSection(
          id: 'k3',
          name: 'Kitchen 3',
          memberIds: ['someone else'],
          listIds: ['Kitchen 3 shop']),
    ]);
    expect(find.text('Kitchen 3'), findsNothing,
        reason: 'only the sections the person is in');
    expect(find.text('Hall cleaning'), findsOneWidget);

    await tester.tap(find.text('Kitchen 2'));
    await _frames(tester);
    expect(find.text('Kitchen 2 shop'), findsOneWidget);
    expect(find.text('Hall cleaning'), findsNothing);
    expect(find.text('Kitchen 3 shop'), findsNothing);

    await tester.tap(find.text('Kitchen 2'));
    await _frames(tester);
    expect(find.text('Hall cleaning'), findsOneWidget);
  });

  testWidgets('without sections the bar is as before', (tester) async {
    await _open(tester, const []);
    expect(find.text('Hall cleaning'), findsOneWidget);
    expect(find.text('Kitchen 2'), findsNothing);
  });
}
