import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/utils/friendly_error.dart';

void main() {
  test('who is turned away', () {
    expect(signupRefusal(SignupMode.open, hasInvite: false), isNull);
    expect(
        signupRefusal(SignupMode.closed, hasInvite: true), SignupMode.closed);
    expect(
        signupRefusal(SignupMode.invite, hasInvite: false), SignupMode.invite);
    expect(signupRefusal(SignupMode.invite, hasInvite: true), isNull);
  });

  test('the server refusals read in the app language', () {
    final de = lookupAppLocalizations(const Locale('de'));
    expect(signupRefusalMessage('new accounts are closed on this server', de),
        de.authSignupClosedBody);
    expect(
        signupRefusalMessage(
            'new accounts on this server need an invite code', de),
        de.authSignupInviteBody);
    expect(signupRefusalMessage('invite expired', de), isNull);
  });

  test('sign-up sends the invite only when there is one', () {
    const base = RegisterRequest(
        email: 'a@b.c', password: 'x', firstName: 'A', lastName: 'B');
    expect(base.toJson().containsKey('invite_code'), isFalse);
    const invited = RegisterRequest(
        email: 'a@b.c',
        password: 'x',
        firstName: 'A',
        lastName: 'B',
        inviteCode: ' abcd2345 ');
    expect(invited.toJson()['invite_code'], 'abcd2345');
  });
}
