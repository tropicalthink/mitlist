import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/chore_catalog.dart';
import 'package:mitlist/utils/chore_subtask_ideas.dart';

void main() {
  test('every chore with ideas is one the app knows, in five languages', () {
    final kinds = {for (final k in ChoreCatalog.kinds) k.id: k};
    expect(choreKindsWithIdeas.length, greaterThan(15));
    for (final id in choreKindsWithIdeas) {
      final kind = kinds[id];
      expect(kind, isNotNull, reason: id);
      final english = choreSubtaskIdeas(kind, 'en');
      expect(english.length, inInclusiveRange(3, 6), reason: id);
      for (final lang in ChoreCatalog.languages) {
        final ideas = choreSubtaskIdeas(kind, lang);
        expect(ideas, hasLength(english.length), reason: '$id $lang');
        expect(ideas.toSet(), hasLength(ideas.length), reason: '$id $lang');
        for (final idea in ideas) {
          expect(idea.trim(), idea);
          expect(idea, isNotEmpty);
          expect(idea.length, lessThanOrEqualTo(30), reason: '$lang $idea');
        }
        if (lang != 'en') {
          expect(ideas, isNot(english), reason: '$id $lang is translated');
        }
      }
    }
  });

  test('a chore nobody knows has none', () {
    expect(choreSubtaskIdeas(null, 'en'), isEmpty);
  });
}
