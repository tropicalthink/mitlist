import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/widgets/pinwall/pinwall_composer.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';

// A 1x1 transparent PNG.
final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

final _at = DateTime.utc(2026, 1, 2);

ItemList _list(String id, String name) => ItemList(
      id: id,
      groupId: _groupId,
      name: name,
      type: 'shopping',
      createdAt: _at,
      updatedAt: _at,
    );

CurrentChore _chore(String id, String name) => CurrentChore(
      chore: Chore(
        id: id,
        groupId: _groupId,
        name: name,
        description: null,
        rotationType: 'none',
        frequency: 'weekly',
        isActive: true,
        createdAt: _at,
        updatedAt: _at,
      ),
      pendingAssignment: null,
      dueStatus: 'upcoming',
      assignedToMe: false,
    );

/// The household's lists, chores and expenses as this device has them.
List<Override> _household({
  List<ItemList> lists = const [],
  List<CurrentChore> chores = const [],
}) =>
    [
      cachedListsByGroupProvider(_groupId)
          .overrideWith((ref) => Stream.value(lists)),
      cachedCurrentChoresByGroupProvider(_groupId)
          .overrideWith((ref) => Stream.value(chores)),
      cachedExpensesByGroupProvider(_groupId)
          .overrideWith((ref) => Stream.value(const [])),
    ];

Future<void> _pump(
  WidgetTester tester, {
  Future<List<XFile>> Function()? pickImages,
  List<Override>? overrides,
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides ?? _household(),
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.only(top: 40),
            child: PinwallComposer(
              groupId: _groupId,
              me: null,
              pickImages: pickImages,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('picked photos show on the note and can be taken off again', (
    tester,
  ) async {
    await _pump(
      tester,
      pickImages: () async => [
        XFile.fromData(_png, name: 'fridge.png', mimeType: 'image/png'),
        XFile.fromData(_png, name: 'door.png', mimeType: 'image/png'),
      ],
    );

    await tester.tap(find.byTooltip('Attach photo'));
    await tester.pump();
    await tester.pump();

    expect(find.byTooltip('Remove photo'), findsNWidgets(2));
    expect(find.byTooltip('2 photos added'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove photo').first);
    await tester.pump();

    expect(find.byTooltip('Remove photo'), findsOneWidget);
    expect(find.byTooltip('1 photo added'), findsOneWidget);
  });

  testWidgets('a household with nothing to link offers no link', (
    tester,
  ) async {
    await _pump(tester, overrides: _household());

    expect(find.byIcon(Icons.link_outlined), findsNothing);
    expect(find.byTooltip('Attach photo'), findsOneWidget);
  });

  testWidgets(
      'the link sheet lists what the household has, in the reader\'s language',
      (tester) async {
    await _pump(
      tester,
      locale: const Locale('de'),
      overrides: _household(
        lists: [_list('l1', 'Wocheneinkauf')],
        chores: [_chore('c1', 'Müll rausbringen')],
      ),
    );

    await tester.tap(find.byIcon(Icons.link_outlined));
    await tester.pumpAndSettle();

    // One sheet: the things themselves, under German headings, with no
    // step that asks for a kind first.
    expect(find.text('Wocheneinkauf'), findsOneWidget);
    expect(find.text('Müll rausbringen'), findsOneWidget);
    expect(find.text('Listen'), findsOneWidget);
    expect(find.text('Aufgaben'), findsOneWidget);
    // No expenses yet: no heading for them.
    expect(find.text('Ausgaben'), findsNothing);
    expect(find.textContaining('chore'), findsNothing);
  });

  testWidgets('picking a list links the note to it', (tester) async {
    await _pump(
      tester,
      overrides: _household(lists: [_list('l1', 'Groceries')]),
    );

    await tester.tap(find.byIcon(Icons.link_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Linked to Groceries'), findsOneWidget);
  });
}
