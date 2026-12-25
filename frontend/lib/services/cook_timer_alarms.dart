import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../theme/colors.dart';
import 'prompt_budget.dart';

/// The alarm of one running cook-mode timer: a notification the phone shows
/// at [at] when mitlist is not in front (locked, another app open).
class CookTimerAlarm {
  const CookTimerAlarm({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    required this.channel,
  });

  /// One per recipe step timer ([cookTimerAlarmId]): setting it again
  /// replaces the alarm, so a timer never has two.
  final int id;
  final DateTime at;

  /// The recipe's name.
  final String title;

  /// The step and timer, as the in-app toast says it.
  final String body;

  /// What the phone's notification settings call these alarms.
  final String channel;
}

/// The phone's alarms. [LocalCookTimerAlarms] in the app; tests use a fake.
abstract interface class CookTimerAlarms {
  /// False where nothing can ring outside the app (web, desktop): cook mode
  /// then asks nothing and sets nothing.
  bool get isSupported;

  /// Whether the phone lets mitlist notify, read without asking.
  Future<bool> isAllowed();

  /// Shows the phone's notification permission ask; true when allowed.
  Future<bool> requestPermission();

  /// Sets [alarm], replacing any alarm with its id.
  Future<void> schedule(CookTimerAlarm alarm);

  /// Takes the alarm back, and its notification if it already showed.
  Future<void> cancel(int id);
}

/// A stable id for the alarm of [recipeId]'s step [step], timer [timer]
/// (FNV-1a, 31 bits): the same timer started again after the app was
/// killed replaces its old alarm instead of ringing twice.
int cookTimerAlarmId(String recipeId, int step, int timer) {
  var hash = 0x811c9dc5;
  for (final unit in '$recipeId/$step/$timer'.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

const _askedKey = 'cook_timer_alarms_asked';

/// Whether this cook-mode visit may set alarms. Asks the phone only when it
/// does not allow notifications yet, never twice on one phone, and only
/// when the session's prompt budget has room (AppPrompt.cookTimerAlarms).
/// False means the timers work in front only, and the app says nothing.
Future<bool> mayRingCookTimers(
    CookTimerAlarms alarms, PromptBudget budget) async {
  if (!alarms.isSupported) return false;
  if (await alarms.isAllowed()) return true;
  final SharedPreferences prefs;
  try {
    prefs = await SharedPreferences.getInstance();
  } catch (_) {
    return false;
  }
  if (prefs.getBool(_askedKey) ?? false) return false;
  if (!budget.tryClaim(AppPrompt.cookTimerAlarms)) return false;
  await prefs.setBool(_askedKey, true);
  return alarms.requestPermission();
}

/// Alarms through flutter_local_notifications on Android and iOS.
///
/// Android: the alarm is inexact (setAndAllowWhileIdle) unless the phone
/// allows exact alarms without asking (Android 11 and older). The app does
/// not declare SCHEDULE_EXACT_ALARM or USE_EXACT_ALARM, which Play reserves
/// for alarm-clock and calendar apps; on Android 12 and newer an alarm can
/// so come late while the phone idles.
///
/// iOS: AppDelegate is untouched, so FlutterFire keeps the notification
/// centre's delegate. The phone shows these alarms only while mitlist is
/// away; in front FlutterFire presents nothing that is not an FCM message,
/// and cook mode takes the alarm back before it would ring.
///
/// A plugin failure means no alarm: the timer still works in front.
class LocalCookTimerAlarms implements CookTimerAlarms {
  static const _channelId = 'cook_timers';

  late final _plugin = FlutterLocalNotificationsPlugin();
  Future<bool>? _ready;

  @override
  bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  IOSFlutterLocalNotificationsPlugin? get _ios =>
      _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();

  Future<bool> _init() => _ready ??= _guard(() async {
        final ready = await _plugin.initialize(
          settings: const InitializationSettings(
            // The squirrel in one ink, as a push shows it: the status bar
            // says which app, the words say it is a timer.
            android: AndroidInitializationSettings('ic_stat_mitlist'),
            // Permission is asked when a timer starts, never on start-up.
            iOS: DarwinInitializationSettings(
              requestAlertPermission: false,
              requestBadgePermission: false,
              requestSoundPermission: false,
            ),
          ),
        );
        return ready ?? false;
      });

  static Future<bool> _guard(Future<bool> Function() call) async {
    try {
      return await call();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> isAllowed() => _guard(() async {
        if (!await _init()) return false;
        final android = _android;
        if (android != null) {
          return await android.areNotificationsEnabled() ?? false;
        }
        final options = await _ios?.checkPermissions();
        return options?.isEnabled ?? false;
      });

  @override
  Future<bool> requestPermission() => _guard(() async {
        if (!await _init()) return false;
        final android = _android;
        if (android != null) {
          return await android.requestNotificationsPermission() ?? false;
        }
        return await _ios?.requestPermissions(alert: true, sound: true) ??
            false;
      });

  @override
  Future<void> schedule(CookTimerAlarm alarm) => _guard(() async {
        if (!await _init()) return false;
        final exact = await _android?.canScheduleExactNotifications() ?? false;
        await _plugin.zonedSchedule(
          id: alarm.id,
          title: alarm.title,
          body: alarm.body,
          scheduledDate: tz.TZDateTime.from(alarm.at, tz.UTC),
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              _channelId,
              alarm.channel,
              importance: Importance.high,
              priority: Priority.high,
              category: AndroidNotificationCategory.reminder,
              color: MitlistColors.primary500,
            ),
            iOS: const DarwinNotificationDetails(
              presentAlert: false,
              presentBanner: false,
              presentList: false,
              presentSound: false,
            ),
          ),
          androidScheduleMode: exact
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.inexactAllowWhileIdle,
        );
        return true;
      });

  @override
  Future<void> cancel(int id) => _guard(() async {
        if (!await _init()) return false;
        await _plugin.cancel(id: id);
        return true;
      });
}

final cookTimerAlarmsProvider =
    Provider<CookTimerAlarms>((ref) => LocalCookTimerAlarms());
