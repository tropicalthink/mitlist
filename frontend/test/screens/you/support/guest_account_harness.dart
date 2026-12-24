import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/notification_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/screens/you/account_screen.dart';
import 'package:mitlist/screens/you/your_data_screen.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/widgets/app_input.dart';

import '../../../frontend_flows_test.dart'
    show FakeAuthService, FakeNotificationService;

const guestId = '33333333-3333-3333-3333-333333333333';

User guestUser({String email = 'guest_1@mitlist.local', bool guest = true}) =>
    User(
      id: guestId,
      email: email,
      firstName: 'Happy',
      lastName: 'Otter',
      isActive: true,
      isVerified: true,
      isGuest: guest,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

/// A guest's session. [claim] is what the server answers a conversion with:
/// a claim whose emailed code finishes it, or none on a server that cannot
/// send email, where the guest is a full account at once. A v1.0.5 server
/// ([keepsGuest]) also answers no claim, but mails a code and keeps the
/// account a guest until it is entered. [convertError] is the server
/// refusing the conversion.
class GuestAuth extends FakeAuthService {
  GuestAuth(
      {this.claim = 'claim-1', this.keepsGuest = false, this.convertError})
      : super(currentUser: guestUser());

  final String? claim;
  final bool keepsGuest;
  final Exception? convertError;
  User me = guestUser();
  String? resentEmail;
  String? resentClaim;

  /// How many conversions reached the server.
  int converts = 0;

  @override
  User? get cachedMe => me;

  @override
  Future<User> getMe() async => me;

  @override
  Future<TokenPair> convertGuest(
    ConvertGuestRequest request, {
    bool rememberMe = true,
  }) async {
    converts++;
    if (convertError != null) throw convertError!;
    if (claim == null) {
      me = guestUser(email: request.email, guest: keepsGuest);
    }
    return TokenPair(
      accessToken: 'access',
      refreshToken: 'refresh',
      user: me,
      claim: claim,
    );
  }

  @override
  Future<void> resendEmailVerification(String email, {String? claim}) async {
    resentEmail = email;
    resentClaim = claim;
  }
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> tapText(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await settle(tester);
}

/// The You page of [auth]'s guest, in [locale], on a server that offers
/// email sign-up, and Google too when [google].
Future<void> pumpGuestAccount(
  WidgetTester tester,
  GuestAuth auth, {
  Locale locale = const Locale('en'),
  bool google = false,
  List<Group> Function()? households,
}) async {
  await tester.binding.setSurfaceSize(const Size(1200, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final db = AppDatabase(DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(db.close);
  final router = GoRouter(initialLocation: '/you', routes: [
    GoRoute(path: '/you', builder: (_, __) => const AccountScreen(), routes: [
      GoRoute(
        path: 'data',
        name: 'yourData',
        builder: (_, __) => const YourDataScreen(),
      ),
    ]),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authStateProvider.overrideWith((ref) => true),
      cachedGroupsProvider
          .overrideWith((ref) async => households?.call() ?? const []),
      appDatabaseProvider.overrideWithValue(db),
      authServiceProviderAsync.overrideWith((ref) async => auth),
      notificationServiceProviderAsync
          .overrideWith((ref) async => FakeNotificationService()),
      oauthProvidersProvider.overrideWith((ref) async => (
            google: google,
            apple: false,
            password: true,
            guest: true,
            passwordReset: true,
            signup: SignupMode.open,
          )),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  await settle(tester);
}

/// Opens the email upgrade sheet from the guest's "Save your account" line,
/// fills it in and sends it.
Future<void> upgradeWithEmail(
  WidgetTester tester,
  String email, {
  Locale locale = const Locale('en'),
  String password = 'Password123!',
}) async {
  final l10n = lookupAppLocalizations(locale);
  await tapText(tester, l10n.accountGuestSaveRow);
  await tapText(tester, l10n.accountCreateFullAccount);
  await fillUpgradeSheet(tester, email, locale: locale, password: password);
}

/// Fills in the open email upgrade sheet and sends it.
Future<void> fillUpgradeSheet(
  WidgetTester tester,
  String email, {
  Locale locale = const Locale('en'),
  String password = 'Password123!',
}) async {
  final l10n = lookupAppLocalizations(locale);
  Finder field(String label) => find.descendant(
      of: find.byWidgetPredicate((w) => w is AppInput && w.label == label),
      matching: find.byType(TextField));
  await tester.enterText(field(l10n.accountYourName), 'Sam Otter');
  await tester.enterText(field(l10n.accountEmail), email);
  await tester.enterText(field(l10n.accountPassword), password);
  // Typing done, as a person closes the keyboard before tapping the button.
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  await tapText(tester, l10n.accountCreateAccount);
}
