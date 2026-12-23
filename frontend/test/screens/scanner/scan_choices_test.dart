import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/screens/scanner/scan_choices.dart';
import 'package:mitlist/services/scan/resolve_result.dart';
import 'package:mitlist/services/scan/scan_models.dart';

void main() {
  GroceryPrediction read(String words,
          {List<String> others = const [],
          double quantity = 1,
          String unit = ''}) =>
      GroceryPrediction(
        id: words,
        rawText: words,
        itemName: words,
        displayName: words,
        quantity: quantity,
        unit: unit,
        alternatives: [
          for (final other in others) ResolveAlternative(displayName: other),
        ],
      );
  List<String> said(GroceryPrediction line, {GroceryPrediction? next}) =>
      [for (final choice in scanChoices(line, next: next)) choice.written];

  test('as read comes first, then what there is, before what there is not', () {
    expect(said(read('schne', others: ['schnee7', 'sahme', 'Sahne'])),
        ['schne', 'Sahne', 'schnee7', 'sahme']);
  });

  test('never more than a glance holds', () {
    expect(said(read('a1', others: ['b1', 'c1', 'd1', 'e1', 'f1'])),
        hasLength(kScanChoices));
  });

  test('two things on one line come apart with one tap', () {
    final choice = scanChoices(read('Milch, Brot', quantity: 2))[1];
    expect([for (final t in choice.things) (t.name, t.quantity)],
        [('Milch', 2.0), ('Brot', 1.0)]);
    expect(choice.shown, '2 Milch + Brot');
    expect(scanChoices(read('Goose Island+Burgers'))[1].shown,
        'Goose Island + Burgers');
    expect(scanChoices(read('Butter (stick, unsalted)')), hasLength(1),
        reason: 'brackets hold one thing');
  });

  test('a word written in two pieces goes together with one tap', () {
    final all = scanChoices(read('Wasch'), next: read('mittel'));
    expect(all.last.written, 'Wasch mittel');
    expect(all.last.withNext, isTrue);
  });

  test('the amount goes along with every reading', () {
    expect(said(read('Mehl', others: ['Mahl'], quantity: 2, unit: 'kg')),
        ['2 kg Mehl', '2 kg Mahl']);
  });

  test('only what stands close behind in the same row is the rest of it', () {
    const a = OcrPlace(100, 50, 100, 20, 0);
    expect(goesOn(a, const OcrPlace(210, 52, 80, 20, 0)), isTrue);
    expect(goesOn(a, const OcrPlace(100, 80, 80, 20, 0)), isFalse,
        reason: 'the line below');
    expect(goesOn(a, const OcrPlace(400, 50, 80, 20, 0)), isFalse,
        reason: 'another column');
  });
}
