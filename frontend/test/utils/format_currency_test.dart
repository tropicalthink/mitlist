import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/format_currency.dart';

// Backend and frontend amount entry currently store entered amounts as cents,
// including for zero-decimal currencies. Display still divides by 100, but
// zero-decimal currencies render without fractional digits.

void main() {
  group('formatCurrency', () {
    test('keeps decimal currency behavior', () {
      expect(formatCurrency(12345, 'USD'), r'$123.45');
    });

    test('formats zero-decimal currencies without minor units', () {
      expect(formatCurrency(50000, 'JPY'), '¥500');
      expect(formatCurrency(120000, 'KRW'), '₩1,200');
      expect(formatCurrency(90000, 'HUF'), 'Ft\u{a0}900');
    });

    test('formats negative zero-decimal currencies', () {
      expect(formatCurrency(-50000, 'JPY'), '-¥500');
    });

    test('writes money the way the language does', () {
      String plain(String s) => s.replaceAll('\u{a0}', ' ');
      expect(plain(formatCurrency(5685, 'EUR', locale: 'de')), '56,85 €');
      expect(formatCurrency(5685, 'EUR', locale: 'en'), '€56.85');
      expect(plain(formatCurrency(123456, 'EUR', locale: 'de')), '1.234,56 €');
    });

    test('writes an amount past ten million as it is, not as 9,999,999', () {
      expect(formatCurrency(1550000000, 'HUF'), 'Ft\u{a0}15,500,000');
      expect(formatCurrency(1550000050, 'EUR'), '€15,500,000.50');
    });

    test('keeps a letter symbol apart from the number', () {
      expect(formatCurrency(1200, 'CHF', locale: 'en'), 'CHF\u{a0}12.00');
    });

    test('keeps postfix currency placement', () {
      expect(formatCurrency(12345, 'SEK'), '123.45 kr');
    });
  });
}
