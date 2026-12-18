// Runtime perf harness for item pictures: what the picture table and
// ItemIcon cost on a 200-line list. Prints its numbers; run with
// `flutter test test/perf/item_icon_perf_test.dart`.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/item_glyph.dart';
import 'package:mitlist/widgets/item_icon.dart';

import '../../tool/item_glyph_coverage.dart';

const _lines = 200;

void main() {
  // 200 names as people write them, in all five languages, with the catalog
  // link and kind a resolved line has.
  late final List<({String id, String name, String category})> rows;

  setUpAll(() {
    final items = loadCatalog();
    rows = [
      for (var i = 0; i < _lines; i++)
        () {
          final it = items[(i * 7919) % items.length];
          final lang = languages[i % languages.length];
          final name =
              it.names[lang]!.isEmpty ? it.names['en']! : it.names[lang]!;
          return (id: it.id, name: name, category: it.category);
        }(),
    ];
  });

  test('now lookups', () {
    final index = Stopwatch()..start();
    warmItemGlyphs();
    index.stop();
    final cold = Stopwatch()..start();
    for (final r in rows) {
      itemGlyphFor(canonicalItemId: r.id, name: r.name, category: r.category);
    }
    cold.stop();
    final warm = Stopwatch()..start();
    for (var pass = 0; pass < 10; pass++) {
      for (final r in rows) {
        itemGlyphFor(canonicalItemId: r.id, name: r.name, category: r.category);
      }
    }
    warm.stop();
    final typed = Stopwatch()..start();
    for (final r in rows) {
      itemGlyphFor(name: '${r.name} x');
    }
    typed.stop();
    // ignore: avoid_print
    print('PERF item-glyph now: index ${index.elapsedMicroseconds} us, '
        '$_lines lines first time ${cold.elapsedMicroseconds} us '
        '(${cold.elapsedMicroseconds ~/ _lines} us/line), again '
        '${warm.elapsedMicroseconds ~/ (10 * _lines)} us/line, '
        'name only ${typed.elapsedMicroseconds ~/ _lines} us/line');
  });

  testWidgets('now ItemIcon frames', (tester) async {
    final dimmed = ValueNotifier(false);
    Widget list() => MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ValueListenableBuilder<bool>(
                valueListenable: dimmed,
                builder: (context, dim, _) => Column(
                  children: [
                    for (final r in rows)
                      ItemIcon(
                        canonicalItemId: r.id,
                        name: r.name,
                        category: r.category,
                        dimmed: dim,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
    final first = Stopwatch()..start();
    await tester.pumpWidget(list());
    first.stop();
    const frames = 30;
    final again = Stopwatch()..start();
    for (var i = 0; i < frames; i++) {
      dimmed.value = !dimmed.value;
      await tester.pump();
    }
    again.stop();
    // ignore: avoid_print
    print('PERF item-icon now: first frame of $_lines '
        '${first.elapsedMicroseconds ~/ 1000} ms, a frame redrawing all '
        '${again.elapsedMicroseconds ~/ frames} us');
  });
}
