import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/list_provider.dart' show grocerySeedProvider;
import 'package:mitlist/screens/scanner/scanner_screen.dart';

// The list scanner says what it reads and offers the two ways to give it a
// photo, without a store question or a camera/gallery sheet in between.

void main() {
  testWidgets('camera and gallery are on the screen, nothing before them',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [grocerySeedProvider.overrideWith((ref) async {})],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ScannerScreen(groupId: 'g1', userId: 'u1'),
      ),
    ));
    await tester.pump();

    expect(find.text('Take a photo'), findsOneWidget);
    expect(find.text('Choose from gallery'), findsOneWidget);
    expect(find.text('Choose your store'), findsNothing);
    expect(find.textContaining('receipt'), findsNothing,
        reason: 'this screen reads shopping lists only');
  });
}
