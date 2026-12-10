import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/activity_models.dart';
import 'package:mitlist/widgets/hub/activity_wall.dart';

void main() {
  testWidgets('an activity row says when it happened once', (tester) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ActivityWall(
          activityError: false,
          activities: [
            ActivityLogModel(
              id: 'a1',
              groupId: 'g1',
              userId: 'u2',
              userName: 'Sam Rivera',
              action: 'chore_completed',
              entityType: 'chore',
              entityId: 'c1',
              title: 'Take out the bins',
              createdAt: DateTime.now(),
            ),
          ],
        ),
      ),
    ));

    expect(find.text('Sam Rivera'), findsOneWidget);
    expect(find.textContaining('today'), findsOneWidget);
  });
}
