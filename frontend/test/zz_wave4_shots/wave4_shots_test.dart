import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/attachment_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/moments/ink.dart';
import 'package:mitlist/moments/line_ink.dart';
import 'package:mitlist/moments/pieces/ink_check.dart';
import 'package:mitlist/moments/pieces/ink_strike_text.dart';
import 'package:mitlist/moments/re_ink_host.dart';
import 'package:mitlist/providers/attachment_provider.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart'
    show connectivityServiceProvider;
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/providers/ripple_provider.dart';
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/router.dart' show currentGroupIdProvider;
import 'package:mitlist/screens/you/household_settings_screen.dart';
import 'package:mitlist/services/attachment_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/spacing.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/utils/ripples.dart';
import 'package:mitlist/utils/thread_ledger.dart';
import 'package:mitlist/widgets/member_badge.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/money/expense_moments_test.dart'
    show Money, owing, me, jonas, groupId;
import '../sheets/household_seniority_settings_test.dart'
    show FakeGroups, features, roster;
import '../support/fakes.dart' show FakeConnectivityService;

/// Plan 072 wave 4 (the household): someone new drawn into the roster,
/// "That was me" re-inking a guest's ticks, someone who left kept faded,
/// and a balance that reached zero while Money was closed. Mid-moment and
/// settled, at 360 wide in en light, en dark and de light. Runs only with
/// `WAVE4_SHOTS=<dir>`.
final _out = Platform.environment['WAVE4_SHOTS'];

const _hid = '11111111-1111-1111-1111-111111111111';
const _mira = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const _sam = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
const _otter = 'cccccccc-cccc-cccc-cccc-cccccccccccc';
const _kim = 'dddddddd-dddd-dddd-dddd-dddddddddddd';

