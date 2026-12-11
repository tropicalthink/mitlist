import '../../models/finance_models.dart';
import '../../models/group_models.dart';

/// Whether [me] may confirm or decline [settlement], by the server's rule
/// (FinanceService.RespondToSettlement): the participant who did not record
/// it, or, once that person has left the household, the receiver or an
/// admin in their place. An unsynced settlement waits for its sync.
bool canAnswerSettlement(
  Settlement settlement,
  String? me,
  Iterable<GroupMemberProfile> roster,
) {
  if (me == null ||
      settlement.isLocal ||
      settlement.status != SettlementStatus.pending) {
    return false;
  }
  final counterparty = settlement.counterpartyId;
  if (counterparty == me) return true;
  final byId = {for (final m in roster) m.userId: m};
  if (byId[counterparty]?.leftAt == null) return false;
  return settlement.toUserId == me || byId[me]?.role == 'admin';
}
