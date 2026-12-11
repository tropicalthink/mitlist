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
}
