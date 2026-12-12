import 'api_error_mapper.dart';

/// Why "Continue as guest" could not prove this is a real device or browser.
enum GuestCheckFailure {
  /// This build has no check set up (no App Check, no Turnstile site key).
  notConfigured,

  /// The browser check's script never loaded: a blocker, usually.
  blocked,

  /// The check ran and did not pass, or gave no token.
  failed,
}

/// Thrown before the guest request is sent: the API refuses a guest without
/// the check's token. Screens word it from [failure]; [message] is for logs.
class GuestCheckException extends ApiException {
  const GuestCheckException(this.failure, super.message);

  final GuestCheckFailure failure;
}
