import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../screens/auth/cold_start_draft.dart';

/// The app beyond the first list: every page and the way between them, the
/// household's data, the server, what reports failures.
///
/// A phone has all of it from the start. A browser on a first visit draws the
/// first list with a tenth of the code and fetches this behind it
/// (first/rest.dart). So what the first list is made of (the screen, its
/// widgets, the theme) imports none of that; the little it wants to know of
/// it, it asks here, and does without until there is an answer
/// (test/structure/first_load_test.dart keeps it so).
abstract interface class RestOfApp {
  /// Starts what the app does beside drawing. [draw] puts it on screen, where
  /// nothing is drawn yet.
  Future<void> start({void Function()? draw});

  /// Waits for what the pages ask before the first of them can be drawn: who
  /// is signed in.
  Future<void> ready(ProviderContainer app);

  /// Every page of the app, with the way between them.
  RouterConfig<Object> pages(WidgetRef ref);

  /// What stands and listens around the pages: the sync bar, notifications.
  Widget around(Widget pages);

  /// Makes the household behind the first list ([ColdStartDraft]).
  ColdStartWork coldStart(ColdStartDraft draft, ProviderContainer app);

  /// A tab's title with the household's name under it, where that helps.
  Widget withHousehold(Widget title);

  /// The bell and the profile, on the tabs.
  List<Widget> shellActions(BuildContext context);

  /// Who is signed in; null until that is known.
  String? userId(Ref ref);

  /// Whether they have the colours that come with the supporter pack.
  bool supporterPerks(Ref ref);
}
