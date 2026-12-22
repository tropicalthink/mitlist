import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/utils/browser_back.dart';

// The browser knows only the router's pages: its Back button used to leave
// the page under an open sheet, and a page pushed on a plain navigator stayed
// standing on the tab it was left on.
void main() {
  late GoRouter router;
  late List<String> addresses;

  Future<void> pump(WidgetTester tester) async {
    final root = GlobalKey<NavigatorState>();
    Widget page(String name) => Scaffold(body: Text(name));
    router = GoRouter(navigatorKey: root, initialLocation: '/chores', routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => shell,
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: '/chores', builder: (_, __) => page('Chores')),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/money', builder: (_, __) => page('Money')),
          ]),
        ],
      ),
      GoRoute(
        path: '/form',
        builder: (_, __) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (_, __) => showDialog<void>(
            context: root.currentContext!,
            builder: (_) => const AlertDialog(content: Text('Discard?')),
          ),
          child: page('Form'),
        ),
      ),
    ]);
    addTearDown(router.dispose);
    final back = BrowserBack(router: router, rootNavigatorKey: root);
    tester.binding.addObserver(back);
    addTearDown(() => tester.binding.removeObserver(back));

    addresses = [];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.navigation, (call) async {
      if (call.method == 'routeInformationUpdated') {
        final args = call.arguments as Map;
        addresses.add('${args['uri']}${args['replace'] == true ? ' (r)' : ''}');
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.navigation, null));
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  /// The browser steps back to [address].
  Future<void> browserBack(WidgetTester tester, String address) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/navigation',
      const JSONMethodCodec().encodeMethodCall(MethodCall(
          'pushRouteInformation', {'location': address, 'state': null})),
      (_) {},
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Back closes a sheet and a pushed page first, then steps back',
      (tester) async {
    await pump(tester);
    router.go('/money');
    await tester.pumpAndSettle();
    final money = tester.element(find.text('Money'));
    Navigator.of(money).push<void>(MaterialPageRoute(
        builder: (_) => const Scaffold(body: Text('Spending'))));
    await tester.pumpAndSettle();
    unawaited(showModalBottomSheet<void>(
        context: tester.element(find.text('Spending')),
        builder: (_) => const Text('Sheet')));
    await tester.pumpAndSettle();
    addresses.clear();

    await browserBack(tester, '/chores');
    expect(find.text('Sheet'), findsNothing);
    expect(find.text('Spending'), findsOneWidget);
    expect(addresses, ['/money'], reason: 'the page is back in the history');

    await browserBack(tester, '/chores');
    expect(find.text('Spending'), findsNothing);
    expect(find.text('Money'), findsOneWidget);

    await browserBack(tester, '/chores');
    expect(find.text('Chores'), findsOneWidget);
  });

  testWidgets('Back asks before it drops what was typed', (tester) async {
    await pump(tester);
    unawaited(router.push('/form'));
    await tester.pumpAndSettle();
    await browserBack(tester, '/chores');
    expect(find.text('Discard?'), findsOneWidget);
    expect(find.text('Form'), findsOneWidget);
  });
}
