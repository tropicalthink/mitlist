/// A provider round-trip this device started and has not finished. Its
/// [appState] goes to the server with the start and comes back on the
/// callback, so the app can tell its own callback from someone else's.
class PendingOAuth {
  const PendingOAuth({
    required this.appState,
    required this.link,
    required this.rememberMe,
  });

  final String appState;

  /// Upgrading the signed-in guest rather than signing someone in.
  final bool link;

  /// Whether the session should outlive the app closing.
  final bool rememberMe;

  /// Whether a callback carrying [callbackAppState] finishes this round-trip
  /// rather than being a finished one replayed or someone else's link.
  bool isFinishedBy(String? callbackAppState) => callbackAppState == appState;

  Map<String, Object> toJson() => {
        'app_state': appState,
        'link': link,
        'remember_me': rememberMe,
      };

  static PendingOAuth? fromJson(Object? json) {
    if (json is! Map) return null;
    final appState = json['app_state'];
    if (appState is! String || appState.isEmpty) return null;
    return PendingOAuth(
      appState: appState,
      link: json['link'] == true,
      rememberMe: json['remember_me'] != false,
    );
  }
}
