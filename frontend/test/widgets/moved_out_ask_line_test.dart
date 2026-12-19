import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/external_calendar_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/widgets/moved_out_ask_line.dart';

// The person someone said moved out (D-82) sees one calm line on Home with
// both answers; nobody else does, and an older server shows nothing.

const _home = '11111111-1111-1111-1111-111111111111';
const _alex = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const _sam = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';

ServerFeatures _features(bool seniority) => (
      email: true,
      pinwallReminderEdit: true,
      memberStay: true,
      mealPlanEntries: true,
      sections: false,
      expenseSplitEdit: true,
      recipeContentEdit: true,
      recurringAnchorDay: false,
      guestStart: false,
      spokenInvites: false,
      householdSeniority: seniority,
      memberMerge: false,
    );

class _Groups implements GroupService {
  _Groups(this.members);
  List<GroupMemberProfile> members;
  final calls = <String>[];

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async =>
      List.of(members);

  @override
  Future<void> cancelMovedOut(String groupId, String userId) async {
    calls.add('still-here $userId');
    members = [
      for (final m in members)
        m.userId == userId
            ? m.copyWith(clearLeavesOn: true, clearLeaveRequest: true)
            : m,
    ];
  }

  @override
  Future<DateTime?> setMemberStay(
      String groupId, String userId, DateTime? leavesOn) async {
    calls.add('stay $userId ${leavesOn?.toIso8601String().substring(0, 10)}');
    members = [
      for (final m in members)
        m.userId == userId ? m.copyWith(clearLeaveRequest: true) : m,
    ];
    return leavesOn;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

List<GroupMemberProfile> _asked({String by = _alex}) => [
      GroupMemberProfile(
        userId: _alex,
        displayName: 'Alex Moreau',
        role: 'member',
        firstJoinedAt: DateTime(2025, 8, 1),
      ),
      GroupMemberProfile(
        userId: _sam,
        displayName: 'Sam Rivera',
        role: 'admin',
        firstJoinedAt: DateTime(2024, 1, 1),
        leavesOn: DateTime(2026, 12, 25),
        leaveRequestedBy: by,
      ),
    ];

Future<void> _pump(
  WidgetTester tester,
  _Groups groups, {
  String me = _sam,
  bool seniority = true,
}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      groupServiceProviderAsync.overrideWith((ref) async => groups),
      currentUserIdProvider.overrideWith((ref) async => me),
      serverFeaturesProvider.overrideWith((ref) async => _features(seniority)),
    ],
    child: const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: MovedOutAskLine(groupId: _home)),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('"I still live here" cancels it and the line goes',
      (tester) async {
    final groups = _Groups(_asked());
    await _pump(tester, groups);
    expect(find.text('Alex says you moved out. You leave on Dec 25'),
        findsOneWidget);
    await tester.tap(find.text('I still live here'));
    await tester.pumpAndSettle();
    expect(groups.calls, ['still-here $_sam']);
    expect(find.byKey(const ValueKey('moved-out-ask-line')), findsNothing);
    expect(find.text('Got it: you still live here'), findsOneWidget);
  });

  testWidgets('"That\'s right" keeps the day as their own', (tester) async {
    final groups = _Groups(_asked());
    await _pump(tester, groups);
    await tester.tap(find.text("That's right"));
    await tester.pumpAndSettle();
    expect(groups.calls, ['stay $_sam 2026-12-25']);
    expect(find.byKey(const ValueKey('moved-out-ask-line')), findsNothing);
  });

  testWidgets('housemates, and the one who asked, see no line', (tester) async {
    await _pump(tester, _Groups(_asked()), me: _alex);
    expect(find.byKey(const ValueKey('moved-out-ask-line')), findsNothing);
  });

  testWidgets('a last day the person set themselves is no ask', (tester) async {
    await _pump(tester, _Groups(_asked(by: _sam)));
    expect(find.byKey(const ValueKey('moved-out-ask-line')), findsNothing);
  });

  testWidgets('an older server shows nothing', (tester) async {
    await _pump(tester, _Groups(_asked()), seniority: false);
    expect(find.byKey(const ValueKey('moved-out-ask-line')), findsNothing);
  });
}
