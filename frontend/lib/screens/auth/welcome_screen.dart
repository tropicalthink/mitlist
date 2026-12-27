import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/app_localizations.dart';
import '../../models/auth_models.dart';
import '../../models/group_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/oauth_provider.dart';
import '../../router_redirect.dart';
import '../../services/first_list_page.dart';
import '../../services/product_events.dart';
import '../../services/prompt_budget.dart';
import '../../sheets/join_household_sheet.dart';
import '../../theme/spacing.dart';
import '../../utils/friendly_error.dart';
import '../../utils/oauth_flow.dart';
import '../../utils/open_in_app.dart';
import '../../utils/server_link.dart';
import '../../utils/silent_failure.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_input.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/brand/brand_mark.dart';
import '../../widgets/brand/squirrel_act.dart';
import '../../widgets/brand/squirrel_motion.dart';
import '../../widgets/google_logo.dart';
import '../../widgets/guest_continue_button.dart';
import '../../widgets/nothing_to_show_yet.dart';
import 'cold_start_screen.dart';

/// Where a signed-out visitor lands.
///
/// On a server with `guest_start` (D-79) a first launch is the household's
/// list itself ([ColdStartScreen]): no welcome, slides or tour. Until the
/// server has answered (at most a moment) the page stays blank; a server
/// that cannot be reached at all gets the list too, which keeps what is
/// typed and makes itself once the server answers. Someone who was signed in
/// here before gets the account-first page instead: they have an account to
/// go back to.
///
/// A server without `guest_start` (older and self-hosted ones) keeps the
/// account-first page: the name, one line, create an account, sign in, and
/// the guest door where the server makes guests. Someone arriving from an
/// invite link sees who invited them and joins with a name, or in one tap
/// with Google or Apple.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  /// The first list is on screen already and this page comes around it
  /// (first/rest.dart).
  static bool get _stands => ColdStartScreen.standing.currentContext != null;

  /// The server has had its moment to answer whether it starts guests.
  bool _waited = _stands;
  Timer? _waitTimer;

  /// Someone was signed in on this device and their session is over (they
  /// logged out, or the server ended it): not a first launch. The cold start
  /// would sign them in as a new guest by itself, and that wipes what this
  /// device still holds for them, changes not sent yet included. Null until
  /// known; decided once, as the cold start's own guest is no such session.
  bool? _returning = _stands ? false : null;

  /// The guest who was here until the server ended their session: they have
  /// no account to sign in to, so the page says how they get back in.
  String? _lostGuest;

  /// They would rather begin anew.
  bool _startAnew = false;

  @override
  void initState() {
    super.initState();
    _waitTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _waited = true);
    });
    if (_returning == null) unawaited(_readLastSession());
  }

  Future<void> _readLastSession() async {
    var returning = false;
    String? lostGuest;
    try {
      final auth = await ref.read(authServiceProviderAsync.future);
      returning = auth.localDataOwner != null && !await auth.isAuthenticated();
      if (returning) lostGuest = auth.lostGuestName;
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    if (!mounted) return;
    setState(() {
      _returning = returning;
      _lostGuest = lostGuest;
    });
  }

  @override
  void dispose() {
    _waitTimer?.cancel();
    super.dispose();
  }

  String? get _inviteCode =>
      GoRouterState.of(context).uri.queryParameters['invite'];

  void _goToAuth(String routeName) {
    final invite = _inviteCode;
    if (invite != null && invite.isNotEmpty) {
      context.goNamed(routeName, queryParameters: {'invite': invite});
    } else {
      context.goNamed(routeName);
    }
  }

  @override
  Widget build(BuildContext context) {
    final invite = _inviteCode;
    final invited = invite != null && invite.isNotEmpty;
    if (!invited) {
      final features = ref.watch(serverFeaturesProvider);
      final guestStart = features.valueOrNull?.guestStart;
      // A server without guest_start gets the account-first page either way.
      if (guestStart != false && _returning == null ||
          features.isLoading && !features.hasValue && !_waited) {
        return const NothingToShowYet(child: Scaffold(body: SizedBox.expand()));
      }
      if (guestStart != false && (_returning == false || _startAnew)) {
        return ColdStartScreen();
      }
    }
    // The list drawn in HTML was not the way in after all.
    unawaited(ref.read(firstListPageProvider)?.leave());
    return _buildAccountFirst(invited ? invite : null);
  }

  Widget _buildAccountFirst(String? invite) {
    final l10n = AppLocalizations.of(context)!;
    final invited = invite != null;
    // Sign-up is an email + password form; without passwords a new account is
    // made by Google or Apple on the login screen, so "create" goes there.
    final providers = ref.watch(oauthProvidersProvider).valueOrNull;
    final passwordAuth = providers?.password ?? true;
    final createRoute = passwordAuth ? 'signup' : 'login';
    // An invitee can join with just a name when the server makes guests
    // (plans/066): no email, password or emailed code before they are in.
    final normalizedInvite = invited ? invite.trim().toUpperCase() : '';
    final invitePreview = invited
        ? ref.watch(publicInvitePreviewProvider(normalizedInvite)).valueOrNull
        : null;
    final expired = invitePreview?.status == InviteStatus.expired;
    final lostGuest = invited ? null : _lostGuest;
    final nameDoor = invited &&
        providers != null &&
        providers.guest &&
        signupRefusal(providers.signup, hasInvite: true) == null &&
        !expired;
    // Whether someone without an invite can begin here at all.
    final newcomers = providers != null &&
        signupRefusal(providers.signup, hasInvite: false) == null;
    final guestStart =
        ref.watch(serverFeaturesProvider).valueOrNull?.guestStart == true;

    Widget wide(Widget child) => SizedBox(width: double.infinity, child: child);

    // No account made or signed in to opens a household whose invite has run
    // out: only a newer one does, or a list of their own.
    Widget enterCode(String text, {required bool solid}) => wide(AppButton(
          key: const ValueKey('welcome-enter-code'),
          text: text,
          size: AppButtonSize.lg,
          variant: solid ? AppButtonVariant.solid : AppButtonVariant.outline,
          color: solid ? AppButtonColor.primary : AppButtonColor.neutral,
          onPressed: () => JoinHouseholdSheet.show(context, signedIn: false),
        ));
    Widget ownList(VoidCallback go) => wide(AppButton(
          key: const ValueKey('welcome-own-list'),
          text: l10n.inviteExpiredOwnList,
          size: AppButtonSize.lg,
          variant: AppButtonVariant.outline,
          color: AppButtonColor.neutral,
          onPressed: go,
        ));
    final haveAccount = wide(AppButton(
      text: l10n.welcomeHaveAccount,
      variant: AppButtonVariant.ghost,
      color: AppButtonColor.neutral,
      onPressed: () => context.goNamed('login'),
    ));

    final actions = <Widget>[
      if (expired) ...[
        enterCode(l10n.inviteExpiredNewCode, solid: false),
        if (newcomers) ...[
          const SizedBox(height: MitlistSpacing.space3),
          ownList(() => context.goNamed('welcome')),
        ],
        const SizedBox(height: MitlistSpacing.sm),
        haveAccount,
      ] else if (lostGuest != null) ...[
        enterCode(l10n.guestBackEnterCode, solid: true),
        if (newcomers && guestStart) ...[
          const SizedBox(height: MitlistSpacing.space3),
          ownList(() => setState(() => _startAnew = true)),
        ],
        const SizedBox(height: MitlistSpacing.sm),
        haveAccount,
      ] else if (nameDoor) ...[
        // Joining by name above is the one solid action; an account stays
        // one tap away for people who want one or already have one.
        wide(AppButton(
          text: l10n.authJoinSignInToJoin,
          variant: AppButtonVariant.ghost,
          color: AppButtonColor.neutral,
          onPressed: () => _goToAuth('login'),
        )),
        if (isMobileBrowser) ...[
          const SizedBox(height: MitlistSpacing.sm),
          wide(AppButton(
            text: l10n.openInAppButton,
            variant: AppButtonVariant.ghost,
            color: AppButtonColor.neutral,
            onPressed: () => launchUrl(
              openInAppUri(
                inAppPath('/join/$normalizedInvite'),
                isAndroid: isAndroidBrowser,
                fallbackUrl: Uri.base,
              ),
              webOnlyWindowName: '_self',
            ),
          )),
        ],
      ] else if (invited) ...[
        // A phone browser is where the invite lands when the device has not
        // claimed the link for the app. Someone who already has the app
        // installed is signed in there, not here, so the hop comes first.
        if (isMobileBrowser) ...[
          wide(AppButton(
            text: l10n.openInAppButton,
            size: AppButtonSize.lg,
            onPressed: () => launchUrl(
              openInAppUri(
                inAppPath('/join/$normalizedInvite'),
                isAndroid: isAndroidBrowser,
                fallbackUrl: Uri.base,
              ),
              webOnlyWindowName: '_self',
            ),
          )),
          const SizedBox(height: MitlistSpacing.space3),
        ],
        wide(AppButton(
          text: l10n.authJoinCreateToJoin,
          // Secondary once the app hop is the headline.
          variant: isMobileBrowser
              ? AppButtonVariant.outline
              : AppButtonVariant.solid,
          size: AppButtonSize.lg,
          onPressed: () => _goToAuth(createRoute),
        )),
        const SizedBox(height: MitlistSpacing.space3),
        wide(AppButton(
          text: l10n.authJoinSignInToJoin,
          variant: AppButtonVariant.outline,
          color: AppButtonColor.neutral,
          size: AppButtonSize.lg,
          onPressed: () => _goToAuth('login'),
        )),
      ] else ...[
        wide(AppButton(
          text: l10n.welcomeGetStarted,
          size: AppButtonSize.lg,
          onPressed: () => context.goNamed(createRoute),
        )),
        const SizedBox(height: MitlistSpacing.space3),
        wide(AppButton(
          text: l10n.welcomeHaveAccount,
          variant: AppButtonVariant.outline,
          color: AppButtonColor.neutral,
          size: AppButtonSize.lg,
          onPressed: () => _goToAuth('login'),
        )),
        if (providers?.guest ?? false) ...[
          const SizedBox(height: MitlistSpacing.sm),
          const GuestContinueButton(),
        ],
      ],
    ];

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(MitlistSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(top: MitlistSpacing.xl),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Masthead(l10n: l10n, beside: invited),
                          if (invited) ...[
                            const SizedBox(height: MitlistSpacing.xl),
                            _InviteCard(code: invite),
                            if (nameDoor) ...[
                              const SizedBox(height: MitlistSpacing.lg),
                              _JoinByName(
                                // Known once the last session was looked at.
                                key: ValueKey('join-as-${_lostGuest ?? ''}'),
                                name: _lostGuest,
                                code: normalizedInvite,
                                household: invitePreview?.householdName,
                              ),
                              _InviteOAuthButtons(
                                google: providers.google,
                                apple: providers.apple,
                              ),
                            ],
                          ] else if (lostGuest != null) ...[
                            const SizedBox(height: MitlistSpacing.xl),
                            _NoteCard(
                              headline: l10n.guestBackTitle(lostGuest),
                              body: l10n.guestBackBody,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: MitlistSpacing.md),
                  ...actions,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The squirrel, the name and the one line under it. The squirrel keeps
/// whoever is here company (it breathes, blinks, looks at its acorn); with
/// an invite it sits [beside] the name, as the page is the invitation's.
class _Masthead extends StatelessWidget {
  const _Masthead({required this.l10n, required this.beside});

  final AppLocalizations l10n;
  final bool beside;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (beside)
          const BrandLockup(
            height: kInviteMarkHeight,
            header: true,
            squirrel:
                SquirrelMotion(act: SquirrelAct.idle, size: kInviteMarkHeight),
          )
        else ...[
          const SquirrelMotion(act: SquirrelAct.idle, size: _aloneSize),
          const SizedBox(height: MitlistSpacing.md),
          const BrandName(height: 44, header: true),
        ],
        const SizedBox(height: MitlistSpacing.sm),
        Text(
          l10n.welcomeTagline,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w400,
              ),
        ),
      ],
    );
  }
}

