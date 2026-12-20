import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/activity_models.dart';
import 'package:mitlist/utils/ripples.dart';

ActivityLogModel _e(String id, String action,
        {String? user = 'sam',
        String? title,
        String? context,
        String? target,
        DateTime? at,
        DateTime? due}) =>
    ActivityLogModel(
      id: id,
      groupId: 'g1',
      userId: user,
      userName: user,
      action: action,
      entityType: 'member',
      entityId: id,
      title: title,
      context: context,
      targetUserId: target,
      dueAt: due,
      createdAt: at ?? DateTime.utc(2026, 12, 10),
    );

void main() {
  group('ripplesFromFeed', () {
    test('reads every household kind', () {
      final r = ripplesFromFeed([
        _e('1', 'member_joined', user: 'alex', title: 'Alex'),
        _e('2', 'member_restored', target: 'kim'),
        _e('3', 'member_left', user: 'jo'),
        _e('4', 'member_removed', target: 'lee'),
        _e('5', 'member_away',
            target: 'sam', context: '2026-12-20', due: DateTime(2026, 12, 27)),
        _e('6', 'member_merged', user: 'ana', target: 'guest'),
        _e('hc:7', 'household_edited',
            context: 'name,currency,time_zone', title: 'Casa'),
        _e('8', 'expense_added'),
      ], me: 'me');
      expect([
        for (final x in r) (x.id, x.kind)
      ], [
        ('1', RippleKind.join),
        ('2', RippleKind.join),
        ('3', RippleKind.leave),
        ('4', RippleKind.leave),
        ('5', RippleKind.away),
        ('6', RippleKind.merge),
        ('hc:7:name', RippleKind.rename),
        ('hc:7:currency', RippleKind.currency),
        ('hc:7:time_zone', RippleKind.timeZone),
      ]);
      final away = r.firstWhere((x) => x.kind == RippleKind.away);
      expect(away.personId, 'sam');
      expect(away.from, DateTime(2026, 12, 20));
      expect(away.until, DateTime(2026, 12, 27));
      expect(r.firstWhere((x) => x.kind == RippleKind.rename).householdName,
          'Casa');
      expect(r.firstWhere((x) => x.kind == RippleKind.merge).otherId, 'guest');
    });

    test('my own doing, and news about me, is not told back to me', () {
      final r = ripplesFromFeed([
        _e('1', 'member_joined', user: 'me'),
        _e('2', 'member_away', user: 'sam', target: 'me'),
        _e('hc:3', 'household_edited', user: 'me', context: 'name'),
        _e('4', 'member_left', user: 'jo'),
      ], me: 'me');
      expect(r.map((x) => x.id), ['4']);
    });
  });

  test('each kind ripples only into the features it changes', () {
    expect(rippleFeatures[RippleKind.currency], {RippleFeature.money});
    expect(rippleFeatures[RippleKind.rename], {RippleFeature.home});
    expect(rippleFeatures[RippleKind.away],
        {RippleFeature.chores, RippleFeature.calendar});
    for (final kind in RippleKind.values) {
      expect(rippleFeatures[kind], isNotEmpty, reason: '$kind');
    }
  });

  group('RippleLedger', () {
    final now = DateTime.utc(2026, 12, 20, 12);
    final since = DateTime.utc(2026, 12, 1);
    Ripple r(String id, RippleKind kind, DateTime at) =>
        Ripple(id: id, kind: kind, at: at);
    final joined = r('j', RippleKind.join, DateTime.utc(2026, 12, 10));
    final money = r('c', RippleKind.currency, DateTime.utc(2026, 12, 12));
    final before = r('old', RippleKind.join, DateTime.utc(2026, 11, 30));

    test(
        'tells each ripple once per feature, oldest first, nothing before '
        'it began', () {
      var ledger = RippleLedger(since: since);
      final all = [money, joined, before];
      expect(
          ledger.unseen(all, RippleFeature.money, now: now), [joined, money]);
      expect(ledger.unseen(all, RippleFeature.chores, now: now), [joined]);
      ledger = ledger.markSeen(RippleFeature.money, [joined.id, money.id]);
      expect(ledger.unseen(all, RippleFeature.money, now: now), isEmpty);
      expect(ledger.unseen(all, RippleFeature.chores, now: now), [joined],
          reason: 'told in Money is not told in Chores');
    });

    test('older than the window is history, not news', () {
      final ledger = RippleLedger(since: DateTime.utc(2026));
      final stale = r('s', RippleKind.join, now.subtract(kRippleWindow * 2));
      expect(ledger.unseen([stale], RippleFeature.lists, now: now), isEmpty);
    });

    test('round-trips through its pref, letting go of ids no longer news', () {
      final ledger = RippleLedger(since: since)
          .markSeen(RippleFeature.chores, ['j', 'gone'], current: [joined]);
      final back = RippleLedger.decode(ledger.encode(), now: now);
      expect(back.since, since);
      expect(back.seen[RippleFeature.chores], {'j'});
      expect(RippleLedger.prefKey('u1', 'g1'), 'ripple_seen:u1:g1');
    });

    test('a missing or unreadable pref starts from now', () {
      expect(RippleLedger.decode(null, now: now).since, now);
      expect(RippleLedger.decode('{nope', now: now).since, now);
    });
  });
}
