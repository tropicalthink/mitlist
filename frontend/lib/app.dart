import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'l10n/app_localizations.dart';
import 'theme/theme.dart';
import 'router.dart';
import 'providers/list_provider.dart'
    show sseServiceProvider, grocerySeedProvider, appDatabaseProvider;
import 'providers/outbox_provider.dart';
import 'services/api_client.dart' show dioProvider;
import 'services/canonical_display.dart' show setGroceryDisplayLang;
import 'services/device_time_zone.dart';
import 'services/server_language_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'providers/account_provider.dart';
import 'providers/theme_provider.dart';
import 'providers/text_settings_provider.dart';
import 'providers/locale_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/notification_provider.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'services/fcm_service.dart';
import 'services/push_permission.dart';
import 'services/push_prompt_gate.dart';
import 'services/prompt_budget.dart';
import 'widgets/push_permission_sheet.dart';
import 'providers/billing_provider.dart' show iapServiceProvider;
import 'providers/initial_sync_provider.dart';
import 'providers/external_calendar_provider.dart'
    show currentUserIdProvider, deviceCalendarSyncProvider;
import 'providers/home_widgets_provider.dart';
import 'providers/household_departure_provider.dart';
import 'providers/widget_discovery_provider.dart';
import 'services/iap_service.dart';
import 'services/product_events.dart';
import 'widgets/intl_locale_scope.dart';
import 'widgets/offline_banner.dart';
import 'widgets/recipe_import_queue_listener.dart';

import 'widgets/app_toast.dart';
import 'utils/notification_navigation.dart';
import 'utils/notification_copy.dart';

class MitlistApp extends ConsumerStatefulWidget {
  const MitlistApp({super.key});

  @override
  ConsumerState<MitlistApp> createState() => _MitlistAppState();
}

