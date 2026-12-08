import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/token_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryTokenStore implements TokenStore {
  String? accessToken = 'access';
  String? refreshToken = 'refresh';

  @override
  Future<String?> getAccessToken() async => accessToken;

  @override
  Future<String?> getRefreshToken() async => refreshToken;

  @override
  Future<void> save({
    required String accessToken,
    required String refreshToken,
  }) async {
    this.accessToken = accessToken;
    this.refreshToken = refreshToken;
  }

  @override
  Future<void> clear() async {
    accessToken = null;
    refreshToken = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'a session the server refused stops this device getting that '
      "account's push notifications, as signing out does", () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var pushEnded = 0;
    final auth = AuthService.forTest(
      Dio(),
      prefs,
      _MemoryTokenStore(),
      endDevicePush: () async => pushEnded++,
    );

    // What the refresh interceptor does when the server refuses the session.
    await auth.clearLocalSession();

    expect(pushEnded, 1);
  });
}
