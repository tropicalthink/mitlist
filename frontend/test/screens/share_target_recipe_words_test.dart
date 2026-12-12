import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/screens/share_target_screen.dart';
import 'package:mitlist/widgets/app_button.dart';

// A link shared into the app as a recipe, by a German reader: the link goes
// to the recipe import as it was shared, with no English added to it, and the
// screen reader hears no English either.

void main() {
  testWidgets('a link shared as a recipe adds no English to it',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final semantics = tester.ensureSemantics();
    final router = GoRouter(
      initialLocation: '/share-target',
      routes: [
        GoRoute(
          path: '/share-target',
          builder: (context, state) => const ShareTargetScreen(),
        ),
        GoRoute(
          path: '/recipes/create',
          builder: (context, state) =>
              Text('import ${state.uri.queryParameters['url']}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    await tester.pumpAndSettle();
    final l10n =
        AppLocalizations.of(tester.element(find.byType(ShareTargetScreen)))!;

    const shared = 'Pfannkuchen\nhttps://example.com/pfannkuchen';
    await tester.enterText(find.byType(TextField), shared);
    await tester.tap(find.text(l10n.shareTargetDestRecipes));
    await tester.pump();

    expect(find.bySemanticsLabel(RegExp('selected')), findsNothing);
    expect(
      tester.getSemantics(
          find.bySemanticsLabel(RegExp(l10n.shareTargetDestRecipes)).first),
      isSemantics(isSelected: true),
    );

    await tester.tap(find.widgetWithText(AppButton, l10n.commonSave));
    await tester.pumpAndSettle();

    // The import reads the page; the link becomes the recipe's source.
    expect(find.text('import https://example.com/pfannkuchen'), findsOneWidget);
    semantics.dispose();
  });
}