class _MitlistAppState extends ConsumerState<MitlistApp>
    with WidgetsBindingObserver {
  final _scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription? _fcmSub;
  StreamSubscription? _fcmTapSub;
  StreamSubscription<bool>? _connectivitySub;
  PushPromptGate? _pushPromptGate;
  bool _deferredInitDone = false;
  Future<void> _languageReport = Future.value();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // The live-update stream backs off up to a minute while the network is
    // gone; reconnect as soon as it is back rather than at the next tick.
    _connectivitySub =
        ref.read(connectivityServiceProvider).onStatusChange.listen((online) {
      if (online) ref.read(sseServiceProvider).wake();
    });
    if (IapService.isSupported) {
      // The store can redeliver unfinished transactions before authentication
      // finishes. Subscribe immediately; failed delivery is retained and
      // retried after the authenticated bootstrap below.
      unawaited(ref.read(iapServiceProvider.future));
    }
  }

  void _ensureDeferredInit() {
    if (_deferredInitDone || !ref.read(authStateProvider)) return;
    _deferredInitDone = true;
    // Drains are skipped while signed out; send whatever waited for this
    // sign-in.
    unawaited(ref
        .read(outboxCoordinatorProvider.future)
        .then((coordinator) => coordinator.drain())
        .catchError((Object _) {}));
    // Cold-start pull of the active household, so screens never sit on stale
    // cache without at least attempting (and surfacing) a refresh.
    unawaited(ref.read(initialSyncProvider.notifier).start());
    // Kick off the grocery/alias seed as early as possible (app bootstrap,
    // right after auth) rather than waiting for whichever screen the user
    // opens first — it's a one-time but heavy load (~280k alias rows) that
    // shares the same serial DB connection as interactive list writes, so
    // starting it here gives it a head start before the user is likely to be
    // actively typing into a list.
    ref.read(grocerySeedProvider);
    if (IapService.isSupported) {
      unawaited(
        ref
            .read(iapServiceProvider.future)
            .then((service) => service.retryPendingVerification()),
      );
    }
    _initPushSubscriptions();
    _startPushPromptGate();
    _queueLanguageReport();
    _startHomeWidgets();
    // A household deleted, or left or lost on another device, moves the app
    // off it as soon as the live stream says so.
    ref.read(householdDepartureProvider);
    // Product events follow the signed-in person's own choice (You).
    unawaited(ref
        .read(currentUserIdProvider.future)
        .then(ProductEvents.instance.usePerson)
        .catchError((Object _) {}));
    // Shared household calendars: upload this phone's shared calendars if
    // this install has a device connection (at most every 15 minutes).
    // Fire-and-forget; it never blocks startup and touches no database.
    unawaited(ref.read(deviceCalendarSyncProvider).syncIfDue());
  }

  /// Home screen widgets, Siri, Controls, the Android quick add and app icon
  /// shortcuts (plans/047): hand native code a credential and a snapshot,
  /// and take over what it queued.
  void _startHomeWidgets() {
    unawaited(ref.read(appShortcutsProvider).initialize((location) {
      ref.read(routerProvider).go(location);
    }));
    unawaited(ref
        .read(homeWidgetsControllerProvider.future)
        .then((controller) => controller.start())
        .catchError((Object _) {}));
  }

  /// Keeps the server's copy of the UI language current, so email arrives in
  /// the language the app shows. Runs after sign-in, on a language change
  /// under You, and when the device language changes; runs one at a time so a
  /// start-up burst queues at most one outbox op.
  void _queueLanguageReport() {
    _languageReport = _languageReport.then((_) => _reportLanguage());
  }

  Future<void> _reportLanguage() async {
    try {
      await ref.read(localeProvider.notifier).ready;
      if (!mounted || !ref.read(authStateProvider)) return;
      final language = effectiveLanguageCode(
        ref.read(localeProvider),
        WidgetsBinding.instance.platformDispatcher.locales,
      );
      final authService = await ref.read(authServiceProviderAsync.future);
      final prefs = await SharedPreferences.getInstance();
      final timeZone = await deviceTimeZone();
      final marker = languageToQueueMarker(
        language: language,
        me: authService.cachedMe,
        lastQueued: prefs.getString(kQueuedServerLanguageKey),
        timeZone: timeZone,
      );
      if (marker == null) return;
      // Queued, not sent: the outbox delivers it with the next sync, so a
      // change made offline still reaches the server.
      final accounts = await ref.read(accountRepositoryProvider.future);
      await accounts.queueLanguage(language, timeZone: timeZone);
      await prefs.setString(kQueuedServerLanguageKey, marker);
    } catch (_) {
      // Signed out mid-flight or storage unavailable: the next launch or
      // language change tries again.
    }
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (ref.read(authStateProvider)) _queueLanguageReport();
  }

  /// Offers push notifications after the user's first change inside a
  /// household, not on the first cold start. The OS dialog only appears once
  /// they have accepted the in-app explainer.
  void _startPushPromptGate() {
    if (!PushPermission.isSupported) return;
    _pushPromptGate = PushPromptGate(
      // Drift replays the current count on subscribe; skip it so ops left
      // over from a previous offline session do not trigger the offer on
      // launch, which is exactly the moment this gate exists to avoid.
      firstActions: ref
          .read(appDatabaseProvider)
          .watchOutboxCount()
          .skip(1)
          .where((count) => count > 0),
      hasHousehold: () => ref.read(currentGroupIdProvider) != null,
      isDecided: PushPromptStore.isDecided,
      hasSystemPermission: PushPermission.isGranted,
      showPrompt: _offerPushNotifications,
    )..start();
  }

  Future<void> _offerPushNotifications() async {
    final context = rootNavigatorKey.currentContext;
    if (context == null || !mounted) return;
    // Not this session (a first run, or another offer already showed): the
    // gate asks again after a change in a later session.
    if (!ref.read(promptBudgetProvider).tryClaim(AppPrompt.pushPermission)) {
      return;
    }
    final accepted = await showPushPermissionSheet(context);
    // Swiping the sheet away counts as an answer too: asking again on the
    // next tap would be nagging.
    await PushPromptStore.markDecided();
    if (accepted != true || !mounted) return;

    final outcome = await PushPermission.request(ref.read(dioProvider));
    if (outcome != PushPermissionOutcome.denied || !context.mounted) return;
    final l10n = AppLocalizations.of(context);
    if (l10n == null) return;
    AppToast.info(context, l10n.pushPromptDeniedHint);
  }

  void _initPushSubscriptions() {
    // Registers the device token at sign-in, before any permission decision:
    // the silent widget refresh push needs no permission (plans/047).
    FcmService.init(ref.read(dioProvider)).catchError((Object _) {
      // Push is optional; nothing in the app may depend on it starting.
      return false;
    }).then((ready) {
      if (!ready || !mounted) return;

      _fcmSub = FcmService.onForegroundMessage.listen((message) {
        // Silent widget refreshes are for native code (plans/047, C6).
        if (message.data['type'] == 'widget_refresh') return;
        ref.invalidate(unreadNotificationCountProvider);
        final title = message.notification?.title;
        final body = message.notification?.body;
        if (title == null && body == null) return;
        final messenger = _scaffoldMessengerKey.currentState;
        if (messenger == null || !messenger.mounted) return;
        final l10n = AppLocalizations.of(messenger.context);
        final text = l10n == null
            ? null
            : resolveNotificationText(
                l10n: l10n,
                fallbackTitle: title ?? '',
                fallbackBody: body ?? title ?? '',
                data: message.data,
              );
        AppToast.notification(
          messenger,
          // A push with only a title has nothing to put underneath it, so the
          // title becomes the body rather than being printed twice.
          title: text == null || text.title.isEmpty ? null : text.title,
          body: text?.body ?? body ?? title!,
          actionLabel: l10n == null
              ? null
              : _notificationActionLabel(message.data['screen'], l10n),
          onAction: () => unawaited(_handleNotificationTap(message)),
        );
      });

      _fcmTapSub = FcmService.onNotificationTap.listen(_handleNotificationTap);

      FcmService.checkInitialMessage().then((msg) {
        if (msg != null) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _handleNotificationTap(msg),
          );
        }
      });
    });
  }

  String _notificationActionLabel(
    String? screen,
    AppLocalizations l10n,
  ) {
    return switch (screen) {
      'listDetail' => l10n.notificationsOpenList,
      'choreDetail' => l10n.notificationsOpenChore,
      'expenseDetail' ||
      'settlements' ||
      'recurringExpenses' =>
        l10n.notificationsOpenMoney,
      'mealPlan' || 'recipeDetail' => l10n.notificationsOpenRecipes,
      'householdHub' => l10n.notificationsOpenHousehold,
      _ => l10n.commonView,
    };
  }

  Future<void> _handleNotificationTap(RemoteMessage message) async {
    final bootstrap = ref.read(authBootstrapProvider);
    if (bootstrap.isLoading || !ref.read(authStateProvider)) {
      return;
    }
    final data = message.data;
    final notificationId = data['notification_id'];
    if (notificationId != null && notificationId.isNotEmpty) {
      unawaited(_markPushNotificationRead(notificationId));
    }
    final router = ref.read(routerProvider);
    await navigateNotificationPayload(
      router,
      data,
      preserveInbox: false,
      switchGroup: ref.read(switchToOwnHouseholdProvider),
    );
  }

  Future<void> _markPushNotificationRead(String notificationId) async {
    try {
      // Queued like an inbox tap, so a push opened offline still ends up read.
      final accounts = await ref.read(accountRepositoryProvider.future);
      await accounts.markNotificationRead(notificationId);
      ref.invalidate(unreadNotificationCountProvider);
    } catch (_) {
      // Navigation should still succeed if the queue write fails.
    }
  }

  @override
  void dispose() {
    _fcmSub?.cancel();
    _fcmTapSub?.cancel();
    _connectivitySub?.cancel();
    _pushPromptGate?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      // Nothing in the background reads live updates (widgets get pushes),
      // and an open stream wakes the phone for every keep-alive. Resume
      // reopens it and replays what was missed.
      ref.read(sseServiceProvider).suspend();
    }
    if (state == AppLifecycleState.paused && ref.read(authStateProvider)) {
      // Leaving the app ends whatever editing session was open (a list, the
      // meal plan, expenses): release the batched notifications now so the
      // household gets its one summary right away. Best-effort; the server's
      // fallback window still delivers if this never arrives.
      unawaited(
        ref
            .read(notificationServiceProviderAsync.future)
            .then((service) => service.flushAllDigests()),
      );
      // Same for queued writes: the sync session ends with the visit, so push
      // them now while the OS still lets us use the network. This goes
      // through an outbox hold (an open list keeps its hold, and undo there
      // falls back to the server restore paths for what this sent): the OS
      // may kill a backgrounded app, and housemates must get the changes.
      final coordinator = ref.read(outboxCoordinatorProvider).valueOrNull;
      if (coordinator != null) {
        unawaited(coordinator.flushSession(reason: 'app paused'));
      }
      ref.read(homeWidgetsControllerProvider).valueOrNull?.onPaused();
    }
    if (state == AppLifecycleState.resumed) {
      // Whatever the connectivity service believes right now was learned before
      // we lost the foreground, when the OS may have been holding our network
      // down. Clear it first so the drain below decides on a fresh probe.
      ref.read(connectivityServiceProvider).reset();
      final coordinator = ref.read(outboxCoordinatorProvider).valueOrNull;
      final widgets = ref.read(homeWidgetsControllerProvider).valueOrNull;
      if (widgets != null && ref.read(authStateProvider)) {
        // Taps on home screen widgets made while away join the outbox before
        // it drains.
        unawaited(widgets.importOps().whenComplete(() {
          coordinator?.drain();
          unawaited(widgets.onResumed());
        }));
      } else {
        coordinator?.drain();
      }
      // Reopen SSE, closed on pause; a resume without a pause (inactive only)
      // force-reconnects in case the OS silently dropped the connection.
      ref.read(sseServiceProvider).reconnect();
      if (IapService.isSupported && ref.read(authStateProvider)) {
        unawaited(
          ref
              .read(iapServiceProvider.future)
              .then((service) => service.retryPendingVerification()),
        );
      }
      // Re-run the banner state now rather than waiting out the poll interval,
      // so a stale offline bar never survives into the first visible frame.
      ref.invalidate(outboxStateProvider);
      ref.invalidate(unreadNotificationCountProvider);
      // Someone may have just added (or removed) a home screen widget.
      ref.invalidate(installedHomeWidgetsProvider);
      if (ref.read(authStateProvider)) {
        unawaited(ref.read(deviceCalendarSyncProvider).syncIfDue());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(authStateProvider, (previous, authenticated) {
      if (!authenticated) {
        _deferredInitDone = false;
        ref.read(initialSyncProvider.notifier).reset();
        ref.invalidate(unreadNotificationCountProvider);
        unawaited(_fcmSub?.cancel());
        unawaited(_fcmTapSub?.cancel());
        _fcmSub = null;
        _fcmTapSub = null;
        unawaited(ref.read(appShortcutsProvider).clear());
        ref.invalidate(homeWidgetsControllerProvider);
        // Stops any calendar upload in flight; a new sign-in gets a new one.
        ref.invalidate(deviceCalendarSyncProvider);
        unawaited(ProductEvents.instance.usePerson(null));
      } else if (previous == false) {
        _ensureDeferredInit();
      }
    });
    ref.listen(authBootstrapProvider, (prev, next) {
      next.whenData((authenticated) {
        if (authenticated) _ensureDeferredInit();
      });
    });
    // Moved off a household that ended or that this person lost elsewhere:
    // say which, so the switch is not a mystery.
    ref.listen<String?>(householdGoneNoticeProvider, (previous, name) {
      final messenger = _scaffoldMessengerKey.currentState;
      if (name == null || messenger == null || !messenger.mounted) return;
      final l10n = AppLocalizations.of(messenger.context);
      if (l10n != null) {
        AppToast.info(messenger.context, l10n.householdGoneNotice(name));
      }
      ref.read(householdGoneNoticeProvider.notifier).state = null;
    });
    ref.listen<Locale?>(localeProvider, (previous, next) {
      if (previous != next && ref.read(authStateProvider)) {
        _queueLanguageReport();
      }
    });
    if (ref.read(authStateProvider)) {
      _ensureDeferredInit();
    }

    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final accent = ref.watch(effectiveAccentProvider);
    final boldText = ref.watch(boldTextProvider);
    final locale = ref.watch(localeProvider);
    // Keep the grocery label language in sync with the app locale so canonical
    // items render in the user's language (de/en/fr/es shipped in the seed).
    setGroceryDisplayLang(locale?.languageCode);

    return MaterialApp.router(
      title: 'mitlist',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _scaffoldMessengerKey,
      theme: MitlistTheme.lightWith(accent, boldText: boldText),
      darkTheme: MitlistTheme.darkWith(accent, boldText: boldText),
      themeMode: themeMode,
      routerConfig: router,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      localeListResolutionCallback: resolveAppLocale,
      builder: (context, child) {
        final showBanner = ref.watch(outboxStateProvider).maybeWhen(
              data: (state) => state.status != OutboxStatus.online,
              orElse: () => false,
            );

        final textSize = ref.watch(textSizeProvider);
        final mediaQuery = MediaQuery.of(context);

        var data = mediaQuery;
        if (showBanner) {
          // The banner occupies the status-bar strip, so the routed content
          // below it must not inset for it a second time.
          data = data.copyWith(padding: data.padding.copyWith(top: 0));
        }
        if (textSize != TextSizeOption.defaultSize) {
          // Composed with whatever the platform asks for, so the app setting
          // reads as "a bit bigger than my phone already makes it".
          data = data.copyWith(
            textScaler: TextScaler.linear(
              mediaQuery.textScaler.scale(1.0) * textSize.scale,
            ),
          );
        }

        var content = child!;
        if (data != mediaQuery) {
          content = MediaQuery(data: data, child: content);
        }

        return IntlLocaleScope(
          child: AppFrame(child: RecipeImportQueueListener(child: content)),
        );
      },
    );
  }
}

/// What every screen sits under: the sync bar above the routed pages.
class AppFrame extends StatelessWidget {
  const AppFrame({super.key, required this.child});

  /// The router's pages.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const OfflineBanner(),
        // Every route's modal barrier hides from screen readers what was
        // painted before it, up to the nearest semantics container. Without
        // one here that reached the sync bar, on every screen.
        Expanded(child: Semantics(container: true, child: child)),
      ],
    );
  }
}
