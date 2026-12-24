import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/router.dart';

void main() {
  test('the last tab reopens only when no address was asked for', () {
    // The app's icon, or the site's front page.
    expect(restoresLastTab(openedAt: '/', openedBranch: 0), isTrue);
    // A reload of Home, a bookmark, a second tab.
    expect(restoresLastTab(openedAt: '/home', openedBranch: 0), isFalse);
    // A link into Money.
    expect(restoresLastTab(openedAt: '/money', openedBranch: 3), isFalse);
    // A notification that opened a tab after a plain start.
    expect(restoresLastTab(openedAt: '/', openedBranch: 3), isFalse);
  });
}
