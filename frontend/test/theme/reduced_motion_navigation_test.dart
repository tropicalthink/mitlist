import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/theme/page_transitions.dart';
import 'package:mitlist/widgets/app_bottom_sheet.dart';
import 'package:mitlist/widgets/app_dialog.dart';

/// With reduced motion on, what opens is in its final place, fully visible,
/// on the first frame: no slide, zoom, scale or fade to sit through.

Widget _app(TargetPlatform platform, Widget home) => MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      theme: ThemeData(
        platform: platform,
        pageTransitionsTheme: mitlistPageTransitions,
      ),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

double _opacity(WidgetTester tester, Finder finder) {
  var value = 1.0;
  for (final fade in tester.widgetList<FadeTransition>(
    find.ancestor(of: finder, matching: find.byType(FadeTransition)),
  )) {
    value *= fade.opacity.value;
  }
  return value;
}

/// Where [finder] is drawn on the first frame and once everything settled.
Future<(Rect, Rect)> _firstAndFinal(WidgetTester tester, Finder finder) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 16));
  final first = tester.getRect(finder);
  await tester.pumpAndSettle();
  return (first, tester.getRect(finder));
}

class _Opener extends StatelessWidget {
  const _Opener(this.open);
  final void Function(BuildContext) open;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => open(context),
            child: const Text('Open'),
          ),
        ),
      );
}

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('a pushed page is in place on its first frame ($platform)',
        (tester) async {
      await tester.pumpWidget(_app(
        platform,
        _Opener((context) => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) =>
                  const Scaffold(body: Center(child: Text('Second page'))),
            ))),
      ));
      await tester.tap(find.text('Open'));
      final (first, settled) =
          await _firstAndFinal(tester, find.text('Second page'));
      expect(first, settled);
      expect(_opacity(tester, find.text('Second page')), 1.0);
    });
  }

  testWidgets('a dialog is fully shown on its first frame', (tester) async {
    await tester.pumpWidget(_app(
      TargetPlatform.android,
      _Opener((context) => showAppDialog<void>(
            context: context,
            title: 'Delete item',
            body: const Text('This cannot be undone.'),
          )),
    ));
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(_opacity(tester, find.text('Delete item')), 1.0);
    final (first, settled) =
        await _firstAndFinal(tester, find.text('Delete item'));
    expect(first, settled);
  });

  testWidgets('a sheet is in place on its first frame', (tester) async {
    await tester.pumpWidget(_app(
      TargetPlatform.android,
      _Opener((context) => showAppBottomSheet<void>(
            context: context,
            title: 'New list',
            body: const Text('Sheet body'),
          )),
    ));
    await tester.tap(find.text('Open'));
    final (first, settled) =
        await _firstAndFinal(tester, find.text('Sheet body'));
    expect(first, settled);
  });
}
