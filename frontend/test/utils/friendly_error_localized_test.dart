import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations_de.dart';
import 'package:mitlist/l10n/app_localizations_en.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/utils/friendly_error.dart';

/// The server's refusal, as a service hands it to a screen.
Exception _refusal(int status, String code, String message) {
  final options = RequestOptions(path: '/groups/join');
  return apiException(DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: options,
      statusCode: status,
      data: {'error': code, 'message': message},
    ),
  ));
}

void main() {
  final de = AppLocalizationsDe();
  final en = AppLocalizationsEn();

  // The server speaks English; a German reader must not get its words.
  group('in German', () {
    test('a wrong invite code says so in German', () {
      final message = friendlyErrorMessage(
          _refusal(400, 'validation_error', 'invalid invite code'), de);
      expect(message,
          'Dieser Einladungscode funktioniert nicht. Prüf ihn oder frag nach einem neuen.');
    });

    test('an expired invite says so in German', () {
      expect(
          friendlyErrorMessage(
              _refusal(400, 'validation_error', 'invite expired'), de),
          de.authJoinExpired);
    });

    test('joining a household again says so in German', () {
      expect(
          friendlyErrorMessage(
              _refusal(409, 'conflict', 'already a member of this group'), de),
          'Du bist schon in diesem Haushalt.');
    });

    test('an admin-only action says so in German', () {
      for (final server in ['permission denied', 'admin access required']) {
        expect(
            friendlyErrorMessage(
                _refusal(403, 'permission_denied', server), de),
            de.errorNoPermission);
      }
    });

    // Joining a household at its free member limit answers 402.
    test('joining a full household says so in German', () {
      final message = friendlyErrorMessage(
          _refusal(402, 'payment_required',
              "households of more than 4 members need premium — one member's subscription covers this household"),
          de);
      expect(message,
          'Dieser Haushalt ist voll. Erst wenn jemand darin Premium hat, können weitere Personen beitreten.');
    });

    // A guest upgrade or sign-up refused for its password read "Something
    // went wrong".
    test('a password the server finds too short says so in German', () {
      expect(
          friendlyErrorMessage(
              _refusal(400, 'validation_error',
                  'validation error on password: password must be at least 10 characters'),
              de),
          de.authSignupPasswordMinLength);
    });

    test('a password the server finds too long says so in German', () {
      expect(
          friendlyErrorMessage(
              _refusal(400, 'validation_error',
                  'validation error on password: password too long'),
              de),
          'Das Passwort ist zu lang. Nutze höchstens 72 Zeichen, mit Umlauten oder Emojis weniger.');
    });

    test('an address the server finds malformed says so in German', () {
      expect(
          friendlyErrorMessage(
              _refusal(400, 'validation_error',
                  'validation error on email: invalid email format'),
              de),
          de.authEmailInvalid);
    });

    test('any other refusal falls back to German, never the server text', () {
      final message = friendlyErrorMessage(
          _refusal(400, 'validation_error', 'role must be admin or member'),
          de);
      // A 400 reads as the status's own wording: check what was entered.
      expect(message, de.errorCheckInput);
    });
  });

  test('in English the server keeps its own words', () {
    expect(
        friendlyErrorMessage(
            _refusal(400, 'validation_error', 'role must be admin or member'),
            en),
        'Role must be admin or member');
  });
}
