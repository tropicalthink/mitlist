import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// The browser's Back button, as people know it from the phone's: it closes
/// what is on top of the page first.
///
/// The browser only knows the router's pages. A sheet, a dialog, a menu or a
/// page pushed on a plain navigator is not in its history, so Back used to
/// leave the page underneath, with the sheet's text lost or the pushed page
/// still standing there on the next visit. Here such a step closes the top
/// route (a form with unsaved text asks first, as everywhere) and the address
/// goes back into the history, so the next Back is the page's own.
///
/// Add it to the binding before the router listens: the first observer that
/// handles a step keeps it from the others.
class BrowserBack with WidgetsBindingObserver {
  BrowserBack({required this.router, required this.rootNavigatorKey});

  final GoRouter router;
  final GlobalKey<NavigatorState> rootNavigatorKey;

  @override
  Future<bool> didPushRouteInformation(
      RouteInformation routeInformation) async {
    final navigator = _navigatorToClose();
    if (navigator == null) return false;
    // The browser is on the entry before already: name this page again.
    router.routeInformationProvider.routerReportsNewRouteInformation(
      router.routeInformationParser
          .restoreRouteInformation(router.routerDelegate.currentConfiguration)!,
      type: RouteInformationReportingType.navigate,
    );
    await navigator.maybePop();
    return true;
  }

  NavigatorState? _navigatorToClose() {
    final root = rootNavigatorKey.currentState;
    if (root == null) return null;
    final onTop = _topRoute(root);
    if (onTop == null) return null;
    if (onTop.settings is! Page) return root;
    final matches = router.routerDelegate.currentConfiguration.matches;
    if (matches.isEmpty) return null;
    final last = matches.last;
    if (last is! ShellRouteMatch) {
      // A page of its own that does not want to go yet (unsaved changes).
      return onTop.popDisposition == RoutePopDisposition.doNotPop ? root : null;
    }
    // The open tab's own navigator.
    final tab = last.navigatorKey.currentState;
    if (tab == null) return null;
    final inTab = _topRoute(tab);
    return inTab != null && inTab.settings is! Page ? tab : null;
  }

  static Route<Object?>? _topRoute(NavigatorState navigator) {
    Route<Object?>? top;
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    return top;
  }
}
