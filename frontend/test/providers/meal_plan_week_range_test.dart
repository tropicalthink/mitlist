import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/meal_plan_provider.dart';

void main() {
  test('the meal plan week runs Monday to Sunday by the calendar', () {
    expect(mealPlanWeekRange(DateTime(2026, 12, 10, 9)),
        (from: '2026-12-07', to: '2026-12-13'));
    // Late on the Sunday the clocks go back (Europe), six 24-hour steps
    // back from now land on Tuesday; the week still starts on Monday.
    expect(mealPlanWeekRange(DateTime(2026, 10, 25, 23, 30)),
        (from: '2026-10-19', to: '2026-10-25'));
  });
}
