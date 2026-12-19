import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/screens/money/settlement_response.dart';
import 'package:mitlist/utils/household_seniority.dart';

GroupMemberProfile _m(
  String id, {
  DateTime? joined,
  DateTime? seen,
  DateTime? left,
  String role = 'member',
}) =>
    GroupMemberProfile(
      userId: id,
      displayName: id,
      role: role,
      firstJoinedAt: joined,
      lastSeenAt: seen,
      leftAt: left,
    );

void main() {
  final now = DateTime(2026, 12, 18, 12);

  test('move-in order: earliest first, a tie by user id, unknown last', () {
    final day = DateTime(2025, 3, 1);
    final ordered = byMoveIn([
      _m('z-unknown'),
      _m('b', joined: day),
      _m('c', joined: DateTime(2024, 1, 1)),
      _m('a', joined: day),
    ]);
    expect([for (final m in ordered) m.userId], ['c', 'a', 'b', 'z-unknown']);
  });

  test('the longest-standing member is the earliest still living there', () {
    final roster = [
      _m('founder', joined: DateTime(2020, 1, 1), left: DateTime(2025, 1, 1)),
      _m('sam', joined: DateTime(2023, 1, 1)),
      _m('alex', joined: DateTime(2024, 1, 1)),
    ];
    expect(longestStanding(roster)?.userId, 'sam');
    // A rejoin keeps first_joined_at (the server sends it), so someone who
    // moved back keeps their place.
    expect(movedInAfterSomeone(roster, 'sam'), isTrue,
        reason: 'the founder, though gone, moved in first');
    expect(movedInAfterSomeone([roster[1], roster[2]], 'sam'), isFalse);
    expect(movedInAfterSomeone(roster, 'nobody'), isNull);
  });

  test('a guest is quiet after 7 days unseen, not 6', () {
    expect(
        isQuietGuest(_m('g', seen: now.subtract(const Duration(days: 6))),
            now: now),
        isFalse);
    expect(
        isQuietGuest(_m('g', seen: now.subtract(const Duration(days: 8))),
            now: now),
        isTrue);
    expect(isQuietGuest(_m('account'), now: now), isFalse,
        reason: 'an account has no last-seen day');
  });

  group('who answers a payment to someone who left', () {
    final payment = Settlement(
      id: 's1',
      groupId: 'g',
      fromUserId: 'sam',
      toUserId: 'gone',
      amount: 1200,
      status: SettlementStatus.pending,
      createdBy: 'sam',
      createdAt: DateTime(2026, 12, 1),
    );
    final roster = [
      _m('gone', joined: DateTime(2022, 1, 1), left: DateTime(2026, 12, 2)),
      _m('mira', joined: DateTime(2023, 1, 1)),
      _m('sam', joined: DateTime(2024, 1, 1), role: 'admin'),
    ];

    test('the former member themselves', () {
      expect(canAnswerSettlement(payment, 'gone', roster, seniority: true),
          isTrue);
    });

    test('with seniority: the longest-standing member, not the admin role', () {
      expect(canAnswerSettlement(payment, 'mira', roster, seniority: true),
          isTrue);
      expect(canAnswerSettlement(payment, 'alex', roster, seniority: true),
          isFalse);
    });

    test('never the one paying: nobody clears their own debt to someone gone',
        () {
      final fromMira = Settlement(
        id: 's3',
        groupId: 'g',
        fromUserId: 'mira',
        toUserId: 'gone',
        amount: 700,
        status: SettlementStatus.pending,
        createdBy: 'mira',
        createdAt: DateTime(2026, 12, 1),
      );
      expect(canAnswerSettlement(fromMira, 'mira', roster, seniority: true),
          isFalse);
    });

    test('an older server: the admin', () {
      expect(canAnswerSettlement(payment, 'mira', roster), isFalse);
      final other = Settlement(
        id: 's2',
        groupId: 'g',
        fromUserId: 'mira',
        toUserId: 'gone',
        amount: 500,
        status: SettlementStatus.pending,
        createdBy: 'mira',
        createdAt: DateTime(2026, 12, 1),
      );
      expect(canAnswerSettlement(other, 'sam', roster), isTrue);
    });
  });

  test('an expense involves its payer and the people in its split', () {
    final expense = Expense(
      id: 'e',
      groupId: 'g',
      payerId: 'sam',
      amount: 3000,
      baseAmount: 3000,
      fxRate: 1,
      description: 'Groceries',
      category: 'groceries',
      currency: 'EUR',
      notes: '',
      date: DateTime(2026, 12, 1),
      createdAt: DateTime(2026, 12, 1),
      splits: const [],
    );
    expect(expense.involves('sam'), isTrue);
    expect(expense.involves('mira'), isFalse);
  });
}
