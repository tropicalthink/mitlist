import 'package:flutter/widgets.dart';

import '../../services/first_lines.dart';
import '../../services/scan/household_suggestion_engine.dart';

/// The first list while it is on no household's yet: what the cold start's
/// screen draws, and what the one who makes the household behind it
/// ([ColdStartWork]) writes down.
class ColdStartDraft extends ChangeNotifier {
  /// The add line, which the list takes over as it is.
  final addLine = HandedAddLine();
  final lines = <String>[];
  final ticked = <int>{};

  /// What fits the words being typed: the list's own engine, handed over to
  /// it with the rest.
  final suggestions = HouseholdSuggestionEngine();
  String suggestedFor = '';

  /// The line whose words were tapped last: only the real list edits lines,
  /// so it opens with this one (unless the add line was taken up again).
  int? editWanted;

  /// The back arrow was tapped before the household existed: it is answered
  /// (with Lists) the moment the list is made. A second tap takes it back.
  bool backWanted = false;

  /// Someone headed for an invite or a sign-in: the list stops making
  /// itself, so their way in is not overtaken by a guest of its own.
  bool paused = false;

  /// The app bar's menu is up.
  bool menuOpen = false;

  /// The app's pages are drawn around this one. On a first visit in a browser
  /// they come later, and only then is there a way to the list: a hand-over
  /// before that ends on Home.
  bool pagesThere = false;

  bool offline = false;

  /// The server takes no guest from here; the person is offered an account.
  bool refused = false;

  /// The language the screen is in.
  Locale locale = const Locale('en');

  /// The screen has gone.
  bool closed = false;

  List<String> get openLines => [
        for (final (i, line) in lines.indexed)
          if (!ticked.contains(i)) line,
      ];

  /// Draws what [change] changed.
  void update(void Function() change) {
    if (closed) return;
    change();
    notifyListeners();
  }

  @override
  void dispose() {
    closed = true;
    addLine.leave();
    super.dispose();
  }
}

/// What goes on behind the first list, with the rest of the app
/// (cold_start_household.dart).
abstract interface class ColdStartWork {
  /// Makes the account, household and list, once.
  void begin();

  /// Nobody has done anything yet: somebody known to this browser gets their
  /// own list after all, not a stranger's empty one.
  void lookWhoseBrowser();

  /// The lines or their ticks changed. False while no list takes them yet.
  bool write();

  /// Every line goes.
  void clear();

  /// The rarer things that fit [words], once their names are read.
  Future<void> suggestRest(String words);

  Future<void> haveInvite(BuildContext context);
  void signIn(BuildContext context);
  void createAccount(BuildContext context);
}
