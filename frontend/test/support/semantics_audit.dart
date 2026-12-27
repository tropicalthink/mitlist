import 'dart:ui' show CheckedState, Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart' show EditableText, Scaffold;
import 'package:flutter_test/flutter_test.dart';

/// What can be wrong with a screen for someone who hears it or works it
/// with keys.
enum A11yFault {
  /// Something to press or type in that no one names.
  unnamed,

  /// The same words said twice: a tooltip repeating the label, a label
  /// repeating the text it stands over, a row and its parts both read out.
  doubled,

  /// Answers a tap, but does not say it is a button (or a switch, a tab...).
  roleless,

  /// Answers a tap, but Tab never reaches it.
  keyless,

  /// Says it is a button that works, but pressing it does nothing (a label
  /// that dropped the tap under it).
  dead,

  /// Smaller than 44 dp in one direction.
  small,
}

class A11yProblem {
  const A11yProblem(this.fault, this.what);

  final A11yFault fault;
  final String what;

  @override
  String toString() => '${fault.name}: $what';
}

String _norm(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

List<String> _lines(String s) => [
      for (final line in s.split('\n'))
        if (_norm(line).isNotEmpty) _norm(line),
    ];

/// Whether [long] says all of [short] as whole words ("oat milk, 2 left"
/// says "oat milk"). Very short words ("2", "ab") are not a repetition.
bool _says(String long, String short) {
  if (long == short) return true;
  if (short.length < 4) return false;
  return RegExp(
          '(^|[^\\p{L}\\p{N}])${RegExp.escape(short)}'
          '(\$|[^\\p{L}\\p{N}])',
          unicode: true)
      .hasMatch(long);
}

/// Walks the semantics tree of what is on screen, in reading order, and
/// lists what is wrong with it. Semantics must be on ([WidgetTester.ensureSemantics]).
///
/// [allow] skips problems whose text contains one of these.
List<A11yProblem> auditSemantics(WidgetTester tester,
    {double minTarget = 44, List<String> allow = const []}) {
  final problems = <A11yProblem>[];
  final view = tester.view;
  final screen = Offset.zero & (view.physicalSize / view.devicePixelRatio);
  final root = tester
      .binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!;

  String? previous;
  // [shown] is what of the screen the scroll view it is in takes.
  void visit(
      SemanticsNode node, Matrix4 toRoot, List<String> above, Rect shown) {
    if (node.isInvisible || node.isMergedIntoParent) return;
    final matrix = toRoot.clone();
    if (node.transform != null) matrix.multiply(node.transform!);
    final data = node.getSemanticsData();
    final flags = data.flagsCollection;
    var said = above;
    var inside = shown;
    if (!flags.isHidden) {
      final rect = MatrixUtils.transformRect(matrix, node.rect);
      final at = Rect.fromLTRB(
          rect.left / view.devicePixelRatio,
          rect.top / view.devicePixelRatio,
          rect.right / view.devicePixelRatio,
          rect.bottom / view.devicePixelRatio);
      if (data.scrollExtentMax != null) inside = shown.intersect(at);
      final label = data.label;
      final parts = [label, data.value, data.hint, data.tooltip];
      final name = parts.firstWhere((p) => p.trim().isNotEmpty,
          orElse: () => '(no name)');
      final what = '"${name.replaceAll('\n', ' | ')}" at '
          '${at.left.round()},${at.top.round()} '
          '${at.width.toStringAsFixed(0)}x${at.height.toStringAsFixed(0)}';
      void add(A11yFault fault, [String more = '']) =>
          problems.add(A11yProblem(fault, '$what$more'));

      final backdrop = data.hasAction(SemanticsAction.dismiss) ||
          (at.width >= screen.width && at.height >= screen.height);
      final taps = data.hasAction(SemanticsAction.tap) && !backdrop;
      final holds = data.hasAction(SemanticsAction.longPress) && !backdrop;
      final field = flags.isTextField;
      final adjusts = data.hasAction(SemanticsAction.increase) ||
          data.hasAction(SemanticsAction.decrease);

      if ((taps || holds || field || adjusts) && name == '(no name)') {
        add(A11yFault.unnamed);
      }

      final lines = _lines(label);
      final tooltip = _norm(data.tooltip);
      if (tooltip.isNotEmpty && lines.any((l) => _says(l, tooltip))) {
        add(A11yFault.doubled, ' (tooltip "${data.tooltip}")');
      }
      // An empty field reads its name and then its hint ("Name", "Your
      // name"): two things.
      outer:
      for (var i = 0; i < lines.length; i++) {
        for (var j = 0; j < lines.length; j++) {
          if (i == j || (lines[i] == lines[j] && i > j)) continue;
          if (field && lines[i] != lines[j]) continue;
          if (_says(lines[i], lines[j])) {
            add(A11yFault.doubled, ' (within its label)');
            break outer;
          }
        }
      }
      final whole = _norm(label);
      if (whole.isNotEmpty) {
        if (above.any((a) => _says(a, whole))) {
          add(A11yFault.doubled, ' (its parent says it too)');
        } else if (whole.length >= 4 && previous == whole) {
          add(A11yFault.doubled, ' (said right before)');
        }
        previous = whole;
        // A page or a scroll view is not a control read out with its parts.
        if (!flags.scopesRoute) said = [...above, ...lines];
      }

      final role = flags.isButton ||
          flags.isLink ||
          flags.isSlider ||
          field ||
          adjusts ||
          flags.isChecked != CheckedState.none ||
          flags.isToggled != Tristate.none ||
          flags.isInMutuallyExclusiveGroup ||
          data.role != SemanticsRole.none;
      if ((taps || holds) && !role) add(A11yFault.roleless);
      if (taps && !field && flags.isFocused == Tristate.none) {
        add(A11yFault.keyless);
      }

      if (flags.isButton &&
          !taps &&
          !holds &&
          !adjusts &&
          !backdrop &&
          flags.isEnabled != Tristate.isFalse) {
        add(A11yFault.dead);
      }

      if (taps || holds) {
        // Half scrolled out of view, a target is only as big as what shows
        // (inside a sheet, which has a border of a pixel).
        final cut = at.left <= shown.left + 1 ||
            at.top <= shown.top + 1 ||
            at.right >= shown.right - 1 ||
            at.bottom >= shown.bottom - 1;
        if (!cut &&
            (at.width < minTarget - .01 || at.height < minTarget - .01)) {
          add(A11yFault.small);
        }
      }
    }
    if (node.mergeAllDescendantsIntoThisNode) return;
    for (final child in node
        .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)) {
      visit(child, matrix, said, inside);
    }
  }

  visit(root, Matrix4.identity(), const [], screen);
  return [
    for (final p in problems)
      if (!allow.any(p.toString().contains)) p,
  ];
}

