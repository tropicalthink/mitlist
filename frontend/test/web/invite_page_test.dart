import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/accent.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/utils/server_link.dart';

/// web/invite_page.js draws the invite before the app is there, so it carries
/// its own copy of a few words, and index.html of a few colours.
void main() {
  final script = File('web/invite_page.js').readAsStringSync();
  final index = File('web/index.html').readAsStringSync();

  final words = {
    'tagline': 'welcomeTagline',
    'invited': 'welcomeInviteHeadline',
    'from': 'welcomeInviteFrom',
    'joinToShare': 'welcomeInviteJoin',
    'name': 'inviteJoinNameLabel',
    'hint': 'inviteJoinNameHint',
    'join': 'inviteJoinHousehold',
    'joining': 'authJoinJoining',
    'note': 'inviteJoinGuestNote',
    'google': 'authLoginGoogle',
    'apple': 'authLoginApple',
    'signIn': 'authJoinSignInToJoin',
    'openApp': 'openInAppButton',
    'offline': 'commonCheckConnection',
    'retry': 'commonRetry',
  };

  for (final language in ['en', 'de', 'fr', 'es', 'nl']) {
    test('the page says in $language what the app says', () {
      final arb =
          jsonDecode(File('lib/l10n/app_$language.arb').readAsStringSync())
              as Map<String, dynamic>;
      final block = RegExp('\\n    $language: \\{([\\s\\S]*?)\\n    \\},')
          .firstMatch(script)![1]!;
      final page = {
        for (final m in RegExp(r'^\s*(\w+): (".*"),$', multiLine: true)
            .allMatches(block))
          m[1]!: jsonDecode(m[2]!) as String,
      };
      words.forEach((key, message) => expect(page[key], arb[message],
          reason: '$key is not $message (lib/l10n/app_$language.arb)'));
      // Said only here: the app itself does not start without them.
      expect(page['storage'], allOf(contains('mitlist'), contains('ookies')));
      final counted = arb['welcomeInviteTo'] as String;
      expect(counted, contains('=1{${page['toOne']}}'));
      expect(counted, contains('other{${page['toMany']}}'));
    });
  }

  test('the way into the phone app names someone\'s own server', () {
    expect(
        script, contains("'?server=' + encodeURIComponent(location.origin)"));
    expect(
        readServerLink(
                'mitlist:///join/ABCD-1234?server=https%3A%2F%2Fa.example')!
            .server,
        'https://a.example');
  });

  String css(Color c) =>
      '#${c.toARGB32().toRadixString(16).substring(2)}'.toUpperCase();

  test('the page starts in the theme\'s colours', () {
    final light = MitlistTheme.lightWith(MitlistAccent.defaultAccent);
    final dark = MitlistTheme.darkWith(MitlistAccent.defaultAccent);
    // In the order they are written: light, chosen dark, the system's dark.
    final blocks = RegExp(r'--surface:[\s\S]*?\}')
        .allMatches(index)
        .map((m) => m[0]!)
        .toList();
    expect(blocks, hasLength(3));
    expect(blocks[1].replaceAll(RegExp(r'\s+'), ' '),
        blocks[2].replaceAll(RegExp(r'\s+'), ' '));
    for (final (theme, block) in [(light, blocks[0]), (dark, blocks[1])]) {
      final scheme = theme.colorScheme;
      final tones = theme.extension<MitlistTones>()!;
      for (final (name, colour) in [
        ('surface', scheme.surface),
        ('raised', theme.inputDecorationTheme.fillColor!),
        ('ink', scheme.onSurface),
        ('muted', scheme.onSurfaceVariant),
        ('control', scheme.outline),
        ('accent', scheme.primary),
        ('accentText', tones.primaryText),
        ('error', scheme.error),
        ('line', scheme.outlineVariant),
        ('hint', theme.inputDecorationTheme.hintStyle!.color!),
      ]) {
        expect(block, contains('--$name: ${css(colour)};'),
            reason: '$name, ${scheme.brightness.name}');
      }
    }
  });
}
