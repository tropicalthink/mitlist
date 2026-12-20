import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/list/list_item_line.dart';

/// Plan 072 thread 3: a line a receipt ticked says so, faintly, and opens
/// the expense.
const _expense = '33333333-3333-4333-8333-333333333333';

ListItem _item({bool checked = true, String? receipt = _expense}) => ListItem(
      id: 'item-1',
      listId: 'list-1',
      name: 'Oat milk',
      quantity: 1,
      unit: '',
      checked: checked,
      position: 0,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      tickedByExpenseId: receipt,
    );

Future<List<String>> _pump(
  WidgetTester tester,
  ListItem item, {
  ThemeMode mode = ThemeMode.light,
  Locale? locale,
  bool reduceMotion = false,
  double width = 390,
}) async {
  tester.view.physicalSize = Size(width * 2, 800 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final opened = <String>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [failedEntityIdsProvider.overrideWithValue(const {})],
      child: MaterialApp(
        theme: MitlistTheme.light,
        darkTheme: MitlistTheme.dark,
        themeMode: mode,
        locale: locale,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: MediaQueryData(
              size: Size(width, 800), disableAnimations: reduceMotion),
          child: Scaffold(
            body: Column(
              children: [
                ListItemLine(
                  item: item,
                  currency: 'EUR',
                  onToggle: (_) {},
                  onEdit: () {},
                  onOpenReceipt: opened.add,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return opened;
}

void main() {
  for (final (mode, reduce) in const [
    (ThemeMode.light, false),
    (ThemeMode.dark, false),
    (ThemeMode.light, true),
  ]) {
    testWidgets(
        'a line the receipt ticked says so and opens its expense '
        '(${mode.name}${reduce ? ', reduced motion' : ''})', (tester) async {
      final opened =
          await _pump(tester, _item(), mode: mode, reduceMotion: reduce);
      final line = find.text('Ticked by the receipt');
      expect(line, findsOneWidget);
      await tester.tap(line);
      expect(opened, [_expense]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a screen reader hears what the tap does', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, _item());
    expect(
      tester.getSemantics(find.text('Ticked by the receipt')),
      matchesSemantics(
        label: 'Ticked by the receipt',
        hint: 'Open the expense',
        isButton: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('an open line, or one ticked by hand, says nothing',
      (tester) async {
    await _pump(tester, _item(checked: false));
    expect(find.text('Ticked by the receipt'), findsNothing);
    await _pump(tester, _item(receipt: null));
    expect(find.text('Ticked by the receipt'), findsNothing);
  });

  testWidgets('German at 360 wide fits on one line', (tester) async {
    await _pump(tester, _item(), locale: const Locale('de'), width: 360);
    expect(find.text('Vom Beleg abgehakt'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
