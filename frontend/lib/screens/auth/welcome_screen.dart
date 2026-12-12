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
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../theme/typography.dart';
import '../../utils/open_in_app.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_icon.dart';
import '../../router_redirect.dart';
import '../../services/product_events.dart';
import '../../services/prompt_budget.dart';
import '../../utils/friendly_error.dart';
import '../../widgets/app_input.dart';
import '../../widgets/app_toast.dart';

/// The first thing a new user sees: the name, one line on what it is, the
/// four things a household shares here, and two doors (start, or sign in).
/// Someone arriving from an invite link sees who invited them instead.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _logoT;
  late final List<Animation<double>> _rowT;
  bool _didStart = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: MitlistAnimations.slow,
    );
    _logoT = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.5, curve: MitlistAnimations.easeEnter),
    );
    _rowT = [
      for (var i = 0; i < 4; i++)
        CurvedAnimation(
          parent: _controller,
          curve: Interval(
            0.2 + i * 0.1,
            0.7 + i * 0.1,
            curve: MitlistAnimations.easeEnter,
          ),
        ),
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _didStart) return;
      _didStart = true;
      final invite = _inviteCode;
      ProductEvents.instance.track(
        ProductEventName.welcomeShown,
        props: {
          'path': invite != null && invite.isNotEmpty ? 'invite' : 'direct'
        },
      );
      if (MediaQuery.of(context).disableAnimations) {
        _controller.value = 1.0;
      } else {
        unawaited(_controller.forward());
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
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
    final l10n = AppLocalizations.of(context)!;
    final invite = _inviteCode;
    final invited = invite != null && invite.isNotEmpty;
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
    final nameDoor = invited &&
        providers != null &&
        providers.guest &&
        signupRefusal(providers.signup, hasInvite: true) == null &&
        invitePreview?.status != InviteStatus.expired;

    Widget wide(Widget child) => SizedBox(width: double.infinity, child: child);

    final actions = <Widget>[
      if (nameDoor) ...[
        // Joining by name above is the one solid action; an account stays
        // one tap away for people who want one or already have one.
        wide(AppButton(
          text: l10n.authJoinSignInToJoin,
          variant: AppButtonVariant.outline,
          color: AppButtonColor.neutral,
          size: AppButtonSize.lg,
          onPressed: () => _goToAuth('login'),
        )),
        const SizedBox(height: MitlistSpacing.sm),
        wide(AppButton(
          text: l10n.authJoinCreateToJoin,
          variant: AppButtonVariant.ghost,
          color: AppButtonColor.neutral,
          onPressed: () => _goToAuth(createRoute),
        )),
        if (isMobileBrowser) ...[
          const SizedBox(height: MitlistSpacing.sm),
          wide(AppButton(
            text: l10n.openInAppButton,
            variant: AppButtonVariant.ghost,
            color: AppButtonColor.neutral,
            onPressed: () => launchUrl(
              openInAppUri(
                '/join/$normalizedInvite',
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
                '/join/${invite.trim().toUpperCase()}',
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
        // Two doors. "Get started" is the account step (Google, Apple,
        // email, or a guest start); the sign-in door is for people who
        // already have one. The sample pages are there for anyone curious,
        // never in the way (plans/066).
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
        const SizedBox(height: MitlistSpacing.sm),
        wide(AppButton(
          text: l10n.welcomeSeeHowItWorks,
          variant: AppButtonVariant.ghost,
          color: AppButtonColor.neutral,
          onPressed: () => context.goNamed('tour'),
        )),
      ],
    ];

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                MitlistSpacing.md,
                MitlistSpacing.md,
                MitlistSpacing.md,
                MitlistSpacing.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(top: MitlistSpacing.xl),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Rise(t: _logoT, child: _Masthead(l10n: l10n)),
                          const SizedBox(height: MitlistSpacing.xl),
                          if (invited) ...[
                            _Rise(
                              t: _rowT.first,
                              child: _InviteCard(code: invite),
                            ),
                            if (nameDoor) ...[
                              const SizedBox(height: MitlistSpacing.lg),
                              _Rise(
                                t: _rowT[1],
                                child: _JoinByName(
                                  code: normalizedInvite,
                                  household: invitePreview?.householdName,
                                ),
                              ),
                            ],
                          ] else
                            _Pillars(l10n: l10n, anims: _rowT),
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

/// Fades a block in with a short rise; under reduced motion the controller
/// starts finished, so it is simply there.
class _Rise extends StatelessWidget {
  const _Rise({required this.t, required this.child});

  final Animation<double> t;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: t,
      child: child,
      builder: (context, child) {
        final v = t.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, (1 - v) * MitlistSpacing.sm),
            child: child,
          ),
        );
      },
    );
  }
}

/// The wordmark and the one line under it.
class _Masthead extends StatelessWidget {
  const _Masthead({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            'mitlist',
            style: MitlistTypography.logo(color: scheme.onSurface),
          ),
        ),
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

/// The four things a household shares here, one plain row each.
class _Pillars extends StatelessWidget {
  const _Pillars({required this.l10n, required this.anims});

  final AppLocalizations l10n;
  final List<Animation<double>> anims;

  @override
  Widget build(BuildContext context) {
    final rows = [
      ('listBullet', l10n.navLists, l10n.welcomePillarLists),
      ('banknotes', l10n.navMoney, l10n.welcomePillarMoney),
      ('clipboardDocumentList', l10n.navChores, l10n.welcomePillarChores),
      ('restaurant', l10n.navKitchen, l10n.welcomePillarKitchen),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, (icon, title, body)) in rows.indexed) ...[
          if (i > 0) const SizedBox(height: MitlistSpacing.lg),
          _Rise(
            t: anims[i],
            child: _PillarRow(icon: icon, title: title, body: body),
          ),
        ],
      ],
    );
  }
}

