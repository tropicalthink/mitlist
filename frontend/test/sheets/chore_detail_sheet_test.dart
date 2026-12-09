import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/sheets/chore_detail_sheet.dart';
import 'package:mitlist/widgets/app_button.dart';

void main() {
  Widget host({String? zone}) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(
          child: ChoreDetailSheet(
            choreId: 'c1',
            title: 'Wipe counters',
            statusLabel: 'Due today',
            assignee: 'Sam',
            frequencyLabel: 'Weekly',
            zone: zone,
            dueDate: DateTime(2026, 9, 22),
          ),
        ),
      ),
    );
  }

  testWidgets('shows the zone the chore is filed under', (tester) async {
    await tester.pumpWidget(host(zone: 'Kitchen'));
    await tester.pumpAndSettle();

    expect(find.text('Zone'), findsOneWidget);
    expect(find.text('Kitchen'), findsOneWidget);
  });

  testWidgets('omits the zone row for an unfiled chore', (tester) async {
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    expect(find.text('Zone'), findsNothing);
  });

  testWidgets('omits the zone row for an empty zone', (tester) async {
    await tester.pumpWidget(host(zone: ''));
    await tester.pumpAndSettle();

    expect(find.text('Zone'), findsNothing);
  });

  // plans/051 finding 6: the one thing people open the sheet for comes
  // first, so it is never below the fold; Skip and Move to tomorrow share a
  // row under it.
  testWidgets('Mark done leads, Skip and Move to tomorrow share a row',
      (tester) async {
    late AppLocalizations l10n;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(
          child: Builder(builder: (context) {
            l10n = AppLocalizations.of(context)!;
            return ChoreDetailSheet(
              choreId: 'c1',
              title: 'Clean the bathroom',
              statusLabel: 'Due soon',
              assignee: 'Aylin',
              nextAssignee: 'Theo',
              frequencyLabel: 'Weekly',
              zone: 'bathroom',
              dueDate: DateTime(2026, 12, 16),
              onMarkDone: () {},
              onSkip: (_) async {},
              onRescheduleTomorrow: () {},
              onEdit: () {},
              onDelete: () {},
            );
          }),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    Finder button(String text) =>
        find.byWidgetPredicate((w) => w is AppButton && w.text == text);
    final markDone = tester.getRect(button(l10n.choreDetailMarkDone));
    final skip = tester.getRect(button(l10n.commonSkip));
    final tomorrow = tester.getRect(button(l10n.choreDetailMoveToTomorrow));
    final details = tester.getRect(find.text(l10n.choreDetailAssignee));

    expect(markDone.bottom, lessThanOrEqualTo(details.top));
    expect(skip.top, greaterThanOrEqualTo(markDone.bottom));
    expect(skip.top, tomorrow.top);
    expect(skip.right, lessThanOrEqualTo(tomorrow.left));
    expect(skip.bottom, lessThanOrEqualTo(details.top));
  });
}
