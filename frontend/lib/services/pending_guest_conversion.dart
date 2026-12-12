import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A guest's email upgrade waiting for its code: the address the code went
/// to and the claim the code proves (none from a v1.0.5 server, which keeps
/// the code on the guest itself). Kept per person until the code is
/// entered or they sign out, so the account page can ask for the code again,
/// also after the app was closed.
class PendingGuestConversion {
  const PendingGuestConversion({required this.email, required this.claim});

  final String email;
  final String? claim;

  /// Followed by the guest's user id. Signing out removes every such key.
  static const keyPrefix = 'guest_conversion_pending:';

  static PendingGuestConversion? read(SharedPreferences prefs, String userId) {
    final raw = prefs.getString('$keyPrefix$userId');
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      return PendingGuestConversion(
        email: json['email'] as String,
        claim: json['claim'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> save(SharedPreferences prefs, String userId) => prefs.setString(
      '$keyPrefix$userId', jsonEncode({'email': email, 'claim': claim}));

  static Future<void> clear(SharedPreferences prefs, String userId) =>
      prefs.remove('$keyPrefix$userId');
}
