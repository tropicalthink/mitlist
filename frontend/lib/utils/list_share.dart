import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';
import '../models/group_models.dart';
import '../models/list_models.dart';
import '../providers/auth_provider.dart';
import '../providers/billing_provider.dart' show householdEntitlementProvider;
import '../providers/group_provider.dart';
import '../providers/outbox_provider.dart' show sendQueuedChangesNow;
import '../services/api_error_mapper.dart';
import '../sheets/your_name_sheet.dart';
import '../widgets/app_toast.dart';
import '../widgets/list/list_share_card.dart';
import 'friendly_error.dart';
import 'invite_link.dart';
import 'list_item_edit.dart' show formatItemAmount;
import 'share_text.dart';

/// How many open items a shared list names before "…and N more".
const kListShareShownItems = 5;

/// "Bread 2×", "Milk 2 l": an item as the message names it.
String sharedLine(ListItem item, {String? locale}) {
  if (item.quantity <= 1 && item.unit.isEmpty) return item.name;
  final amount = formatItemAmount(item.quantity, locale: locale);
  return item.unit.isEmpty
      ? '${item.name} $amount×'
      : '${item.name} $amount ${item.unit}';
}

/// The message sharing a list sends (D-79): the list's open items (the first
/// [shown], then "…and N more"), the invite link and, from a server with
/// spoken codes, the four letters to type instead.
String listShareMessage(
  AppLocalizations l10n, {
  required String listName,
  required List<String> openItems,
  required String link,
  String? spokenCode,
  int shown = kListShareShownItems,
}) {
  final lines = <String>[l10n.listShareHeader(listName)];
  for (final item in openItems.take(shown)) {
    lines.add('• $item');
  }
  if (openItems.length > shown) {
    lines.add(l10n.listShareMore(openItems.length - shown));
  }
  lines
    ..add('')
    ..add(l10n.listShareJoin(link));
  if (spokenCode != null && spokenCode.isNotEmpty) {
    lines.add(l10n.listShareSpokenCode(spokenCode));
  }
  return lines.join('\n');
}

/// One invite per household and app run: sharing twice, or sharing and then
/// showing the code, hands out the same code. A new one once it is within an
/// hour of expiring.
final householdInviteProvider =
    FutureProvider.family<GroupInvite, String>((ref, groupId) async {
  final svc = await ref.read(groupServiceProviderAsync.future);
  return svc.inviteMember(groupId, const InviteMemberRequest(role: 'member'));
});

Future<GroupInvite> freshHouseholdInvite(WidgetRef ref, String groupId) {
  dropStaleHouseholdInvite(ProviderScope.containerOf(ref.context), groupId);
  return ref.read(householdInviteProvider(groupId).future);
}

/// Forgets the kept invite when it is no use any more, so the next read makes
/// a new one: it could not be made (offline, a full household since paid
/// for), or it lapses within the hour.
void dropStaleHouseholdInvite(ProviderContainer container, String groupId) {
  final provider = householdInviteProvider(groupId);
  if (!container.exists(provider)) return;
  final kept = container.read(provider);
  if (kept.isLoading) return;
  final invite = kept.valueOrNull;
  if (!kept.hasError && invite != null) {
    final soon = DateTime.now().add(const Duration(hours: 1));
    // The spoken code lapses after 48 h, before the code itself does.
    final spokenEnds =
        invite.spokenCode == null ? null : invite.spokenExpiresAt;
    if (!invite.expiresAt.isBefore(soon) &&
        (spokenEnds == null || !spokenEnds.isBefore(soon))) {
      return;
    }
  }
  container.invalidate(provider);
}

/// Whether the person has shared [groupId]'s list from the line under it;
/// the line steps aside once they have.
abstract final class ListShareStore {
  static String key(String groupId) => 'list_share_done:$groupId';

  static Future<bool> done(String groupId) async =>
      (await SharedPreferences.getInstance()).getBool(key(groupId)) ?? false;

  static Future<void> markDone(String groupId) async =>
      (await SharedPreferences.getInstance()).setBool(key(groupId), true);

  /// The last invite sent with a list, while nobody has come: when it was
  /// sent and until when its link works.
  static String sentKey(String groupId) => 'list_share_sent:$groupId';

