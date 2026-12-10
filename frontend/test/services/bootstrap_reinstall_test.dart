import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/token_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'a reinstalled app starts signed out, though the iOS Keychain kept the '
      'previous install\'s tokens', () async {
    // Uninstalling removed the app's preferences; the Keychain survives.
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'previous-access',
      'refresh_token': 'previous-refresh',
    });
    final store = SecureTokenStore();
    final auth = AuthService.forTest(
      Dio(),
      await SharedPreferences.getInstance(),
      store,
    );

    expect(await auth.bootstrapSession(), isFalse);
    expect(await store.getRefreshToken(), isNull);
  });

  test('a remembered session survives a restart', () async {
    SharedPreferences.setMockInitialValues({'persist_session': true});
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'access',
      'refresh_token': 'refresh',
    });
    final auth = AuthService.forTest(
      Dio(),
      await SharedPreferences.getInstance(),
      SecureTokenStore(),
    );

    expect(await auth.bootstrapSession(), isTrue);
  });
}
