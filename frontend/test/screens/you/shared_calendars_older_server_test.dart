import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/external_calendar_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/screens/you/shared_calendars_screen.dart';
import 'package:mitlist/services/device_calendar/device_calendar_source.dart';
import 'package:mitlist/services/device_calendar/device_calendar_sync.dart';
import 'package:mitlist/services/external_calendar_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_external_calendar.dart';
import '../../support/fake_network.dart';

/// A self-hosted v1.0.5 server: no /calendar/external/* routes, so its
/// router answers them with a plain-text 404.
FakeNetwork _v105() => FakeNetwork(routes: {
      'GET /calendar/external/connections': (_) =>
          const FakeReply.text(404, '404 page not found'),
    });

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'on a server without shared calendars the page says so calmly, '
      'not "not found"', (tester) async {
    final phone = FakeDeviceCalendarSource();
    final service = ExternalCalendarService(
        Dio(BaseOptions(baseUrl: 'https://home.example'))
          ..httpClientAdapter = _v105());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        externalCalendarServiceProvider.overrideWith((ref) async => service),
        deviceCalendarSourceProvider.overrideWithValue(phone),
        deviceCalendarPlatformProvider
            .overrideWithValue(TargetPlatform.android),
        deviceInstallIdProvider.overrideWith((ref) async => 'install'),
        currentUserIdProvider.overrideWith((ref) async => 'me'),
        cachedGroupsProvider.overrideWith((ref) async => [
              Group(
                id: 'g1',
                name: 'Home',
                createdAt: DateTime(2026),
                updatedAt: DateTime(2026),
              ),
            ]),
        deviceCalendarSyncProvider.overrideWith((ref) => DeviceCalendarSync(
              api: () async => service,
              source: phone,
              isSignedIn: () => true,
              currentUserId: () async => 'me',
            )),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SharedCalendarsScreen(),
      ),
    ));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final l10n = lookupAppLocalizations(const Locale('en'));

    expect(find.text("This server doesn't offer shared calendars yet."),
        findsOneWidget);
    expect(find.text(l10n.errorNotFound), findsNothing);
    expect(find.text(l10n.commonRetry), findsNothing);
  });
}