const _aloneSize = 136.0;

/// The squirrel's height beside the name on an invitation: the size
/// web/invite_page.js draws them, which this page takes over from.
const kInviteMarkHeight = 64.0;

/// Google and Apple under the name field: one tap into the household with an
/// account that is already saved. The invite rides along, so the callback
/// lands on the accepted invite and from there in the list.
class _InviteOAuthButtons extends ConsumerStatefulWidget {
  const _InviteOAuthButtons({required this.google, required this.apple});

  final bool google;
  final bool apple;

  @override
  ConsumerState<_InviteOAuthButtons> createState() =>
      _InviteOAuthButtonsState();
}

class _InviteOAuthButtonsState extends ConsumerState<_InviteOAuthButtons>
    with WidgetsBindingObserver, OAuthLaunchHandler {
  @override
  void showOAuthError(String? message) {
    if (message != null && mounted) AppToast.error(context, message);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.google && !widget.apple) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final busy = oauthProvider != null;
    return Padding(
      padding: const EdgeInsets.only(top: MitlistSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.google)
            AppButton(
              text: l10n.authLoginGoogle,
              icon: const GoogleLogo(size: 20),
              variant: AppButtonVariant.outline,
              color: AppButtonColor.neutral,
              isLoading: oauthProvider == 'google',
              onPressed: busy ? null : () => startOAuth('google'),
            ),
          if (widget.google && widget.apple)
            const SizedBox(height: MitlistSpacing.sm),
          if (widget.apple)
            AppButton(
              text: l10n.authLoginApple,
              icon: const AppIcon(name: 'apple', size: 20),
              variant: AppButtonVariant.outline,
              color: AppButtonColor.neutral,
              isLoading: oauthProvider == 'apple',
              onPressed: busy ? null : () => startOAuth('apple'),
            ),
        ],
      ),
    );
  }
}

