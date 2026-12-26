import 'package:flutter/material.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../widgets/brand/brand_mark.dart';
import '../../widgets/nothing_to_show_yet.dart';
import '../../widgets/spinner.dart';

/// Shown while persisted auth is restored. Avoids flashing marketing / sign-in
/// routes when reloading deep links into the app.
///
/// The squirrel and the name stand in the very middle, the size and place
/// they have on the browser's loading page (web/index.html), so the app
/// taking over from that page moves nothing. The spinner hangs below, the
/// same one in the same place.
class SessionBootstrapScreen extends StatelessWidget {
  const SessionBootstrapScreen({super.key});

  /// The lockup's height here and in web/index.html.
  static const markHeight = 48.0;

  /// The room the spinner hangs in, under the mark, here and there.
  static const spinnerRoom = 28.0;

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: SafeArea(
        child: Center(
          child: NothingToShowYet(
              child: _Late(
                  child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // As much above as hangs below: the mark stays in the middle.
              SizedBox(height: MitlistSpacing.lg + spinnerRoom),
              BrandLockup(height: markHeight),
              SizedBox(height: MitlistSpacing.lg),
              SizedBox(
                width: spinnerRoom,
                height: spinnerRoom,
                child: AppSpinner(),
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
