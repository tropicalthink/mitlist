import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/nav_badge_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _me = 'user-1';

ReimbursementSuggestion _owe(String from, String to, int amount) =>
    ReimbursementSuggestion(
      fromUserId: from,
      fromDisplayName: from,
      toUserId: to,
      toDisplayName: to,
      amount: amount,
    );

/// The Money tab's badge as [userId] sees it: they owe Sam, they already paid
/// Alex (waiting for Alex to confirm), and Sam owes Alex.
Future<NavBadgeCounts> _badgeFor(String userId) async {
  final container = ProviderContainer(overrides: [
    cachedGroupsProvider.overrideWith((ref) async => [
          Group(
            id: _groupId,
            name: 'Flat 4B',
            isPersonal: false,
            memberCount: 3,
            createdAt: DateTime.utc(2026, 1, 1),
            updatedAt: DateTime.utc(2026, 1, 1),
          ),
        ]),
    currentUserIdProvider.overrideWith((ref) async => userId),
    cachedCurrentChoresByGroupProvider(_groupId)
        .overrideWith((ref) => Stream.value(const <CurrentChore>[])),
    cachedFinanceSummaryByGroupProvider(_groupId)
        .overrideWith((ref) => Stream.value(FinanceSummary(
              balances: const [],
              reimbursements: [
                _owe(_me, 'sam', 500),
                _owe(_me, 'alex', 1200),
                _owe('sam', 'alex', 9000),
              ],
            ))),
    cachedSettlementsByGroupProvider(_groupId)
        .overrideWith((ref) => Stream.value([
              Settlement(
                id: 's-1',
                groupId: _groupId,
                fromUserId: _me,
                toUserId: 'alex',
                amount: 1200,
                status: SettlementStatus.pending,
                createdBy: _me,
                createdAt: DateTime.utc(2026, 3, 1),
              ),
            ])),
  ]);
  addTearDown(container.dispose);
  container.listen(navBadgeCountsProvider, (_, __) {});
  await container.read(cachedGroupsProvider.future);
  await container.read(currentUserIdProvider.future);
  await container.read(cachedCurrentChoresByGroupProvider(_groupId).future);
  await container.read(cachedFinanceSummaryByGroupProvider(_groupId).future);
  await container.read(cachedSettlementsByGroupProvider(_groupId).future);
  return container.read(navBadgeCountsProvider);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the Money badge counts only payments the caller still has to make',
      () async {
    expect((await _badgeFor(_me)).settlementCount, 1,
        reason: 'Sam is owed; Alex is already paid; Sam owing Alex is theirs');
  });

  test('the Money badge is off for someone who owes nothing', () async {
    expect((await _badgeFor('alex')).settlementCount, 0);
  });
}
