import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/household_tab_title.dart';
import 'package:mitlist/widgets/mitlist_app_bar.dart';

Future<void> _pump(
  WidgetTester tester, {
  required String? household,
  double textScale = 1,
  TargetPlatform platform = TargetPlatform.android,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 780);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [tabHouseholdNameProvider.overrideWithValue(household)],
    child: MaterialApp(
      theme: MitlistTheme.light.copyWith(platform: platform),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        appBar: MitlistAppBar.titleText(
          'Einkaufslisten',
          showStandardActions: false,
          showHousehold: true,
        ),
      ),
    ),
  ));
}

void main() {
  const longName = 'Wohngemeinschaft Lindenstrasse zwölf, Hinterhaus links';

  testWidgets('a long household name at twice the text size stays in the bar',
      (tester) async {
    await _pump(tester, household: longName, textScale: 2);

    expect(find.text(longName), findsOneWidget);
    expect(tester.takeException(), isNull);
    final bar = tester.getRect(find.byType(AppBar));
    expect(tester.getRect(find.text(longName)).right,
        lessThanOrEqualTo(bar.right));
  });

  testWidgets('the name sits under the title, centred with it on iOS',
      (tester) async {
    await _pump(tester, household: 'Flat 4B', platform: TargetPlatform.iOS);

    final title = tester.getRect(find.text('Einkaufslisten'));
    final name = tester.getRect(find.text('Flat 4B'));
    expect(name.top, greaterThanOrEqualTo(title.bottom));
    expect(name.center.dx, moreOrLessEquals(title.center.dx, epsilon: 1));
  });

  testWidgets('on Android the name lines up with the title start',
      (tester) async {
    await _pump(tester, household: 'Flat 4B');

    final title = tester.getRect(find.text('Einkaufslisten'));
    final name = tester.getRect(find.text('Flat 4B'));
    expect(name.left, moreOrLessEquals(title.left, epsilon: 1));
  });

  testWidgets('no household name leaves the title alone', (tester) async {
    await _pump(tester, household: null);

    expect(find.text('Einkaufslisten'), findsOneWidget);
    expect(find.byType(Column), findsNothing);
  });
}
