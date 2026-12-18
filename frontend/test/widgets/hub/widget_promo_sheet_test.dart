import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/home_widgets_provider.dart';
import 'package:mitlist/providers/widget_discovery_provider.dart';
import 'package:mitlist/services/prompt_budget.dart';
import 'package:mitlist/services/widgets/widget_promo.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/hub/widget_promo_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/widgets/fake_widget_bridge.dart';

const _primary = ValueKey('widgetPromo-add');
const _notNow = ValueKey('widgetPromo-notNow');
const _headline = 'Your shopping list, on your home screen';

/// List screen stand-in: one button opens the sheet directly, one notes a
/// list visit and runs the gate.
Future<void> _pumpHome(
  WidgetTester tester, {
  required FakeWidgetBridge bridge,
  required TargetPlatform platform,
  DateTime Function()? clock,
}) async {
  await tester.binding.setSurfaceSize(const Size(800, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (context, state) => Scaffold(
          body: Consumer(
            builder: (context, ref, _) => Column(
              children: [
                TextButton(
                  onPressed: () => showWidgetPromoSheet(context, ref),
                  child: const Text('open'),
                ),
                TextButton(
                  onPressed: () =>
                      noteListVisitAndMaybeOfferWidgets(context, ref),
                  child: const Text('offer'),
                ),
              ],
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/you',
        builder: (context, state) => const Text('you'),
        routes: [
          GoRoute(
            path: 'widgets',
            name: 'widgets',
            builder: (context, state) =>
                const Scaffold(body: Text('widgets page')),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        widgetBridgeProvider.overrideWithValue(bridge),
        homeWidgetPlatformProvider.overrideWithValue(platform),
        authStateProvider.overrideWith((ref) => true),
        cachedGroupsProvider.overrideWith((ref) async => const []),
        if (clock != null) widgetPromoClockProvider.overrideWithValue(clock),
      ],
      child: MaterialApp.router(
        theme: MitlistTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  expect(find.text(_headline), findsOneWidget);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('primary button', () {
    testWidgets('Android: pins the shopping list widget in one tap',
        (tester) async {
      final bridge = FakeWidgetBridge()..pinSupported = true;
      await _pumpHome(tester, bridge: bridge, platform: TargetPlatform.android);
      await _open(tester);
      expect(find.text('Add to home screen'), findsOneWidget);

      await tester.tap(find.byKey(_primary));
      await tester.pumpAndSettle();
      expect(bridge.pinRequests, ['shopping_list']);
      expect(find.text(_headline), findsNothing);
      expect(find.text('widgets page'), findsNothing);
    });

    testWidgets('Android: a refused pin opens the Widgets page',
        (tester) async {
      final bridge = FakeWidgetBridge()
        ..pinSupported = true
        ..pinShown = false;
      await _pumpHome(tester, bridge: bridge, platform: TargetPlatform.android);
      await _open(tester);

      await tester.tap(find.byKey(_primary));
      await tester.pumpAndSettle();
      expect(bridge.pinRequests, ['shopping_list']);
      expect(find.text('widgets page'), findsOneWidget);
    });

    testWidgets('Android without pinning: opens the Widgets page',
        (tester) async {
      final bridge = FakeWidgetBridge()..pinSupported = false;
      await _pumpHome(tester, bridge: bridge, platform: TargetPlatform.android);
      await _open(tester);
      expect(find.text('Show me how'), findsOneWidget);

      await tester.tap(find.byKey(_primary));
      await tester.pumpAndSettle();
      expect(bridge.pinRequests, isEmpty);
      expect(find.text('widgets page'), findsOneWidget);
    });

    testWidgets('iOS: opens the Widgets page', (tester) async {
      final bridge = FakeWidgetBridge()..pinSupported = true;
      await _pumpHome(tester, bridge: bridge, platform: TargetPlatform.iOS);
      await _open(tester);
      expect(find.text('Show me how'), findsOneWidget);

      await tester.tap(find.byKey(_primary));
      await tester.pumpAndSettle();
      expect(bridge.pinRequests, isEmpty);
      expect(find.text('widgets page'), findsOneWidget);
    });
  });

  testWidgets('"Not now" closes the sheet and does nothing else',
      (tester) async {
    final bridge = FakeWidgetBridge()..pinSupported = true;
    await _pumpHome(tester, bridge: bridge, platform: TargetPlatform.android);
    await _open(tester);

    await tester.tap(find.byKey(_notNow));
    await tester.pumpAndSettle();
    expect(find.text(_headline), findsNothing);
    expect(bridge.pinRequests, isEmpty);
    expect(find.text('widgets page'), findsNothing);
  });

  /// Two earlier list visits this week, so the next one is the third.
  Map<String, Object> twoVisitsBefore(DateTime now) => {
        ListVisitStore.key: [
          for (final d in [3, 1])
            '${now.subtract(Duration(days: d)).millisecondsSinceEpoch}',
        ],
      };

  group('gate', () {
    testWidgets('the third list visit of the week shows it and records when',
        (tester) async {
      var now = DateTime(2026, 11, 20, 9);
      final bridge = FakeWidgetBridge()..installed = const [];
      await _pumpHome(
        tester,
        bridge: bridge,
        platform: TargetPlatform.android,
        clock: () => now,
      );

      await tester.tap(find.text('offer'));
      await tester.pumpAndSettle();
      // Back on the list a minute later: the same visit.
      now = now.add(const Duration(minutes: 1));
      await tester.tap(find.text('offer'));
      await tester.pumpAndSettle();
      now = DateTime(2026, 11, 21, 18);
      await tester.tap(find.text('offer'));
      await tester.pumpAndSettle();
      expect(find.text(_headline), findsNothing);
      expect(await WidgetPromoStore.lastShownAt(), isNull);

      now = DateTime(2026, 11, 22, 9);
      await tester.tap(find.text('offer'));
      await tester.pumpAndSettle();
      expect(find.text(_headline), findsOneWidget);
      expect(await WidgetPromoStore.lastShownAt(), now);
    });

    testWidgets('visits older than a week do not count', (tester) async {
      final now = DateTime(2026, 11, 22, 9);
      SharedPreferences.setMockInitialValues({
        ListVisitStore.key: [
          for (final d in [9, 8])
            '${now.subtract(Duration(days: d)).millisecondsSinceEpoch}',
        ],
      });
      final bridge = FakeWidgetBridge()..installed = const [];
      await _pumpHome(
        tester,
        bridge: bridge,
        platform: TargetPlatform.android,
        clock: () => now,
      );

      await tester.tap(find.text('offer'));
      await tester.pumpAndSettle();
      expect(find.text(_headline), findsNothing);
    });

    testWidgets('not while the keyboard is up; the next visit offers it',
        (tester) async {
      var now = DateTime(2026, 11, 22, 9);
      SharedPreferences.setMockInitialValues(twoVisitsBefore(now));
      final bridge = FakeWidgetBridge()..installed = const [];
      await _pumpHome(
        tester,
        bridge: bridge,
        platform: TargetPlatform.android,
        clock: () => now,
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();

      await tester.tap(find.text('offer'));
      await tester.pumpAndSettle();
      expect(find.text(_headline), findsNothing);
      expect(await WidgetPromoStore.lastShownAt(), isNull);

      tester.view.resetViewInsets();
      now = now.add(const Duration(hours: 5));
      await tester.pump();
      await tester.tap(find.text('offer'));
      await tester.pumpAndSettle();
      expect(find.text(_headline), findsOneWidget);
    });

    testWidgets('not in the session someone signed up or set up a household',
        (tester) async {
      final now = DateTime(2026, 11, 22, 9);
      SharedPreferences.setMockInitialValues(twoVisitsBefore(now));
      final bridge = FakeWidgetBridge()..installed = const [];
      await _pumpHome(
        tester,
        bridge: bridge,
        platform: TargetPlatform.android,
        clock: () => now,
      );
      ProviderScope.containerOf(tester.element(find.text('offer')))
          .read(promptBudgetProvider)
          .markFirstRun();

      await tester.tap(find.text('offer'));
      await tester.pumpAndSettle();
      expect(find.text(_headline), findsNothing);
      expect(await WidgetPromoStore.lastShownAt(), isNull);
      // The visit still counts.
      expect(await ListVisitStore.load(), hasLength(3));
    });

    testWidgets('not when another offer already showed this session',
        (tester) async {
      final now = DateTime(2026, 11, 22, 9);
      SharedPreferences.setMockInitialValues(twoVisitsBefore(now));
      final bridge = FakeWidgetBridge()..installed = const [];
      await _pumpHome(
        tester,
        bridge: bridge,
        platform: TargetPlatform.android,
        clock: () => now,
      );
      ProviderScope.containerOf(tester.element(find.text('offer')))
          .read(promptBudgetProvider)
          .tryClaim(AppPrompt.pushPermission);

      await tester.tap(find.text('offer'));
      await tester.pumpAndSettle();
      expect(find.text(_headline), findsNothing);
    });

    testWidgets('not again within six weeks, again after with none installed',
        (tester) async {
      final shown = DateTime(2026, 10, 1, 9);
      var now = shown.add(const Duration(days: 41));
      SharedPreferences.setMockInitialValues({
        WidgetPromoStore.key: shown.millisecondsSinceEpoch,
        ...twoVisitsBefore(now),
      });
      final bridge = FakeWidgetBridge()..installed = const [];
      await _pumpHome(
        tester,
        bridge: bridge,
        platform: TargetPlatform.android,
        clock: () => now,
      );

      await tester.tap(find.text('offer'));
      await tester.pumpAndSettle();
      expect(find.text(_headline), findsNothing);

      now = shown.add(const Duration(days: 42));
      await tester.tap(find.text('offer'));
      await tester.pumpAndSettle();
      expect(find.text(_headline), findsOneWidget);
    });

    testWidgets('never with a widget installed or an unknown state later',
        (tester) async {
      final shown = DateTime(2026, 1, 1);
      final now = DateTime(2026, 11, 22);
      SharedPreferences.setMockInitialValues({
        WidgetPromoStore.key: shown.millisecondsSinceEpoch,
        ...twoVisitsBefore(now),
      });
      final bridge = FakeWidgetBridge()..installed = null;
      await _pumpHome(
        tester,
        bridge: bridge,
        platform: TargetPlatform.android,
        clock: () => now,
      );

      await tester.tap(find.text('offer'));
      await tester.pumpAndSettle();
      expect(find.text(_headline), findsNothing);

      SharedPreferences.setMockInitialValues(twoVisitsBefore(now));
      bridge.installed = const ['shopping_list'];
      final container = ProviderScope.containerOf(
        tester.element(find.text('offer')),
      );
      container.invalidate(installedHomeWidgetsProvider);
      await tester.tap(find.text('offer'));
      await tester.pumpAndSettle();
      expect(find.text(_headline), findsNothing);
    });
  });
}
