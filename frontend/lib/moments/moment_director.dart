import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../services/prompt_budget.dart';
import '../utils/haptics.dart';
import 'ink_shaders.dart';
import 'moment.dart';

/// How a moment plays, as the director decided it.
@immutable
class MomentPlay {
  const MomentPlay({
    required this.motion,
    required this.words,
    required this.speed,
  });

  /// Whether the thing moves; false shows its end state at once (reduced
  /// motion, a burst, another moment on stage).
  final bool motion;

  /// Whether the moment may say its line.
  final bool words;

  /// Tempo (law 4): how many times faster than the first of a run of the
  /// same kind. 1 to 3.
  final double speed;

  static const MomentPlay still =
      MomentPlay(motion: false, words: false, speed: 1);
}

/// Decides every moment (plan 072): budgets, tempo, reduced motion, prompts
/// and collisions, and plays the haptic by tier. Screens never call
/// Haptics themselves (test/structure/moments_haptics_test.dart).
///
/// - [touch]: tier 0, the selection haptic now.
/// - [play]: asks how a moment plays. Closed plays the success haptic now;
///   Done waits for its contact frame ([contact] or [penStroke]); a
///   housemate's mark plays none, except someone moving in (D-84).
class MomentDirector {
  MomentDirector({
    PromptBudget? prompts,
    String? Function()? userId,
    DateTime Function()? now,
    Future<SharedPreferences>? prefs,
  })  : _prompts = prompts,
        _userId = userId ?? (() => null),
        // The clock tests can move (package:clock), so a held stage ends
        // on the test's time as on the phone's.
        _now = now ?? clock.now {
    unawaited((prefs ?? SharedPreferences.getInstance()).then<void>(
      (p) => _prefs = p,
      onError: (Object _) {},
    ));
  }

  final PromptBudget? _prompts;
  final String? Function() _userId;
  final DateTime Function() _now;
  SharedPreferences? _prefs;

  /// Lines from moments: at most this many a run and a day per person
  /// (Restraint).
  static const int wordsPerRun = 3;
  static const int wordsPerDay = 5;

  /// A run of the same kind within this window plays faster (law 4).
  static const Duration tempoWindow = Duration(seconds: 10);

  /// How long a moment holds the stage for lower ones (law 10).
  static const Duration stageHold = Duration(milliseconds: 1600);

  /// More housemates' marks than this in one go land without motion.
  static const int burst = 3;

  int _wordsThisRun = 0;
  final Map<String, List<DateTime>> _runs = {};
  MomentPriority? _stage;
  DateTime? _stageAt;
  final Set<String> _closedToday = {};

  /// A shared director for widgets with no ProviderScope above them (tests
  /// of a single widget). Its budgets are its own.
  static final MomentDirector fallback = MomentDirector(prefs: Future.error(0));

  /// The app's director, or [fallback].
  static MomentDirector of(BuildContext context) {
    try {
      return ProviderScope.containerOf(context, listen: false)
          .read(momentDirectorProvider);
    } catch (_) {
      return fallback;
    }
  }

  /// Tier 0: a press. The selection haptic, nothing else.
  void touch() => unawaited(Haptics.selection());

  /// A weighty press (picking a line up to drag it, a long press).
  void press() => unawaited(Haptics.medium());

  /// Decides how [moment] plays. [reduceMotion] is the person's setting
  /// ([MitlistAnimations.enabled]). [own]: the person's own hand brought it
  /// about; a Closed moment a housemate finished never buzzes here (D-84).
  MomentPlay play(Moment moment, {bool reduceMotion = false, bool own = true}) {
    final now = _now();
    final speed = _tempo(moment, now);
    final onStage = _stage;
    final stageLive = onStage != null &&
        _stageAt != null &&
        now.difference(_stageAt!) < stageHold;
    final outranked = stageLive && onStage.index < moment.priority.index;
    final words = moment.speaks && !outranked && _maySpeak(moment, now);
    // Only words hold the stage: a silent moment (a tick landing) never
    // quiets the words that follow it (the list it just finished).
    if (moment.speaks && (words || !outranked)) {
      if (moment.tier != MomentTier.touch) {
        _stage = moment.priority;
        _stageAt = now;
      }
    }
    switch (moment.tier) {
      case MomentTier.touch:
        unawaited(Haptics.selection());
      case MomentTier.done:
        // On the motion's contact frame ([contact], [penStroke]); with
        // reduced motion the piece makes contact right after its frame.
        break;
      case MomentTier.closed:
        if (own && moment.buzzes) unawaited(Haptics.success());
      case MomentTier.together:
        // Not your hand: no buzz. Someone moving in keeps theirs (D-84).
        if (moment is HousemateJoined) unawaited(Haptics.light());
      case MomentTier.keepsake:
        break;
    }
    return MomentPlay(motion: !reduceMotion, words: words, speed: speed);
  }

