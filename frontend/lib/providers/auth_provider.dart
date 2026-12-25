import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../repositories/account_repository.dart';
import '../services/auth_service.dart';
import '../services/first_home.dart' show placeKeptFirstLines;
import '../exceptions.dart';
import 'list_provider.dart' show appDatabaseProvider;
import '../services/widgets/widget_bridge.dart';
import 'home_widgets_provider.dart' show widgetBridgeProvider;
import 'oauth_provider.dart' show serverProvidersAnswerProvider;
import '../utils/silent_failure.dart';

/// Provider for the AuthService instance.
final authServiceProvider = Provider<AuthService>((ref) {
  throw const UnauthorizedException(
      'AuthService not initialized. Call await ref.read(authServiceProvider.future) first.');
});

final authServiceProviderAsync = FutureProvider<AuthService>((ref) async {
  return await AuthService.createWithWipe(
      ref: ref, wipeLocalData: localDataWipe(ref));
});

/// What a session's end, or another account's sign-in, does to the data on
/// this device. A session that ends with writes still queued keeps the
/// database for the same account to send them after signing back in (the
/// account screen also blocks logout until they sync); another account's
/// sign-in wipes it whole first.
LocalDataWipe localDataWipe(Ref ref) {
  final db = ref.read(appDatabaseProvider);
  return ({required bool keepQueuedWrites}) async {
    // Widgets on this device must not keep showing the household once
    // signed out. Their queue goes too: the app imports it on every
    // resume, so anything left is from a session that is over.
    await ref.read(widgetBridgeProvider).clearAll();
    // The UI language is queued per account; the next sign-in reports
    // it again.
    await AccountRepository.discardQueued(db);
    if (keepQueuedWrites && await db.outboxCount() != 0) return;
    await db.clearAllUserData();
  };
}

/// Provider for authentication state.
final authStateProvider = StateProvider<bool>((ref) {
  return false;
});

/// Shows the app signed in to the session [auth] just saved. [ownerBefore]
/// is [AuthService.localDataOwner] read before saving it. An emailed link can
/// sign another account in over a live session: the app then passes through
/// signed out first, so nothing it built for the previous account (the
/// household list, the active household, sync, push) carries over.
void enterSavedSession(WidgetRef ref, AuthService auth, String? ownerBefore) {
  final signedIn = ref.read(authStateProvider.notifier);
  if (signedIn.state && auth.localDataOwner != ownerBefore) {
    signedIn.state = false;
  }
  signedIn.state = true;
}

/// One-shot post-auth route (e.g. `/onboarding`) consumed by [routerProvider]
/// redirect on the next navigation refresh.
final pendingAuthNavigationProvider = StateProvider<String?>((ref) => null);

/// The session just ended without the person asking for it (the server no
/// longer takes it): signing in again goes back to where they were. After a
/// sign-out of their own it does not; [routerProvider] tells the two apart.
final sessionLostProvider = StateProvider<bool>((ref) => false);

/// Set by sign-up and guest creation as they sign a brand-new account in:
/// it belongs to no household yet, so onboarding shows its choices without
/// first asking the server. Onboarding clears it.
final newAccountProvider = StateProvider<bool>((ref) => false);

/// Whether the current session is a guest account.
final isGuestProvider = StateProvider<bool>((ref) => false);

/// Bootstraps auth state from persisted session data on app start.
final authBootstrapProvider = FutureProvider<bool>((ref) async {
  final authService = await ref.read(authServiceProviderAsync.future);
  // Nobody was signed in on this device: its first screen waits for what the
  // server offers (`/oauth/providers`), so that is asked beside the session
  // question, not after it.
  if (authService.localDataOwner == null) {
    unawaited(ref.read(serverProvidersAnswerProvider.future));
  }
  return authService.bootstrapSession();
});

/// Applies bootstrap results to [authStateProvider] outside provider init.
final authBootstrapListenerProvider = Provider<void>((ref) {
  ref.listen(authBootstrapProvider, (_, next) {
    next.whenData((authenticated) async {
      ref.read(authStateProvider.notifier).state = authenticated;
      if (authenticated) {
        try {
          final authService = await ref.read(authServiceProviderAsync.future);
          // The saved profile first, so an offline launch still knows a guest
          // is a guest (the upgrade prompts depend on it); then the server.
          final cached = authService.cachedMe;
          if (cached != null) {
            ref.read(isGuestProvider.notifier).state = cached.isGuest;
            // A first launch the app was killed in: the rest of its lines.
            unawaited(placeKeptFirstLines(ref.read, cached.id)
                .catchError(reportSilentFailure));
          }
          final user = await authService.getMe();
          ref.read(isGuestProvider.notifier).state = user.isGuest;
        } catch (e, st) {
          reportSilentFailure(e, st);
        }
      } else {
        ref.read(isGuestProvider.notifier).state = false;
        // No session on this start (signed out, or one that was not to be
        // remembered): widgets must not keep showing the household.
        unawaited(WidgetBridge.instance.clearAll());
      }
    });
  });
});
