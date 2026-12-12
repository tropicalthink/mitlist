import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Motion takes its durations from `MitlistAnimations`
/// (lib/theme/animations.dart), through `MitlistAnimations.resolve` so
/// reduced motion turns it off (AGENTS.md, Design System, Motion).
///
/// Flags a `Duration(milliseconds|seconds|microseconds: …)` literal given as
/// the `duration:` or `reverseDuration:` of an animation, either branch of a
/// conditional included: an `AnimationController`, an `Animated…` or
/// `…Transition` widget, a `TweenAnimationBuilder`, or a scroll
/// (`animateTo`, `animateToPage`, `ensureVisible`, `nextPage`,
/// `previousPage`). Timers, debounces and timeouts keep their literals.
void main() {
  test('animation durations come from MitlistAnimations', () {
    final literal = RegExp(
      r'\bDuration\(\s*(?:milliseconds|seconds|microseconds)\s*:',
    );
    final animation = RegExp(
      r'^(?:AnimationController|Animated\w*|\w*Transition|'
      r'TweenAnimationBuilder|animateTo|animateToPage|ensureVisible|'
      r'nextPage|previousPage)$',
    );
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/theme/') || path.startsWith('lib/l10n/')) {
        continue;
      }
      final source = entity.readAsStringSync();
      for (final match in literal.allMatches(source)) {
        final argument = _enclosingArgument(source, match.start);
        if (argument != 'duration' && argument != 'reverseDuration') continue;
        if (!animation.hasMatch(_enclosingCall(source, match.start))) continue;
        final line = '\n'.allMatches(source.substring(0, match.start)).length;
        offenders.add('$path:${line + 1}');
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Use MitlistAnimations.resolve(context, MitlistAnimations.…).',
    );
  });
}

/// The name of the argument whose value holds [offset]: "duration" for
/// `duration: reduce ? Duration.zero : const Duration(milliseconds: 350)`;
/// null for a positional one.
String? _enclosingArgument(String source, int offset) {
  var depth = 0;
  var i = offset - 1;
  for (; i >= 0; i--) {
    final c = source[i];
    if (c == ')' || c == ']' || c == '}') {
      depth++;
    } else if (c == '(' || c == '[' || c == '{') {
      if (depth == 0) break;
      depth--;
    } else if (depth == 0 && (c == ',' || c == ';')) {
      break;
    }
  }
  final argument = source.substring(i + 1, offset);
  return RegExp(r'^\s*(\w+)\s*:').firstMatch(argument)?.group(1);
}

/// The name of the call whose argument list holds [offset], type arguments
/// dropped: "TweenAnimationBuilder" for `TweenAnimationBuilder<double>(…)`.
String _enclosingCall(String source, int offset) {
  var depth = 0;
  for (var i = offset - 1; i >= 0; i--) {
    final c = source[i];
    if (c == ')' || c == ']' || c == '}') {
      depth++;
    } else if (c == '(' || c == '[' || c == '{') {
      if (depth == 0) {
        if (c != '(') return '';
        final name = RegExp(r'(\w+)\s*(?:<[^()]*>)?\s*$')
            .firstMatch(source.substring(0, i));
        return name?.group(1) ?? '';
      }
      depth--;
    }
  }
  return '';
}
