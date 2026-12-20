import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/token_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_network.dart';
import 'support/guest_account_harness.dart';

class _NoTokens implements TokenStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The You page, with the export answered by a real [AuthService] over
/// [network].
class _ServerExport extends GuestAuth {
  _ServerExport(this.server);
  final AuthService server;

  @override
  Future<String> exportMyData() => server.exportMyData();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'on a v1.0.5 server "All my data" says the server does not offer it, '
      'not "Not found"', (tester) async {
    // v1.0.5 has no GET /auth/me/export: its router answers a plain 404.
    final network = FakeNetwork(routes: {
      'GET /auth/me/export': (_) =>
          const FakeReply.text(404, '404 page not found'),
    });
    final dio = Dio(BaseOptions(baseUrl: 'https://home.example'))
      ..httpClientAdapter = network;
    final server = AuthService.forTest(
        dio, await SharedPreferences.getInstance(), _NoTokens());
    final en = lookupAppLocalizations(const Locale('en'));

    await pumpGuestAccount(tester, _ServerExport(server));
    await tapText(tester, en.accountYourDataRow);
    await tapText(tester, en.accountExportEverything);

    expect(find.text("This server doesn't offer exporting all your data yet."),
        findsOneWidget);
    expect(find.text(en.errorNotFound), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });
}
