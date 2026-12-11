import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/password_policy.dart';

/// Mirrors `TestPassword` in `backend/pkg/validation/validation_test.go`.
/// The backend is the enforcing side; if these two disagree, the form will
/// either block a password the server accepts or wave through one it rejects.
void main() {
  test('10 characters of anything is enough', () {
    expect(PasswordPolicy.isSatisfied('aaaaaaaaaa'), isTrue);
    expect(PasswordPolicy.isSatisfied('correct horse'), isTrue);
  });

  test('9 characters is not, however complex', () {
    expect(PasswordPolicy.isSatisfied('Pa0!aaaaa'), isFalse);
    expect(PasswordPolicy.isSatisfied(''), isFalse);
  });

  test('at most 72 bytes, as bcrypt reads them, like the server', () {
    expect(PasswordPolicy.isTooLong('a' * 72), isFalse);
    expect(PasswordPolicy.isTooLong('a' * 73), isTrue);
    // 40 characters, 80 bytes.
    expect(PasswordPolicy.isTooLong('ö' * 40), isTrue);
    expect(PasswordPolicy.isTooLong('ö' * 36), isFalse);
  });

  test('counts characters, not UTF-16 units, like the server', () {
    // Five emoji are ten UTF-16 units but five characters.
    expect(PasswordPolicy.isSatisfied('😀😀😀😀😀'), isFalse);
    expect(PasswordPolicy.isSatisfied('ünïcödé123'), isTrue);
  });
}
