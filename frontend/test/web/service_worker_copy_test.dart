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

  test('a push about the page being looked at stays quiet, except in Safari',
      () async {
    const cases = '''
      const list = { screen: 'listDetail', id: 'l1' };
      const run = async (agent, pages, d) => {
        Object.defineProperty(self, 'navigator',
            { value: { userAgent: agent }, configurable: true });
        globalThis.clients = { matchAll: async () => pages };
        return isOnScreen(d);
      };
      const chrome = 'Mozilla/5.0 Chrome/140.0 Mobile Safari/537.36';
      const on = [{ focused: true, url: 'https://x/lists/l1?add=1' }];
      (async () => {
        const said = [];
        for (const [agent, pages, d] of [
          [chrome, on, list],
          ['Mozilla/5.0 Gecko Firefox/140.0', on, list],
          ['Mozilla/5.0 Version/26.0 Mobile Safari/604.1', on, list],
          [chrome, [{ focused: false, url: 'https://x/lists/l1' }], list],
          [chrome, [{ focused: true, url: 'https://x/lists/l2' }], list],
          [chrome, on, { ...list, copy: '{"template":"list_reminder"}' }],
          [chrome, on, { screen: 'householdHub', entity_type: 'member' }],
        ]) said.push(await run(agent, pages, d));
        console.log(said.join());
      })();
    ''';
    final page =
        File('${Directory.systemTemp.createTempSync('worker').path}/w.js')
          ..writeAsStringSync('globalThis.self = globalThis; '
              'globalThis.addEventListener = () => {}; '
              'globalThis.importScripts = () => {};\n$worker\n$cases');
    addTearDown(() => page.parent.deleteSync(recursive: true));
    final said = await Process.run('node', [page.path]);
    expect(said.stderr, isEmpty);
    expect(said.stdout.toString().trim(),
        'true,true,false,false,false,false,true');
  },
      skip: Process.runSync('sh', ['-c', 'command -v node']).exitCode != 0
          ? 'needs node'
          : false);
}
