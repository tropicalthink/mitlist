import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/group_models.dart';
import '../models/member_claim_models.dart';
import '../utils/member_names.dart';
import 'group_provider.dart';
import 'oauth_provider.dart' show serverFeaturesProvider;
import 'presence_provider.dart' show boardMembersProvider;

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

/// How long after moving in someone is asked whether a guest of their name
/// was them: after that both have been living there.
const _justMovedIn = Duration(days: 7);

/// A guest who lived in the household before the reader moved in, goes by
/// the same first name and may be claimed: most likely the reader, from a
/// browser that forgot them. The server is asked only when there is one.
final myEarlierSelfProvider = FutureProvider.autoDispose
    .family<GroupMemberProfile?, ({String groupId, String meId})>(
        (ref, who) async {
  final roster = await ref.watch(boardMembersProvider(who.groupId).future);
  final me = roster.where((m) => m.userId == who.meId).firstOrNull;
  final since = me?.firstJoinedAt;
  final name = firstNameOf(me).toLowerCase();
  if (since == null ||
      name.isEmpty ||
      DateTime.now().difference(since) > _justMovedIn) {
    return null;
  }
  final prefs = await SharedPreferences.getInstance();
  final alike = roster.where((m) =>
      m.isActive &&
      m.userId != who.meId &&
      // Only guests have a last visit.
      m.lastSeenAt != null &&
      (m.firstJoinedAt?.isBefore(since) ?? false) &&
      firstNameOf(m).toLowerCase() == name &&
      prefs.getBool(_notMeKey(who.meId, m.userId)) != true);
  if (alike.isEmpty) return null;
  final claims = await ref.watch(memberClaimsProvider(who.groupId).future);
  return alike
      .where((m) => claims?.claimable.contains(m.userId) ?? false)
      .firstOrNull;
});

String _notMeKey(String meId, String guestId) => 'not_me:$meId:$guestId';

/// "Someone else": this guest is not asked about again.
Future<void> sayNotMe(String meId, String guestId) async =>
    (await SharedPreferences.getInstance())
        .setBool(_notMeKey(meId, guestId), true);
