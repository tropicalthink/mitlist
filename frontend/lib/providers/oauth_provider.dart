import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';

/// Which sign-in methods the backend offers. `password` covers the whole
/// email + password surface: login, registration, reset and change-password.
/// `guest` is whether new guest accounts can be created at all.
/// `passwordReset` is whether a forgotten password can be reset by emailed
/// code; a server with no email provider cannot send one.
/// Who may create a new account on this server (`SIGNUP_MODE`): anyone,
/// only someone bringing a working household invite, or nobody. Sign-in is
/// never affected.
enum SignupMode { open, invite, closed }

typedef OAuthProviderAvailability = ({
  bool google,
  bool apple,
  bool password,
  bool guest,
  bool passwordReset,
  SignupMode signup,
});

/// Whether this server turns a new account away: [SignupMode.closed], or
/// [SignupMode.invite] when the person brought no invite code. Null when a
/// new account may be made (an invite-only server still checks the code).
SignupMode? signupRefusal(SignupMode mode, {required bool hasInvite}) =>
    switch (mode) {
      SignupMode.closed => SignupMode.closed,
      SignupMode.invite when !hasInvite => SignupMode.invite,
      _ => null,
    };

/// What to assume when the server cannot be asked: no OAuth buttons (they
/// would dead-end), but the password form, because a backend too old to
/// report the flag offers passwords unconditionally. No guest door: it is
/// the abuse-prone one, so it only opens when the server says so.
const OAuthProviderAvailability _unknownAvailability = (
  google: false,
  apple: false,
  password: true,
  guest: false,
  passwordReset: true,
  signup: SignupMode.open,
);

/// The server's `/oauth/providers` answer: what it offers and how it is set
/// up. Null when it could not be asked.
final serverCapabilitiesProvider = FutureProvider<Map<dynamic, dynamic>?>((
  ref,
) async {
  final dio = ref.watch(dioProvider);
  try {
    final response = await dio.get('/oauth/providers');
    final data = response.data;
    return data is Map ? data : null;
  } catch (_) {
    return null;
  }
});

/// Reads [serverCapabilitiesProvider] so sign-in buttons and forms for
/// methods the server does not offer can be hidden instead of dead-ending at
/// the backend.
final oauthProvidersProvider = FutureProvider<OAuthProviderAvailability>((
  ref,
) async {
  final data = await ref.watch(serverCapabilitiesProvider.future);
  if (data == null) return _unknownAvailability;
  // Missing key: a backend that predates PASSWORD_AUTH_ENABLED.
  final password = data['password'] != false;
  return (
    google: data['google'] == true,
    apple: data['apple'] == true,
    password: password,
    // Missing key: a backend that predates GUEST_AUTH_ENABLED, which the
    // hosted service never ran with guests on anyway. Closed until told.
    guest: data['guest'] == true,
    // Missing key: a backend that predates the flag, where reset came with
    // passwords unconditionally.
    passwordReset: password && data['password_reset'] != false,
    // Missing key: a server from before SIGNUP_MODE, which is open.
    signup: switch (data['signup']) {
      'invite' => SignupMode.invite,
      'closed' => SignupMode.closed,
      _ => SignupMode.open,
    },
  );
});
