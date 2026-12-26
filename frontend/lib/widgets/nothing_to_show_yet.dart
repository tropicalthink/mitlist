import 'package:flutter/widgets.dart';

import '../utils/app_update.dart';

/// The app is there, but what to show is not known yet. In a browser the
/// page's own waiting view (web/index.html) stays over [child] meanwhile, so
/// what a person waited under does not go and come back.
class NothingToShowYet extends StatefulWidget {
  const NothingToShowYet({super.key, required this.child});

  final Widget child;

  @override
  State<NothingToShowYet> createState() => _NothingToShowYetState();
}

class _NothingToShowYetState extends State<NothingToShowYet> {
  @override
  void initState() {
    super.initState();
    keepWaitingPage(true);
  }

  @override
  void dispose() {
    // Once what comes instead has been drawn.
    WidgetsBinding.instance.addPostFrameCallback((_) => keepWaitingPage(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
