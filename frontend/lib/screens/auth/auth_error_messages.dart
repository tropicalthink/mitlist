import '../../l10n/app_localizations.dart';
import '../../services/api_error_mapper.dart';
import '../../utils/friendly_error.dart';

/// What a sign-in, sign-up or code screen says when its request failed.
///
/// The refusal the screen is about ([refused], read from a 400: a wrong
/// password, a wrong code) gets its own words; a rate limit says to wait;
/// anything else ([friendlyErrorMessage]) says what really happened, so
/// only someone who is offline is told to check their connection.
String authErrorMessage(
  Object error,
  AppLocalizations l10n, {
  String? refused,
}) {
  final status =
      error is ApiException ? error.cause?.response?.statusCode : null;
  // The login's own throttle answers 400 with this message, the rate
  // limiter in front of every auth route a bare 429.
  if (status == 429 || _serverSays(error, 'too many attempts')) {
    return l10n.authTooManyAttempts;
  }
  if (status == 400 && refused != null) return refused;
  return friendlyErrorMessage(error, l10n);
}

/// A failed password sign-in. The server answers a wrong address and a
/// wrong password alike, so the message names both.
String loginErrorMessage(Object error, AppLocalizations l10n) =>
    authErrorMessage(
      error,
      l10n,
      refused: _serverSays(error, 'invalid email or password')
          ? l10n.authLoginWrongCredentials
          : null,
    );

/// The `error` a Google or Apple round-trip came back with. The server
/// passes on the provider's code or its own English error text, which is
/// never shown: a refused new account is explained, a cancel said plainly,
/// and anything else names the provider.
String oauthErrorMessage(
  String error,
  String? provider,
  AppLocalizations l10n,
) {
  final refusal = signupRefusalMessage(error, l10n);
  if (refusal != null) return refusal;
  if (error == 'access_denied' || error == 'user_cancelled_authorize') {
    return l10n.oauthCancelled;
  }
  return switch (provider) {
    'google' => l10n.oauthFailed('Google'),
    'apple' => l10n.oauthFailed('Apple'),
    _ => l10n.errorGenericRetry,
  };
}

bool _serverSays(Object error, String text) =>
    error is ApiException &&
    (error.serverMessage?.toLowerCase().contains(text) ?? false);
