import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Chats read an invite link without running the app: the web server gives
/// them the page that says who invites to what (GET /invites/{code}/card).
void main() {
  final conf = File('nginx/default.conf.template').readAsStringSync();
  final readers = RegExp(
      RegExp(r'\$mitlist_link_reader \{[^}]*"~\*([^"]+)" 1;')
          .firstMatch(conf)![1]!,
      caseSensitive: false);
  final invite =
      RegExp(RegExp(r'location ~ "(\^/join/[^"]+)"').firstMatch(conf)![1]!);

  test('the programs that read links for chats are known', () {
    for (final agent in [
      'WhatsApp/2.23.20.0 A',
      'TelegramBot (like TwitterBot)',
      'facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)',
      // iMessage.
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_11_1) AppleWebKit/601.2.4 '
          '(KHTML, like Gecko) Version/9.0.1 Safari/601.2.4 '
          'facebookexternalhit/1.1 Facebot Twitterbot/1.0',
      'Slackbot-LinkExpanding 1.0 (+https://api.slack.com/robots)',
      'Mozilla/5.0 (compatible; Discordbot/2.0; +https://discordapp.com)',
    ]) {
      expect(readers.hasMatch(agent), isTrue, reason: agent);
    }
  });

  test('a person always gets the app, inside a chat app too', () {
    for (final agent in [
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, '
          'like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) '
          'AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 '
          '[FBAN/FBIOS;FBAV/420.0;FBBV/1;FBDV/iPhone15,2]',
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) '
          'AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 '
          'Instagram 300.0.0.0',
      'Mozilla/5.0 (Linux; Android 14; Pixel 8; wv) AppleWebKit/537.36 '
          'Chrome/126.0 Mobile Safari/537.36 Telegram-Android/10.14.5',
    ]) {
      expect(readers.hasMatch(agent), isFalse, reason: agent);
    }
  });

  test('only an invite is described, never someone\'s own code', () {
    expect(invite.hasMatch('/join/BOLD-MAPLE-7K2QX9PLMN4RT'), isTrue);
    expect(invite.hasMatch('/join/K7PM-3XQD'), isFalse);
    expect(invite.hasMatch('/join/KRMP'), isFalse);
  });
}
