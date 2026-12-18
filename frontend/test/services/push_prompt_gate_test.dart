import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/push_prompt_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The notification ask itself is in context now (D-79: the first time a
// housemate's change shows up on a list, `ListHouseholdLines`); the store
// still keeps it to once per device.
void main() {
  test('the store persists the decision across launches', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await PushPromptStore.isDecided(), isFalse);
    await PushPromptStore.markDecided();
    expect(await PushPromptStore.isDecided(), isTrue);
  });
}
