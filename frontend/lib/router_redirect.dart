import 'utils/handover_code.dart';

/// Pure redirect resolver for [GoRouter]. Extracted for unit testing.
class AppRedirectInput {
  const AppRedirectInput({
    required this.location,
    required this.queryParameters,
    required this.authBootstrapLoading,
    required this.authState,
    this.pendingAuthNavigation,
    this.requestedPathWithQuery,
    this.isOwnOAuthCallback = false,
  });

  final String location;
  final Map<String, String> queryParameters;
  final bool authBootstrapLoading;
  final bool authState;
  final String? pendingAuthNavigation;

  /// Full path + query of the route being redirected (e.g. `/lists?foo=bar`).
  final String? requestedPathWithQuery;

  /// The callback carries back the app state of a provider round-trip this
  /// device started and has not finished: a guest's upgrade, which arrives
  /// already signed in and must reach the callback screen untouched. Any
  /// other callback (a finished one replayed, or someone else's link) is not
  /// this device's sign-in.
  final bool isOwnOAuthCallback;
}

class AppRedirectResult {
  const AppRedirectResult({
    this.redirect,
    this.clearPendingAuth = false,
    this.resumeAfterAuth,
  });

  final String? redirect;
  final bool clearPendingAuth;

  /// Where a signed-out visitor was headed when they were bounced to
  /// /welcome: a link from an email (the feedback board, a list) that should
  /// still open once they have signed in. The router parks it as the pending
  /// post-auth destination unless something more specific is already there.
  final String? resumeAfterAuth;
}

const sessionBootstrapPath = '/_session';

const authRoutePrefixes = [
  '/welcome',
  '/login',
  '/signup',
  '/auth/callback',
  // Email links. A signed-in visitor stays on them too: a guest verifying
  // the address they just added is signed in, and someone resetting a
  // password on a device that still holds another session must be able to
  // finish, so neither is bounced home the way /login is.
  '/verify',
  '/reset-password',
];

/// Routes a signed-out visitor is allowed to see.
///
/// A shared recipe link has to render for someone who has neither the app nor
/// an account — that is the whole point of the fallback — so it cannot bounce
/// to /welcome like every other route. Neither can the page that asks about
/// another server: a phone fresh from the store is not signed in anywhere.
/// Nor the page where someone goes on as themselves from another device.
const publicRoutePrefixes = ['/r/', '/connect'];

final _inviteCodePattern = RegExp(r'^[A-Za-z0-9\-]{4,}$');

bool isPublicRoute(String location) =>
    publicRoutePrefixes.any((prefix) => location.startsWith(prefix)) ||
    isHandoverPath(location);

bool isSessionBootstrapPath(String location) =>
    location.startsWith(sessionBootstrapPath);

bool isPlausibleInviteCode(String code) => _inviteCodePattern.hasMatch(code);

/// Where someone goes once they have signed up, signed in or joined as a
/// guest from an invite: the join page, already accepted. They said yes on
/// the invite page; the join page does not ask again (plans/066).
String acceptInvitePath(String code) =>
    '/join/${Uri.encodeComponent(code)}?accept=1';

/// The bounce to /welcome for a signed-out visitor on a private route,
/// remembering [target] so sign-in can resume it. Home is where sign-in lands
/// anyway, so it is not worth remembering.
AppRedirectResult _welcomeResuming(String target) {
  final path = Uri.tryParse(target)?.path ?? target;
  final worthResuming = target.startsWith('/') &&
      !target.startsWith('//') &&
      path != '/' &&
      path != '/home' &&
      !isSessionBootstrapPath(path);
  return AppRedirectResult(
    redirect: '/welcome',
    resumeAfterAuth: worthResuming ? target : null,
  );
}

