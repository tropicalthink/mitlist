import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations_de.dart';
import 'package:mitlist/services/app_check_service.dart';
import 'package:mitlist/services/turnstile_provider.dart';
import 'package:mitlist/utils/friendly_error.dart';

// "Continue as guest" that fails its device or browser check says why in the
// reader's language, not in the English the check was written in.

void main() {
  final de = AppLocalizationsDe();

  test('a browser check that could not load says so in German', () {
    expect(
      friendlyErrorMessage(
        const TurnstileUnavailableException(
          'Secure guest sign-up is unavailable because the verification '
          'script could not load. Check for a blocker and try again.',
        ),
        de,
      ),
      'Die Prüfung für die Anmeldung konnte nicht geladen werden. Prüfe, ob '
      'ein Blocker aktiv ist, und versuche es erneut.',
    );
  });

  test('a check that failed says so in German', () {
    expect(
      friendlyErrorMessage(
        const TurnstileUnavailableException(
          'Secure guest sign-up could not be verified. Please try again.',
        ),
        de,
      ),
      'Wir konnten dieses Gerät für den Gastzugang nicht prüfen. Versuche es '
      'erneut.',
    );
  });

  test('a build without the check says so in German', () {
    expect(
      friendlyErrorMessage(
        const AppCheckUnavailableException(
          'Secure guest sign-up is unavailable because Firebase App Check '
          'is not configured for this build',
        ),
        de,
      ),
      'Der Gastzugang ist in dieser Version der App nicht verfügbar. '
      'Erstelle stattdessen ein Konto.',
    );
  });
}
