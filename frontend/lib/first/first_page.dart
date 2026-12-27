import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';

import '../screens/auth/cold_start_screen.dart';
import '../widgets/reading_width.dart';

/// The first list on its own, before the app has its pages (first/rest.dart):
/// one page at the address the browser is on, which stays as it is.
class FirstPage {
  late final config = RouterConfig<Object>(
    routerDelegate: _OnePage(),
    routeInformationParser: const _AnyAddress(),
    // As the pages have it, so the browser's own history goes on.
    routeInformationProvider: PlatformRouteInformationProvider(
      initialRouteInformation: RouteInformation(
        uri: Uri.parse(
            WidgetsBinding.instance.platformDispatcher.defaultRouteName),
      ),
    ),
  );
}

class _AnyAddress extends RouteInformationParser<Object> {
  const _AnyAddress();

  @override
  Future<Object> parseRouteInformation(RouteInformation address) =>
      SynchronousFuture(address);
}

class _OnePage extends RouterDelegate<Object> with ChangeNotifier {
  final _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) => Navigator(
        key: _navigator,
        pages: const [_Still()],
        onDidRemovePage: (_) {},
      );

  @override
  Future<bool> popRoute() async =>
      await _navigator.currentState?.maybePop() ?? false;

  @override
  Future<void> setNewRoutePath(Object address) => SynchronousFuture(null);
}

/// A page that is there at once and leaves without moving, as the one the
/// router has for it.
class _Still extends Page<void> {
  const _Still();

  @override
  Route<void> createRoute(BuildContext context) => PageRouteBuilder(
        settings: this,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, __, ___) => ReadingWidth(child: ColdStartScreen()),
      );
}
