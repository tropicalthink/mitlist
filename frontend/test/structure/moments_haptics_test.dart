import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'moments_allowlist.dart';

/// Plan 072: haptics come from the moment director by tier, and what moves
/// in space moves on a spring (MitlistSprings), never on an easing curve.
///
/// Outside lib/moments/, lib/theme/ and lib/utils/haptics.dart:
/// - no direct Haptics.* call;
/// - no Curves.ease*/Curves.linear or MitlistAnimations.ease* curve driving
///   something spatial (a slide, a size, a scale, a turn, a scroll, an
///   offset). Fades keep their curves.
///
/// Today's call sites are counted per file in moments_allowlist.dart. The
/// counts only go down: a file over its count fails, and a file under it
/// fails too until its count is lowered, so the list tightens as each area
/// moves to the director.
void main() {
  bool exempt(String path) =>
      path.startsWith('lib/moments/') ||
      path.startsWith('lib/theme/') ||
      path == 'lib/utils/haptics.dart' ||
      path.startsWith('lib/l10n/');

  Map<String, int> count(bool Function(List<String> lines, int i) hit) {
    final found = <String, int>{};
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (exempt(path)) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trimLeft().startsWith('//')) continue;
        if (hit(lines, i)) found[path] = (found[path] ?? 0) + 1;
      }
    }
    return found;
  }

  void ratchet(String what, Map<String, int> found, Map<String, int> allowed) {
    final over = <String>[];
    final under = <String>[];
    for (final path in {...found.keys, ...allowed.keys}) {
      final n = found[path] ?? 0;
      final a = allowed[path] ?? 0;
      if (n > a) over.add('$path: $n (allowed $a)');
      if (n < a) under.add("'$path': $n, (was $a)");
    }
    expect(over, isEmpty,
        reason: 'New $what outside lib/moments: go through the moment '
            'director (MomentDirector.of(context)) / a MitlistSprings spring.');
    expect(under, isEmpty,
        reason: 'Fewer $what than allowed: lower these counts in '
            'test/structure/moments_allowlist.dart.');
  }

  test('haptics come from the moment director', () {
    final call = RegExp(
        r'\bHaptics\.(selection|light|medium|success|failure|penStroke)\(');
    ratchet('direct Haptics calls',
        count((lines, i) => call.hasMatch(lines[i])), allowedHaptics);
  });

  test('spatial motion runs on springs, not curves', () {
    final curve = RegExp(
        r'\b(Curves\.(ease\w*|linear)|MitlistAnimations\.ease(Enter|Exit|Move))\b');
    final spatial =
        RegExp(r'Slide|Size|Scale|Rotation|Align|Positioned|Transform|Offset|'
            r'animateTo|ensureVisible|scrollTo|heightFactor|translate|jumpTo|'
            r'Padding|Container');
    final found = count((lines, i) {
      if (!curve.hasMatch(lines[i])) return false;
      // The statement around the curve: a few lines up to where it began.
      final from = i - 8 < 0 ? 0 : i - 8;
      final window = lines.sublist(from, i + 1).join('\n');
      final fade = RegExp(r'Fade|Opacity|opacity|Color|color').hasMatch(window);
      return spatial.hasMatch(window) && !(fade && !_strongSpatial(window));
    });
    ratchet('curve-driven spatial motion', found, allowedSpatialCurves);
  });
}

bool _strongSpatial(String window) => RegExp(
      r'SlideTransition|SizeTransition|ScaleTransition|RotationTransition|'
      r'AnimatedAlign|AnimatedPositioned|AnimatedSlide|AnimatedScale|'
      r'AnimatedRotation|AnimatedSize|animateTo|ensureVisible|heightFactor|'
      r'Transform\.translate|Transform\.scale|Offset\(',
    ).hasMatch(window);
