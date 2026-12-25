import 'package:flutter/material.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../theme/typography.dart';
import '../../widgets/nothing_to_show_yet.dart';

/// Shown while persisted auth is restored. Avoids flashing marketing / sign-in
/// routes when reloading deep links into the app.
class SessionBootstrapScreen extends StatelessWidget {
  const SessionBootstrapScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: NothingToShowYet(
              child: _Late(
                  child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('mitlist',
                  style: MitlistTypography.logo(
                    color: Theme.of(context).colorScheme.onSurface,
                  )),
              const SizedBox(height: MitlistSpacing.lg),
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ],
          ))),
        ),
      ),
    );
  }
}

/// Fades its child in only when it is still there after a moment: restoring
/// a session usually takes a few milliseconds, and a logo and spinner for
/// that long are a flash between the launch screen and the app.
class _Late extends StatelessWidget {
  const _Late({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: MitlistAnimations.restoreReveal,
        curve: const Interval(0.7, 1),
        builder: (context, t, child) => Opacity(opacity: t, child: child),
        child: child,
      );
}
