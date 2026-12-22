import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../screens/auth/welcome_screen.dart';
import '../services/invite_door.dart';

/// `/welcome`. While the HTML invite page (web/invite_page.js) covers the
/// app, nobody sees this page, and drawing it (its shaders, its own look-up
/// of the invite) only holds up Join on a slow phone.
class WelcomePage extends ConsumerWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(invitePageCoversProvider)
          ? ColoredBox(color: Theme.of(context).colorScheme.surface)
          : const WelcomeScreen();
}
