import 'dart:async';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/repositories/server_answers.dart';
import 'package:mitlist/storage/app_database.dart';

/// Two refreshes of one thing at once: the server may answer them in another
/// order than they were asked in.
void main() {
  late AppDatabase db;
  late ServerAnswers answers;
  late List<Completer<List<String>>> questions;
  var saved = <String>[];
  final shown = <List<String>>[];

  Future<void> refresh() => answers.refresh((asked) async {
        final question = Completer<List<String>>();
        questions.add(question);
        final answer = await question.future;
        if (!answers.takes('things', asked, answer: answer)) return;
        shown.add(saved = answer);
      });

  setUp(() {
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    answers = ServerAnswers(db);
    questions = [];
    saved = ['milk'];
    shown.clear();
  });
  tearDown(() => db.close());

  Future<void> come(int question, List<String> answer) async {
    questions[question].complete(answer);
    await pumpEventQueue();
  }

  test('the later question answered with less does not hide the new thing',
      () async {
    final both = [refresh(), refresh()];
    await come(0, ['milk', 'bread']);
    expect(saved, ['milk', 'bread']);
    // Asked later, worked out before the bread went on.
    await come(1, ['milk']);
    expect(saved, ['milk', 'bread'], reason: 'which is newer is not known');
    expect(questions, hasLength(3), reason: 'so the server is asked again');
    await come(2, ['milk', 'bread']);
    await Future.wait(both);
    expect(saved, ['milk', 'bread']);
    expect(shown.every((s) => s.contains('bread')), isTrue);
  });

  test('the earlier question answered with more is not thrown away', () async {
    final both = [refresh(), refresh()];
    await come(1, ['milk']);
    await come(0, ['milk', 'bread']);
    expect(questions, hasLength(3));
    await come(2, ['milk', 'bread']);
    await Future.wait(both);
    expect(saved, ['milk', 'bread']);
  });

  test('two answers that agree are left at that', () async {
    final both = [refresh(), refresh()];
    await come(0, ['milk', 'bread']);
    await come(1, ['milk', 'bread']);
    await Future.wait(both);
    expect(questions, hasLength(2));
  });

  test('what was told live is not lost with the answer it overtook', () async {
    final one = refresh();
    answers.overtake('things');
    await come(0, ['milk', 'bread']);
    expect(saved, ['milk']);
    await come(1, ['bread']);
    await one;
    expect(saved, ['bread']);
  });

  test('answers that never agree come to an end', () async {
    final all = [for (var i = 0; i < 10; i++) refresh()];
    for (var i = 0; i < questions.length && i < 200; i++) {
      await come(i, ['answer $i']);
    }
    expect(questions.length, lessThan(60));
    await Future.wait(all);
  });

  test('a read that fails is tried again until it goes through', () {
    fakeAsync((async) {
      var tries = 0;
      unawaited(answers.readAgain(() async {
        if (++tries < 3) throw StateError('offline');
      }));
      async.elapse(const Duration(seconds: 4));
      expect(tries, 1);
      async.elapse(const Duration(minutes: 10));
      expect(tries, 3);
    });
  });
}