  static Future<({DateTime at, DateTime until})?> sent(String groupId) async {
    final raw =
        (await SharedPreferences.getInstance()).getStringList(sentKey(groupId));
    if (raw == null || raw.length != 2) return null;
    final at = DateTime.tryParse(raw[0]), until = DateTime.tryParse(raw[1]);
    return at == null || until == null ? null : (at: at, until: until);
  }

  static Future<void> markSent(String groupId, DateTime until) async =>
      (await SharedPreferences.getInstance()).setStringList(sentKey(groupId), [
        DateTime.now().toIso8601String(),
        until.toIso8601String(),
      ]);

  static Future<void> forgetSent(String groupId) async =>
      (await SharedPreferences.getInstance()).remove(sentKey(groupId));

  /// "Just me": this person lives alone in this household, so the list
  /// stops asking them who they live with. Per person and household, like
  /// the tabs' intro lines; sharing stays in the list menu and household
  /// settings.
  static String aloneKey(String userId, String groupId) =>
      'list_share_alone:$userId:$groupId';

  static Future<bool> alone(String userId, String groupId) async =>
      (await SharedPreferences.getInstance())
          .getBool(aloneKey(userId, groupId)) ??
      false;

  static Future<void> markAlone(String userId, String groupId) async =>
      (await SharedPreferences.getInstance())
          .setBool(aloneKey(userId, groupId), true);
}

/// Makes sure housemates will see a name: a guest made at the first launch
/// has none, and is asked for it here, the first time it is shown to others.
/// False when they backed out.
Future<bool> ensureShownName(BuildContext context, WidgetRef ref) async {
  try {
    final auth = await ref.read(authServiceProviderAsync.future);
    final me = auth.cachedMe ?? await auth.getMe();
    if (me.hasName && me.firstName.trim().isNotEmpty) return true;
  } catch (_) {
    // Unknown: share anyway; the name can be set in You.
    return true;
  }
  if (!context.mounted) return false;
  return await showYourNameSheet(context) ?? false;
}

/// Shares [listName]: its open items, the invite link and, where the server
/// has them, the spoken code, with a picture of the list when one can be
/// drawn. A full household goes to the premium page instead.
Future<bool> shareList(
  BuildContext context,
  WidgetRef ref, {
  required String groupId,
  required String householdName,
  required String listName,
  required List<ListItem> openItems,
  required String currency,
  bool spokenInvites = false,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final router = GoRouter.of(context);
  final entitlement =
      ref.read(householdEntitlementProvider(groupId)).valueOrNull;
  if (entitlement != null && !entitlement.canAddMember) {
    await router.pushNamed('premium', pathParameters: {'groupId': groupId});
    return false;
  }
  if (!await ensureShownName(context, ref) || !context.mounted) return false;
  // Whoever opens the link lands in this list: what is on it, still queued
  // while the list holds the outbox, goes to the server alongside.
  sendQueuedChangesNow(ref, reason: 'sharing the list');
  try {
    final invite = await freshHouseholdInvite(ref, groupId);
    final base = await ref.read(inviteLinkBaseProvider.future);
    final message = listShareMessage(
      l10n,
      listName: listName,
      openItems: [
        for (final i in openItems) sharedLine(i, locale: l10n.localeName),
      ],
      link: buildWebInviteLink(invite.code, base: base),
      spokenCode: spokenInvites ? invite.spokenCode : null,
    );
    List<XFile>? files;
    if (context.mounted) {
      final png = await renderListShareCard(
        context,
        householdName: householdName,
        listName: listName,
        items: openItems,
        currency: currency,
      );
      if (png != null) {
        files = [
          XFile.fromData(png, mimeType: 'image/png', name: 'mitlist-list.png'),
        ];
      }
    }
    if (!context.mounted) return false;
    await shareText(context, text: message, subject: listName, files: files);
    await ListShareStore.markDone(groupId);
    await ListShareStore.markSent(groupId, invite.expiresAt);
    return true;
  } catch (e) {
    if (e is ApiException && e.isPaymentRequired) {
      ref.invalidate(householdEntitlementProvider(groupId));
      await router.pushNamed('premium', pathParameters: {'groupId': groupId});
      return false;
    }
    if (context.mounted) AppToast.error(context, friendlyErrorMessage(e, l10n));
    return false;
  }
}
