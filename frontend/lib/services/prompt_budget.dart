import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Everything the app offers on its own, unasked: a sheet, a tour, a system
/// permission ask. Add a kind here before adding a new one.
enum AppPrompt {
  pushPermission,
  widgetPromo,
  calendarTour,

  /// The phone's notification ask when a cook-mode timer starts.
  cookTimerAlarms,
}

/// The app's allowance of unasked prompts: at most one per session (one run
/// of the app), and none in the session where the person signed up, set up a
/// household or joined one. A first visit shows the one thing to do next;
/// offers wait until the app is already useful to them.
///
/// Every prompt asks [tryClaim] right before it shows and stays away when it
/// gets false. Its own rules (how often, to whom) still apply first; the
/// budget only decides whether this session has room.
class PromptBudget {
  PromptBudget({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  AppPrompt? _shown;
  bool _firstRun = false;
  DateTime? _claimedAt;
  DateTime? _lineAt;

  /// How long a moment's line and a prompt keep apart (plan 072, Budgets):
  /// a prompt asked for within this of a line waits for the next visit, and
  /// a line within this of a prompt stays unsaid.
  static const Duration apart = Duration(seconds: 8);

  bool _within(DateTime? at) =>
      at != null && _now().difference(at) < PromptBudget.apart;

  /// A moment just said its line (lib/moments/moment_director.dart).
  void noteLineShown() => _lineAt = _now();

  /// Whether a prompt was claimed just now, so a moment keeps its words.
  bool get promptJustShown => _within(_claimedAt);

  /// This session is the person's first run (sign-up, household setup, a
  /// join): no prompt for the rest of it.
  void markFirstRun() => _firstRun = true;

  /// Whether a prompt could still show this session.
  bool get hasRoom => !_firstRun && _shown == null;

  /// Takes this session's one prompt for [prompt]. False when the session is
  /// a first run or another prompt already showed.
  bool tryClaim(AppPrompt prompt) {
    if (!hasRoom || _within(_lineAt)) return false;
    _shown = prompt;
    _claimedAt = _now();
    return true;
  }

  /// Takes this session's one prompt for an ask that answers something the
  /// person is looking at right now (D-79: notifications the first time a
  /// housemate changes their list), which may come in the first run too.
  /// Still one per run.
  bool tryClaimInContext(AppPrompt prompt) {
    if (_shown != null || _within(_lineAt)) return false;
    _shown = prompt;
    _claimedAt = _now();
    return true;
  }
}

/// One budget per app run; signing out and in again in the same run does not
/// refill it.
final promptBudgetProvider = Provider<PromptBudget>((ref) => PromptBudget());
