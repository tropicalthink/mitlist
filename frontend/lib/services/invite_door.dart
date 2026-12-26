import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_language.dart';
import '../models/auth_models.dart';
import '../models/group_models.dart';
import '../pages/app_pages.dart';
import '../providers/auth_provider.dart';
import '../providers/group_provider.dart';
import '../providers/list_provider.dart';
import '../providers/locale_provider.dart';
import '../providers/oauth_provider.dart';
import '../providers/presence_provider.dart';
import '../router.dart';
import '../router_redirect.dart';
import '../theme/animations.dart';
import '../utils/friendly_error.dart';
import '../utils/oauth_flow.dart';
import '../utils/open_joined_household.dart';
import '../utils/silent_failure.dart';
import 'device_time_zone.dart';
import 'invite_door_page.dart';
import 'invite_door_stub.dart'
    if (dart.library.js_interop) 'invite_door_web.dart';
import 'product_events.dart';
import 'prompt_budget.dart';
import 'server_language_sync.dart' show effectiveLanguageCode;
import 'turnstile_service.dart';

/// The HTML invite page is over the app, which need not draw what nobody sees
/// (WelcomePage).
final invitePageCoversProvider =
    StateProvider<bool>((ref) => openInvitePage()?.open ?? false);

/// Does what the person pressed on the HTML invite page.
///
/// Opening an invite link in a browser shows web/invite_page.js at once,
/// while the app is still being downloaded. It stays on top of the app until
/// the app has something further on to show: the list they were invited to,
/// or the sign-in page. So the person sees one invite page, never two, and no
/// loading page between Join and the list. The app's own invite page
/// (WelcomeScreen) is for everyone the HTML one is not shown to.
class InviteDoor {
  InviteDoor(this._ref, {InvitePage? page})
      : _page = page ?? openInvitePage(),
        _container = ProviderScope.containerOf(_ref.context, listen: false);

  final WidgetRef _ref;
  final InvitePage? _page;
  final ProviderContainer _container;

  /// The guest is made. A Join that failed after that must not make another.
  bool _guestMade = false;

  /// False when the browser turned out to know someone with an account.
  bool _isGuest = true;

  Future<void> open() async {
    final page = _page;
    if (page == null) return;
    var signedIn = false;
    try {
      signedIn = await _ref.read(authBootstrapProvider.future);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    // They have an account here after all: the app asks them its own way.
    if (signedIn) return _leave(page);
    // Made ready while they type: Join needs all of it, and it takes a moment.
    TurnstileService.instance.warm();
    unawaited(_ref.read(serverFeaturesProvider.future));
    unawaited(loadArea(PageArea.lists).catchError((_) {}));
    page.listen((action, name) => unawaited(_act(page, action, name)));
  }

  Future<void> _act(InvitePage page, InviteAction action, String name) async {
    try {
      switch (action) {
        case InviteAction.join:
          await _join(page.code, name);
          await _settled();
          await _leave(page);
        case InviteAction.signin:
          await loadArea(PageArea.account);
          _ref
              .read(routerProvider)
              .goNamed('login', queryParameters: {'invite': page.code});
          await _settled();
          await _leave(page);
        case InviteAction.google || InviteAction.apple:
          _ref.read(pendingAuthNavigationProvider.notifier).state =
              acceptInvitePath(page.code);
          // The browser leaves for the provider from here.
          await launchOAuthProvider(_ref,
              provider: action.name, rememberMe: true, inviteCode: page.code);
      }
    } catch (e) {
      page.failed(friendlyErrorMessage(e, appLocalizationsFor(_locale)));
    }
  }

  Locale get _locale => Locale(effectiveLanguageCode(
        _ref.read(localeProvider),
        WidgetsBinding.instance.platformDispatcher.locales,
      ));

  /// Makes the guest, joins, and opens the household's list.
  Future<void> _join(String code, String name) async {
    final words = name.trim().split(RegExp(r'\s+'));
    final auth = await _ref.read(authServiceProviderAsync.future);
    if (!_guestMade) {
      final features = await _ref.read(serverFeaturesProvider.future);
      // Only a server with guest_start takes these with the guest.
      final told = features.guestStart == true;
      final made = await auth.createGuest(
        inviteCode: code,
        firstName: told ? words.first : null,
        language: told ? _locale.languageCode : null,
        timeZone: told
            ? await deviceTimeZone()
                .timeout(const Duration(seconds: 1), onTimeout: () => null)
            : null,
      );
      _guestMade = true;
      _isGuest = made.user?.isGuest ?? true;
      if (!made.cameBack && (!told || words.length > 1)) {
        try {
          await auth.updateMe(UpdateUserRequest(
            firstName: words.first,
            // Empty, not left out: one word is the whole name.
            lastName: words.skip(1).join(' '),
          ));
        } catch (e, st) {
          // The household still gets them; the name can be set again in You.
          reportSilentFailure(e, st);
        }
      }
      if (!made.cameBack) {
        ProductEvents.instance.track(
          ProductEventName.signupCompleted,
          props: {'method': 'guest', 'path': 'invite'},
        );
      }
    }
    _ref.read(promptBudgetProvider).markFirstRun();

    Group? group;
    try {
      final groups = await _ref.read(groupServiceProviderAsync.future);
      group = await groups.joinGroup(JoinGroupRequest(code: code));
      ProductEvents.instance.householdStarted(
        ProductEventName.householdJoined,
        group.id,
        source: 'link',
      );
      await _ref.read(currentGroupIdProvider.notifier).set(group.id);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    // The join page tries again and says what is wrong with the invite.
    final list = group?.openListId;
    _ref.read(pendingAuthNavigationProvider.notifier).state = group == null
        ? acceptInvitePath(code)
        : list == null
            ? '/home'
            : '/lists/${Uri.encodeComponent(list)}';
    _ref.read(isGuestProvider.notifier).state = _isGuest;
    _ref.read(authStateProvider.notifier).state = true;
    if (group == null) return;

    // The list page needs the list and its rows to be drawn whole.
    final landing = landingAfterJoinIn(_container, group)
        .timeout(_patience, onTimeout: () => null);
    await Future.wait([
      landing,
      if (list != null) ...[_rowsOf(list), _peopleOf(group.id)],
    ]);
  }

  /// Long enough for a slow phone; after it the app shows its own loading.
  static const _patience = Duration(seconds: 6);

  /// Until the list's rows are on the device, so it is drawn with them.
  Future<void> _rowsOf(String list) async {
    try {
      final lists = await _container.read(listRepositoryProvider.future);
      await lists.refreshItems(list).timeout(_patience);
    } catch (_) {
      // The list says it itself.
    }
  }

  /// Who lives there: the list's first line, which would push the rows down
  /// if it came after them.
  Future<void> _peopleOf(String household) async {
    try {
      await _container
          .read(boardMembersProvider(household).future)
          .timeout(_patience);
    } catch (_) {
      // The list does without.
    }
  }

  Future<void> _leave(InvitePage page) async {
    _container.read(invitePageCoversProvider.notifier).state = false;
    await WidgetsBinding.instance.endOfFrame;
    page.leave();
  }

  /// The page the app went to is drawn and has stopped moving.
  Future<void> _settled() async {
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(MitlistAnimations.medium);
    await WidgetsBinding.instance.endOfFrame;
  }
}
