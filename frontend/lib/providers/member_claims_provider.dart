import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/member_claim_models.dart';
import 'group_provider.dart';
import 'oauth_provider.dart' show serverFeaturesProvider;

/// The household's open "That was me" claims and the guests the reader may
/// claim (D-83); null on a server without `member_merge` or when it cannot
/// be read. Screens invalidate it on roster events.
final memberClaimsProvider =
    FutureProvider.autoDispose.family<MemberClaims?, String>(
  (ref, groupId) async {
    final merge = ref.watch(
            serverFeaturesProvider.select((f) => f.valueOrNull?.memberMerge)) ??
        false;
    if (!merge) return null;
    try {
      final svc = await ref.watch(groupServiceProviderAsync.future);
      return await svc.memberClaims(groupId);
    } catch (_) {
      return null;
    }
  },
);
