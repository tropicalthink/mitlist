/// Supplies a Cloudflare Turnstile token for requests that need web abuse
/// protection. Mirrors `AppCheckTokenProvider` so guest creation can ask for
/// "whatever proof this platform offers" without branching on the platform.
abstract interface class TurnstileTokenProvider {
  /// Returns a single-use token, or null when Turnstile is not configured for
  /// this build.
  Future<String?> getToken();
}
