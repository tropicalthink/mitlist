import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/sheets/create_list_sheet.dart';

// A new list asks one real question: shopping (grocery smarts) or to-do.
// "Custom" behaved exactly like To-do.

final _group = Group(
  id: '11111111-1111-1111-1111-111111111111',
  name: 'Flat',
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

Future<void> _pump(WidgetTester tester, {String? initialType}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      cachedGroupsProvider.overrideWith((ref) async => [_group])
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: CreateListSheet(initialType: initialType),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('a new list offers Shopping and To-do only', (tester) async {
    await _pump(tester);

    expect(find.text('Shopping'), findsOneWidget);
    expect(find.text('To-do'), findsOneWidget);
    expect(find.text('Custom'), findsNothing);
  });

  testWidgets('asked for a custom list, it keeps that choice', (tester) async {
    await _pump(tester, initialType: 'custom');

    expect(find.text('Custom'), findsOneWidget);
  });
}
