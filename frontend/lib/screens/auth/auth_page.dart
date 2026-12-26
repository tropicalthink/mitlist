import 'package:flutter/material.dart';

import '../../theme/spacing.dart';
import '../../widgets/brand/brand_mark.dart';
import '../../widgets/whole_words.dart';

/// The page every sign-in screen sits on: the squirrel with the name (the
/// same mark as the icon that was tapped to get here), an optional title,
/// then the screen's own content on the plain page, width-capped and
/// scrollable so a keyboard or a large text size never hides a field.
class AuthPage extends StatelessWidget {
  const AuthPage({
    super.key,
    required this.child,
    this.title,
    this.footer,
  });

  final String? title;
  final Widget child;

  /// Quiet links under the content (a server switch, a way back).
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              MitlistSpacing.md,
              MitlistSpacing.xl,
              MitlistSpacing.md,
              MitlistSpacing.lg,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const ExcludeSemantics(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: BrandLockup(height: 40),
                    ),
                  ),
                  const SizedBox(height: MitlistSpacing.xl),
                  if (title != null) ...[
                    Semantics(
                      header: true,
                      child: WholeWords(
                        title!,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(height: MitlistSpacing.lg),
                  ],
                  child,
                  if (footer != null) ...[
                    const SizedBox(height: MitlistSpacing.md),
                    footer!,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
