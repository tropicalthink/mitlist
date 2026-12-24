import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../providers/oauth_provider.dart';
import '../theme/animations.dart';
import '../theme/spacing.dart';
import 'alert.dart';

/// Where someone waits for an emailed code: says that it is late when the
/// server cannot send email at the moment, instead of leaving them to look
/// for it. The server keeps the code and sends it as soon as it can. Empty
/// while email works; asks again now and then, as an outage can begin after
/// the code was asked for.
class EmailDelayNote extends ConsumerStatefulWidget {
  const EmailDelayNote({super.key});

  static const askEvery = Duration(seconds: 45);

  @override
  ConsumerState<EmailDelayNote> createState() => _EmailDelayNoteState();
}

class _EmailDelayNoteState extends ConsumerState<EmailDelayNote> {
  late final Timer _again;

  @override
  void initState() {
    super.initState();
    _again = Timer.periodic(EmailDelayNote.askEvery,
        (_) => ref.read(emailDownProvider.notifier).askAgain());
  }

  @override
  void dispose() {
    _again.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedSize(
        duration: MitlistAnimations.resolve(context, MitlistAnimations.fast),
        alignment: Alignment.topCenter,
        child: ref.watch(emailDownProvider)
            ? Padding(
                padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
                child: Semantics(
                  liveRegion: true,
                  child: AppAlert(
                    type: AppAlertType.info,
                    message: AppLocalizations.of(context)!.authEmailDelayed,
                  ),
                ),
              )
            : const SizedBox(width: double.infinity),
      );
}
