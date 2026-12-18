import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/services/server_language_sync.dart';

User _user({String? language, bool isGuest = false}) => User(
      id: 'u1',
      email: 'a@example.com',
      firstName: 'Ada',
      lastName: 'L',
      isActive: true,
      isVerified: true,
      isGuest: isGuest,
      language: language,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

void main() {
  group('effectiveLanguageCode', () {
    test('an explicit choice wins over the device', () {
      expect(
        effectiveLanguageCode(const Locale('nl'), const [Locale('fr', 'FR')]),
        'nl',
      );
    });

    test('System follows a supported device language', () {
      expect(effectiveLanguageCode(null, const [Locale('fr', 'CA')]), 'fr');
      expect(
        effectiveLanguageCode(null, const [Locale('it'), Locale('es')]),
        'es',
      );
    });

    test('an unsupported device language falls back to English', () {
      // Not to the first shipped translation: gen-l10n sorts those, so an
      // Italian or Japanese phone was shown German and mailed in German.
      expect(effectiveLanguageCode(null, const [Locale('it')]), 'en');
      expect(
        effectiveLanguageCode(null, const [Locale('ja'), Locale('pl')]),
        'en',
      );
    });
  });

  testWidgets('the app shows English to a device in an unshipped language',
      (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('it', 'IT')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    Locale? shown;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      localeListResolutionCallback: resolveAppLocale,
      home: Builder(builder: (context) {
        shown = Localizations.localeOf(context);
        return const SizedBox.shrink();
      }),
    ));
    expect(shown, const Locale('en'));
  });

  group('languageToQueueMarker', () {
    test('a new language for this account is queued', () {
      expect(
        languageToQueueMarker(language: 'de', me: _user(), lastQueued: 'u1:en'),
        'u1:de',
      );
      expect(
        languageToQueueMarker(language: 'de', me: _user(), lastQueued: null),
        'u1:de',
      );
    });

    test('a new device time zone is queued with the language', () {
      expect(
        languageToQueueMarker(
            language: 'de',
            me: _user(),
            lastQueued: 'u1:de:Europe/Berlin',
            timeZone: 'Asia/Tokyo'),
        'u1:de:Asia/Tokyo',
      );
      expect(
        languageToQueueMarker(
            language: 'de',
            me: _user(),
            lastQueued: 'u1:de:Asia/Tokyo',
            timeZone: 'Asia/Tokyo'),
        isNull,
      );
    });

    test('the same language is not queued twice', () {
      expect(
        languageToQueueMarker(language: 'de', me: _user(), lastQueued: 'u1:de'),
        isNull,
      );
    });

    test('another account on this device queues its own', () {
      expect(
        languageToQueueMarker(
            language: 'de', me: _user(), lastQueued: 'someone-else:de'),
        'u1:de',
      );
    });

    test('a guest queues their language too; an unknown account nothing', () {
      expect(
        languageToQueueMarker(
            language: 'de', me: _user(isGuest: true), lastQueued: null),
        'u1:de',
      );
      expect(
        languageToQueueMarker(language: 'de', me: null, lastQueued: null),
        isNull,
      );
    });
  });

  test('language round-trips through the user and update models', () {
    final user = User.fromJson(_user(language: 'fr').toJson());
    expect(user.language, 'fr');
    expect(
        const UpdateUserRequest(language: 'nl').toJson(), {'language': 'nl'});
    expect(const UpdateUserRequest().toJson(), isEmpty);
  });
}