/// Texts that did not get the room they need: ended in "…" or cut off.
List<String> cutTexts(WidgetTester tester) {
  final cut = <String>[];
  void visit(RenderObject object) {
    if (object is RenderParagraph && object.hasSize && object.size.width > 0) {
      final text = object.text.toPlainText();
      // Icons are text too.
      final words = RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(text);
      if (words &&
          (object.didExceedMaxLines ||
              object.textSize.height > object.size.height + .5)) {
        cut.add(text.replaceAll('\n', ' | '));
      }
    }
    object.visitChildren(visit);
  }

  visit(tester.binding.renderViews.first);
  return cut;
}

/// The words a screen reader says for what is on screen, in order.
List<String> spoken(WidgetTester tester) {
  final out = <String>[];
  void visit(SemanticsNode node) {
    if (node.isInvisible || node.isMergedIntoParent) return;
    final data = node.getSemanticsData();
    if (!data.flagsCollection.isHidden) {
      final words = [data.label, data.value, data.tooltip]
          .where((s) => s.trim().isNotEmpty)
          .join(' · ');
      if (words.isNotEmpty) out.add(words.replaceAll('\n', ' | '));
    }
    if (node.mergeAllDescendantsIntoThisNode) return;
    node
        .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)
        .forEach(visit);
  }

  visit(tester
      .binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
  return out;
}

