import '../../l10n/app_localizations.dart';
import '../../services/scan/capture_quality_service.dart';

/// The camera's advice in the reader's language.
String captureHintText(AppLocalizations l10n, CaptureHint hint) =>
    switch (hint) {
      CaptureHint.clearerPhoto => l10n.captureHintClearerPhoto,
      CaptureHint.holdSteady => l10n.captureHintHoldSteady,
      CaptureHint.moreLight => l10n.captureHintMoreLight,
      CaptureHint.reduceGlare => l10n.captureHintReduceGlare,
      CaptureHint.moveCloser => l10n.captureHintMoveCloser,
      CaptureHint.ready => l10n.captureHintReady,
      CaptureHint.usable => l10n.captureHintUsable,
      CaptureHint.frameList => l10n.liveSmartCaptureFrameList,
      CaptureHint.findEdges => l10n.captureHintFindEdges,
      CaptureHint.edgesFound => l10n.captureHintEdgesFound,
      CaptureHint.leaveRoom => l10n.captureHintLeaveRoom,
    };
