import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/list_provider.dart' show sseServiceProvider;
import 'package:mitlist/providers/presence_provider.dart'
    show boardMembersProvider;
import 'package:mitlist/providers/shopping_presence_provider.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/list/shopping_now_line.dart';
import 'package:mitlist/widgets/member_badge.dart';

const _gid = '11111111-1111-1111-1111-111111111111';
const _list = '22222222-2222-2222-2222-222222222222';
const _other = '33333333-3333-3333-3333-333333333333';

class _FakeSse extends SseService {
  final _ctrl = StreamController<SseEvent>.broadcast();
  @override
  Future<void> connect(String groupId) async {}
  @override
  Stream<SseEvent> get events => _ctrl.stream;
  void shoppers(List<Map<String, Object>> shoppers, {String group = _gid}) =>
      _ctrl.add(SseEvent(
        type: 'presence:shopping',
        groupId: group,
        payload: {'shoppers': shoppers},
      ));
  @override
  void dispose() => _ctrl.close();
}

Map<String, Object> _trip(String userId,
        {List<String> lists = const [_list], int staleIn = 900}) =>
    {'user_id': userId, 'list_ids': lists, 'stale_in': staleIn};

const _roster = [
  GroupMemberProfile(userId: 'me', displayName: 'Robin Vos', role: 'admin'),
  GroupMemberProfile(userId: 'sam', displayName: 'Sam Berg', role: 'member'),
  GroupMemberProfile(userId: 'kim', displayName: 'Kim Lee', role: 'member'),
];

Future<(_FakeSse, void Function(Duration))> _pump(
  WidgetTester tester, {
  Locale locale = const Locale('en'),
  double width = 390,
  bool dark = false,
  bool compact = false,
  List<GroupMemberProfile> roster = _roster,
}) async {
  tester.view.physicalSize = Size(width * 3, 300 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final sse = _FakeSse();
  var now = DateTime.utc(2026, 12, 11, 18);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      sseServiceProvider.overrideWithValue(sse),
      shoppingClockProvider.overrideWithValue(() => now),
      currentUserIdProvider.overrideWith((ref) async => 'me'),
      boardMembersProvider.overrideWith((ref, id) async => roster),
    ],
    child: MaterialApp(
      theme: MitlistTheme.light,
      darkTheme: MitlistTheme.dark,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Column(children: [
          ShoppingNowLine(groupId: _gid, listId: _list, compact: compact),
        ]),
      ),
    ),
  ));
  await tester.pump();
  return (sse, (Duration d) => now = now.add(d));
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('a housemate shopping the list shows one quiet line',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final (sse, _) = await _pump(tester);
    expect(find.byKey(const ValueKey('shopping-now')), findsNothing);

    sse.shoppers([_trip('sam')]);
    await _settle(tester);

    expect(find.text('Sam is shopping now'), findsOneWidget);
    final badge = tester.widget<MemberBadge>(find.byType(MemberBadge));
    expect(badge.userId, 'sam');
    expect(badge.initials, 'SB');
    // A screen reader reads the words; the badge is decoration.
    expect(find.bySemanticsLabel('Sam is shopping now'), findsOneWidget);
    expect(find.bySemanticsLabel('SB'), findsNothing);
    semantics.dispose();
  });

  testWidgets('not for the reader, another list or a stranger', (tester) async {
    final (sse, _) = await _pump(tester);
    sse.shoppers([
      _trip('me'),
      _trip('kim', lists: [_other]),
      _trip('gone'),
    ]);
    await _settle(tester);
    expect(find.byKey(const ValueKey('shopping-now')), findsNothing);

    sse.shoppers([_trip('sam')], group: 'another-household');
    await _settle(tester);
    expect(find.byKey(const ValueKey('shopping-now')), findsNothing);
  });

  testWidgets('it goes when the trip ends, or goes stale', (tester) async {
    final (sse, advance) = await _pump(tester);
    sse.shoppers([_trip('sam')]);
    await _settle(tester);
    sse.shoppers([]);
    await _settle(tester);
    expect(find.byKey(const ValueKey('shopping-now')), findsNothing);

    sse.shoppers([_trip('sam', staleIn: 60)]);
    await _settle(tester);
    expect(find.text('Sam is shopping now'), findsOneWidget);
    advance(const Duration(seconds: 61));
    await tester.pump(const Duration(seconds: 61));
    await _settle(tester);
    expect(find.byKey(const ValueKey('shopping-now')), findsNothing);
  });

  testWidgets('two at once, in German on a small phone, light and dark',
      (tester) async {
    for (final dark in [false, true]) {
      final (sse, _) = await _pump(tester,
          locale: const Locale('de'), width: 360, dark: dark);
      sse.shoppers([_trip('sam'), _trip('kim')]);
      await _settle(tester);
      expect(find.text('Sam und 1 weitere Person kaufen gerade ein'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the list card says it too', (tester) async {
    final (sse, _) = await _pump(tester, compact: true);
    sse.shoppers([_trip('kim')]);
    await _settle(tester);
    expect(find.text('Kim is shopping now'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a big household: one line, one badge, former members unnamed',
      (tester) async {
    final roster = [
      const GroupMemberProfile(
          userId: 'me', displayName: 'Robin Vos', role: 'admin'),
      for (var i = 1; i < 45; i++)
        GroupMemberProfile(
            userId: 'm$i', displayName: 'Person $i Example', role: 'member'),
    ];
    final (sse, _) = await _pump(tester,
        locale: const Locale('de'), width: 360, roster: roster);
    // Twelve housemates on the list, one who has since left the household.
    sse.shoppers([
      for (var i = 1; i <= 12; i++) _trip('m$i'),
      _trip('gone'),
    ]);
    await _settle(tester);
    expect(find.textContaining('und 11 weitere kaufen gerade ein'),
        findsOneWidget);
    expect(find.byType(MemberBadge), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
