import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../l10n/app_localizations.dart';
import '../../services/scan/capture_boundary_service.dart';
import '../../services/scan/capture_preprocessor_service.dart';
import '../../services/scan/capture_quality_service.dart';
import '../../services/scan/document_rectifier_service.dart';
import '../../theme/animations.dart';
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import '../../theme/spacing.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/spinner.dart';
import 'capture_hint_text.dart';
import 'smart_capture_screen.dart';

class LiveSmartCaptureScreen extends StatefulWidget {
  const LiveSmartCaptureScreen({
    super.key,
    required this.title,
    this.look = true,
  });

  final String title;

  /// See [pickSmartCapture].
  final bool look;

  @override
  State<LiveSmartCaptureScreen> createState() => _LiveSmartCaptureScreenState();
}

class _LiveSmartCaptureScreenState extends State<LiveSmartCaptureScreen>
    with WidgetsBindingObserver {
  final _qualityService = const CaptureQualityService();
  final _boundaryService = const CaptureBoundaryService();
  CameraController? _controller;
  CaptureQualityResult? _quality;
  CaptureBoundaryResult? _boundary;

  /// Sensor orientation (degrees clockwise) of the chosen back camera.
  /// Captured when the camera is selected in [_initCamera].
  int _sensorOrientation = 90;

  String? _error;
  bool _initializing = true;
  bool _capturing = false;
  bool _streaming = false;
  DateTime _lastSampleAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initCamera());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      if (_streaming) {
        // Already stopped by the platform or the camera: nothing to undo.
        unawaited(controller.stopImageStream().catchError((_) {}));
      }
      unawaited(controller.dispose());
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (_streaming) {
        _streaming = false;
        // Already stopped by the platform or the camera: nothing to undo.
        unawaited(controller.stopImageStream().catchError((_) {}));
      }
      unawaited(controller.dispose());
      _controller = null;
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_initCamera());
    }
  }

  Future<void> _initCamera() async {
    setState(() {
      _initializing = true;
      _error = null;
    });

    try {
      final cameras = await availableCameras();
      if (!mounted) return;
      if (cameras.isEmpty) {
        setState(() {
          _error = AppLocalizations.of(context)!.liveSmartCaptureNoCamera;
          _initializing = false;
        });
        return;
      }

      final camera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      _sensorOrientation = camera.sensorOrientation;
      final controller = CameraController(
        camera,
        // Print reads as well from 1280 pixels, handwriting a little worse.
        widget.look ? ResolutionPreset.high : ResolutionPreset.veryHigh,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await controller.initialize();
      await controller.setFlashMode(FlashMode.off);
      if (!mounted) {
        await controller.dispose();
        return;
      }

      _controller = controller;
      setState(() => _initializing = false);
      await _startQualityStream(controller);
    } catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        // Refused is not broken: say where to allow it, and that a photo from
        // the gallery does as well.
        _error = e is CameraException && e.code.startsWith('CameraAccess')
            ? l10n.liveSmartCaptureRefused
            : l10n.liveSmartCaptureCouldNotOpen;
        _initializing = false;
      });
    }
  }

  Future<void> _startQualityStream(CameraController controller) async {
    try {
      await controller.startImageStream(_handleCameraImage);
      _streaming = true;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _quality ??= CaptureQualityResult(
          level: CaptureQualityLevel.okay,
          score: 0.5,
          hint: CaptureHint.frameList,
          sharpness: 0,
          brightness: 0.5,
          contrast: 0,
          glareRatio: 0,
        );
      });
    }
  }

  void _handleCameraImage(CameraImage image) {
    final now = DateTime.now();
    if (now.difference(_lastSampleAt) < const Duration(milliseconds: 450)) {
      return;
    }
    _lastSampleAt = now;
    if (image.planes.isEmpty) return;

    final plane = image.planes.first;
    final pixelStride = plane.bytesPerPixel ?? 1;
    final quality = _qualityService.assessLumaPlane(
      bytes: plane.bytes,
      width: image.width,
      height: image.height,
      bytesPerRow: plane.bytesPerRow,
      pixelStride: pixelStride,
    );
    final boundary = _boundaryService.detectLumaPlane(
      bytes: plane.bytes,
      width: image.width,
      height: image.height,
      bytesPerRow: plane.bytesPerRow,
      pixelStride: pixelStride,
    );
    if (!mounted) return;
    setState(() {
      _quality = quality;
      _boundary = boundary;
    });
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || _capturing || !controller.value.isInitialized) {
      return;
    }
    setState(() => _capturing = true);
    try {
      if (_streaming) {
        _streaming = false;
        await controller.stopImageStream();
      }
      final file = await controller.takePicture();
      // Build a crop hint from the last detected boundary, but only when the
      // boundary was confidently found. Gallery picks use null (no live data).
      final b = _boundary;
      final hint = (b != null && b.level == CaptureBoundaryLevel.found)
          ? CaptureCropHint(
              left: b.left,
              top: b.top,
              right: b.right,
              bottom: b.bottom,
              sensorOrientation: _sensorOrientation,
            )
          : null;
      final result = await _reviewFile(file.path, cropHint: hint);
      if (!mounted) return;
      if (result != null) {
        Navigator.of(context).pop(result);
        return;
      }
      await _startQualityStream(controller);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            AppLocalizations.of(context)!.liveSmartCaptureCouldNotCapture);
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _pickGallery() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 2200,
      maxHeight: 2200,
      imageQuality: 96,
    );
    if (picked == null || !mounted) return;
    // Gallery images have no live detection — boundary stays null.
    final result = await _reviewFile(picked.path, cropHint: null);
    if (!mounted) return;
    if (result != null) Navigator.of(context).pop(result);
  }

  Future<SmartCaptureResult?> _reviewFile(String path,
      {CaptureCropHint? cropHint}) async {
    final originalBytes = Uint8List.fromList(await File(path).readAsBytes());
    if (!widget.look) return SmartCaptureResult.asTaken(path, originalBytes);
    final processed = await preprocessCaptureInBackground(originalBytes);
    if (!mounted) return null;
    return Navigator.of(context).push<SmartCaptureResult>(
      MaterialPageRoute(
        builder: (_) => SmartCaptureScreen(
          title: widget.title,
          originalPath: path,
          originalBytes: processed.originalBytes,
          processedBytes: processed.processedBytes,
          quality: processed.quality,
          cropHint: cropHint,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final controller = _controller;
    final ready = controller != null && controller.value.isInitialized;
    final quality = _quality;
    final boundary = _boundary;

    return Scaffold(
      // Black stage: the inline-camera route unfolds a dark panel over the
      // app, then the live preview fades in on top once the controller is
      // ready — no hard cut when the platform view attaches.
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedSwitcher(
              duration:
                  MitlistAnimations.resolve(context, MitlistAnimations.medium),
              child: ready
                  ? Stack(
                      key: const ValueKey('camera-preview'),
                      fit: StackFit.expand,
                      children: [
                        _CameraPreview(controller: controller),
                        _BoundaryOverlay(boundary: boundary),
                      ],
                    )
                  : Center(
                      key: const ValueKey('camera-initializing'),
                      child: _initializing
                          ? const AppSpinner(size: AppSpinnerSize.lg)
                          : Padding(
                              padding: const EdgeInsets.all(MitlistSpacing.xl),
                              child: Text(
                                _error ??
                                    l10n.liveSmartCaptureCameraUnavailable,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyLarge
                                    ?.copyWith(color: Colors.white70),
                                textAlign: TextAlign.center,
                              ),
                            ),
                    ),
            ),
            Positioned(
              left: MitlistSpacing.md,
              top: MitlistSpacing.md,
              child: IconButton(
                icon: const AppIcon(name: 'arrowLeft', color: Colors.white),
                tooltip: l10n.commonBack,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            Positioned(
              left: MitlistSpacing.md,
              right: MitlistSpacing.md,
              bottom: MitlistSpacing.md,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _LiveHint(
                    quality: quality,
                    boundary: boundary,
                    error: _error,
                  ),
                  const SizedBox(height: MitlistSpacing.md),
                  // Camera-style controls: gallery on the left, round shutter
                  // in the middle. The shutter always captures — quality only
                  // drives its color — so no separate "use anyway" escape
                  // hatch is needed.
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _CameraRoundButton(
                        icon: 'image',
                        tooltip: l10n.liveSmartCaptureGallery,
                        onTap: _capturing ? null : _pickGallery,
                      ),
                      _ShutterButton(
                        enabled: ready && !_capturing,
                        capturing: _capturing,
                        emphasized: quality?.level == CaptureQualityLevel.good,
                        label: l10n.liveSmartCaptureScan,
                        onTap: _capture,
                      ),
                      // Balances the gallery button so the shutter stays
                      // centered.
                      const SizedBox(width: _CameraRoundButton.diameter),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small translucent round control overlaid on the camera feed.
class _CameraRoundButton extends StatelessWidget {
  const _CameraRoundButton({
    required this.icon,
    required this.tooltip,
    this.onTap,
  });

  static const double diameter = 48;

  final String icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Material(
        color: Colors.black.withValues(alpha: 0.45),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: AppTap(
          ink: true,
          onTap: onTap,
          label: tooltip,
          child: SizedBox(
            width: diameter,
            height: diameter,
            child: Center(
              child: AppIcon(
                name: icon,
                color: onTap == null ? Colors.white38 : Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Camera-style round shutter: a white ring whose core fills brand-primary
/// when the live quality check says the shot is good, and shows a spinner
/// while a capture is processing.
class _ShutterButton extends StatelessWidget {
  const _ShutterButton({
    required this.enabled,
    required this.capturing,
    required this.emphasized,
    required this.label,
    required this.onTap,
  });

  final bool enabled;
  final bool capturing;
  final bool emphasized;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final ringColor = enabled || capturing ? Colors.white : Colors.white38;
    final coreColor = !enabled && !capturing
        ? Colors.white38
        : emphasized
            ? colorScheme.primary
            : Colors.white;
    return AppTap(
      label: label,
      onTap: enabled ? onTap : null,
      child: Container(
        width: 68,
        height: 68,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: ringColor, width: 4),
        ),
        padding: const EdgeInsets.all(4),
        child: capturing
            ? const Center(
                child: AppSpinner(
                  size: AppSpinnerSize.md,
                  color: Colors.white,
                ),
              )
            : AnimatedContainer(
                duration:
                    MitlistAnimations.resolve(context, MitlistAnimations.micro),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: coreColor,
                ),
              ),
      ),
    );
  }
}

class _CameraPreview extends StatelessWidget {
  const _CameraPreview({required this.controller});

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    final previewSize = controller.value.previewSize;
    if (previewSize == null) return CameraPreview(controller);
    // Cover-fit the preview into whatever box hosts it (the inline camera
    // card is a different aspect than the screen), cropping the overflow.
    // previewSize is reported in sensor (landscape) orientation — swap it
    // for the portrait UI.
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: previewSize.height,
          height: previewSize.width,
          child: CameraPreview(controller),
        ),
      ),
    );
  }
}

class _LiveHint extends StatelessWidget {
  const _LiveHint({
    required this.quality,
    required this.boundary,
    required this.error,
  });

  final CaptureQualityResult? quality;
  final CaptureBoundaryResult? boundary;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final q = quality;
    final b = boundary;
    final hint =
        (b?.level == CaptureBoundaryLevel.found ? q?.hint : b?.hint) ?? q?.hint;
    final text = error ??
        (hint == null
            ? l10n.liveSmartCaptureFrameList
            : captureHintText(hint, l10n));
    final isReady = q?.level == CaptureQualityLevel.good &&
        b?.level == CaptureBoundaryLevel.found;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MitlistSpacing.md,
        vertical: MitlistSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(
            name: isReady ? 'checkCircle' : 'documentScanner',
            color: isReady
                ? MitlistTones.of(context).primaryText
                : colorScheme.onSurfaceVariant,
            size: 18,
          ),
          const SizedBox(width: MitlistSpacing.sm),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class _BoundaryOverlay extends StatelessWidget {
  const _BoundaryOverlay({required this.boundary});

  final CaptureBoundaryResult? boundary;

  @override
  Widget build(BuildContext context) {
    final b = boundary;
    if (b == null || !b.hasBounds) return const SizedBox.shrink();

    final color = switch (b.level) {
      CaptureBoundaryLevel.found => MitlistColors.success500,
      CaptureBoundaryLevel.partial => MitlistColors.warning500,
      CaptureBoundaryLevel.missing => Theme.of(context).colorScheme.outline,
    };

    return IgnorePointer(
      child: CustomPaint(
        painter: _BoundaryPainter(boundary: b, color: color),
      ),
    );
  }
}

class _BoundaryPainter extends CustomPainter {
  const _BoundaryPainter({required this.boundary, required this.color});

  final CaptureBoundaryResult boundary;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTRB(
      boundary.left * size.width,
      boundary.top * size.height,
      boundary.right * size.width,
      boundary.bottom * size.height,
    );
    if (rect.width <= 0 || rect.height <= 0) return;

    final scrim = Paint()
      ..color = Colors.black.withValues(alpha: 0.22)
      ..style = PaintingStyle.fill;
    final cutout = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(rect);
    canvas.drawPath(cutout, scrim);

    final border = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawRect(rect, border);

    final corner = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.square;
    const len = 28.0;
    for (final p in [
      rect.topLeft,
      rect.topRight,
      rect.bottomLeft,
      rect.bottomRight,
    ]) {
      final xDir = p.dx == rect.left ? 1.0 : -1.0;
      final yDir = p.dy == rect.top ? 1.0 : -1.0;
      canvas.drawLine(p, Offset(p.dx + len * xDir, p.dy), corner);
      canvas.drawLine(p, Offset(p.dx, p.dy + len * yDir), corner);
    }
  }

  @override
  bool shouldRepaint(covariant _BoundaryPainter oldDelegate) {
    return oldDelegate.boundary != boundary || oldDelegate.color != color;
  }
}