  /// Housemates' marks arriving together: motion only for a few.
  bool arrivalsMove(int count, {bool reduceMotion = false}) =>
      !reduceMotion && count > 0 && count <= burst;

  /// A Done moment's motion made contact (a line landed): the light haptic.
  void contact() => unawaited(Haptics.light());

  /// A pen stroke of [length] by the person's own hand starts: the native
  /// pattern runs along it and ends in its tick as the pen lifts. Answers
  /// whether it did; when not, the stroke calls [contact] as it lifts.
  Future<bool> penStroke(Duration length, {double weight = 1}) =>
      Haptics.penStroke(length, weight: weight);

  /// A toast that already answers (an error, an Undo) holds the stage, so
  /// no lower moment speaks over it.
  void noteToast({required bool error}) {
    _stage = error ? MomentPriority.error : MomentPriority.undo;
    _stageAt = _now();
  }

  // ---- Frame budget (law 7, graceful down) ---------------------------------

  int _moving = 0;
  int _misses = 0;
  bool _watching = false;

  /// The budget a frame of a moment must hold: a 60 Hz frame and a half.
  static const Duration frameBudget = Duration(microseconds: 25000);

  /// A piece's motion started; frames are watched while any is moving.
  void motionStarted() {
    _moving++;
    if (!_watching) {
      _watching = true;
      SchedulerBinding.instance.addTimingsCallback(_onTimings);
    }
  }

  void motionEnded() {
    if (_moving > 0) _moving--;
  }

  void _onTimings(List<FrameTiming> timings) {
    if (_moving == 0 || InkShaders.degraded) return;
    for (final timing in timings) {
      if (timing.totalSpan > frameBudget) _misses++;
    }
    if (_misses >= 2) InkShaders.degrade();
  }

  // ---- Budgets ---------------------------------------------------------------

  double _tempo(Moment moment, DateTime now) {
    if (moment.tier != MomentTier.done) return 1;
    final run = _runs.putIfAbsent(moment.kind, () => [])
      ..removeWhere((at) => now.difference(at) > tempoWindow)
      ..add(now);
    return (1 + 0.5 * (run.length - 1)).clamp(1.0, 3.0);
  }

  bool _maySpeakToday(DateTime now) {
    final prefs = _prefs;
    final user = _userId();
    if (prefs == null || user == null) return true;
    return (prefs.getInt(_dayKey(user, now)) ?? 0) < wordsPerDay;
  }

  bool _maySpeak(Moment moment, DateTime now) {
    if (_wordsThisRun >= wordsPerRun) return false;
    if (!_maySpeakToday(now)) return false;
    if (_prompts?.promptJustShown ?? false) return false;
    final key = moment.budgetKey;
    final user = _userId() ?? '';
    final today = _day(now);
    if (key != null) {
      final memo = '$user|$key|$today';
      if (_closedToday.contains(memo)) return false;
      final prefs = _prefs;
      if (prefs?.getString('moment_closed:$user:$key') == today) return false;
      _closedToday.add(memo);
      unawaited(prefs?.setString('moment_closed:$user:$key', today));
    }
    _wordsThisRun++;
    final prefs = _prefs;
    final u = _userId();
    if (prefs != null && u != null) {
      final dayKey = _dayKey(u, now);
      unawaited(prefs.setInt(dayKey, (prefs.getInt(dayKey) ?? 0) + 1));
    }
    _prompts?.noteLineShown();
    return true;
  }

  static String _day(DateTime at) =>
      '${at.year}-${at.month.toString().padLeft(2, '0')}-'
      '${at.day.toString().padLeft(2, '0')}';

  static String _dayKey(String user, DateTime at) =>
      'moment_words:$user:${_day(at)}';
}

/// One director per app run.
final momentDirectorProvider = Provider<MomentDirector>((ref) {
  return MomentDirector(
    prompts: ref.read(promptBudgetProvider),
    userId: () => ref.read(currentUserIdProvider).valueOrNull,
  );
});
