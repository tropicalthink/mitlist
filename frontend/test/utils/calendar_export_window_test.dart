import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/calendar_export_window.dart';

void main() {
  // The server serves at most 366 days per read; the export asked for 15
  // months and always failed.
  test('the export window fits one calendar read', () {
    for (final now in [
      DateTime(2026, 12, 11),
      DateTime(2027, 1, 31),
      DateTime(2028, 2, 29),
      DateTime(2026, 3, 1),
    ]) {
      final (:from, :to) = calendarExportWindow(now);
      // to is the last day included.
      expect(to.difference(from).inDays, lessThanOrEqualTo(365),
          reason: '$now');
      expect(from.isBefore(DateTime(now.year, now.month - 2)), isTrue,
          reason: 'three months back');
      expect(to.isAfter(DateTime(now.year, now.month + 8)), isTrue,
          reason: 'most of a year ahead');
    }
  });
}