/// Who invited you and where to: the screen's one highlight card.
///
/// Once the public preview answers it says who sent it and where it leads
/// ("Sam invited you" / "to Flat 3B · 3 people", plans/048 stage 7), or that
/// the link has expired. Until then, or when the lookup fails, it keeps the
/// generic invite copy.
class _InviteCard extends ConsumerWidget {
  const _InviteCard({required this.code});

  final String code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final normalized = code.trim().toUpperCase();
    final preview =
        ref.watch(publicInvitePreviewProvider(normalized)).valueOrNull;
    final (headline, subtitle) = switch (preview) {
      null => (l10n.welcomeInviteHeadline, l10n.welcomeInviteSubtitle),
      PublicInvitePreview(
        status: InviteStatus.expired,
        inviterName: final inviter,
      ) =>
        (
          l10n.welcomeInviteExpiredTitle,
          inviter == null
              ? l10n.welcomeInviteExpiredBody
              : l10n.welcomeInviteExpiredAsk(inviter),
        ),
      PublicInvitePreview(
        inviterName: final inviter?,
        householdName: final household,
        memberCount: final count,
      ) =>
        (
          l10n.welcomeInviteFrom(inviter),
          l10n.welcomeInviteTo(household, count)
        ),
      PublicInvitePreview(householdName: final household) => (
          l10n.welcomeInviteHeadline,
          l10n.welcomeInviteJoin(household),
        ),
    };

