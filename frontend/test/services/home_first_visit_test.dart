import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/home_first_visit.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('no prompts on the day of the first visit, from the next day on', () {
    final first = DateTime(2026, 12, 11, 9, 30);
    expect(HomeFirstVisit.promptsAllowed(first, first), isFalse);
    expect(
      HomeFirstVisit.promptsAllowed(first, DateTime(2026, 12, 11, 23, 59)),
      isFalse,
    );
    // Day two counts by the calendar, not by 24 hours.
    expect(
      HomeFirstVisit.promptsAllowed(first, DateTime(2026, 12, 12, 0, 5)),
      isTrue,
    );
  });

  test('the first visit is recorded once and then read back', () async {
    SharedPreferences.setMockInitialValues({});
    final first = DateTime(2026, 12, 11, 9, 30);
    expect(await HomeFirstVisit.recordAndRead(first), first);
    final later = DateTime(2026, 12, 14);
    expect(
      (await HomeFirstVisit.recordAndRead(later)).millisecondsSinceEpoch,
      first.millisecondsSinceEpoch,
    );
  });
}