/// A signed-out visitor holding an invite link is sent to /welcome with the
/// code pinned to the query, so it survives sign-in and lands them on the
/// accept page afterwards. Returns null when [location] is not a join link.
String? welcomeWithInviteFor(String location) {
  if (!location.startsWith('/join/')) return null;
  var code = location.substring('/join/'.length);
  final cut = code.indexOf(RegExp(r'[?#]'));
  if (cut >= 0) code = code.substring(0, cut);
  if (!isPlausibleInviteCode(code)) return null;
  return '/welcome?invite=${Uri.encodeComponent(code)}';
}

AppRedirectResult resolveAppRedirect(AppRedirectInput input) {
  final location = input.location;
  final isAuthRoute =
      authRoutePrefixes.any((prefix) => location.startsWith(prefix));

  if (input.authBootstrapLoading) {
    if (location.startsWith('/auth/callback')) {
      return const AppRedirectResult();
    }
    if (isSessionBootstrapPath(location)) {
      return const AppRedirectResult();
    }
    final target = input.requestedPathWithQuery ?? location;
    return AppRedirectResult(
      redirect: '$sessionBootstrapPath?continue=${Uri.encodeComponent(target)}',
    );
  }

  if (isSessionBootstrapPath(location)) {
    final cont = input.queryParameters['continue'];
    String? continueTarget;
    if (cont != null && cont.isNotEmpty) {
      final decoded = Uri.decodeComponent(cont);
      if (decoded.startsWith('/') && !decoded.startsWith('//')) {
        continueTarget = decoded;
      }
    }

    if (input.authState) {
      return AppRedirectResult(redirect: continueTarget ?? '/home');
    }

    // A signed-out visitor may still land where they asked to go when it is
    // an auth route or a public one. A share link opened in a fresh browser
    // passes through this gate first; bouncing it to /welcome would lose the
    // recipe they were sent.
    if (continueTarget != null &&
        (authRoutePrefixes.any((p) => continueTarget!.startsWith(p)) ||
            isPublicRoute(continueTarget))) {
      return AppRedirectResult(redirect: continueTarget);
    }
    // Same for an invite link: every fresh page load passes through this gate
    // before the /join/ handling below gets a look in, so without this the
    // code was dropped and the recipient ended up on a bare welcome page.
    if (continueTarget != null) {
      final welcome = welcomeWithInviteFor(continueTarget);
      if (welcome != null) return AppRedirectResult(redirect: welcome);
      return _welcomeResuming(continueTarget);
    }
    return const AppRedirectResult(redirect: '/welcome');
  }

  if (!input.authState && !isAuthRoute) {
    if (isPublicRoute(location)) {
      return const AppRedirectResult();
    }
    final welcome = welcomeWithInviteFor(location);
    if (welcome != null) return AppRedirectResult(redirect: welcome);
    return _welcomeResuming(input.requestedPathWithQuery ?? location);
  }

  if (input.authState &&
      input.isOwnOAuthCallback &&
      location.startsWith('/auth/callback')) {
    return const AppRedirectResult();
  }

  if (input.authState && isAuthRoute) {
    if (input.pendingAuthNavigation != null) {
      return AppRedirectResult(
        redirect: input.pendingAuthNavigation,
        clearPendingAuth: true,
      );
    }
    final invite = input.queryParameters['invite'];
    if (invite != null && isPlausibleInviteCode(invite)) {
      return AppRedirectResult(redirect: acceptInvitePath(invite));
    }
    if (location.startsWith('/signup')) {
      return const AppRedirectResult(redirect: '/onboarding');
    }
    // A signed-in visit to the callback with nothing pending is a replay, not
    // a sign-in: a genuine callback parks its destination in
    // pendingAuthNavigation before flipping auth state. Android re-delivers
    // the OAuth deep link as the launch intent on every cold start after a
    // provider sign-in, so treating it as a fresh sign-in put a household
    // member on the setup screen at each boot. Home decides for itself
    // whether onboarding is needed.
    if (location.startsWith('/welcome') ||
        location.startsWith('/login') ||
        location.startsWith('/auth/callback')) {
      return const AppRedirectResult(redirect: '/home');
    }
    return const AppRedirectResult();
  }

  return const AppRedirectResult();
}
