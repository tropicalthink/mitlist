import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/screens/lists/invite_code_screen.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/utils/invite_link.dart';
import 'package:mitlist/utils/list_share.dart';

class _Sse implements SseService {
  final controller = StreamController<SseEvent>.broadcast();

  @override
  Stream<SseEvent> get events => controller.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  testWidgets('whoever holds up the code sees who came in with it',
      (tester) async {
    final sse = _Sse();
    addTearDown(sse.controller.close);
    final roster = [
      const GroupMemberProfile(
          userId: 'me', displayName: 'Sam', role: 'member'),
    ];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sseServiceProvider.overrideWithValue(sse),
        boardMembersProvider.overrideWith((ref, id) async => List.of(roster)),
        inviteLinkBaseProvider.overrideWith((ref) async => 'https://x.test'),
        serverProvidersAnswerProvider
            .overrideWith((ref) async => {'spoken_invites': true}),
        householdInviteProvider.overrideWith((ref, id) async => GroupInvite(
              id: 'i1',
              groupId: id,
              code: 'SUNNY-OTTER-X7WM2K9PQ6R8S',
              expiresAt: DateTime.now().add(const Duration(days: 7)),
              usedBy: null,
              usedAt: null,
              spokenCode: 'NXWX',
            )),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: InviteCodeScreen(groupId: 'g1', householdName: 'Home'),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Good for 48 hours.'), findsOneWidget);

    roster.add(const GroupMemberProfile(
        userId: 'alex', displayName: 'Alex Moreau', role: 'member'));
    sse.controller.add(const SseEvent(
        type: 'member:joined', groupId: 'g2', payload: {'user_id': 'alex'}));
    await tester.pumpAndSettle();
    expect(find.text('Alex joined'), findsNothing, reason: 'another household');

    sse.controller.add(const SseEvent(
        type: 'member:joined', groupId: 'g1', payload: {'user_id': 'alex'}));
    await tester.pumpAndSettle();
    expect(find.text('Alex joined'), findsOneWidget);
    expect(find.text('Good for 48 hours.'), findsNothing);
  });
}
