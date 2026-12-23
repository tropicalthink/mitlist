import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/other_tabs.dart';

void main() {
  bool changed(String? key, String? before, String? after) =>
      sessionChangedElsewhere(
        key: key,
        before: before,
        after: after,
        userKey: 'user',
        ownerKey: 'owner',
      );

  test('a tab follows a sign-out, a sign-in and another person', () {
    expect(changed('user', '{"id":"a"}', null), isTrue);
    expect(changed('user', null, '{"id":"a"}'), isTrue);
    expect(changed('owner', 'server a', 'server b'), isTrue);
  });

  test('nothing else reloads a tab', () {
    expect(changed('user', '{"id":"a"}', '{"id":"a","name":"Ann"}'), isFalse);
    expect(changed('owner', null, 'server a'), isFalse);
    expect(changed('theme_mode', 'light', 'dark'), isFalse);
    expect(changed(null, null, null), isFalse);
  });
}
