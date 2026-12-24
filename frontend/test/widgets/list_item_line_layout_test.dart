import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/moments/ink.dart';
import 'package:mitlist/moments/pieces/ink_strike_text.dart';
import 'package:mitlist/moments/pieces/ink_stroke.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/list/list_item_line.dart';

ListItem _item(
  String name, {
  double quantity = 1,
  String unit = '',
  String note = '',
  int? priceCents,
}) =>
    ListItem(
      id: 'item-$name',
      listId: 'list-1',
      name: name,
      quantity: quantity,
      unit: unit,
      note: note,
      checked: false,
      position: 0,
      priceCents: priceCents,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

Future<void> _pump(WidgetTester tester, List<ListItem> items) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [failedEntityIdsProvider.overrideWithValue(const {})],
      child: MaterialApp(
        theme: MitlistTheme.light,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Column(
            children: [
              for (final item in items)
                ListItemLine(
                  key: ValueKey(item.id),
                  item: item,
                  currency: 'EUR',
                  onToggle: (_) {},
                  onEdit: () {},
                ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

double _height(WidgetTester tester, String name) =>
    tester.getSize(find.byKey(ValueKey('item-$name'))).height;

void main() {
  // "Hafermilch un…" is no help in the shop.
  testWidgets('a long name is read whole, on a second line', (tester) async {
    const long = 'Tomaten passiert ohne Salz';
    await _pump(tester, [_item('Milk'), _item(long)]);

    final painted = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(long), matching: find.byType(RichText)));
    expect(painted.didExceedMaxLines, isFalse);
    expect(_height(tester, long), greaterThan(_height(tester, 'Milk') + 10));
  });

  testWidgets('a long name that is done is struck on both lines',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 160,
          child: InkStrikeText(
            text: 'Wholegrain bread from the market',
            struck: true,
            maxLines: 2,
            style: const TextStyle(fontSize: 16),
            hand: InkHand.plain,
            ink: Colors.black,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final strokes = tester.widgetList<InkStroke>(find.byType(InkStroke));
    expect(strokes, hasLength(2));
    expect(strokes.every((s) => s.drawn && (s.size?.width ?? 0) > 0), isTrue);
    final tops = [
      for (final e in find.byType(InkStroke).evaluate())
        tester.getTopLeft(find.byWidget(e.widget)).dy,
    ];
    expect(tops[1], greaterThan(tops[0]));
  });

  testWidgets('amount and price sit on the name\'s row, at its end', (
    tester,
  ) async {
    await _pump(tester, [
      _item('Milk'),
      _item('Oat milk', quantity: 2, unit: 'l', priceCents: 249),
    ]);

    final name = find.text('Oat milk');
    final facts = find.text('2 l · €2.49');
    expect(facts, findsOneWidget);
    expect(
      tester.getCenter(facts).dy,
      moreOrLessEquals(tester.getCenter(name).dy, epsilon: 1),
    );
    expect(
      tester.getTopLeft(facts).dx,
      greaterThan(tester.getTopRight(name).dx),
    );
    // One row, as tall as a line with nothing but a name.
    expect(_height(tester, 'Oat milk'), _height(tester, 'Milk'));
  });

  testWidgets('a bare line is one 44dp row; a note adds a line under it', (
    tester,
  ) async {
    await _pump(tester, [
      _item('Milk'),
      _item('Olive oil', note: 'the green tin'),
    ]);

    expect(_height(tester, 'Milk'), 44);
    expect(find.text('the green tin'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('the green tin')).dy,
      greaterThan(tester.getBottomLeft(find.text('Olive oil')).dy - 1),
    );
    expect(_height(tester, 'Olive oil'), greaterThan(44));
  });

  testWidgets('a long name gives way to its amount instead of overflowing', (
    tester,
  ) async {
    await _pump(tester, [
      _item(
        'Extra virgin cold pressed olive oil from the market stall',
        quantity: 2,
        unit: 'bottles',
      ),
    ]);

    expect(tester.takeException(), isNull);
    expect(find.text('2 bottles'), findsOneWidget);
    expect(
      tester.getTopRight(find.text('2 bottles')).dx,
      lessThanOrEqualTo(390),
    );
  });
}
