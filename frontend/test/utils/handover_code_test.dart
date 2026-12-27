import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/handover_code.dart';

void main() {
  test('a code from another device is told from an invite', () {
    for (final typed in ['K7PM-3XQD', 'k7pm3xqd', ' K7PM 3XQD ']) {
      expect(handoverCodeOf(typed), 'K7PM-3XQD');
    }
    for (final invite in [
      'KRMP',
      'BOLD-MAPLE-7K2QX9PLMN4RT',
      'ABCD-1234', // no 0, 1, I, L or O in one
      'K7PM-3XQ',
      'K7PM-3XQDA',
      '',
    ]) {
      expect(handoverCodeOf(invite), isNull, reason: invite);
    }
  });

  test('its link is told from an invite link', () {
    expect(isHandoverPath('/join/K7PM-3XQD'), isTrue);
    expect(isHandoverPath('/join/k7pm3xqd?server=https%3A%2F%2Fa.example'),
        isTrue);
    expect(isHandoverPath('/join/BOLD-MAPLE-7K2QX9PLMN4RT'), isFalse);
    expect(isHandoverPath('/join/KRMP'), isFalse);
    expect(isHandoverPath('/you/handover'), isFalse);
  });

  test('the page drawn before the app leaves it alone too', () {
    final script = File('web/invite_page.js').readAsStringSync();
    expect(
        script,
        contains(r'/^[A-HJKMNP-Z2-9]{4}-?[A-HJKMNP-Z2-9]{4}$/i.test(code)) '
            'return;'));
  });
}
