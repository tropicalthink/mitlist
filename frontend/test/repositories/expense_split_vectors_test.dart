import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/repositories/finance_repository.dart';

/// The splits shown for an expense that has not synced yet come from the
/// app's copy of the server's split rule. Both copies check these vectors
/// (contracts/splits), so they cannot drift apart.
void main() {
  final doc = jsonDecode(
    File('../contracts/splits/split_vectors_v1.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  group('unsynced expense splits match the server —', () {
    for (final c in (doc['cases'] as List).cast<Map<String, dynamic>>()) {
      test(c['name'] as String, () {
        final splits = FinanceRepository.localExpenseSplits(
          expenseId: 'e',
          request: {
            'amount': c['total'],
            'payer_id': '',
            'split_mode': c['mode'],
            'splits': c['inputs'],
          },
          createdAt: DateTime.utc(2026),
        );
        if (c['refused'] == true) {
          expect(splits, isEmpty, reason: 'the server refuses this split');
          return;
        }
        expect({for (final s in splits) s.userId: s.amount}, c['expected']);
      });
    }
  });
}
