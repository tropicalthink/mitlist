import '../../models/finance_models.dart';
import '../../models/group_models.dart';
import '../../utils/household_seniority.dart';

/// Whether [me] may confirm or decline [settlement], by the server's rule
/// (FinanceService.RespondToSettlement): the participant who did not record
/// it, or, once that person has left the household, the receiver or someone
/// in their place: an admin, or with [seniority] (D-82) the longest-standing
/// member unless they are the one paying (nobody clears their own debt to
/// someone who has gone). A former member keeps answering their own
/// payments. An unsynced settlement waits for its sync.
bool canAnswerSettlement(
  Settlement settlement,
  String? me,
  Iterable<GroupMemberProfile> roster, {
  bool seniority = false,
}) {
  if (me == null ||
      settlement.isLocal ||
      settlement.status != SettlementStatus.pending) {
    return false;
  }
  final counterparty = settlement.counterpartyId;
  if (counterparty == me) return true;
  final byId = {for (final m in roster) m.userId: m};
  if (byId[counterparty]?.leftAt == null) return false;
  if (settlement.toUserId == me) return true;
  if (seniority) {
    return longestStanding(roster)?.userId == me && settlement.fromUserId != me;
  }
  return byId[me]?.role == 'admin';
}
