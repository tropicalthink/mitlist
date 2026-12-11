import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/finance_models.dart';

// The server sends next_due as the household's midnight in UTC: Berlin's
// 15 December arrives as 2026-12-14T23:00:00Z. Under TZ=Europe/Berlin the day
// itself slips; isUtc shows the same fault in any zone.
void main() {
  test('a recurring expense keeps the day it is due on', () {
    final rule = RecurringExpense.fromJson({
      'id': 'r1',
      'group_id': 'g1',
      'payer_id': 'u1',
      'amount': 5000,
      'description': 'Rent',
      'next_due': DateTime(2026, 12, 15).toUtc().toIso8601String(),
      'created_at': DateTime(2026, 12, 1).toUtc().toIso8601String(),
    });

    expect(DateUtils.dateOnly(rule.nextDue), DateTime(2026, 12, 15));
    expect(rule.nextDue.isUtc, isFalse);
    expect(DateUtils.dateOnly(rule.createdAt), DateTime(2026, 12, 1));
    expect(rule.createdAt.isUtc, isFalse);
  });
}
