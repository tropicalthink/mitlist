import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/screens/money/expenses_screen.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/member_badge.dart';

import '../../support/fake_network.dart';
import '../../support/offline_app.dart';

// Money's "Add expense" button floats over the expenses. Scrolled to the
// end, the last expense sits above the button, never under it: German on a
// 360 dp phone, at 100 % and 200 % text.

Future<void> _loadFonts() async {
  for (final (family, file) in const [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
  ]) {
    final loader = FontLoader(family)
      ..addFont(File(file)
          .readAsBytes()
          .then((bytes) => ByteData.view(bytes.buffer)));
    await loader.load();
  }
}

/// A household with a month of expenses: more than one screen holds.
class _BusyHousehold extends HouseholdServer {
  @override
  Map<String, FakeRoute> routes() => {
        ...super.routes(),
        'GET /expenses': (_) => FakeReply.ok([
              for (var i = 0; i < 14; i++)
                {
                  ...expense,
                  'id': '44444444-4444-4444-4444-4444444444${(10 + i)}',
                  'description': 'Einkauf ${i + 1}',
                  'amount': 1000 + i * 137,
                  'date': DateTime.now()
                      .toUtc()
                      .subtract(Duration(days: i))
                      .toIso8601String(),
                },
            ]),
      };
}

void main() {
  setUpAll(_loadFonts);
  setUp(OfflineApp.setUpPlatform);

  for (final scale in const [1.0, 2.0]) {
    testWidgets(
        'German, 360 dp, ${(scale * 100).round()} % text: the last expense is not under the button',
        (tester) async {
      final app = OfflineApp(server: _BusyHousehold());
      app.net.link = const Healthy();
      app.connectivity.setOnline(true);
      await app.open(
        tester,
        const ExpensesScreen(),
        locale: const Locale('de'),
        size: const Size(360, 780),
        wrap: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      final l10n = lookupAppLocalizations(const Locale('de'));
      final scrollable = find
          .ancestor(
              of: find.byType(MemberBadge).first,
              matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      expect(position.maxScrollExtent, greaterThan(0),
          reason: 'the expenses fit on one screen');
      // The end is an estimate until the rows there are built.
      for (var i = 0; i < 3; i++) {
        position.jumpTo(position.maxScrollExtent);
        await tester.pump(const Duration(milliseconds: 300));
      }

      final button = tester.getRect(find
          .ancestor(
              of: find.text(l10n.expenseAddExpense),
              matching: find.byType(AppButton))
          .first);
      final lastRow = tester.getRect(find
          .ancestor(
              of: find.byType(MemberBadge).last, matching: find.byType(InkWell))
          .first);
      expect(lastRow.bottom, lessThanOrEqualTo(button.top),
          reason: 'the last expense ends at ${lastRow.bottom}, '
              'under the button from ${button.top}');
      await app.dispose(tester);
    });
  }
}
