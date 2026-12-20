import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Plan 072's three shaders, loaded after the first frame when the screen
/// is idle (law 7: start-up untouched), and the paper grain baked from one
/// of them into a small tile.
///
/// Every piece draws without them: a mark made before they are ready, on a
/// renderer that cannot run them, or after the device fell behind its frame
/// budget ([degrade]) is the same mark without the wet edge and the grain.
abstract final class InkShaders {
  static ui.FragmentProgram? _ink;
  static ui.FragmentProgram? _flow;
  static ui.Image? _grain;
  static Future<void>? _warming;
  static bool _degraded = false;

  /// The wet rim's program, once warmed (null before, or where shaders do
  /// not run).
  static ui.FragmentProgram? get ink => _degraded ? null : _ink;

  /// Two inks meeting.
  static ui.FragmentProgram? get flow => _degraded ? null : _flow;

  /// The paper grain: a 64 px tile, white with the grain in its alpha.
  static ui.Image? get grain => _degraded ? null : _grain;

  /// The size of the grain tile.
  static const int grainTile = 64;

  /// Whether the pieces draw their plain versions for the rest of the run.
  static bool get degraded => _degraded;

  /// The device missed its frame budget twice while a moment played: plain
  /// pieces from now on (law 7, graceful down).
  static void degrade() => _degraded = true;

  /// Loads the shaders once the first frame is up and the app is idle.
  static void warmWhenIdle() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      SchedulerBinding.instance.scheduleTask<void>(
        () => unawaited(warm()),
        Priority.idle,
      );
    });
  }

  /// Loads the shaders and bakes the grain. Safe to call again; never
  /// throws (a renderer without shaders keeps the plain pieces).
  static Future<void> warm() => _warming ??= _load();

  static Future<void> _load() async {
    try {
      final loaded = await Future.wait([
        ui.FragmentProgram.fromAsset('shaders/ink.frag'),
        ui.FragmentProgram.fromAsset('shaders/inkflow.frag'),
        ui.FragmentProgram.fromAsset('shaders/paper.frag'),
      ]);
      _ink = loaded[0];
      _flow = loaded[1];
      _grain = await _bake(loaded[2]);
      // Draw each once off screen, so its pipeline is compiled before the
      // first mark needs it.
      _prime();
    } catch (error) {
      // No shaders here (a renderer without them, a test without the
      // assets): the plain pieces.
      _ink = null;
      _flow = null;
      _grain = null;
      if (kDebugMode) debugPrint('InkShaders: plain pieces ($error)');
    }
  }

  static Future<ui.Image> _bake(ui.FragmentProgram paper) async {
    final shader = paper.fragmentShader()
      ..setFloat(0, grainTile.toDouble())
      ..setFloat(1, grainTile.toDouble())
      ..setFloat(2, 16);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(
      ui.Rect.fromLTWH(0, 0, grainTile.toDouble(), grainTile.toDouble()),
      ui.Paint()..shader = shader,
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(grainTile, grainTile);
    } finally {
      picture.dispose();
      shader.dispose();
    }
  }

  static void _prime() {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final ink = _ink?.fragmentShader();
    final flow = _flow?.fragmentShader();
    if (ink != null) {
      for (var i = 0; i < 6; i++) {
        ink.setFloat(i, 0.5);
      }
      canvas.drawRect(
          const ui.Rect.fromLTWH(0, 0, 2, 2), ui.Paint()..shader = ink);
    }
    if (flow != null) {
      for (var i = 0; i < 11; i++) {
        flow.setFloat(i, 1);
      }
      canvas.drawRect(
          const ui.Rect.fromLTWH(0, 0, 2, 2), ui.Paint()..shader = flow);
    }
    final picture = recorder.endRecording();
    unawaited(picture.toImage(2, 2).then((image) {
      image.dispose();
      picture.dispose();
      ink?.dispose();
      flow?.dispose();
    }).catchError((Object _) {}));
  }

  /// Forgets what was loaded (tests).
  @visibleForTesting
  static void reset() {
    _ink = null;
    _flow = null;
    _grain = null;
    _warming = null;
    _degraded = false;
  }
}
