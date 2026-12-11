import 'dart:convert';

/// Password rule shared by every screen that lets a user choose a password:
/// at least [minLength] characters, nothing else (Heed D-23), and at most
/// [maxBytes] bytes.
///
/// This mirrors `Password()` in `backend/pkg/validation/validation.go`. The
/// backend is the enforcing side; this copy lets the form say the rule is
/// unmet while the person types instead of after a round trip. Keep the two
/// in sync; if they drift, the backend wins.
class PasswordPolicy {
  const PasswordPolicy._();

  /// Minimum length in characters (Unicode code points, as Go counts runes).
  static const int minLength = 10;

  static bool isSatisfied(String password) =>
      password.runes.length >= minLength;

  /// Maximum length in UTF-8 bytes: bcrypt reads no more, so the server
  /// refuses a longer password (`MaxPasswordLength`). Accented letters and
  /// emoji take two to four bytes each.
  static const int maxBytes = 72;

  static bool isTooLong(String password) =>
      utf8.encode(password).length > maxBytes;
}
