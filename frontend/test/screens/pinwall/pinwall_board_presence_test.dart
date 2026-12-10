import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/screens/pinwall/pinwall_board_presence.dart';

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
}
