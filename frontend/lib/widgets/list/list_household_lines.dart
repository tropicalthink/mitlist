import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_localizations.dart';
import '../../models/group_models.dart';
import '../../models/list_models.dart';
import '../../providers/auth_provider.dart'
    show authServiceProviderAsync, isGuestProvider;
import '../../providers/group_provider.dart';
import '../../providers/list_provider.dart' show sseServiceProvider;
import '../../providers/member_claims_provider.dart';
import '../../providers/oauth_provider.dart';
import '../../providers/outbox_provider.dart' show sendQueuedChangesNow;
import '../../providers/presence_provider.dart' show boardMembersProvider;
import '../../screens/lists/invite_code_screen.dart';
import '../../services/api_client.dart' show dioProvider;
import '../../services/prompt_budget.dart';
import '../../services/push_permission.dart';
import '../../services/push_prompt_gate.dart' show PushPromptStore;
import '../../sheets/that_was_me_sheet.dart';
import '../../sheets/your_name_sheet.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../moments/pieces/ink_ring.dart';
import '../../providers/ripple_provider.dart';
import '../../utils/ripples.dart';
import '../../utils/list_share.dart';
import '../../utils/member_names.dart';
import '../app_toast.dart';
import '../item_icon.dart';
import '../member_badge.dart';
import 'list_quiet_line.dart';
import 'save_account_line.dart';

/// Who shares the list and who started it ("Sam started this · 2 min ago",
/// D-79), for a household in its first week or a list someone just joined.
/// A member who arrives while the list is open grows into the row.
class ListPeopleLine extends ConsumerWidget {
  const ListPeopleLine({
    super.key,
    required this.groupId,
    required this.items,
    required this.meId,
    this.arrived = const {},
    this.now,
    this.pictures = true,
  });

  final String groupId;
  final List<ListItem> items;
  final String? meId;

  /// The list draws item pictures: the sentence starts on the names' column.
  final bool pictures;

  /// Members who joined while the list was open.
  final Set<String> arrived;

  /// Fixed time for tests.
  final DateTime? now;

