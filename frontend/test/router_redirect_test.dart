import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/router_redirect.dart';

void main() {
  test('a code from another device opens its page, signed in or not', () {
    const path = '/join/K7PM-3XQD';
    for (final signedIn in [false, true]) {
      expect(
          resolveAppRedirect(AppRedirectInput(
            location: path,
            queryParameters: const {},
            authBootstrapLoading: false,
            authState: signedIn,
          )).redirect,
          isNull);
      expect(
          resolveAppRedirect(AppRedirectInput(
            location: sessionBootstrapPath,
            queryParameters: {'continue': Uri.encodeComponent(path)},
            authBootstrapLoading: false,
            authState: signedIn,
          )).redirect,
          path);
    }
  });

  group('resolveAppRedirect', () {
    test('a signed-in guest finishing a provider upgrade stays on the callback',
        () {
      const input = AppRedirectInput(
        location: '/auth/callback',
        queryParameters: {
          'provider': 'google',
          'handoff': 'h',
          'link': '1',
          'app_state': 'this-device',
        },
        authBootstrapLoading: false,
        authState: true,
        isOwnOAuthCallback: true,
      );
      // An authenticated callback this device is not waiting on is bounced
      // home; its own upgrade must reach the callback screen.
      expect(resolveAppRedirect(input).redirect, isNull);
      expect(
        resolveAppRedirect(const AppRedirectInput(
          location: '/auth/callback',
          queryParameters: {'provider': 'google', 'handoff': 'h'},
          authBootstrapLoading: false,
          authState: true,
        )).redirect,
        '/home',
      );
    });

    test('a forged upgrade callback while signed in goes home', () {
      // Someone else's handoff, marked as a guest upgrade so it would slip
      // past the replay guard. This device started no upgrade, so it must
      // not reach the callback screen and replace the session.
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/auth/callback',
          queryParameters: {
            'provider': 'google',
            'handoff': 'someone-elses-code',
            'link': '1',
          },
          authBootstrapLoading: false,
          authState: true,
        ),
      );

      expect(result.redirect, '/home');
    });

    test('a replayed upgrade callback while signed in goes home', () {
      // Android re-delivers the last OAuth deep link on every cold start.
      // After a guest upgrade that link carries link=1; the upgrade is long
      // done, and the spent handoff would only show an error.
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/auth/callback',
          queryParameters: {
            'provider': 'google',
            'handoff': 'spent-code',
            'link': '1',
          },
          authBootstrapLoading: false,
          authState: true,
        ),
      );

      expect(result.redirect, '/home');
    });

    test('a replayed callback while signed in goes home, not to onboarding',
        () {
      // Android relaunches the app with the OAuth deep link as its launch
      // intent on every cold start after a provider sign-in. Nothing is
      // pending, so this is not a sign-in in progress; the hub decides whether
      // the account still needs household setup.
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/auth/callback',
          queryParameters: {'provider': 'google', 'handoff': 'stale'},
          authBootstrapLoading: false,
          authState: true,
        ),
      );

      expect(result.redirect, '/home');
      expect(result.clearPendingAuth, isFalse);
    });

    test('a completed callback follows the parked destination', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/auth/callback',
          queryParameters: {'provider': 'google', 'handoff': 'h'},
          authBootstrapLoading: false,
          authState: true,
          pendingAuthNavigation: '/onboarding',
        ),
      );

      expect(result.redirect, '/onboarding');
      expect(result.clearPendingAuth, isTrue);
    });

    test('a signed-out visitor may open a shared recipe', () {
      // The whole point of a share link is that it renders for someone with
      // neither the app nor an account. Bouncing to /welcome would strand them.
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/r/ABCDEFGH',
          queryParameters: {},
          authBootstrapLoading: false,
          authState: false,
        ),
      );

      expect(result.redirect, isNull);
    });

    test('a signed-out visitor is still bounced off a private route', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/recipes',
          queryParameters: {},
          authBootstrapLoading: false,
          authState: false,
        ),
      );

      expect(result.redirect, '/welcome');
    });

    test('while bootstrap is loading, deep links use session gate', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/lists',
          queryParameters: {},
          authBootstrapLoading: true,
          authState: false,
          requestedPathWithQuery: '/lists',
        ),
      );

      expect(result.redirect, '/_session?continue=%2Flists');
      expect(result.clearPendingAuth, isFalse);
    });

    test('while bootstrap is loading, oauth callback is allowed through', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/auth/callback',
          queryParameters: {},
          authBootstrapLoading: true,
          authState: false,
        ),
      );

      expect(result.redirect, isNull);
    });

    test('while bootstrap is loading, session path stays put', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/_session',
          queryParameters: {},
          authBootstrapLoading: true,
          authState: false,
        ),
      );

      expect(result.redirect, isNull);
    });

    test('unauthenticated bootstrap sends user to welcome', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/_session',
          queryParameters: {},
          authBootstrapLoading: false,
          authState: false,
        ),
      );

      expect(result.redirect, '/welcome');
    });

    test('authenticated bootstrap sends user to home', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/_session',
          queryParameters: {},
          authBootstrapLoading: false,
          authState: true,
        ),
      );

      expect(result.redirect, '/home');
    });

    test('authenticated bootstrap honors continue deep link', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/_session',
          queryParameters: {'continue': '/lists'},
          authBootstrapLoading: false,
          authState: true,
        ),
      );

      expect(result.redirect, '/lists');
    });

    test('unauthenticated bootstrap honors continue to login', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/_session',
          queryParameters: {'continue': '/login'},
          authBootstrapLoading: false,
          authState: false,
        ),
      );

      expect(result.redirect, '/login');
    });

    test('unauthenticated bootstrap honors continue to a shared recipe', () {
      // A share link opened in a fresh browser goes through the session gate
      // before the public-route exemption gets a look in; it must come out the
      // other side still pointing at the recipe.
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/_session',
          queryParameters: {'continue': '/r/ABCDEFGH'},
          authBootstrapLoading: false,
          authState: false,
        ),
      );

      expect(result.redirect, '/r/ABCDEFGH');
    });

    test('unauthenticated bootstrap keeps the invite from a join link', () {
      // Opening an invite link in a fresh browser goes through the session
      // gate first. The recipient must come out on welcome *with* the code,
      // otherwise sign-in drops them on home and the invite is lost.
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/_session',
          queryParameters: {'continue': '/join/SUNNY-TACO-ABC123'},
          authBootstrapLoading: false,
          authState: false,
        ),
      );

      expect(result.redirect, '/welcome?invite=SUNNY-TACO-ABC123');
    });

    test('unauthenticated bootstrap with an implausible join code falls back',
        () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/_session',
          queryParameters: {'continue': '/join/x'},
          authBootstrapLoading: false,
          authState: false,
        ),
      );

      expect(result.redirect, '/welcome');
    });

    test('authenticated bootstrap sends a join link straight to the page', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/_session',
          queryParameters: {'continue': '/join/SUNNY-TACO-ABC123'},
          authBootstrapLoading: false,
          authState: true,
        ),
      );

      expect(result.redirect, '/join/SUNNY-TACO-ABC123');
    });

    test('authenticated user on login is redirected to home', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/login',
          queryParameters: {},
          authBootstrapLoading: false,
          authState: true,
        ),
      );

      expect(result.redirect, '/home');
    });

    test('authenticated user on signup is redirected to onboarding', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/signup',
          queryParameters: {},
          authBootstrapLoading: false,
          authState: true,
        ),
      );

      expect(result.redirect, '/onboarding');
    });

    // They signed in from the invite, so the join page does not ask again.
    test('authenticated user on welcome with invite goes to join', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/welcome',
          queryParameters: {'invite': 'SUNNY-TACO'},
          authBootstrapLoading: false,
          authState: true,
        ),
      );

      expect(result.redirect, '/join/SUNNY-TACO?accept=1');
    });

    test('pending post-auth navigation overrides login redirect', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/login',
          queryParameters: {},
          authBootstrapLoading: false,
          authState: true,
          pendingAuthNavigation: '/onboarding',
        ),
      );

      expect(result.redirect, '/onboarding');
      expect(result.clearPendingAuth, isTrue);
    });

    test('unauthenticated join link preserves invite on welcome', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/join/SUNNY-TACO',
          queryParameters: {},
          authBootstrapLoading: false,
          authState: false,
        ),
      );

      expect(result.redirect, '/welcome?invite=SUNNY-TACO');
    });

    test('unauthenticated protected route redirects to welcome', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/home',
          queryParameters: {},
          authBootstrapLoading: false,
          authState: false,
        ),
      );

      expect(result.redirect, '/welcome');
    });

    test('the old tour address is not a signed-out page any more', () {
      // D-79: no feature tour; a stale link goes where a signed-out
      // visitor goes.
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/tour',
          queryParameters: {},
          authBootstrapLoading: false,
          authState: false,
        ),
      );

      expect(result.redirect, startsWith('/welcome'));
    });

    test('a signed-out email link is remembered for after sign-in', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/you/feature-board',
          queryParameters: {},
          authBootstrapLoading: false,
          authState: false,
          requestedPathWithQuery: '/you/feature-board?from=email',
        ),
      );

      expect(result.redirect, '/welcome');
      expect(result.resumeAfterAuth, '/you/feature-board?from=email');
    });

    test('a cold-start email link survives the session gate', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/_session',
          queryParameters: {'continue': '%2Fyou%2Ffeature-board'},
          authBootstrapLoading: false,
          authState: false,
        ),
      );

      expect(result.redirect, '/welcome');
      expect(result.resumeAfterAuth, '/you/feature-board');
    });

    test('home and the bare gate are not worth resuming', () {
      for (final location in ['/home', '/_session']) {
        final result = resolveAppRedirect(
          AppRedirectInput(
            location: location,
            queryParameters: const {},
            authBootstrapLoading: false,
            authState: false,
          ),
        );
        expect(result.redirect, '/welcome');
        expect(result.resumeAfterAuth, isNull, reason: location);
      }
    });

    test('signing in resumes the remembered link', () {
      final result = resolveAppRedirect(
        const AppRedirectInput(
          location: '/login',
          queryParameters: {},
          authBootstrapLoading: false,
          authState: true,
          pendingAuthNavigation: '/you/feature-board',
        ),
      );

      expect(result.redirect, '/you/feature-board');
      expect(result.clearPendingAuth, isTrue);
    });
  });
}
