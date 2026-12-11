import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/screens/pinwall/pinwall_board_presence.dart';
import 'package:mitlist/theme/theme.dart';

const _groupId = 'group-1';
const _me = 'user-me';
const _housemate = 'user-2';

void main() {
  testWidgets(
      'the live dot pulses when the board opens and when someone arrives, '
      'then rests without drawing frames', (tester) async {
    final online = StreamController<Set<String>>();
    addTearDown(online.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineMemberIdsProvider(_groupId)
              .overrideWith((ref) => online.stream),
          boardMembersProvider(_groupId).overrideWith(
            (ref) async => const [
              GroupMemberProfile(userId: _me, displayName: 'Me', role: 'admin'),
              GroupMemberProfile(
                userId: _housemate,
                displayName: 'Sam',
                role: 'member',
              ),
            ],
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BoardPresenceBar(groupId: _groupId, meId: _me, dark: false),
          ),
        ),
      ),
    );

    online.add({_me});
    await tester.pump();
    await tester.pump();
    expect(find.byType(BoardPresenceBar), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'pulsing');

    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'at rest');

    online.add({_me, _housemate});
    await tester.pump();
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'Sam arrived');

    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'at rest');
  });

  // The initials on each avatar are text: they reach 4.5:1 on its colour,
  // and the live dot is the theme's success colour, in light and dark.
  for (final dark in [false, true]) {
    testWidgets(
        'avatar initials reach 4.5:1 and the live dot is the success colour '
        '(${dark ? 'dark' : 'light'})', (tester) async {
      final theme = dark ? MitlistTheme.dark : MitlistTheme.light;
      const roster = [
        GroupMemberProfile(userId: _me, displayName: 'Me', role: 'admin'),
        GroupMemberProfile(userId: 'u-2', displayName: 'Sam', role: 'member'),
        GroupMemberProfile(userId: 'u-3', displayName: 'Ana', role: 'member'),
        GroupMemberProfile(userId: 'u-4', displayName: 'Kai', role: 'member'),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            onlineMemberIdsProvider(_groupId).overrideWith(
                (ref) => Stream.value({for (final m in roster) m.userId})),
            boardMembersProvider(_groupId).overrideWith((ref) async => roster),
          ],
          child: MaterialApp(
            theme: theme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Scaffold(
                body:
                    BoardPresenceBar(groupId: _groupId, meId: _me, dark: dark),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final bar = find.byType(BoardPresenceBar);
      final initials =
          find.descendant(of: bar, matching: find.byType(Text)).evaluate();
      expect(initials, hasLength(roster.length));
      for (final element in initials) {
        final text = element.widget as Text;
        Color? fill;
        element.visitAncestorElements((a) {
          final w = a.widget;
          final d = w is Container
              ? w.decoration
              : (w is DecoratedBox ? w.decoration : null);
          if (d is BoxDecoration && d.color != null) {
            fill = d.color;
            return false;
          }
          return true;
        });
        final ink = text.style!.color!;
        final ratio = _contrast(ink, fill!);
        expect(ratio, greaterThanOrEqualTo(4.5),
            reason: '"${text.data}": ${ratio.toStringAsFixed(2)}:1');
      }

      final dots = find
          .descendant(
            of: bar,
            matching: find.byWidgetPredicate((w) =>
                w is Container &&
                w.child == null &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).shape == BoxShape.circle),
          )
          .evaluate()
          .map((e) =>
              ((e.widget as Container).decoration as BoxDecoration).color);
      expect(dots, [theme.colorScheme.tertiary]);
    });
  }
}

/// WCAG 2.x contrast ratio between two opaque colours.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
