import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/widgets/pinwall/pinwall_composer.dart';

import '../../support/fakes.dart';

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

Future<void> _pump(
  WidgetTester tester, {
  Future<List<XFile>> Function()? pickImages,
  List<Override> overrides = const [],
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: const Locale('en'),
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

  testWidgets('linking when there is nothing to link says so', (tester) async {
    await _pump(
      tester,
      overrides: [
        cachedCurrentChoresByGroupProvider(_groupId)
            .overrideWith((ref) => Stream.value(const [])),
        choreServiceProviderAsync.overrideWith(
          (ref) async => FakeChoreService()..currentChores = [],
        ),
      ],
    );

    await tester.tap(find.byTooltip('Link to a chore, list…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A chore'));
    await tester.pumpAndSettle();

    expect(find.text('No chores to link yet.'), findsOneWidget);
  });
}
