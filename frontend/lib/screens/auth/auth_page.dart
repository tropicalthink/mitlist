import 'package:flutter/material.dart';

import '../../theme/spacing.dart';
import '../../theme/typography.dart';

/// The page every sign-in screen sits on: the wordmark, an optional title,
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
                  ExcludeSemantics(
                    child: Text(
                      'mitlist',
                      style: MitlistTypography.logo(color: scheme.onSurface)
                          .copyWith(fontSize: 32),
                    ),
                  ),
                  const SizedBox(height: MitlistSpacing.xl),
                  if (title != null) ...[
                    Semantics(
                      header: true,
                      child: Text(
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
