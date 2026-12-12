import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Web push shows what `web/service_worker.js` makes of a payload. Every
/// notification the server words (a template) needs the app's wording there
/// too, or a web user reads the server's English; every screen a
/// notification opens needs a route, or the tap lands on `/`.
void main() {
  final worker = File('web/service_worker.js').readAsStringSync();
  final payload = File('../backend/internal/models/notification_payload.go')
      .readAsStringSync();

  test('every server template has the app\'s wording in the service worker',
      () {
    final templates = RegExp(r'NotificationTemplate\w+\s*=\s*"(\w+)"')
        .allMatches(payload)
        .map((m) => m.group(1)!)
        .toList();
    expect(templates, isNotEmpty);
    for (final template in templates) {
      expect(
          worker.contains(RegExp('\\b$template\\s*:')) ||
              worker.contains("case '$template':") ||
              worker.contains("copy.template === '$template'"),
          isTrue,
          reason: '$template has no copy in service_worker.js');
    }
  });

  test('every notification screen opens its page from a web push', () {
    final screens = RegExp(r'Screen\w+\s*=\s*"(\w+)"')
        .allMatches(payload)
        .map((m) => m.group(1)!)
        .toList();
    expect(screens, contains('weeklySummary'));
    for (final screen in screens) {
      expect(worker, contains("case '$screen':"),
          reason: '$screen opens / from a web push');
    }
  });
}
