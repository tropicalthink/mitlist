import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/utils/live_events.dart';

SseEvent _event(String type) =>
    SseEvent(type: type, groupId: 'g1', payload: const {});

void main() {
  test('an open feed reads again for what it has a line for', () {
    // "Mira added the section Upstairs" is a line of its own.
    expect(_event('group:sections_changed').changesFeed, isTrue);
    expect(_event('group:updated').changesFeed, isTrue);
    expect(_event('member:joined').changesFeed, isTrue);
    expect(_event('pinwall:post_moved').changesFeed, isFalse);
    expect(_event('presence:delta').changesFeed, isFalse);
  });
}
