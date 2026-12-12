import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/screens/home/household_hub_screen.dart';

import '../../support/fake_network.dart';
import '../../support/offline_app.dart';

// Home's top bar shows the household's name. A long one ("Zuhause von Ada",
// a German street name, 200 % text on a 360 dp phone) wraps between words
// and the bar grows with it: no word is ever cut, nothing overflows.

/// The top bar's title: the first text in the bar that starts with [name]'s
/// first word.
Finder _titleText(String name) => find.descendant(
    of: find.byType(SliverAppBar),
    matching: find.byWidgetPredicate((w) =>
        w is RichText &&
        w.text.toPlainText().startsWith(name.split(' ').first)));

RenderParagraph _title(WidgetTester tester, String name) =>
    tester.renderObject(_titleText(name).first);

/// Where each line of [p] starts, as offsets into its text.
List<int> _lineStarts(RenderParagraph p) {
  final text = p.text.toPlainText();
  final boxes = p.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: text.length));
  final tops = <double>{};
  final starts = <int>[];
  for (final box in boxes) {
    if (!tops.add(box.top.roundToDouble())) continue;
    starts.add(p
        .getPositionForOffset(
            Offset(box.left + 0.5, (box.top + box.bottom) / 2))
        .offset);
  }
  return starts;
}

/// The bundled fonts, so widths are the ones a phone draws (the test font
/// gives every glyph a square box).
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

void main() {
  setUpAll(_loadFonts);
  setUp(OfflineApp.setUpPlatform);

  const names = [
    'Zuhause von Ada',
    'Wohngemeinschaft Kastanienallee 41',
    'Haushalt der Familie Müller-Lüdenscheidt',
  ];

  for (final scale in const [1.0, 2.0]) {
    for (final name in names) {
      testWidgets('German, 360 dp, ${(scale * 100).round()} % text: "$name"',
          (tester) async {
        final app = OfflineApp();
        app.net.link = const Healthy();
        app.connectivity.setOnline(true);
        app.server.groupName = name;
        await app.open(
          tester,
          const HouseholdHubScreen(),
          locale: const Locale('de'),
          size: const Size(360, 800),
          wrap: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        );
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 250));
          if (_titleText(name).evaluate().isNotEmpty &&
              find.textContaining(Household.note).evaluate().isNotEmpty) {
            break;
          }
        }
        await tester.pump(const Duration(milliseconds: 300));

        expect(tester.takeException(), isNull);
        expect(_titleText(name), findsWidgets);
        final p = _title(tester, name);
        final shown = p.text.toPlainText();
        // The whole name, or whole words of it and "…".
        expect(
            shown == name ||
                (shown.endsWith('…') &&
                    name.startsWith(shown.substring(0, shown.length - 1)) &&
                    name[shown.length - 1] == ' '),
            isTrue,
            reason: 'shown "$shown" for "$name"');
        expect(p.didExceedMaxLines, isFalse, reason: '"$shown" was clipped');
        // Every line starts a word: no word is split over two lines.
        for (final start in _lineStarts(p)) {
          if (start == 0) continue;
          expect(shown[start - 1] == ' ', isTrue,
              reason: '"$shown" breaks inside a word at $start');
        }
        // The bar is tall enough for the title.
        final bar = tester.getRect(find
            .descendant(
                of: find.byType(SliverAppBar),
                matching: find.byType(NavigationToolbar))
            .first);
        final title = tester.getRect(_titleText(name).first);
        expect(title.bottom, lessThanOrEqualTo(bar.bottom + 0.5));
        expect(title.top, greaterThanOrEqualTo(bar.top - 0.5));
        await app.dispose(tester);
      });
    }
  }
}