    return _NoteCard(
      headline: headline,
      body: subtitle,
      // Of no use to anyone once it has run out.
      code: preview?.status == InviteStatus.expired ? null : normalized,
    );
  }
}

/// What this page has to say to whoever opened it, in its one card.
class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.headline, required this.body, this.code});

  final String headline;
  final String body;

  /// The invite's code, to compare or read out.
  final String? code;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final code = this.code;
    return AppCard(
      highlight: true,
      padding: AppCardPadding.lg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              headline,
              style: theme.textTheme.headlineSmall?.copyWith(
                color: scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: MitlistSpacing.sm),
          Text(
            body,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          if (code != null) ...[
            const SizedBox(height: MitlistSpacing.md),
            Semantics(
              label: l10n.inviteCodeLabel(code),
              excludeSemantics: true,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: MitlistSpacing.space3,
                  vertical: MitlistSpacing.sm,
                ),
                color: scheme.surfaceContainerHighest,
                child: Text(
                  code,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.onSurface,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The invitee's one-field door (plans/066): their name, then Join. It makes
/// a guest account carrying the invite (an invite-only server lets that in),
/// sets the name housemates will see, and heads for the join page with the
/// invite already accepted. Email and password can be added later from You.
class _JoinByName extends ConsumerStatefulWidget {
  const _JoinByName(
      {super.key, required this.code, required this.household, this.name});

  /// Who was here last, as a guest: most likely the same person.
  final String? name;
  final String code;
  final String? household;

  @override
  ConsumerState<_JoinByName> createState() => _JoinByNameState();
}

class _JoinByNameState extends ConsumerState<_JoinByName> {
  late final _name = TextEditingController(text: widget.name);
  bool _joining = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(_onChanged);
  }

  void _onChanged() => setState(() {});

  @override
  void dispose() {
    _name.removeListener(_onChanged);
    _name.dispose();
    super.dispose();
  }

  bool get _canJoin => _name.text.trim().isNotEmpty && !_joining;

  Future<void> _join() async {
    if (!_canJoin) return;
    final parts = _name.text.trim().split(RegExp(r'\s+'));
    setState(() => _joining = true);
    try {
      final auth = await ref.read(authServiceProviderAsync.future);
      final made = await auth.createGuest(inviteCode: widget.code);
      try {
        if (!made.cameBack) {
          await auth.updateMe(UpdateUserRequest(
            firstName: parts.first,
            // Empty, not left out: one word is the whole name.
            lastName: parts.length > 1 ? parts.skip(1).join(' ') : '',
          ));
        }
      } catch (_) {
        // The household still gets them; the name can be set again in You.
      }
      ProductEvents.instance.track(
        ProductEventName.signupCompleted,
        props: {'method': 'guest', 'path': 'invite'},
      );
      ref.read(promptBudgetProvider).markFirstRun();
      ref.read(pendingAuthNavigationProvider.notifier).state =
          acceptInvitePath(widget.code);
      ref.read(isGuestProvider.notifier).state = made.user?.isGuest ?? true;
      ref.read(authStateProvider.notifier).state = true;
    } catch (e) {
      if (!mounted) return;
      setState(() => _joining = false);
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final household = widget.household;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AppInput(
          label: l10n.inviteJoinNameLabel,
          hint: l10n.inviteJoinNameHint,
          controller: _name,
          enabled: !_joining,
          textInputAction: TextInputAction.go,
          autofillHints: const [AutofillHints.name],
          maxLength: 80,
          onSubmitted: (_) => _join(),
        ),
        const SizedBox(height: MitlistSpacing.space3),
        AppButton(
          text: household == null
              ? l10n.sheetJoinJoin
              : l10n.inviteJoinHousehold(household),
          size: AppButtonSize.lg,
          isLoading: _joining,
          onPressed: _canJoin ? _join : null,
        ),
        const SizedBox(height: MitlistSpacing.sm),
        Text(
          l10n.inviteJoinGuestNote,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }
}
