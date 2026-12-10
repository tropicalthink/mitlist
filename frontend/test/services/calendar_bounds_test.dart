import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/calendar_service.dart';

void main() {
  test('a calendar bound is the local midnight with its UTC offset', () {
    final bound = localMidnightRfc3339(DateTime(2026, 12, 8, 15, 30));
    expect(bound, startsWith('2026-12-08T00:00:00'));
    expect(RegExp(r'[+-]\d\d:\d\d$').hasMatch(bound), isTrue, reason: bound);
    expect(
        DateTime.parse(bound).isAtSameMomentAs(DateTime(2026, 12, 8)), isTrue);
  });
}