class _PillarRow extends StatelessWidget {
  const _PillarRow({
    required this.icon,
    required this.title,
    required this.body,
  });

  final String icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: MitlistSpacing.space10,
            height: MitlistSpacing.space10,
            alignment: Alignment.center,
            color: scheme.primaryContainer,
            child: AppIcon(
                name: icon,
                size: 22,
                color: MitlistTones.of(context).primaryText),
          ),
          const SizedBox(width: MitlistSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: MitlistSpacing.xs / 2),
                Text(
                  body,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final normalized = code.trim().toUpperCase();
    final preview =
        ref.watch(publicInvitePreviewProvider(normalized)).valueOrNull;
    final (headline, subtitle) = switch (preview) {
      null => (l10n.welcomeInviteHeadline, l10n.welcomeInviteSubtitle),
      PublicInvitePreview(status: InviteStatus.expired) => (
          l10n.welcomeInviteExpiredTitle,
          l10n.welcomeInviteExpiredBody,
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
            subtitle,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: MitlistSpacing.md),
          Semantics(
            label: l10n.inviteCodeLabel(normalized),
            excludeSemantics: true,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: MitlistSpacing.space3,
                vertical: MitlistSpacing.sm,
              ),
              color: scheme.surfaceContainerHighest,
              child: Text(
                normalized,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: scheme.onSurface,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ),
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
  const _JoinByName({required this.code, required this.household});

  final String code;
  final String? household;

  @override
  ConsumerState<_JoinByName> createState() => _JoinByNameState();
}

class _JoinByNameState extends ConsumerState<_JoinByName> {
  final _name = TextEditingController();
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
      await auth.createGuest(inviteCode: widget.code);
      try {
        await auth.updateMe(UpdateUserRequest(
          firstName: parts.first,
          // Empty, not left out: one word is the whole name.
          lastName: parts.length > 1 ? parts.skip(1).join(' ') : '',
        ));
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
      ref.read(isGuestProvider.notifier).state = true;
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