Future<void> _loadFonts() async {
  for (final (family, asset) in [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('JetBrains Mono', 'assets/fonts/JetBrainsMono.ttf'),
    ('Noto Emoji Items', 'assets/fonts/NotoEmoji-ItemIcons.ttf'),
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

/// A shopping list's ticked lines as the list draws them after a merge:
/// the server has rewritten the guest's ticks to Sam (they re-ink from the
/// guest's colour), Mira's, and Kim's, who moved out (faded).
class _Ticks extends StatelessWidget {
  const _Ticks({required this.lang});
  final String lang;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const roster = [_mira, _sam, _otter, _kim];
    final rows = lang == 'de'
        ? const [
            ('Hafermilch', _sam),
            ('Brot', _sam),
            ('Äpfel', _mira),
            ('Spülmittel', _kim),
            ('Kaffee', _sam),
          ]
        : const [
            ('Oat milk', _sam),
            ('Bread', _sam),
            ('Apples', _mira),
            ('Dish soap', _kim),
            ('Coffee', _sam),
          ];
    return Scaffold(
      appBar: AppBar(title: Text(lang == 'de' ? 'Einkauf' : 'Groceries')),
      body: ListView(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        children: [
          for (final (name, by) in rows)
            Builder(builder: (context) {
              final line = LineInk.of(
                makerId: by,
                meId: _mira,
                roster: roster,
                theme: theme,
                former: const {_kim},
              );
              final hand = InkHand.of(by);
              return SizedBox(
                height: 52,
                child: Row(children: [
                  InkCheck(
                      value: true, hand: hand, ink: line.ink, animate: false),
                  const SizedBox(width: MitlistSpacing.sm),
                  Expanded(
                    child: InkStrikeText(
                      text: name,
                      struck: true,
                      style: theme.textTheme.bodyLarge,
                      hand: hand,
                      ink: line.ink,
                      animate: false,
                    ),
                  ),
                  MemberBadge(
                    userId: by,
                    initials: switch (by) {
                      _sam => 'S',
                      _mira => 'M',
                      _ => 'K',
                    },
                    roster: roster,
                    faded: by == _kim,
                  ),
                ]),
              );
            }),
        ],
      ),
    );
  }
}

void main() {
  final key = GlobalKey();

  Future<void> shoot(WidgetTester tester, String name) async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(_out!).createSync(recursive: true);
      File('$_out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360 * 2, 800 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (arguments, events) {}),
    );
  }

  Future<void> frames(WidgetTester tester, int n, [int ms = 100]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(Duration(milliseconds: ms));
    }
  }

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  Map<String, Object> ledger(String user) => {
        RippleLedger.prefKey(user, _hid):
            RippleLedger(since: DateTime.utc(2026, 1, 1)).encode(),
      };

  for (final (lang, dark) in const [
    ('en', false),
    ('en', true),
    ('de', false)
  ]) {
    final mode = dark ? ThemeMode.dark : ThemeMode.light;
    final tag = '$lang-${dark ? 'dark' : 'light'}';
    final locale = Locale(lang);

    MaterialApp material(Widget home) => MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: locale,
          themeMode: mode,
          theme: MitlistTheme.light,
          darkTheme: MitlistTheme.dark,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        );

    testWidgets('someone new in the roster $tag', (tester) async {
      await _loadFonts();
      phone(tester);
      SharedPreferences.setMockInitialValues(
          {'current_group_id': _hid, ...ledger(_mira)});
      final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
          closeStreamsSynchronously: true));
      addTearDown(db.close);
      final groups = FakeGroups(roster(_mira));
      final joined = Ripple(
        id: 'j1',
        kind: RippleKind.join,
        at: DateTime.now().subtract(const Duration(hours: 3)),
        actorId: _sam,
        personId: _sam,
        personName: 'Sam',
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          groupServiceProviderAsync.overrideWith((ref) async => groups),
          groupRepositoryProvider.overrideWith(
              (ref) async => GroupRepository(db: db, groups: groups)),
          cachedGroupsProvider.overrideWith((ref) async => [
                Group(
                  id: _hid,
                  name: 'Linden Street',
                  memberCount: 3,
                  createdAt: DateTime.utc(2025, 3, 4),
                  updatedAt: DateTime.utc(2025, 3, 4),
                ),
              ]),
          attachmentServiceProviderAsync
              .overrideWith((ref) async => _Storage()),
          currentUserIdProvider.overrideWith((ref) async => _mira),
          authStateProvider.overrideWith((ref) => true),
          connectivityServiceProvider
              .overrideWithValue(FakeConnectivityService()),
          serverFeaturesProvider.overrideWith((ref) async => features()),
          householdRipplesProvider.overrideWith((ref, id) async => [joined]),
        ],
        child: RepaintBoundary(
          key: key,
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            locale: locale,
            themeMode: mode,
            theme: MitlistTheme.light,
            darkTheme: MitlistTheme.dark,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: GoRouter(initialLocation: '/h', routes: [
              GoRoute(
                path: '/h',
                builder: (_, __) =>
                    const HouseholdSettingsScreen(groupId: _hid),
              ),
            ]),
          ),
        ),
      ));
      final container = ProviderScope.containerOf(
          tester.element(find.byType(HouseholdSettingsScreen)));
      await container.read(currentGroupIdProvider.notifier).ensureLoaded();
      // The page loads its members off the fake clock.
      for (var i = 0;
          i < 100 && find.text('Sam Rivera').evaluate().isEmpty;
          i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await frames(tester, 6, 50);
      await shoot(tester, 'roster-join-mid-$tag');
      await frames(tester, 30);
      await shoot(tester, 'roster-join-settled-$tag');
      await done(tester);
    }, skip: _out == null);

    testWidgets('that was me: the guest ticks re-ink $tag', (tester) async {
      await _loadFonts();
      phone(tester);
      SharedPreferences.setMockInitialValues(ledger(_mira));
      final merge = Ripple(
        id: 'hc:1',
        kind: RippleKind.merge,
        at: DateTime.now().subtract(const Duration(hours: 1)),
        actorId: _sam,
        personId: _sam,
        otherId: _otter,
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserIdProvider.overrideWith((ref) async => _mira),
          householdRipplesProvider.overrideWith((ref, id) async => [merge]),
          boardMembersProvider.overrideWith((ref, id) async => [
                for (final id in const [_mira, _sam, _otter, _kim])
                  GroupMemberProfile(
                    userId: id,
                    displayName: id,
                    role: 'member',
                    leftAt: id == _kim || id == _otter
                        ? DateTime.utc(2026, 12, 1)
                        : null,
                  ),
              ]),
        ],
        child: RepaintBoundary(
          key: key,
          child: material(ReInkHost(
            groupId: _hid,
            feature: RippleFeature.lists,
            child: _Ticks(lang: lang),
          )),
        ),
      ));
      await frames(tester, 3, 50);
      await shoot(tester, 'reink-before-$tag');
      await frames(tester, 6, 100);
      await shoot(tester, 'reink-mid-$tag');
      await frames(tester, 30);
      await shoot(tester, 'reink-settled-$tag');
      await done(tester);
    }, skip: _out == null);

    testWidgets('even while Money was closed $tag', (tester) async {
      await _loadFonts();
      phone(tester);
      final money = Money();
      await money.pump(tester,
          summary: owing(0),
          mode: mode,
          locale: locale,
          size: const Size(360, 800),
          settleFrames: 3,
          wrap: (child) => RepaintBoundary(key: key, child: child),
          prefs: {BalanceSeen.prefKey(me, groupId): '-2000|$jonas'});
      await frames(tester, 3, 100);
      await shoot(tester, 'even-mid-$tag');
      await frames(tester, 30);
      await shoot(tester, 'even-settled-$tag');
      await done(tester);
    }, skip: _out == null);
  }
}
