import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/utils/friendly_error.dart';

// plans/068: the server answers in English; a reader of another language
// never sees those words, only what the refusal means in theirs.

Exception _refusal(int status, String message) {
  final options = RequestOptions(path: '/x');
  return apiException(DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: options,
      statusCode: status,
      data: {'error': 'validation_error', 'message': message},
    ),
  ));
}

void main() {
  for (final language in const ['de', 'fr', 'es', 'nl']) {
    final l10n = lookupAppLocalizations(Locale(language));

    test('$language: a refusal it knows reads in $language', () {
      expect(
          friendlyErrorMessage(
              _refusal(401, 'invalid email or password'), l10n),
          l10n.errorWrongEmailOrPassword);
      expect(
          friendlyErrorMessage(
              _refusal(409, 'already a member of this group'), l10n),
          l10n.errorAlreadyMember);
      expect(
          friendlyErrorMessage(
              _refusal(400, 'password must be at least 10 characters'), l10n),
          l10n.authSignupPasswordMinLength);
    });

    test('$language: a failed sync reads in $language', () {
      expect(syncErrorText('Not found.', l10n), l10n.errorNotFound);
      expect(syncErrorText('invite expired', l10n), l10n.authJoinExpired);
      expect(syncErrorText('item name too long', l10n), l10n.errorGenericRetry);
    });

    test('$language: an unknown refusal says what it means, not the English',
        () {
      expect(friendlyErrorMessage(_refusal(400, 'invalid UUID'), l10n),
          l10n.errorCheckInput);
      expect(friendlyErrorMessage(_refusal(409, 'list name taken'), l10n),
          l10n.errorConflict);
      expect(friendlyErrorMessage(_refusal(429, 'slow down'), l10n),
          l10n.errorTooManyTries);
    });

    test(
        '$language: someone refused for the others on their network has not '
        'tried too often', () {
      // As POST /auth/guest answers.
      final options = RequestOptions(path: '/auth/guest');
      final refused = apiException(DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        response: Response(requestOptions: options, statusCode: 429, data: {
          'error': 'guest creation limit reached; sign in or try again later'
        }),
      ));
      expect(friendlyErrorMessage(refused, l10n), l10n.errorManyFromHere);
    });
  }
}
