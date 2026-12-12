import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/l10n/app_localizations_en.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/utils/member_stays.dart';

// D-62: who leaves soon, in one quiet line.
void main() {
  setUpAll(() => initializeDateFormatting('en'));
  final l10n = AppLocalizationsEn();
  final now = DateTime(2027, 1, 5, 14);
  String day(int d) => DateFormat.MMMd('en').format(DateTime(2027, 1, d));

  GroupMemberProfile member(String id, String name, {DateTime? leavesOn}) =>
      GroupMemberProfile(
          userId: id, displayName: name, role: 'member', leavesOn: leavesOn);

  test('nobody leaving soon says nothing', () {
    final members = [
      member('a', 'Aylin Demir'),
      member('b', 'Lea Brandt', leavesOn: DateTime(2027, 3, 1)),
    ];
    expect(stayLine(l10n: l10n, members: members, myUserId: 'a', now: now),
        isNull);
  });

  test('one housemate leaving soon is named with the day', () {
    final members = [
      member('a', 'Aylin Demir'),
      member('b', 'Lea Brandt', leavesOn: DateTime(2027, 1, 10)),
    ];
    expect(stayLine(l10n: l10n, members: members, myUserId: 'a', now: now),
        'Lea leaves on ${day(10)}');
    expect(
        stayLine(
            l10n: l10n,
            members: members,
            myUserId: 'a',
            settleUp: true,
            now: now),
        'Lea leaves on ${day(10)}. Settle up before they go.');
  });

  test('the reader\'s own last day comes first', () {
    final members = [
      member('a', 'Aylin Demir', leavesOn: DateTime(2027, 1, 12)),
      member('b', 'Lea Brandt', leavesOn: DateTime(2027, 1, 10)),
    ];
    expect(stayLine(l10n: l10n, members: members, myUserId: 'a', now: now),
        'You leave on ${day(12)}');
    expect(
        stayLine(
            l10n: l10n,
            members: members,
            myUserId: 'a',
            settleUp: true,
            now: now),
        'You leave on ${day(12)}. Settle up before you go.');
  });

  test('on Money only people with something to settle are named', () {
    final members = [
      member('a', 'Aylin Demir'),
      member('b', 'Lea Brandt', leavesOn: DateTime(2027, 1, 10)),
      member('c', 'Sam Ito', leavesOn: DateTime(2027, 1, 11)),
    ];
    expect(
        stayLine(
            l10n: l10n,
            members: members,
            myUserId: 'a',
            settleUp: true,
            only: {'a', 'c'},
            now: now),
        'Sam leaves on ${day(11)}. Settle up before they go.');
    expect(
        stayLine(
            l10n: l10n,
            members: members,
            myUserId: 'a',
            settleUp: true,
            only: const {},
            now: now),
        isNull);
  });

  // D-55: a big house with people coming and going names a few.
  test('many leaving are named three at a time, soonest first', () {
    final members = [
      for (var i = 0; i < 9; i++)
        member('m$i', 'Mate$i Person', leavesOn: DateTime(2027, 1, 14 - i)),
    ];
    expect(stayLine(l10n: l10n, members: members, myUserId: 'x', now: now),
        'Leaving soon: Mate8, Mate7, Mate6, 6 more');
  });

  test('a former member or a day already over is not mentioned', () {
    final members = [
      GroupMemberProfile(
          userId: 'b',
          displayName: 'Lea Brandt',
          role: 'member',
          leftAt: DateTime(2027, 1, 1),
          leavesOn: DateTime(2027, 1, 10)),
      member('c', 'Sam Ito', leavesOn: DateTime(2027, 1, 4)),
    ];
    expect(stayLine(l10n: l10n, members: members, myUserId: 'a', now: now),
        isNull);
  });

  test('the member list reads leaves_on as a local day', () {
    final m = GroupMemberProfile.fromJson(const {
      'user_id': 'b',
      'display_name': 'Lea Brandt',
      'role': 'member',
      'leaves_on': '2027-01-10',
    });
    expect(m.leavesOn, DateTime(2027, 1, 10));
    expect(
        GroupMemberProfile.fromJson(const {'user_id': 'a'}).leavesOn, isNull);
  });
}
