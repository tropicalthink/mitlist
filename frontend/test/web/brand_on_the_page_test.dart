import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mitlist/screens/auth/session_bootstrap_screen.dart';
import 'package:mitlist/screens/auth/welcome_screen.dart';
import 'package:mitlist/theme/spacing.dart';
import 'package:mitlist/widgets/spinner.dart';

/// The browser's own pages (loading, an invitation) show the squirrel and the
/// name before the app is there: the brand's drawing itself, at the size and
/// place the app shows them when it takes over. And the tab, a push and the
/// saved app name the icons that are there.
void main() {
  final index = File('web/index.html').readAsStringSync();
  final invite = File('web/invite_page.js').readAsStringSync();

  test('the page draws the squirrel and the name as brand/mark/lockup.svg', () {
    final lockup = File('../brand/mark/lockup.svg').readAsStringSync();
    final inner = lockup
        .substring(lockup.indexOf('\n') + 1, lockup.lastIndexOf('</svg>'))
        .trim();
    // The name is the last group; in the page it takes the page's ink.
    final name = inner.indexOf('<g transform="translate(284 80.1)');
    expect(name, greaterThan(0));
    final drawn = inner.substring(0, name) +
        inner
            .substring(name)
            .replaceAll('fill="#221B17"', 'fill="currentColor"');
    expect(
        index,
        contains('<symbol id="mitlist-mark" viewBox="0 0 902 256">'
            '$drawn</symbol>'));
    expect('#F97316'.allMatches(drawn.substring(name)), hasLength(1),
        reason: 'the first dot is the squirrel\'s orange');
  });

  test('loading shows them where the app does while it restores a session', () {
    expect(
        index,
        contains('<div id="loading" aria-hidden="true">'
            '<svg class="lockup" viewBox="0 0 902 256" role="img" '
            'aria-label="mitlist"><use href="#mitlist-mark"/></svg>'
            '<svg class="spin" viewBox="0 0 64 64" aria-hidden="true">'
            '<g class="sq"><g class="sq-t"><use href="#mitlist-tail"/></g>'
            '<g class="sq-a"><use href="#mitlist-acorn"/></g></g></svg>'
            '</div>'));
    const height = SessionBootstrapScreen.markHeight;
    expect(index, contains('#loading .lockup { display: block; height: 48px;'));
    expect(height, 48);
    // What the page says when it is stuck hangs under the mark.
    expect(index, contains('margin-top: ${(height / 2 + 16).round()}px;'));
    // The spinner: under the mark by the app's gap, in the middle of the
    // room the app gives its own.
    final spinner = AppSpinner.dimensionOf(AppSpinnerSize.md).round();
    final under = (height / 2 +
            MitlistSpacing.lg +
            (SessionBootstrapScreen.spinnerRoom - spinner) / 2)
        .round();
    expect(
        index,
        contains('#loading .spin { position: absolute; top: 50%; left: 50%; '
            'width: ${spinner}px; height: ${spinner}px; '
            'margin: ${under}px 0 0 -${spinner ~/ 2}px; }'));
    // Stuck, nothing is loading: the spinner goes.
    expect(invite, contains("loading.querySelector('.spin')"));
  });

  test('the spinner on the page is the kit\'s: its shapes and its motion', () {
    String part(String svg, String from, String to) {
      final start = svg.indexOf(from) + from.length;
      return svg.substring(start, svg.indexOf(to, start));
    }

    final colour = File('../brand/mark/spinner.svg').readAsStringSync();
    final ink = File('../brand/mark/spinner-one-colour.svg')
        .readAsStringSync()
        .replaceAll('fill="#221B17"', 'fill="currentColor"');
    // Every keyframe, and what reduced motion does instead.
    final css = part(colour, '<style>', '</style>');
    expect(css, contains('@keyframes sq-t{'));
    expect(css, contains('prefers-reduced-motion:reduce'));
    expect(index, contains('<style>$css</style>'));
    expect(
        index,
        contains('<defs>'
            '<g id="mitlist-tail">'
            '${part(colour, '<g class="sq-t">', '</g><g class="sq-a">')}</g>'
            '<g id="mitlist-acorn">'
            '${part(colour, '<g class="sq-a">', '</g></g></svg>')}</g>'
            '<g id="mitlist-tail-ink">'
            '${part(ink, '<g class="sq1-t">', '</g><g class="sq1-a">')}</g>'
            '<g id="mitlist-acorn-ink">'
            '${part(ink, '<g class="sq1-a">', '</g></g></svg>')}</g>'
            '</defs>'));
    expect('currentColor'.allMatches(part(index, '<defs>', '</defs>')),
        hasLength(2));
    // A button of the invite page that is busy shows it in its label's ink.
    expect(
        invite,
        contains('<g class="sq-t"><use href="#mitlist-tail-ink"/></g>'
            "' +\n      '"
            '<g class="sq-a"><use href="#mitlist-acorn-ink"/></g>'));
    expect(invite, isNot(contains('invite-turn')));
  });

  test('an invitation shows them as the app\'s own invitation page does', () {
    expect(invite, contains('<use href="#mitlist-mark"/>'));
    expect(invite, contains('role="img" aria-label="mitlist"'));
    expect(
        invite,
        contains('#invite .logo svg{display:block;'
            'height:${kInviteMarkHeight.round()}px;'));
  });

  test('a link pasted in a chat shows the name, the line and the squirrel', () {
    final picture = RegExp(r'<meta property="og:image" content="/([^"]+)">')
        .firstMatch(index)![1]!;
    final card = img.decodePng(File('web/$picture').readAsBytesSync())!;
    expect((card.width, card.height), (1200, 630));
    expect(index, contains('<meta property="og:image:width" content="1200">'));
    expect(index, contains('<meta property="og:image:height" content="630">'));
    // Chats drop a picture that is too heavy.
    expect(File('web/$picture').lengthSync(), lessThan(300 * 1024));
    expect(
        index,
        contains('<meta property="og:title" '
            'content="mitlist: the trick to living together">'));
  });

  test('the tab has the hand-placed 16 and the smooth 32', () {
    for (final (file, side) in [('favicon.png', 16), ('favicon-32.png', 32)]) {
      expect(
          index,
          contains('<link rel="icon" type="image/png" '
              'sizes="${side}x$side" href="$file"/>'));
      final picture = img.decodePng(File('web/$file').readAsBytesSync())!;
      expect((picture.width, picture.height), (side, side), reason: file);
    }
  });

  test('a push shows the app\'s icon and the one-ink squirrel as its badge',
      () {
    final worker = File('web/service_worker.js').readAsStringSync();
    expect(worker, contains("icon: '/icons/Icon-192.png',"));
    expect(worker, contains("badge: '/icons/badge-96.png',"));
    final badge =
        img.decodePng(File('web/icons/badge-96.png').readAsBytesSync())!;
    expect((badge.width, badge.height), (96, 96));
    // One ink: a status bar draws only where it is not clear.
    final inks = {
      for (final p in badge)
        if (p.a > 0) (p.r, p.g, p.b),
    };
    expect(inks, hasLength(1));
  });

  test('every file saved by its name is one the saved app answers for', () {
    final tool = File('tool/finish_web_build.dart').readAsStringSync();
    final list = RegExp(r'for \(final name in \[([^\]]*)\]\)\s*File\(')
        .firstMatch(tool)![1]!;
    final saved =
        RegExp(r"'([^']+)'").allMatches(list).map((m) => m[1]!).toList();
    expect(
        saved,
        containsAll([
          'favicon.png',
          'favicon-32.png',
          'icons/Icon-192.png',
          'icons/badge-96.png',
        ]));
    final named = RegExp(RegExp(r'const NAMED =\s*/(.*)/;')
        .firstMatch(File('web/offline_worker.js').readAsStringSync())![1]!
        .replaceAll(r'\/', '/'));
    for (final file in saved) {
      expect(
          File('web/$file').existsSync() || file.endsWith('.dart.js'), isTrue,
          reason: file);
      expect(named.hasMatch('/$file'), isTrue, reason: file);
    }
  });
}
