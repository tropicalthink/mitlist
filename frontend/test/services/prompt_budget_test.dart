import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/prompt_budget.dart';

void main() {
  test('one unasked prompt per session', () {
    final budget = PromptBudget();
    expect(budget.tryClaim(AppPrompt.widgetPromo), isTrue);
    expect(budget.tryClaim(AppPrompt.calendarTour), isFalse);
    expect(budget.tryClaim(AppPrompt.pushPermission), isFalse);
    expect(budget.hasRoom, isFalse);
  });

  test('no prompt in the session of a first run', () {
    final budget = PromptBudget()..markFirstRun();
    for (final prompt in AppPrompt.values) {
      expect(budget.tryClaim(prompt), isFalse, reason: prompt.name);
    }
  });

  test('a new session has room again', () {
    PromptBudget().tryClaim(AppPrompt.widgetPromo);
    expect(PromptBudget().tryClaim(AppPrompt.calendarTour), isTrue);
  });
}
