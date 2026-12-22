import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/sheets/conflict_resolution_sheet.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';

/// Opens the conflict sheet in German over [conflicts], for a list in a
/// household that keeps its money in euros.
Future<void> _open(WidgetTester tester, List<Conflict> conflicts,
    {Stream<List<Conflict>>? later}) async {
  final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
      closeStreamsSynchronously: true));
  addTearDown(db.close);
  await db.upsertListsRows([
    ListsTableCompanion(
      id: const Value('list-1'),
      groupId: const Value('group-1'),
      name: const Value('Einkauf'),
      type: const Value('shopping'),
      createdAt: Value(DateTime.utc(2026)),
      updatedAt: Value(DateTime.utc(2026)),
    ),
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      conflictsProvider.overrideWith((ref) => later ?? Stream.value(conflicts)),
      cachedGroupsProvider.overrideWith((ref) async => [
            Group(
              id: 'group-1',
              name: 'WG',
              currency: 'EUR',
              createdAt: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
            ),
          ]),
    ],
    child: MaterialApp(
      theme: MitlistTheme.light,
      locale: const Locale('de'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showConflictResolutionSheet(context),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

String _shown(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
    .join('\n');

void main() {
  testWidgets('an item conflict reads in German, as the list line shows it',
      (tester) async {
    await _open(tester, [
      Conflict(
        id: 'c1',
        entityType: 'updateItem',
        entityId: 'item-1',
        localPayloadJson: jsonEncode({
          'listId': 'list-1',
          'itemId': 'item-1',
          'patch': {
            'price_cents': 250,
            'checked': true,
            'quantity': 2.0,
            'unit': 'l',
          },
        }),
        serverPayloadJson: jsonEncode({
          'id': 'item-1',
          'list_id': 'list-1',
          'name': 'Hafermilch',
          'quantity': 1,
          'unit': '',
          'note': '',
          'checked': false,
          'price_cents': 199,
        }),
        createdAt: DateTime.utc(2026),
      ),
    ]);

    final shown = _shown(tester);
    for (final raw in [
      'price_cents',
      'checked',
      'quantity',
      'unit',
      'name:',
      'no visible',
      'Item',
    ]) {
      expect(shown, isNot(contains(raw)), reason: shown);
    }
    expect(shown, contains('Hafermilch'));
    expect(shown, matches(RegExp(r'2,50\s€')));
    expect(shown, matches(RegExp(r'1,99\s€')));
    expect(shown, contains('2 l'));
    expect(shown, contains('Gekauft'));
    expect(shown, contains('Nicht gekauft'));
  });

  Conflict renamed() => Conflict(
        id: 'c1',
        entityType: 'updateItem',
        entityId: 'item-1',
        localPayloadJson: jsonEncode({
          'listId': 'list-1',
          'itemId': 'item-1',
          'patch': {'name': 'Bread dark'},
          'base': {'name': 'Bread'},
        }),
        serverPayloadJson: jsonEncode({
          'id': 'item-1',
          'list_id': 'list-1',
          'name': 'Bread rolls',
          'quantity': 2,
          'checked': false,
        }),
        createdAt: DateTime.utc(2026),
      );

  testWidgets('two names for one line: only the names are compared, calmly',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _open(tester, [renamed()]);

    expect(find.text('Bread'), findsOneWidget);
    expect(find.text('Bread dark'), findsOneWidget);
    expect(find.text('Bread rolls'), findsOneWidget);
    expect(find.text('Behalten'), findsNWidgets(2));
    expect(find.bySemanticsLabel('Deins behalten: Bread dark'), findsOneWidget);
    final shown = _shown(tester);
    expect(shown, isNot(contains('Server')));
    expect(shown, isNot(contains('Nicht gekauft')),
        reason: 'nobody touched it');
  });

  testWidgets('the sheet closes once the last one is settled', (tester) async {
    final conflicts = StreamController<List<Conflict>>();
    addTearDown(conflicts.close);
    conflicts.add([renamed()]);
    await _open(tester, const [], later: conflicts.stream);
    expect(find.text('Bread rolls'), findsOneWidget);

    conflicts.add(const []);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Was soll bleiben?'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  // Keeping mine sends only what I changed: the rest of the other version
  // stays either way, so listing it made one changed name look like six.
  testWidgets('only what the choice is about is shown', (tester) async {
    await _open(tester, [
      Conflict(
        id: 'c2',
        entityType: 'updateExpense',
        entityId: 'expense-1',
        localPayloadJson: jsonEncode({
          'patch': {'description': 'Aldi Süd'},
        }),
        serverPayloadJson: jsonEncode({
          'id': 'expense-1',
          'description': 'Aldi Nord',
          'amount': 4250,
          'currency': 'EUR',
          'category': 'groceries',
          'notes': 'Milch',
        }),
        createdAt: DateTime.utc(2026),
      ),
    ]);
    final shown = _shown(tester);
    expect(shown, contains('Beschreibung: Aldi Süd'));
    expect(shown, contains('Beschreibung: Aldi Nord'));
    expect(shown, isNot(contains('42,50')), reason: shown);
    expect(shown, isNot(contains('Milch')), reason: shown);
    expect(shown, isNot(contains('Server')), reason: shown);
  });
}
