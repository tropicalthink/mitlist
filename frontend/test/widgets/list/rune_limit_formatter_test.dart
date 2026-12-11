import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/widgets/list/list_composer_bar.dart';

void main() {
  const formatter = RuneLimitFormatter(200);

  TextEditingValue typed(String text,
          {TextRange composing = TextRange.empty}) =>
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
        composing: composing,
      );

  // An input method composing past the limit was let through; once it
  // committed, the field counted as already full and kept all 201 letters,
  // which the server refuses.
  test('a word composed past the limit is cut to it once committed', () {
    final composing = formatter.formatEditUpdate(
      typed('a' * 199),
      typed('a' * 201, composing: const TextRange(start: 199, end: 201)),
    );
    final committed = formatter.formatEditUpdate(composing, typed('a' * 201));
    expect(committed.text.runes.length, 200);
  });

  test('typing into a full field is refused', () {
    final full = typed('a' * 200);
    final next = formatter.formatEditUpdate(full, typed('${'a' * 200}b'));
    expect(next.text, 'a' * 200);
  });

  test('a paste into a shorter text is cut to fit', () {
    final next = formatter.formatEditUpdate(typed('a' * 150), typed('a' * 250));
    expect(next.text.runes.length, 200);
  });

  TextEditingValue at(String text, int cursor,
          {TextRange composing = TextRange.empty}) =>
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: cursor),
        composing: composing,
      );
  final name = '${'a' * 100}${'z' * 100}';

  // A keyboard that composes words (Gboard, iOS, Chinese and Japanese input)
  // writing in the middle of a full name: on commit the name lost its last
  // letters instead of the word that did not fit.
  test(
      'a word committed in the middle of a full name is dropped, not the '
      'name\'s end', () {
    final word = '${'a' * 100}hello${'z' * 100}';
    final composing = formatter.formatEditUpdate(at(name, 100),
        at(word, 105, composing: const TextRange(start: 100, end: 105)));
    final committed = formatter.formatEditUpdate(composing, at(word, 105));
    expect(committed.text, name);
    expect(committed.selection.extentOffset, 100);
  });

  test('a paste in the middle of a name is cut at its own end', () {
    final next = formatter.formatEditUpdate(at('${'a' * 50}${'z' * 100}', 50),
        at('${'a' * 50}${'b' * 100}${'z' * 100}', 150));
    expect(next.text, '${'a' * 50}${'b' * 50}${'z' * 100}');
    expect(next.selection.extentOffset, 100);
  });

  test('typing in the middle of a full name is refused', () {
    final next = formatter.formatEditUpdate(
        at(name, 100), at('${'a' * 100}b${'z' * 100}', 101));
    expect(next.text, name);
    expect(next.selection.extentOffset, 100);
  });
}
