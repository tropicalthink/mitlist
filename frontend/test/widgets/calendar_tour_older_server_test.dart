import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart';
import 'package:mitlist/services/calendar_tour.dart';
import 'package:mitlist/services/external_calendar_service.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/calendar_tour.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_network.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the tour is not offered by a server without shared calendars',
      (tester) async {
    // v1.0.5: its router answers every /calendar/external/* with a 404.
    final server = ExternalCalendarService(
        Dio(BaseOptions(baseUrl: 'https://home.example'))
          ..httpClientAdapter = FakeNetwork(routes: {
            'GET /calendar/external/connections': (_) =>
                const FakeReply.text(404, '404 page not found'),
          }));
    final calendarButton = GlobalKey();
    bool? started;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => true),
        currentUserIdProvider.overrideWith((ref) async => 'maya'),
        externalCalendarServiceProvider.overrideWith((ref) async => server),
        calendarTourClockProvider
            .overrideWithValue(() => DateTime(2026, 11, 24, 12)),
      ],
      child: MaterialApp(
        theme: MitlistTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          appBar: AppBar(actions: [
            IconButton(
                key: calendarButton,
                tooltip: 'calendar',
                onPressed: () {},
                icon: const Icon(Icons.calendar_month)),
          ]),
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () async => started = await maybeStartCalendarTour(
                  context, ref,
                  calendarButton: calendarButton,
                  onboardingDone: true,
                  otherPromoThisVisit: false,
                  memberCount: 2,
                  householdSince: DateTime(2026, 1, 1)),
              child: const Text('home visit'),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('home visit'));
    await tester.pumpAndSettle();

    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(started, isFalse);
    expect(find.text(l10n.calendarTourHome), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(CalendarTourStore.key('maya')), isNull);
  });
}
