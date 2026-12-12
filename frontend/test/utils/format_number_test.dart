import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/utils/format_number.dart';
import 'package:mitlist/utils/list_item_edit.dart';

String plain(String s) =>
    s.replaceAll('\u{a0}', ' ').replaceAll('\u{202f}', ' ');

void main() {
  group('formatDecimal', () {
    test('writes the decimal mark the language uses', () {
      expect(formatDecimal(1.5, locale: 'en'), '1.5');
      expect(formatDecimal(1.5, locale: 'de'), '1,5');
      expect(formatDecimal(1.5, locale: 'fr'), '1,5');
      expect(formatDecimal(1.5, locale: 'es'), '1,5');
      expect(formatDecimal(1.5, locale: 'nl'), '1,5');
    });

    test('drops trailing zeros unless asked for decimals', () {
      expect(formatDecimal(2.0, locale: 'de'), '2');
      expect(formatDecimal(0.25, locale: 'de'), '0,25');
      expect(formatDecimal(4.0, minDecimals: 1, maxDecimals: 1, locale: 'de'),
          '4,0');
      expect(formatDecimal(4.46, maxDecimals: 1, locale: 'fr'), '4,5');
    });

    test('a field\'s text has no grouping, so it reads back the same', () {
      expect(formatDecimal(1250, locale: 'de'), '1.250');
      expect(formatDecimal(1250, grouping: false, locale: 'de'), '1250');
      Intl.withLocale('de', () {
        expect(parseItemAmount(formatItemAmount(1000)), 1000);
        expect(parsePriceCents(formatPriceInput(123456)), 123456);
      });
    });
  });

  group('amountInputText', () {
    test('holds cents with the given decimal point and no grouping', () {
      expect(amountInputText(1802, decimalSeparator: ','), '18,02');
      expect(amountInputText(123456, decimalSeparator: ','), '1234,56');
      expect(amountInputText(5, decimalSeparator: '.'), '0.05');
    });
  });

  group('formatBytes', () {
    test('sizes read in the language', () {
      expect(plain(formatBytes(1500000000, locale: 'de')), '1,5 GB');
      expect(plain(formatBytes(1500000000, locale: 'fr')), '1,5 Go');
      expect(plain(formatBytes(250000000, locale: 'en')), '250 MB');
      expect(plain(formatBytes(2000, locale: 'nl')), '2 kB');
    });
  });

  group('list item amounts and prices', () {
    test('follow the app language', () {
      Intl.withLocale('de', () {
        expect(formatItemAmount(1.5), '1,5');
        expect(formatItemAmount(2), '2');
        expect(formatPriceInput(300), '3,00');
      });
      Intl.withLocale('en', () {
        expect(formatItemAmount(1.5), '1.5');
        expect(formatPriceInput(300), '3.00');
      });
    });

    test('what is shown parses back to the same value', () {
      Intl.withLocale('fr', () {
        expect(parseItemAmount(formatItemAmount(0.75)), 0.75);
        expect(parsePriceCents(formatPriceInput(1249)), 1249);
      });
    });
  });
}
