import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// AppToast plays its own haptic (success and undo: light, error: failure;
/// info plays none). A Haptics call on the way to such a toast makes one
/// event buzz twice, which reads as two things happening.
///
/// Looks at what follows each Haptics call in the same block: a success,
/// undo or error toast there, before the block ends, a catch, or a dialog or
/// sheet (the person's answer to it is a new moment), is the same event.
void main() {
  test('no haptic on the way to an AppToast that plays one', () {
    final haptic =
        RegExp(r'Haptics\.(success|failure|light|medium|heavy|selection)\(\)');
    final toast = RegExp(r'AppToast\.(success|error|undo)\(');
    final prompt = RegExp(
        r'\.show\w*\(|showAppDialog|showAppBottomSheet|showModalBottomSheet|showDialog');
    int indent(String line) => line.length - line.trimLeft().length;

    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (!haptic.hasMatch(lines[i])) continue;
        final depth = indent(lines[i]);
        for (var j = i + 1; j < lines.length; j++) {
          final line = lines[j];
          if (line.trim().isEmpty) continue;
          // Left the block the haptic is in.
          if (indent(line) < depth) break;
          // A toast in the catch below answers a different outcome.
          if (line.contains('catch')) break;
          if (prompt.hasMatch(line)) break;
          // The same statement level, or one guard (if/try) in.
          if (indent(line) <= depth + 2 && toast.hasMatch(line)) {
            offenders.add('${entity.path}:${i + 1}');
            break;
          }
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Drop the Haptics call; the toast already plays one.',
    );
  });

  test('no haptic right after an AppToast that plays one', () {
    // Looks back from each Haptics call through the statements before it at
    // the same level of its block, to the start of the block or a dialog or
    // sheet.
    final haptic =
        RegExp(r'Haptics\.(success|failure|light|medium|heavy|selection)\(\)');
    final toast = RegExp(r'AppToast\.(success|error|undo)\(');
    final prompt = RegExp(
        r'\.show\w*\(|showAppDialog|showAppBottomSheet|showModalBottomSheet|showDialog');
    int indent(String line) => line.length - line.trimLeft().length;

    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (!haptic.hasMatch(lines[i])) continue;
        final depth = indent(lines[i]);
        for (var j = i - 1; j >= 0; j--) {
          final line = lines[j];
          if (line.trim().isEmpty) continue;
          if (indent(line) < depth) break;
          if (prompt.hasMatch(line)) break;
          if (indent(line) == depth && toast.hasMatch(line)) {
            offenders.add('${entity.path}:${i + 1}');
            break;
          }
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Drop the Haptics call; the toast already plays one.',
    );
  });

  test('haptics go through utils/haptics.dart', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('utils/haptics.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains('HapticFeedback.')) {
          offenders.add('${entity.path}:${i + 1}');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Call Haptics (utils/haptics.dart), whose kinds carry one '
          'meaning each, instead of HapticFeedback.',
    );
  });
}
