import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/mitlist_bottom_nav.dart';
import 'package:mitlist/widgets/reading_width.dart';

// A wide desktop window: a page keeps to a width that reads well, and a
// photo or the pinwall board may still take the whole window.

const _items = [
  MitlistNavItem(iconName: 'home', label: 'Home'),
  MitlistNavItem(iconName: 'listBullet', label: 'Lists'),
];

Future<void> _window(WidgetTester tester, double width) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  addTearDown(tester.view.reset);
}

void main() {
  Future<Rect> push(WidgetTester tester, {Object? arguments}) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      theme: MitlistTheme.light,
      home: const SizedBox(),
    ));
    nav.currentState!.push(MaterialPageRoute<void>(
      settings: RouteSettings(arguments: arguments),
      builder: (context) => Scaffold(
        body: Text('${MediaQuery.sizeOf(context).width}',
            key: const ValueKey('width')),
      ),
    ));
    await tester.pumpAndSettle();
    return tester.getRect(find.byType(Scaffold));
  }

  testWidgets('a page is centred at a width that reads well', (tester) async {
    await _window(tester, 1440);
    final page = await push(tester);
    expect(page.width, 840);
    expect(page.center.dx, 720);
    // What the page asks for its width is what it has.
    expect(find.text('840.0'), findsOneWidget);
  });

  testWidgets('a phone gets the page as it was', (tester) async {
    await _window(tester, 390);
    final page = await push(tester);
    expect((page.left, page.width), (0, 390));
  });

  testWidgets('a photo may take the whole window', (tester) async {
    await _window(tester, 1440);
    expect((await push(tester, arguments: fullWidthPage)).width, 1440);
  });

  testWidgets('the tabs sit under the page, walked with Tab and Enter',
      (tester) async {
    await _window(tester, 1440);
    int? tapped;
    await tester.pumpWidget(MaterialApp(
      theme: MitlistTheme.light,
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/', arguments: fullWidthPage),
        builder: (_) => Scaffold(
          bottomNavigationBar: MitlistBottomNav(
            currentIndex: 0,
            items: _items,
            onTap: (i) => tapped = i,
          ),
        ),
      ),
    ));
    expect(tester.getSize(find.byType(MitlistBottomNav)).width, 1440);
    expect(tester.getCenter(find.text('Home').first).dx, closeTo(510, 1));
    expect(tester.getCenter(find.text('Lists').first).dx, closeTo(930, 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(tapped, 1);
  });
}
