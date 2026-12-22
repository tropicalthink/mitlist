import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/finance_service.dart';
import '../models/finance_models.dart';
import '../providers/list_provider.dart';
import '../repositories/finance_repository.dart';

final financeServiceProviderAsync = FutureProvider<FinanceService>((ref) async {
  return await FinanceService.create(ref);
});

final financeRepositoryProvider =
    FutureProvider<FinanceRepository>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  final service = await ref.read(financeServiceProviderAsync.future);
  return FinanceRepository(
    db: db,
    remote: service,
    onLocalWrite: ref.watch(syncSchedulerProvider).noteLocalWrite,
  );
});

/// The households whose Money screen is open and fetches its own live
/// changes; see householdLiveProvider.
final liveMoneyScreensProvider = Provider<Set<String>>((ref) => {});

final cachedExpensesByGroupProvider =
    StreamProvider.family<List<Expense>, String>((ref, groupId) async* {
  ref.keepAlive();
  final repo = await ref.watch(financeRepositoryProvider.future);
  yield* repo.watchExpensesByGroup(groupId);
});

final cachedFinanceSummaryByGroupProvider =
    StreamProvider.family<FinanceSummary?, String>((ref, groupId) async* {
  ref.keepAlive();
  final repo = await ref.watch(financeRepositoryProvider.future);
  yield* repo.watchSummaryByGroup(groupId);
});

/// The household's settlements, including ones still queued offline, so a
/// surface can tell which payments are already waiting for confirmation.
final cachedSettlementsByGroupProvider =
    StreamProvider.family<List<Settlement>, String>((ref, groupId) async* {
  ref.keepAlive();
  final repo = await ref.watch(financeRepositoryProvider.future);
  yield* repo.watchSettlements(groupId);
});
