import '../../l10n/app_localizations.dart';
import '../../services/scan/capture_quality_service.dart';

/// [hint] in the reader's language.
String captureHintText(CaptureHint hint, AppLocalizations l10n) =>
    switch (hint) {
      CaptureHint.frameList => l10n.liveSmartCaptureFrameList,
      CaptureHint.findEdges => l10n.captureHintFindEdges,
      CaptureHint.moveCloser => l10n.captureHintMoveCloser,
      CaptureHint.edgesFound => l10n.captureHintEdgesFound,
      CaptureHint.leaveRoom => l10n.captureHintLeaveRoom,
      CaptureHint.holdSteady => l10n.captureHintHoldSteady,
      CaptureHint.clearerPhoto => l10n.captureHintClearerPhoto,
      CaptureHint.moreLight => l10n.captureHintMoreLight,
      CaptureHint.reduceGlare => l10n.captureHintReduceGlare,
      CaptureHint.readyToScan => l10n.captureHintReadyToScan,
      CaptureHint.looksUsable => l10n.captureHintLooksUsable,
    };
