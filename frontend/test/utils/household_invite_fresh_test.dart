import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/screens/lists/invite_code_screen.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/utils/invite_link.dart';
import 'package:mitlist/utils/list_share.dart';

// One invite is handed out per household and app run; one that could not be
// made, or no longer works, must not be handed out again.

class _Groups implements GroupService {
  final answers = <GroupInvite Function()>[];
  int asked = 0;

  @override
  Future<GroupInvite> inviteMember(
          String groupId, InviteMemberRequest request) async =>
      answers[asked++]();

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnimplementedError('${i.memberName}');
}

GroupInvite _invite(String spoken, {required Duration spokenFor}) =>
    GroupInvite(
      id: spoken,
      groupId: 'g1',
      code: 'LONG$spoken',
      expiresAt: DateTime.now().add(const Duration(days: 7)),
      usedBy: null,
      usedAt: null,
      spokenCode: spoken,
      spokenExpiresAt: DateTime.now().add(spokenFor),
    );

void main() {
  late _Groups groups;
  late WidgetRef ref;
  late BuildContext context;

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(ProviderScope(
        overrides: [
          groupServiceProviderAsync.overrideWith((ref) async => groups),
          inviteLinkBaseProvider.overrideWith((ref) async => 'https://x.test'),
          serverProvidersAnswerProvider
              .overrideWith((ref) async => {'spoken_invites': true}),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(builder: (c, r, _) {
            ref = r;
            context = c;
            return const Scaffold();
          }),
        ),
      ));

  setUp(() => groups = _Groups());

  testWidgets('an invite that could not be made is asked for again',
      (tester) async {
    groups.answers.addAll([
      () => throw Exception('offline'),
      () => _invite('MOLE', spokenFor: const Duration(hours: 48)),
    ]);
    await pump(tester);
    await expectLater(freshHouseholdInvite(ref, 'g1'), throwsException);
    // Online again, the same tap works.
    expect((await freshHouseholdInvite(ref, 'g1')).spokenCode, 'MOLE');
  });

  testWidgets('Show a code never shows letters that stopped working',
      (tester) async {
    groups.answers.addAll([
      () => _invite('DEAD', spokenFor: const Duration(minutes: -5)),
      () => _invite('MOLE', spokenFor: const Duration(hours: 48)),
    ]);
    await pump(tester);
    // Handed out two days ago in the same run of the app.
    await ref.read(householdInviteProvider('g1').future);
    unawaited(
        InviteCodeScreen.show(context, groupId: 'g1', householdName: 'Home'));
    await tester.pumpAndSettle();
    expect(groups.asked, 2);
    expect(find.textContaining('DEAD'), findsNothing);
  });
}
