import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/locale_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/api_harness.dart';
import '../support/fake_network.dart';

// The server writes a sign-up code or a guest's upgrade email before it
// knows the account's language, so every request names the one the app
// shows.
void main() {
  test('a request names the language picked under You', () async {
    SharedPreferences.setMockInitialValues({'app_locale': 'de'});
    final h = ApiHarness(
        net: FakeNetwork(routes: {
      'POST /auth/register': (_) => const FakeReply.ok({}),
    }));
    addTearDown(h.dispose);
    await h.container.read(localeProvider.notifier).ready;
    expect(h.container.read(localeProvider), const Locale('de'));

    await h.dio.post<Object?>('/auth/register', data: {'email': 'a@b.c'});

    expect(h.net.requests.single.headers['Accept-Language'], 'de');
  });
}
