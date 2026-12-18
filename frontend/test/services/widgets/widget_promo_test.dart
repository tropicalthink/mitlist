import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/widgets/widget_bridge.dart';
import 'package:mitlist/services/widgets/widget_promo.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WidgetPromoDecision', () {
    final now = DateTime(2026, 11, 22, 9);

    bool decide({
      DateTime? lastShownAt,
      List<String>? installed = const [],
      bool supported = true,
      int visits = 3,
      DateTime? at,
    }) =>
        WidgetPromoDecision.shouldShow(
          now: at ?? now,
          lastShownAt: lastShownAt,
          installedKinds: installed,
          supported: supported,
          listVisitsThisWeek: visits,
        );

    test('shows the first time on the third list visit of the week', () {
      expect(decide(), isTrue);
      expect(decide(visits: 5), isTrue);
    });

    test('never before the third list visit of the week', () {
      expect(decide(visits: 0), isFalse);
      expect(decide(visits: 2), isFalse);
      expect(
        decide(
          visits: 2,
          lastShownAt: now.subtract(const Duration(days: 100)),
        ),
        isFalse,
      );
    });

    test('not again after 41 days', () {
      expect(
        decide(lastShownAt: now.subtract(const Duration(days: 41))),
        isFalse,
      );
      expect(
        decide(
          lastShownAt: now.subtract(
            const Duration(days: 42) - const Duration(minutes: 1),
          ),
        ),
        isFalse,
      );
    });

    test('again after 42 days while no widget is installed', () {
      expect(
        decide(lastShownAt: now.subtract(const Duration(days: 42))),
        isTrue,
      );
      expect(
        decide(lastShownAt: now.subtract(const Duration(days: 200))),
        isTrue,
      );
    });

    test('never when a widget is installed', () {
      expect(decide(installed: const ['chores']), isFalse);
      expect(
        decide(
          installed: const ['shopping_list', 'shopping_list'],
          lastShownAt: now.subtract(const Duration(days: 90)),
        ),
        isFalse,
      );
    });

    test('unknown installed state: first showing only', () {
      expect(decide(installed: null), isTrue);
      expect(
        decide(
          installed: null,
          lastShownAt: now.subtract(const Duration(days: 90)),
        ),
        isFalse,
      );
    });

    test('never on a platform without widgets', () {
      expect(decide(supported: false), isFalse);
      expect(
        decide(
          supported: false,
          lastShownAt: now.subtract(const Duration(days: 90)),
        ),
        isFalse,
      );
    });
  });

  group('ListVisitLog', () {
    final now = DateTime(2026, 12, 18, 18);

    test('adds a visit and keeps them oldest first', () {
      final visits = ListVisitLog.record(
        [now.subtract(const Duration(days: 1))],
        now,
      );
      expect(visits, [now.subtract(const Duration(days: 1)), now]);
    });

    test('the third separate visit within a week reaches the count', () {
      var visits = <DateTime>[];
      for (final daysAgo in [6, 3, 0]) {
        visits = ListVisitLog.record(
          visits,
          now.subtract(Duration(days: daysAgo)),
        );
      }
      expect(visits, hasLength(ListVisitLog.needed));
    });

    test('drops visits older than a week', () {
      final visits = ListVisitLog.record([
        now.subtract(const Duration(days: 8)),
        now.subtract(const Duration(days: 7)),
        now.subtract(const Duration(days: 6, hours: 23)),
      ], now);
      expect(visits, [now.subtract(const Duration(days: 6, hours: 23)), now]);
    });

    test('opening a list again within half an hour is the same visit', () {
      var visits = ListVisitLog.record(const [], now);
      visits = ListVisitLog.record(
        visits,
        now.add(const Duration(minutes: 5)),
      );
      visits = ListVisitLog.record(
        visits,
        now.add(const Duration(minutes: 29)),
      );
      expect(visits, [now]);
      visits = ListVisitLog.record(
        visits,
        now.add(const Duration(minutes: 30)),
      );
      expect(visits, hasLength(2));
    });

    test('a clock moved back leaves no visit in the future', () {
      final visits = ListVisitLog.record(
        [now.add(const Duration(days: 2))],
        now,
      );
      expect(visits, [now]);
    });
  });

  group('ListVisitStore', () {
    test('keeps the week of visits in prefs', () async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime(2026, 12, 18, 9);
      await ListVisitStore.noteVisit(now.subtract(const Duration(days: 9)));
      await ListVisitStore.noteVisit(now.subtract(const Duration(days: 2)));
      final visits = await ListVisitStore.noteVisit(now);
      expect(visits, [now.subtract(const Duration(days: 2)), now]);
      expect(await ListVisitStore.load(), visits);
    });
  });

  group('WidgetPromoStore', () {
    test('round-trips the last showing', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await WidgetPromoStore.lastShownAt(), isNull);
      final at = DateTime(2026, 11, 1, 8, 30);
      await WidgetPromoStore.markShown(at);
      expect(await WidgetPromoStore.lastShownAt(), at);
    });
  });

  group('WidgetBridge discovery methods', () {
    const channel = MethodChannel('test/widgets');
    final calls = <MethodCall>[];

    void handle(Future<Object?>? Function(MethodCall call) handler) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) {
        calls.add(call);
        return handler(call);
      });
    }

    setUp(calls.clear);
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('installedWidgets returns the kinds and keeps duplicates', () async {
      handle((call) async => ['shopping_list', 'chores', 'shopping_list', 7]);
      final bridge = WidgetBridge(channel: channel, isSupported: true);
      expect(
        await bridge.installedWidgets(),
        ['shopping_list', 'chores', 'shopping_list'],
      );
      expect(calls.single.method, 'installedWidgets');
    });

    test('a missing native method reads as unknown and false', () async {
      // No handler: MissingPluginException.
      final bridge = WidgetBridge(channel: channel, isSupported: true);
      expect(await bridge.installedWidgets(), isNull);
      expect(await bridge.isPinWidgetSupported(), isFalse);
      expect(await bridge.pinWidget('chores'), isFalse);
    });

    test('a native failure reads as unknown', () async {
      handle((call) async => throw PlatformException(code: 'boom'));
      final bridge = WidgetBridge(channel: channel, isSupported: true);
      expect(await bridge.installedWidgets(), isNull);
    });

    test('pinWidget sends the kind', () async {
      handle((call) async => true);
      final bridge = WidgetBridge(channel: channel, isSupported: true);
      expect(await bridge.isPinWidgetSupported(), isTrue);
      expect(await bridge.pinWidget('shopping_list'), isTrue);
      expect(calls.last.method, 'pinWidget');
      expect(calls.last.arguments, {'kind': 'shopping_list'});
    });

    test('unsupported platforms never call native code', () async {
      handle((call) async => ['chores']);
      final bridge = WidgetBridge(channel: channel, isSupported: false);
      expect(await bridge.installedWidgets(), isNull);
      expect(await bridge.pinWidget('chores'), isFalse);
      expect(calls, isEmpty);
    });
  });
}
