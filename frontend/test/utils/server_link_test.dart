import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/config/api_config.dart';
import 'package:mitlist/config/api_level.dart';
import 'package:mitlist/utils/server_link.dart';

void main() {
  tearDown(() {
    ApiConfig.setRuntimeBaseUrl(null);
    ApiConfig.debugIsWeb = null;
  });

  group('readServerLink', () {
    test('an invite of someone\'s own server keeps its address', () {
      final link = readServerLink(
          'Join us on mitlist: https://lists.example.org/join/sunny-taco-42 (code SUNNY-TACO-42)')!;
      expect(link.server, 'https://lists.example.org');
      expect(link.invite, 'SUNNY-TACO-42');
      expect(link.host, 'lists.example.org');
    });

    test('the app form of the same link', () {
      final link = readServerLink(
          'mitlist:///join/ABCD-1234?server=https%3A%2F%2Flists.example.org%3A8443')!;
      expect(link.server, 'https://lists.example.org:8443');
      expect(link.invite, 'ABCD-1234');
    });

    test('a server\'s own code has no invite', () {
      final link = readServerLink('https://pi.tail1234.ts.net/connect')!;
      expect(link.server, 'https://pi.tail1234.ts.net');
      expect(link.invite, isNull);
    });

    test('the hosted app is the server the app was built for', () {
      expect(readServerLink('https://app.mitlist.me/join/ABCD-1234')!.server,
          isNull);
      expect(
          readServerLink('https://mitlist.me/join/ABCD-1234')!.server, isNull);
    });

    test('a code alone, another page or no link at all is none', () {
      for (final text in [
        'ABCD-1234',
        'mitlist:///join/ABCD-1234',
        'https://example.org/menu',
        'hello',
        '',
      ]) {
        expect(readServerLink(text), isNull, reason: text);
      }
    });
  });

  test('serverAddress reads what people type', () {
    expect(serverAddress('lists.example.org'), 'https://lists.example.org');
    expect(serverAddress(' https://lists.example.org/ '),
        'https://lists.example.org');
    expect(serverAddress('https://lists.example.org/you/about'),
        'https://lists.example.org');
    expect(
        serverAddress('http://192.168.1.20:8080'), 'http://192.168.1.20:8080');
    for (final no in ['', 'pi', 'my server', 'ftp://example.org']) {
      expect(serverAddress(no), isNull, reason: no);
    }
  });

  group('connectRedirect in the phone app', () {
    String? go(String path, {String? webApp}) => connectRedirect(
          Uri.parse(path),
          isWeb: false,
          webAppUrl: () => webApp,
        );
    const theirs = 'https%3A%2F%2Flists.example.org';

    test('an invite of another server asks first', () {
      expect(go('/join/ABCD-1234?server=$theirs'),
          '/connect?server=$theirs&invite=ABCD-1234');
    });

    test('on that server already, it is an ordinary invite', () {
      ApiConfig.setRuntimeBaseUrl('https://lists.example.org');
      expect(go('/join/ABCD-1234?server=$theirs'), isNull);
      expect(go('/connect?server=$theirs&invite=ABCD-1234'), '/join/ABCD-1234');
      expect(go('/connect?server=$theirs'), '/home');
    });

    test('an API at another address than its web app counts as one', () {
      ApiConfig.setRuntimeBaseUrl('https://api.example.org');
      expect(
          go('/join/ABCD-1234?server=$theirs',
              webApp: 'https://lists.example.org'),
          isNull);
    });

    test('other links are left alone', () {
      expect(go('/join/ABCD-1234'), isNull);
      expect(go('/lists?server=1'), isNull);
      expect(go('/connect'), '/home');
    });
  });

  test('in a browser only a server\'s own web app has the page', () {
    ApiConfig.debugIsWeb = true;
    expect(connectRedirect(Uri.parse('/connect'), isWeb: true), isNull);
    expect(inAppPath('/join/ABCD-1234'), startsWith('/join/ABCD-1234?server='));
    ApiConfig.setRuntimeBaseUrl('https://elsewhere.example.org');
    expect(connectRedirect(Uri.parse('/connect'), isWeb: true), '/home');
    expect(inAppPath('/join/ABCD-1234'), '/join/ABCD-1234');
  });

  test('which of the two is behind', () {
    expect(ServerFit.of(null), ServerFit.match);
    expect(ServerFit.of({}), ServerFit.serverOlder);
    expect(ServerFit.of({'api_level': kApiLevel}), ServerFit.match);
    expect(ServerFit.of({'api_level': kApiLevel + 1}), ServerFit.appOlder);
  });
}