  /// A household is new for a week: after that everyone knows who is in it.
  static bool shows({
    required int activeMembers,
    required DateTime? householdSince,
    required bool someoneArrived,
    required DateTime now,
  }) =>
      activeMembers >= 2 &&
      (someoneArrived ||
          (householdSince != null &&
              now.difference(householdSince) < const Duration(days: 7)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final at = now ?? DateTime.now();
    final roster = [
      for (final m in ref.watch(boardMembersProvider(groupId)).valueOrNull ??
          const <GroupMemberProfile>[])
        if (m.isActive) m,
    ];
    final group = ref
        .watch(cachedGroupsProvider)
        .valueOrNull
        ?.where((g) => g.id == groupId)
        .firstOrNull;
    if (!shows(
      activeMembers: roster.length,
      householdSince: group?.createdAt,
      someoneArrived: arrived.isNotEmpty,
      now: at,
    )) {
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    final ids = [for (final m in roster) m.userId];
    final letters =
        badgeLetters({for (final m in roster) m.userId: m.displayName});
    final sentence =
        startedLine(l10n, items: items, roster: roster, meId: meId, now: at);
    final shown = roster.take(5).toList();
    const size = MitlistSpacing.space6;
    const step = size - MitlistSpacing.xs * 1.5;
    // The first badge sits in the checkboxes' column; the sentence on the
    // names' column, or just after the badges when more of them need room.
    const firstLeft = (MitlistSpacing.space11 - size) / 2;
    final stackWidth = firstLeft + size + step * (shown.length - 1);
    final gutter =
        MitlistSpacing.space11 + (pictures ? ItemIcon.boxWidth(context) : 0);
    final lead = math.max(gutter, stackWidth + MitlistSpacing.sm);
    return Semantics(
      container: true,
      label: sentence,
      excludeSemantics: true,
      child: Padding(
        key: const ValueKey('list-people-line'),
        padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.sm),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: MitlistSpacing.space11),
          child: Row(
            children: [
              SizedBox(
                width: lead,
                height: size,
                child: Stack(
                  children: [
                    for (final (i, m) in shown.indexed)
                      Positioned(
                        left: firstLeft + i * step,
                        // Someone new: their ink drawn round their badge,
                        // the first time it is seen here (plan 072).
                        child: InkRing(
                          key: ValueKey('member-badge-${m.userId}'),
                          userId: m.userId,
                          roster: ids,
                          play: arrived.contains(m.userId),
                          size: size,
                          child: MemberBadge(
                            userId: m.userId,
                            initials: letters[m.userId]!,
                            roster: ids,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Text(
                  sentence,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// "Sam started this · 2 min ago": whoever added the list's first line,
  /// and when. Without lines, who is here.
  static String startedLine(
    AppLocalizations l10n, {
    required List<ListItem> items,
    required List<GroupMemberProfile> roster,
    required String? meId,
    required DateTime now,
  }) {
    final first = items.isEmpty
        ? null
        : items.reduce((a, b) => a.createdAt.isBefore(b.createdAt) ? a : b);
    if (first == null) return l10n.listPeopleCount(roster.length);
    final by = first.addedBy;
    final ago = now.difference(first.createdAt);
    final when = ago.inMinutes < 1
        ? l10n.listStartedJustNow
        : ago.inMinutes < 60
            ? l10n.listStartedMinutesAgo(ago.inMinutes)
            : ago.inHours < 24
                ? l10n.listStartedHoursAgo(ago.inHours)
                : l10n.listStartedDaysAgo(ago.inDays);
    if (by != null && by == meId) return l10n.listStartedByYou(when);
    final who = by == null
        ? ''
        : firstNameOf(roster.where((m) => m.userId == by).firstOrNull);
    if (who.isEmpty) return l10n.listStartedWhen(when);
    return l10n.listStartedBy(who, when);
  }
}

/// The one letter a member's badge shows in these lines: the first of the
/// name they speak of, so "Sam Ortiz" and "Alex" read alike (S, A).
String memberInitial(String name) => firstLetter(name);

/// The quiet lines under a list in its first days (D-79): news of who
/// arrived, then at most one ask ([askFor] picks it):
/// - "Alex joined · added coffee" when a member arrives while it is open
///   (one haptic), with their badge growing into [ListPeopleLine];
/// - "Alex added coffee. Hear about changes like this?" the first time a
///   housemate's change shows up here, the in-context notification ask
///   (the run's one prompt);
/// - "There’s already a Sam here. Was that you?" for someone who has just
///   moved in again, from a browser or phone that forgot them
///   ([myEarlierSelfProvider]);
/// - "Your housemates see you as Happy Otter" for a guest still under the
///   placeholder name once someone else lives there;
/// - for a guest in a shared household, "Keep Home safe" ([SaveAccountLine]);
/// - in a household of one, once the list has two lines: "Who do you live
///   with?" with Share this list (the screen's one solid button), Show a
///   code and "Just me", which quiets it for good for that person and
///   household ([ListShareStore.markAlone]);
/// - from the day after they shared it, while they are still the only one:
///   until when the link works, or that it has run out.
///
/// Each sits on the list's columns ([ListQuietLine]); an ask arrives and
/// leaves in one motion ([QuietLineSlot]).
///
/// [onArrived] tells the screen who arrived, for the people line. [onAsk]
/// says which ask is up, so the screen's own button can step back from the
/// share line's solid one.
/// The asks [ListHouseholdLines] can make, one at a time
/// ([ListHouseholdLines.askFor]).
enum HouseholdAsk { notify, earlierSelf, name, saveAccount, share, waiting }

class ListHouseholdLines extends ConsumerStatefulWidget {
  const ListHouseholdLines({
    super.key,
    required this.groupId,
    required this.listName,
    required this.items,
    required this.meId,
    this.currency = 'USD',
    this.onArrived,
    this.onAsk,
    this.pictures = true,
  });

  final String groupId;
  final String listName;
  final List<ListItem> items;
  final String? meId;
  final String currency;
  final ValueChanged<Set<String>>? onArrived;
  final ValueChanged<HouseholdAsk?>? onAsk;

  /// The list draws item pictures ([ListQuietLine.pictures]).
  final bool pictures;

  /// Which one ask shows under the list, if any: never two at once, so the
  /// list stays the loudest thing on screen. The notification ask comes
  /// first (it holds the run's one prompt and speaks of what just happened),
  /// then whether a guest of the same name was them, then the name
  /// housemates already see, then saving the account, then, alone in the
  /// household, sharing the list, or that nobody has come yet.
  static HouseholdAsk? askFor({
    required bool notifyAsk,
    required bool unnamed,
    required bool isGuest,
    required int? memberCount,
    required int openItems,
    required bool shared,
    bool earlierSelf = false,
    bool hasStake = true,
    bool waiting = false,
  }) {
    if (notifyAsk) return HouseholdAsk.notify;
    final together = (memberCount ?? 0) >= 2;
    if (earlierSelf && together) return HouseholdAsk.earlierSelf;
    if (unnamed && together) return HouseholdAsk.name;
    if (SaveAccountLine.shows(
      isGuest: isGuest,
      memberCount: memberCount,
      hasStake: hasStake,
    )) {
      return HouseholdAsk.saveAccount;
    }
    if (waiting && memberCount != null && !together) {
      return HouseholdAsk.waiting;
    }
    if (showsShareLine(
      openItems: openItems,
      memberCount: memberCount,
      shared: shared,
    )) {
      return HouseholdAsk.share;
    }
    return null;
  }

  /// Whether "Who do you live with?" shows.
  static bool showsShareLine({
    required int openItems,
    required int? memberCount,
    required bool shared,
  }) =>
      !shared && openItems >= 2 && memberCount != null && memberCount <= 1;

  @override
  ConsumerState<ListHouseholdLines> createState() => _ListHouseholdLinesState();
}

class _ListHouseholdLinesState extends ConsumerState<ListHouseholdLines> {
  StreamSubscription<dynamic>? _sse;

  /// Line ids present when the list was opened; a housemate's line that is
  /// not among them arrived during this visit.
  Set<String>? _seen;
  final Set<String> _arrived = {};
  final Map<String, DateTime> _arrivedAt = {};
  HouseholdAsk? _toldAsk;
  bool _shared = true;
  bool _sharing = false;

  /// The invite they sent a day ago or more ([ListShareStore.sent]).
  ({DateTime at, DateTime until})? _sent;

  /// The notification ask, once claimed: who and what it speaks of.
  ({String who, String item})? _notifyAsk;
  bool _askChecked = false;

  /// The placeholder name a guest started with ("Happy Otter") while they
  /// have not given their own (`has_name` false); null once named or when
  /// unknown.
  String? _placeholderName;

  /// Arrivals told by a ripple (plan 072, law 9) whose words the day's
  /// budget did not allow: their ink is drawn in, without a line.
  final Set<String> _quietArrivals = {};

  @override
  void initState() {
    super.initState();
    unawaited(_readShared());
    _listen();
    unawaited(_checkName());
    // Someone who moved in since this person last opened a list: their ink
    // is drawn into the roster now, once (thread 7).
    ref.listenManual(
      unseenRipplesProvider(
          (groupId: widget.groupId, feature: RippleFeature.lists)),
      (_, __) => _reviewRipples(),
    );
    ref.listenManual(
      boardMembersProvider(widget.groupId),
      (_, __) => _reviewRipples(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _reviewRipples());
  }

  /// The list's own part of a join: the newcomer's ink in its roster, with
  /// the one buzz someone moving in keeps (D-84). One a visit; the rest
  /// wait. A rejoin is not new ink, someone who left is not in the roster,
  /// and an arrival already seen live is told: those are only marked.
  void _reviewRipples() {
    if (!mounted) return;
    final unseen = ref
        .read(unseenRipplesProvider(
            (groupId: widget.groupId, feature: RippleFeature.lists)))
        .valueOrNull;
    final roster = ref.read(boardMembersProvider(widget.groupId)).valueOrNull;
    if (unseen == null || unseen.isEmpty || roster == null) return;
    final told = <Ripple>[];
    Ripple? arrival;
    for (final r in unseen) {
      if (r.kind != RippleKind.join && r.kind != RippleKind.leave) continue;
      final person = r.personId;
      final fresh = r.kind == RippleKind.join &&
          !r.rejoined &&
          person != null &&
          person != widget.meId &&
          !_arrived.contains(person) &&
          roster.any((m) => m.userId == person && m.isActive);
      if (!fresh) {
        told.add(r);
      } else if (arrival == null) {
        arrival = r;
        told.add(r);
      }
    }
    if (told.isEmpty) return;
    unawaited(ref
        .read(rippleLedgerProvider(widget.groupId).notifier)
        .markSeen(RippleFeature.lists, told));
    if (arrival == null) return;
    final director = MomentDirector.of(context);
    final words = director
        .play(RippleTold(arrival.id, RippleFeature.lists.name),
            reduceMotion: !MitlistAnimations.enabled(context))
        .words;
    _onMemberJoined(arrival.personId!, live: false, words: words);
  }

  /// Shared already, put away, or "Just me" said by this person.
  Future<void> _readShared() async {
    final meId = widget.meId;
    final done = await ListShareStore.done(widget.groupId) ||
        (meId != null && await ListShareStore.alone(meId, widget.groupId));
    final sent = done &&
            meId != null &&
            !await ListShareStore.alone(meId, widget.groupId)
        ? await ListShareStore.sent(widget.groupId)
        : null;
    if (!mounted) return;
    setState(() {
      _shared = done;
      _sent = sent != null &&
              DateTime.now().difference(sent.at) >= const Duration(days: 1)
          ? sent
          : null;
    });
  }

  Future<void> _claimEarlierSelf(GroupMemberProfile guest) async {
    final roster = ref.read(boardMembersProvider(widget.groupId)).valueOrNull;
    final said = await ThatWasMeSheet.claim(
      context,
      groupId: widget.groupId,
      guest: guest,
      pair: roster?.where((m) => m.isActive).length == 2,
    );
    if (said && mounted) ref.invalidate(memberClaimsProvider(widget.groupId));
  }

  Future<void> _notMe(GroupMemberProfile guest) async {
    final meId = widget.meId;
    if (meId == null) return;
    await sayNotMe(meId, guest.userId);
    if (mounted) ref.invalidate(myEarlierSelfProvider);
  }

  /// "Just me": they live alone, so the list stops asking, for good, for
  /// this person and household. Sharing is still in the list menu.
  void _justMe() {
    setState(() => _shared = true);
    final meId = widget.meId;
    unawaited(meId == null
        ? ListShareStore.markDone(widget.groupId)
        : ListShareStore.markAlone(meId, widget.groupId));
    AppToast.info(context, AppLocalizations.of(context)!.listShareJustMeDone);
  }

  /// Reads the signed-in person from memory only: a guest still under the
  /// server's placeholder is asked for a name once someone else is there to
  /// see it (D-79).
  Future<void> _checkName() async {
    try {
      final auth = await ref.read(authServiceProviderAsync.future);
      final me = auth.cachedMe;
      if (!mounted || me == null) return;
      final unnamed = me.isGuest && !me.hasName;
      setState(() => _placeholderName = unnamed
          ? [me.firstName, me.lastName].where((s) => s.isNotEmpty).join(' ')
          : null);
    } catch (_) {
      // No account service here (tests): nothing to ask.
    }
  }

  Future<void> _askName() async {
    final saved = await showYourNameSheet(context);
    if (saved == true && mounted) setState(() => _placeholderName = null);
  }

  void _listen() {
    try {
      final sse = ref.read(sseServiceProvider);
      _sse = sse.events.listen((e) {
        if (e.type != 'member:joined' || e.groupId != widget.groupId) return;
        final userId = e.payload['user_id'];
        if (userId is! String || userId == widget.meId) return;
        _onMemberJoined(userId);
      });
    } catch (_) {
      // No live stream here (tests, signed out): nothing arrives live.
    }
  }

  /// [live]: they joined while the list is open (else a ripple tells it on
  /// the first visit since). [words]: the day's budget let the line show.
  void _onMemberJoined(String userId, {bool live = true, bool words = true}) {
    if (_arrived.contains(userId)) return;
    if (live) {
      // Someone new is about to open this list: what is still queued here
      // goes now, not when the person leaves it.
      sendQueuedChangesNow(ref, reason: 'a housemate joined');
    }
    // A housemate joining keeps its one buzz (D-84).
    MomentDirector.of(context).play(HousemateJoined(userId));
    if (live) {
      ref.invalidate(boardMembersProvider(widget.groupId));
      unawaited(ref.read(refreshCachedGroupsProvider)());
    }
    setState(() {
      _arrived.add(userId);
      _arrivedAt[userId] = DateTime.now();
      if (!words) _quietArrivals.add(userId);
    });
    widget.onArrived?.call(Set.of(_arrived));
  }

  @override
  void didUpdateWidget(covariant ListHouseholdLines oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Who is signed in came after the list opened: their "Just me" counts.
    if (oldWidget.meId == null && widget.meId != null) {
      unawaited(_readShared());
    }
    _noticeHousemateChange();
  }

  @override
  void dispose() {
    _sse?.cancel();
    super.dispose();
  }

  /// The first housemate line seen arriving: the moment notifications make
  /// sense (D-79). Asked once per device, and only when the run's prompt is
  /// still free.
  void _noticeHousemateChange() {
    final ids = {for (final i in widget.items) i.id};
    final seen = _seen;
    if (seen == null) {
      if (widget.items.isNotEmpty) _seen = ids;
      return;
    }
    if (_askChecked) return;
    final fresh = widget.items.where((i) =>
        !seen.contains(i.id) && i.addedBy != null && i.addedBy != widget.meId);
    _seen = seen..addAll(ids);
    final item = fresh.firstOrNull;
    if (item == null) return;
    _askChecked = true;
    unawaited(_maybeAsk(item));
  }

  Future<void> _maybeAsk(ListItem item) async {
    if (!PushPermission.isSupported) return;
    if (await PushPromptStore.isDecided()) return;
    if (await PushPermission.isGranted()) return;
    if (!mounted) return;
    if (!ref.read(promptBudgetProvider).tryClaimInContext(
          AppPrompt.pushPermission,
        )) {
      return;
    }
    final roster = ref.read(boardMembersProvider(widget.groupId)).valueOrNull;
    final who =
        firstNameOf(roster?.where((m) => m.userId == item.addedBy).firstOrNull);
    setState(() => _notifyAsk = (who: who, item: item.name));
  }

  Future<void> _answerAsk(bool yes) async {
    setState(() => _notifyAsk = null);
    await PushPromptStore.markDecided();
    if (!yes || !mounted) return;
    final l10n = AppLocalizations.of(context)!;
    final outcome = await PushPermission.request(ref.read(dioProvider));
    if (outcome == PushPermissionOutcome.denied && mounted) {
      AppToast.info(
        context,
        kIsWeb ? l10n.pushPromptDeniedHintBrowser : l10n.pushPromptDeniedHint,
      );
    }
  }

  String _householdName(AppLocalizations l10n) =>
      ref
          .read(cachedGroupsProvider)
          .valueOrNull
          ?.where((g) => g.id == widget.groupId)
          .firstOrNull
          ?.name ??
      l10n.coldStartHouseholdName;

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    final l10n = AppLocalizations.of(context)!;
    final shared = await shareList(
      context,
      ref,
      groupId: widget.groupId,
      householdName: _householdName(l10n),
      listName: widget.listName,
      openItems: [
        for (final i in widget.items)
          if (!i.checked) i
      ],
      currency: widget.currency,
      spokenInvites:
          ref.read(serverFeaturesProvider).valueOrNull?.spokenInvites ?? false,
    );
    if (!mounted) return;
    setState(() {
      _sharing = false;
      if (shared) {
        _shared = true;
        _sent = null;
      }
    });
    // Sharing asks a guest their name first.
    unawaited(_checkName());
  }

  Future<void> _showCode() async {
    final l10n = AppLocalizations.of(context)!;
    if (!await ensureShownName(context, ref) || !mounted) return;
    unawaited(_checkName());
    // As with Share this list: whoever types the code lands in this list.
    sendQueuedChangesNow(ref, reason: 'showing an invite code');
    await InviteCodeScreen.show(
      context,
      groupId: widget.groupId,
      householdName: _householdName(l10n),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final members = ref.watch(boardMembersProvider(widget.groupId));
    final roster = members.valueOrNull;
    final memberCount = ref.watch(householdMemberCountProvider(widget.groupId));
    final isGuest = ref.watch(isGuestProvider);
    final canSave = ref.watch(canSaveAccountProvider);
    final pictures = widget.pictures;
    final news = <Widget>[];

    for (final userId in _arrived) {
      if (_quietArrivals.contains(userId)) continue;
      final member = roster?.where((m) => m.userId == userId).firstOrNull;
      final name = firstNameOf(member);
      // Their name is on its way with the new roster: the line waits for it
      // rather than say "Someone joined" and change its mind.
      if (name.isEmpty && members.isLoading) continue;
      final since = _arrivedAt[userId]!;
      final added = widget.items
          .where((i) => i.addedBy == userId && !i.createdAt.isBefore(since))
          .map((i) => i.name)
          .lastOrNull;
      final who = name.isEmpty ? l10n.listSomeone : name;
      news.add(QuietLineEntrance(
        key: ValueKey('member-joined-slot-$userId'),
        child: ListQuietLine(
          key: ValueKey('member-joined-$userId'),
          pictures: pictures,
          leading: MemberBadge(
            userId: userId,
            initials: badgeLetters({
                  for (final m in roster ?? const <GroupMemberProfile>[])
                    m.userId: m.displayName,
                })[userId] ??
                memberInitial(who),
            roster: [for (final m in roster ?? const []) m.userId],
          ),
          text: added == null
              ? l10n.listMemberJoined(who)
              : l10n.listMemberJoinedAdded(who, added),
        ),
      ));
    }

    final meId = widget.meId;
    final earlierSelf = meId == null || (memberCount ?? 0) < 2
        ? null
        : ref
            .watch(myEarlierSelfProvider((groupId: widget.groupId, meId: meId)))
            .valueOrNull;
    final sent = _sent;
    final ask = ListHouseholdLines.askFor(
      notifyAsk: _notifyAsk != null,
      earlierSelf: earlierSelf != null,
      hasStake: isGuest &&
          (ref.watch(guestHasStakeProvider(widget.groupId)).valueOrNull ??
              false),
      waiting: sent != null,
      unnamed: _placeholderName != null,
      isGuest: isGuest && canSave,
      memberCount: memberCount,
      openItems: widget.items.where((i) => !i.checked).length,
      shared: _shared,
    );
    if (ask != _toldAsk) {
      _toldAsk = ask;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onAsk?.call(ask);
      });
    }
    final Widget? askLine = switch (ask) {
      null => null,
      HouseholdAsk.notify => ListQuietLine(
          key: const ValueKey('notify-ask-line'),
          pictures: pictures,
          icon: 'bell',
          text: _notifyAsk!.who.isEmpty
              ? l10n.listNotifyAskSomeone(_notifyAsk!.item)
              : l10n.listNotifyAsk(_notifyAsk!.who, _notifyAsk!.item),
          actionLabel: l10n.listNotifyAskYes,
          onAction: () => _answerAsk(true),
          onDismiss: () => _answerAsk(false),
        ),
      HouseholdAsk.earlierSelf => ListQuietLine(
          key: const ValueKey('earlier-self-line'),
          pictures: pictures,
          icon: 'userGroup',
          text: l10n.sameNameAsk(firstNameOf(earlierSelf)),
          actionLabel: l10n.memberClaimAction,
          onAction: () => unawaited(_claimEarlierSelf(earlierSelf!)),
          answerLabel: l10n.sameNameNo,
          onAnswer: () => unawaited(_notMe(earlierSelf!)),
        ),
      HouseholdAsk.waiting => ListQuietLine(
          key: const ValueKey('share-waiting-line'),
          pictures: pictures,
          icon: 'userPlus',
          text: sent!.until.isAfter(DateTime.now())
              ? l10n.listShareWaiting(DateFormat.MMMEd(
                      Localizations.localeOf(context).toLanguageTag())
                  .format(sent.until.toLocal()))
              : l10n.listShareRanOut,
          actionLabel: l10n.listShareAgain,
          onAction: _sharing ? null : _share,
          onDismiss: () {
            setState(() => _sent = null);
            unawaited(ListShareStore.forgetSent(widget.groupId));
          },
        ),
      HouseholdAsk.name => ListQuietLine(
          key: const ValueKey('name-ask-line'),
          pictures: pictures,
          icon: 'userCircle',
          text: l10n.listNameAsk(
              _placeholderName!.isEmpty ? l10n.listSomeone : _placeholderName!),
          actionLabel: l10n.listNameAskAction,
          onAction: _askName,
        ),
      HouseholdAsk.saveAccount => SaveAccountLine(
          key: const ValueKey('save-account-slot'),
          groupId: widget.groupId,
          pictures: pictures,
        ),
      HouseholdAsk.share => ListQuietLine(
          key: const ValueKey('share-list-line'),
          pictures: pictures,
          primary: true,
          icon: 'userPlus',
          text: l10n.listShareLine,
          actionLabel: l10n.listShareAction,
          onAction: _sharing ? null : _share,
          secondaryLabel: l10n.listShowCodeAction,
          onSecondary: _showCode,
          answerLabel: l10n.listShareJustMe,
          onAnswer: _justMe,
          onDismiss: () {
            setState(() => _shared = true);
            unawaited(ListShareStore.markDone(widget.groupId));
          },
        ),
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [...news, QuietLineSlot(child: askLine)],
    );
  }
}
