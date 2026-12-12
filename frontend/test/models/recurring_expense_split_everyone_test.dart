import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/finance_models.dart';

void main() {
  Map<String, dynamic> json([Map<String, dynamic> extra = const {}]) => {
        'id': 'r',
        'group_id': 'g',
        'payer_id': 'p',
        'amount': 100,
        'description': 'Rent',
        'next_due': '2027-01-01T00:00:00Z',
        'created_at': '2026-01-01T00:00:00Z',
        ...extra,
      };

  test(
      'split_everyone is read, kept in the cache, and unknown from an '
      'older server', () {
    final everyone = RecurringExpense.fromJson(json({'split_everyone': true}));
    expect(everyone.splitEveryone, isTrue);
    expect(RecurringExpense.fromJson(everyone.toJson()).splitEveryone, isTrue);

    final older = RecurringExpense.fromJson(json());
    expect(older.splitEveryone, isNull);
    expect(older.toJson().containsKey('split_everyone'), isFalse);
  });
}
