import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/attachment_models.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/billing_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/attachment_provider.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/billing_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/home_widgets_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/notification_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart'
    show connectivityServiceProvider;
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/router.dart' show currentGroupIdProvider;
import 'package:mitlist/screens/you/account_screen.dart';
import 'package:mitlist/screens/you/household_settings_screen.dart';
import 'package:mitlist/services/attachment_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../frontend_flows_test.dart'
    show FakeAuthService, FakeNotificationService;
import '../services/widgets/fake_widget_bridge.dart';
import '../support/fakes.dart' show FakeConnectivityService;
import '../sheets/household_seniority_settings_test.dart'
    show FakeGroups, features, roster;

/// You and Household settings at 360 wide, en and de, light and dark, each
/// as one picture of the whole page, for a typical person: one household of
/// three, a password account, on the store build (billing, feedback and
/// product events on). Runs only with SETTINGS_SHOTS=1; SHOTS_DIR names the
/// folder and SHOTS_PHASE (before/after) the file prefix. Prints each page's
/// full length in logical pixels.
final _on = Platform.environment['SETTINGS_SHOTS'] == '1';
final _dir = Platform.environment['SHOTS_DIR'] ?? '../.shots';
final _phase = Platform.environment['SHOTS_PHASE'] ?? 'now';
const _groupId = '11111111-1111-1111-1111-111111111111';
const _mira = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';

Future<void> _loadFonts() async {
  for (final (family, asset) in [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('JetBrains Mono', 'assets/fonts/JetBrainsMono.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]) {
    try {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    } catch (_) {}
  }
}

class _Storage implements AttachmentService {
  @override
  Future<StorageUsage> getStorageUsage({required String groupId}) async =>
      const StorageUsage(
        usedBytes: 12 * 1024 * 1024,
        reservedBytes: 0,
        limitBytes: 1024 * 1024 * 1024,
        availableBytes: 1012 * 1024 * 1024,
        unlimited: false,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

final _user = User(
  id: _mira,
  email: 'mira@example.com',
  firstName: 'Mira',
  lastName: 'Okafor',
  isActive: true,
  isVerified: true,
  isGuest: false,
  createdAt: DateTime.utc(2025, 3, 4),
  updatedAt: DateTime.utc(2025, 3, 4),
);

final _group = Group(
  id: _groupId,
  name: 'Linden Street',
  memberCount: 3,
  timeZone: 'Europe/Berlin',
  currency: 'EUR',
  choreZones: const ['Kitchen', 'Bathroom', 'Garden'],
  createdAt: DateTime.utc(2025, 3, 4),
  updatedAt: DateTime.utc(2025, 3, 4),
);

class _Groups extends FakeGroups {
  _Groups() : super(roster(_mira));

  @override
  Future<Group> getGroup(String groupId) async => _group;
}

void main() {
  final key = GlobalKey();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (arguments, events) {}),
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  /// The whole page in one picture: the view grows to the scroll content's
  /// length, measured at 360x800 first. Answers that length.
  Future<double> shoot(WidgetTester tester, String name) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    // Grown until the page stops growing: what loads late lands in it too.
    var length = 0.0;
    for (var i = 0; i < 6; i++) {
      final scrollable = find.byType(Scrollable).first;
      final position = tester.state<ScrollableState>(scrollable).position;
      final top = tester.getTopLeft(scrollable).dy;
      final next = top + position.maxScrollExtent + position.viewportDimension;
      if ((next - length).abs() < 1) break;
      length = next;
      tester.view.physicalSize = Size(360 * 2, length * 2);
      await tester.pumpAndSettle();
    }
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(_dir).createSync(recursive: true);
      File('$_dir/$_phase-$name.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    });
    // ignore: avoid_print
    print('LENGTH|$_phase|$name|${length.round()}');
    return length;
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360 * 2, 800 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  Widget app(
          Widget Function() page, String path, Locale locale, ThemeMode mode) =>
      RepaintBoundary(
        key: key,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          locale: locale,
          themeMode: mode,
          theme: MitlistTheme.light,
          darkTheme: MitlistTheme.dark,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: GoRouter(initialLocation: path, routes: [
            GoRoute(path: path, builder: (_, __) => page()),
          ]),
        ),
      );

  for (final lang in const ['en', 'de']) {
    for (final dark in const [false, true]) {
      final mode = dark ? ThemeMode.dark : ThemeMode.light;
      final tag = '$lang-${dark ? 'dark' : 'light'}';

      testWidgets('You $tag', (tester) async {
        await _loadFonts();
        phone(tester);
        SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
        final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
            closeStreamsSynchronously: true));
        addTearDown(db.close);
        await tester.pumpWidget(ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => true),
            cachedGroupsProvider.overrideWith((ref) async => [_group]),
            appDatabaseProvider.overrideWithValue(db),
            connectivityServiceProvider
                .overrideWithValue(FakeConnectivityService()),
            serverFeaturesProvider.overrideWith((ref) async => features()),
            authServiceProviderAsync.overrideWith(
                (ref) async => FakeAuthService(currentUser: _user)),
            notificationServiceProviderAsync
                .overrideWith((ref) async => FakeNotificationService()),
            widgetBridgeProvider.overrideWithValue(FakeWidgetBridge()),
            billingStatusProvider
                .overrideWith((ref) async => const BillingStatus(
                      enabled: true,
                      webEnabled: true,
                      appleEnabled: true,
                      googleEnabled: true,
                      freeLimit: 4,
                      supporterEnabled: true,
                    )),
            oauthProvidersProvider.overrideWith((ref) async => (
                  google: true,
                  apple: true,
                  password: true,
                  guest: true,
                  passwordReset: true,
                  signup: SignupMode.open,
                )),
          ],
          child: app(() => const AccountScreen(), '/you', Locale(lang), mode),
        ));
        await tester.pumpAndSettle();
        await shoot(tester, 'you-$tag');
      }, skip: !_on);

      testWidgets('Household settings $tag', (tester) async {
        await _loadFonts();
        phone(tester);
        SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
        final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
            closeStreamsSynchronously: true));
        addTearDown(db.close);
        final groups = _Groups();
        await tester.pumpWidget(ProviderScope(
          overrides: [
            groupServiceProviderAsync.overrideWith((ref) async => groups),
            groupRepositoryProvider.overrideWith(
                (ref) async => GroupRepository(db: db, groups: groups)),
            cachedGroupsProvider.overrideWith((ref) async => [_group]),
            attachmentServiceProviderAsync
                .overrideWith((ref) async => _Storage()),
            currentUserIdProvider.overrideWith((ref) async => _mira),
            authStateProvider.overrideWith((ref) => true),
            connectivityServiceProvider
                .overrideWithValue(FakeConnectivityService()),
            serverFeaturesProvider.overrideWith((ref) async => features()),
          ],
          child: app(() => const HouseholdSettingsScreen(groupId: _groupId),
              '/you/household', Locale(lang), mode),
        ));
        final container = ProviderScope.containerOf(
            tester.element(find.byType(HouseholdSettingsScreen)));
        await container.read(currentGroupIdProvider.notifier).ensureLoaded();
        await tester.pumpAndSettle();
        await shoot(tester, 'household-$tag');
      }, skip: !_on);
    }
  }
}
