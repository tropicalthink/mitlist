import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/section_models.dart';
import '../services/section_service.dart';
import '../widgets/member_search.dart' show isBigHousehold;
import 'group_provider.dart' show cachedGroupsProvider;
import 'list_provider.dart' show sseServiceProvider;
import 'oauth_provider.dart';

final sectionServiceProvider =
    FutureProvider<SectionService>((ref) => SectionService.connect(ref));

/// A household's sections (plans/064). Empty on a server without them, for
/// a household that has none, or when they cannot be read: everything then
/// looks and behaves as it did before sections. Read again when a housemate
/// changes them.
final householdSectionsProvider =
    FutureProvider.family<List<HouseholdSection>, String>((ref, groupId) async {
  final features = await ref.watch(serverFeaturesProvider.future);
  if (!features.sections) return const [];
  final service = await ref.watch(sectionServiceProvider.future);
  final sub = ref.read(sseServiceProvider).events.listen((event) {
    if (event.groupId != groupId) return;
    if (event.type == 'group:sections_changed' || event.isResync) {
      ref.invalidateSelf();
    }
  });
  ref.onDispose(sub.cancel);
  try {
    return await service.list(groupId);
  } catch (_) {
    return const [];
  }
});

/// The sections a screen shows for [groupId]: none, and nothing asked of the
/// server, unless the household is big (plans/064). A small household never
/// pays for sections, and one that shrank keeps its sections on the server.
List<HouseholdSection> watchSectionsOfBigHousehold(
    WidgetRef ref, String groupId) {
  final groups = ref.watch(cachedGroupsProvider).valueOrNull ?? const [];
  final count =
      groups.where((g) => g.id == groupId).firstOrNull?.memberCount ?? 0;
  if (!isBigHousehold(count)) return const [];
  return ref.watch(householdSectionsProvider(groupId)).valueOrNull ?? const [];
}
