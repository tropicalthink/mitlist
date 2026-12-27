import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/activity_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/activity_provider.dart';
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/screens/home/activity_feed_screen.dart';
import 'package:mitlist/services/activity_service.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/hub/activity_wall.dart';

ActivityLogModel _event(int i) => ActivityLogModel(
      id: 'e$i',
      groupId: 'g1',
      userId: 'u2',
      userName: 'Sam Rivera',
      action: 'chore_completed',
      entityType: 'chore',
      entityId: 'c$i',
      title: 'Chore $i',
      createdAt: DateTime.now().subtract(Duration(minutes: i)),
    );

/// Serves 45 lines, [activityFeedPageSize] at a time; the first ask for the
/// second page fails when [failOnce].
class _PagedActivity implements ActivityService {
  _PagedActivity({this.failOnce = false});

  bool failOnce;

  /// While set, an older page waits for it.
  Completer<void>? holdOlder;
  final asked = <String?>[];
  final all = [for (var i = 0; i < 45; i++) _event(i)];

  @override
  Future<ActivityPage> listActivityPage(String groupId,
      {int limit = 30, String? before}) async {
    asked.add(before);
    // The answer is as of now, however late it lands.
    final hold = before == null ? null : holdOlder;
    if (hold != null) {
      final start = int.parse(before!);
      final end = (start + limit).clamp(0, all.length);
      final page = ActivityPage(
        events: all.sublist(start, end),
        nextBefore: end < all.length ? '$end' : null,
      );
      await hold.future;
      return page;
    }
    if (before != null && failOnce) {
      failOnce = false;
      throw Exception('offline');
    }
    final start = before == null ? 0 : int.parse(before);
    final end = (start + limit).clamp(0, all.length);
    return ActivityPage(
      events: all.sublist(start, end),
      nextBefore: end < all.length ? '$end' : null,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

Future<void> _pump(WidgetTester tester, ActivityService service,
    {Locale locale = const Locale('en'), ThemeData? theme}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      activityServiceProviderAsync.overrideWith((ref) async => service),
      boardMembersProvider
          .overrideWith((ref, id) async => const <GroupMemberProfile>[]),
    ],
    child: MaterialApp(
      locale: locale,
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const ActivityFeedScreen(groupId: 'g1', currentUserId: 'me'),
    ),
  ));
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

Future<void> _scrollToEnd(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  testWidgets('the whole feed, page after page, each line once',
      (tester) async {
    final service = _PagedActivity();
    await _pump(tester, service);

    expect(find.text('Activity'), findsOneWidget);
    expect(find.byType(ActivityRow), findsWidgets);
    await _scrollToEnd(tester);

    expect(service.asked, [null, '30']);
    expect(find.textContaining('Chore 44'), findsOneWidget);
    expect(find.textContaining('Chore 0 '), findsNothing,
        reason: 'scrolled past the top');
  });

  testWidgets('a page asked for before a refresh leaves no gap after it',
      (tester) async {
    final service = _PagedActivity();
    await _pump(tester, service);
    final older = Completer<void>();
    service.holdOlder = older;
    // The end is reached: the next page is on its way, slowly.
    await _scrollToEnd(tester);
    expect(service.asked, [null, '30']);

    // Meanwhile five things happened, and the person pulls to refresh.
    service.all.insertAll(0, [for (var i = 100; i < 105; i++) _event(i)]);
    final refresh = tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh();
    await tester.pump();
    await refresh;
    service.holdOlder = null;
    older.complete();
    await tester.pump();
    await _scrollToEnd(tester);

    await tester.drag(find.byType(ListView), const Offset(0, 100000));
    await tester.pump(const Duration(milliseconds: 300));
    final shown = <String>{};
    for (var i = 0; i < 80; i++) {
      for (final row in tester.widgetList<ActivityRow>(
          find.byType(ActivityRow, skipOffstage: false))) {
        shown.add(row.line.event.id);
      }
      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect({for (final e in service.all) e.id}.difference(shown), isEmpty);
  });

  testWidgets('a page that fails offers a retry', (tester) async {
    final service = _PagedActivity(failOnce: true);
    await _pump(tester, service);
    await _scrollToEnd(tester);

    expect(find.text("Couldn't load more."), findsOneWidget);
    await tester.tap(find.text('Retry'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    await _scrollToEnd(tester);
    expect(find.textContaining('Chore 44'), findsOneWidget);
    expect(service.asked, [null, '30', '30']);
  });

  testWidgets('German at 360 wide, dark, does not overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester, _PagedActivity(),
        locale: const Locale('de'), theme: MitlistTheme.dark);

    expect(find.text('Aktivität'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