/// Collects layout overflows instead of failing on the first, until the
/// returned function is called.
(List<String>, VoidCallback) catchOverflows() {
  final overflows = <String>[];
  final before = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.exceptionAsString();
    if (text.contains('overflowed')) {
      final where =
          RegExp(r'(\w+):file:\S*/lib/(\S+)').firstMatch(details.toString());
      overflows.add('${text.split('\n').first} ${where?.group(0) ?? ''}');
    } else {
      before?.call(details);
    }
  };
  return (overflows, () => FlutterError.onError = before);
}

/// Fields that turn into another field once something is typed in them. A
/// browser with a screen reader on makes its own text field from each
/// field's node, so a new node is a new, empty one: the letters typed so far
/// are lost and the keyboard has nowhere to go.
Future<List<String>> fieldsReplacedByTyping(WidgetTester tester) async {
  final replaced = <String>[];
  final fields = tester
      .widgetList<EditableText>(find.byType(EditableText))
      .where((f) => !f.readOnly)
      .toList();
  for (final field in fields) {
    final finder = find.byWidgetPredicate(
        (w) => w is EditableText && identical(w.controller, field.controller));
    if (finder.evaluate().length != 1) continue;
    final was = field.controller.text;
    await tester.enterText(finder, '');
    await tester.pump(const Duration(milliseconds: 300));
    if (finder.evaluate().length != 1) continue;
    final node = tester.getSemantics(finder);
    await tester.enterText(finder, '1');
    await tester.pump(const Duration(milliseconds: 300));
    if (finder.evaluate().length != 1 ||
        tester.getSemantics(finder).id != node.id) {
      replaced.add(node.label.isEmpty ? node.hint : node.label);
    }
    if (finder.evaluate().length != 1) continue;
    await tester.enterText(finder, was);
    await tester.pump(const Duration(milliseconds: 300));
  }
  return replaced;
}

/// Words the screen breaks in the middle ("Benachrichtigun-gen" without its
/// hyphen), as `word in "text"`: a word too long for its line is written
/// smaller (WholeWords, FittingTitle) or gets a line of its own.
List<String> brokenWords(WidgetTester tester) {
  final found = <String>{};
  void visit(RenderObject object) {
    if (object is RenderParagraph && object.hasSize) {
      final text = object.text.toPlainText();
      for (final word
          in RegExp(r'[\p{L}\p{N}]{5,}', unicode: true).allMatches(text)) {
        final lines = {
          for (final part in object.getBoxesForSelection(
              TextSelection(baseOffset: word.start, extentOffset: word.end)))
            part.top.round(),
        };
        if (lines.length > 1) found.add('${word[0]} in "$text"');
      }
    }
    object.visitChildren(visit);
  }

  visit(tester.binding.renderViews.first);
  return found.toList();
}

/// Sums of money the screen cuts ("1.496,36" without its €): half a sum is a
/// wrong one.
List<String> cutSums(WidgetTester tester) {
  final sum = RegExp(r'\d\s?[€£$]|[€£$]\s?\d');
  final found = <String>{};
  void visit(RenderObject object) {
    if (object is RenderParagraph && object.hasSize) {
      final text = object.text.toPlainText();
      if (text.length < 20 && sum.hasMatch(text) && object.didExceedMaxLines) {
        found.add(text);
      }
    }
    object.visitChildren(visit);
  }

  visit(tester.binding.renderViews.first);
  return found.toList();
}

/// Bars at the foot of a page that take more than half of it.
List<String> tallFootBars(WidgetTester tester) => [
      for (final element in find.byType(Scaffold).evaluate())
        if ((element.widget as Scaffold).bottomNavigationBar case final bar?)
          for (final e in find.byWidget(bar).evaluate())
            if (e.size case final size?)
              if (size.height > (element.size?.height ?? 0) / 2)
                '${bar.runtimeType} is ${size.height.round()} high',
    ];
