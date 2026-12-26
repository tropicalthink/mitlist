import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/mitlist_bottom_nav.dart';
import 'package:mitlist/widgets/reading_width.dart';
import 'package:mitlist/widgets/side_nav.dart';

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

  testWidgets('a page in columns gets more', (tester) async {
    await _window(tester, 1440);
    expect((await push(tester, arguments: widePage)).width, 1160);
  });

  testWidgets('on a desktop the tabs stand at the side and are kept',
      (tester) async {
    int? tapped;
    await _window(tester, 800);
    await tester.pumpWidget(MaterialApp(
      theme: MitlistTheme.light,
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/', arguments: fullWidthPage),
        builder: (context) => Row(children: [
          if (SideNav.fits(context))
            SideNav(items: _items, currentIndex: 0, onTap: (i) => tapped = i),
          const Expanded(
            key: ValueKey('tabs'),
            child: BesideSideNav(child: _Tab()),
          ),
        ]),
      ),
    ));
    expect(find.byType(SideNav), findsNothing);
    await tester.tap(find.text('800.0, 0'));
    await tester.pumpAndSettle();
    await _window(tester, 1440);
    await tester.pumpAndSettle();
    // What it takes is not the tab's, and the tab is the one it was.
    expect(find.text('1232.0, 1'), findsOneWidget);
    await tester.tap(find.text('Lists'));
    expect(tapped, 1);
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

class _Tab extends StatefulWidget {
  const _Tab();

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  int _pressed = 0;

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: () => setState(() => _pressed++),
        child: Text('${MediaQuery.sizeOf(context).width}, $_pressed'),
      );
}
