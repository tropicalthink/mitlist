import '../models/auth_models.dart';

export '../l10n/app_locale.dart';

/// Preference key holding the last `<userId>:<language>` this device queued
/// for the server.
const kQueuedServerLanguageKey = 'server_language_queued';

/// Decides whether the app's language (and the device's [timeZone], which
/// households nobody gave a zone follow) must be queued for the server, which
/// writes email in that language. Returns the marker to remember once queued,
/// or null when there is nothing to do: no known account yet, or this exact
/// language and zone already queued for this account. Guests count too: a
/// guest started on the first launch (D-79) gets notifications and household
/// days in them. Works from local state only, so it answers offline; the outbox
/// delivers the change.
String? languageToQueueMarker({
  required String language,
  required User? me,
  required String? lastQueued,
  String? timeZone,
}) {
  if (me == null) return null;
  final marker =
      timeZone == null ? '${me.id}:$language' : '${me.id}:$language:$timeZone';
  return marker == lastQueued ? null : marker;
}
