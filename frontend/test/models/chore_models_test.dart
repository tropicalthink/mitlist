import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/chore_models.dart';

// The server sends a day as the household's midnight in UTC: Berlin's
// 15 December arrives as 2026-12-14T23:00:00Z. Under TZ=Europe/Berlin the day
// itself slips; isUtc shows the same fault in any zone.
void main() {
  test('a chore turn keeps the days the person sees', () {
    final a = ChoreAssignment.fromJson({
      'id': 'a1',
      'chore_id': 'c1',
      'user_id': 'u1',
      'status': 'completed',
      'due_date': DateTime(2026, 12, 15).toUtc().toIso8601String(),
      'assigned_at': DateTime(2026, 12, 8).toUtc().toIso8601String(),
      'completed_at': DateTime(2026, 12, 15, 0, 30).toUtc().toIso8601String(),
    });

    expect(DateUtils.dateOnly(a.dueDate!), DateTime(2026, 12, 15));
    expect(a.dueDate!.isUtc, isFalse);
    expect(DateUtils.dateOnly(a.assignedAt), DateTime(2026, 12, 8));
    expect(a.assignedAt.isUtc, isFalse);
    expect(DateUtils.dateOnly(a.completedAt!), DateTime(2026, 12, 15));
    expect(a.completedAt!.isUtc, isFalse);
  });

  test('the last time a chore was done keeps its day', () {
    final stats = ChoreStats.fromJson({
      'tracked_count': 3,
      'last_tracked_at':
          DateTime(2026, 12, 15, 0, 30).toUtc().toIso8601String(),
    });

    expect(DateUtils.dateOnly(stats.lastTrackedAt!), DateTime(2026, 12, 15));
    expect(stats.lastTrackedAt!.isUtc, isFalse);
  });
}
