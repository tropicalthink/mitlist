import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/activity_models.dart';
import 'package:mitlist/theme/member_colors.dart';
import 'package:mitlist/widgets/hub/activity_wall.dart';
import 'package:mitlist/widgets/member_badge.dart';

ActivityLogModel _row(String id, String userId, String userName,
        {String action = 'chore_completed', String? title, String? context}) =>
    ActivityLogModel(
      id: id,
      groupId: 'g1',
      userId: userId,
      userName: userName,
      action: action,
      entityType: action == 'member_joined' ? 'group' : 'chore',
      entityId: 'e-$id',
      title: title ?? 'Take out the bins',
      context: context,
      createdAt: DateTime.now(),
    );

Future<void> _pump(WidgetTester tester, List<ActivityLogModel> rows,
    {String? me,
    List<String> roster = const [],
    VoidCallback? onSeeAll}) async {
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: ActivityWall(
        activityError: false,
        activities: rows,
        currentUserId: me,
        names: {for (final id in roster) id: id},
        onSeeAll: onSeeAll,
      ),
    ),
  ));
}

void main() {
  testWidgets('people coming and going: who left, and who is back',
      (tester) async {
    await _pump(tester, [
      _row('a1', 'u2', 'Sam Rivera', action: 'member_left', title: 'Sam'),
      _row('a2', 'u3', 'Alex Chen',
          action: 'member_joined', title: 'Alex', context: 'rejoined'),
      _row('a3', 'u4', 'Kim Lee', action: 'member_joined', title: 'Kim'),
    ]);

    expect(find.text('Left the household'), findsOneWidget);
    expect(find.text('Back in the household'), findsOneWidget);
    expect(find.text('Joined the household'), findsOneWidget);
  });

  testWidgets('an activity row says when it happened once', (tester) async {
    await _pump(tester, [_row('a1', 'u2', 'Sam Rivera')]);

    expect(find.text('Sam Rivera'), findsOneWidget);
    expect(find.textContaining('today'), findsOneWidget);
  });

  testWidgets('the reader joining reads "You", not their own name',
      (tester) async {
    await _pump(
      tester,
      [_row('a1', 'me', 'Jo Novak', action: 'member_joined', title: 'Jo')],
      me: 'me',
    );

    expect(find.text('You'), findsOneWidget);
    expect(find.text('Joined the household'), findsOneWidget);
    expect(find.textContaining('Jo'), findsOneWidget);
  });

  testWidgets('each person wears the colour they have on Money and Calendar',
      (tester) async {
    const roster = ['me', 'u2', 'u3'];
    await _pump(
      tester,
      [
        _row('a1', 'u2', 'Sam Rivera'),
        _row('a2', 'u3', 'Alex Chen'),
        _row('a3', 'u2', 'Sam Rivera'),
      ],
      me: 'me',
      roster: roster,
    );

    Color colourOf(int row) {
      final badge = find.byType(MemberBadge).at(row);
      final box = tester.widget<DecoratedBox>(find
          .descendant(of: badge, matching: find.byType(DecoratedBox))
          .first);
      return (box.decoration as BoxDecoration).color!;
    }

    expect(find.byType(MemberBadge), findsNWidgets(3));
    expect(colourOf(0),
        MemberColors.of('u2', Brightness.light, roster).background);
    expect(colourOf(1),
        MemberColors.of('u3', Brightness.light, roster).background);
    expect(colourOf(0), colourOf(2));
    expect(colourOf(0), isNot(colourOf(1)));
  });

  testWidgets('"See all" opens the whole feed; Home shows five lines',
      (tester) async {
    var opened = 0;
    await _pump(
      tester,
      [
        for (var i = 0; i < 8; i++)
          _row('a$i', 'u2', 'Sam Rivera', title: 'Chore $i'),
      ],
      onSeeAll: () => opened++,
    );

    expect(find.textContaining('Completed Chore'), findsNWidgets(5));
    await tester.tap(find.text('See all'));
    expect(opened, 1);
  });

  testWidgets('what one person did in a row names them once', (tester) async {
    await _pump(tester, [
      _row('a1', 'u2', 'Sam Rivera', title: 'Bins'),
      _row('a2', 'u2', 'Sam Rivera', title: 'Dishes'),
      _row('a3', 'u3', 'Alex Chen', title: 'Floor'),
      _row('a4', 'u2', 'Sam Rivera', title: 'Windows'),
    ]);

    expect(find.byType(MemberBadge), findsNWidgets(3));
    expect(find.text('Sam Rivera'), findsNWidgets(2));
    expect(find.text('Alex Chen'), findsOneWidget);
    expect(find.text('Completed Dishes'), findsOneWidget);
  });
}
