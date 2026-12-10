import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/utils/chore_share_line.dart';

void main() {
  const names = {'a': 'Aylin Demir', 'b': 'Theo Laurent', 'me': 'Mira Kahn'};
  String line(List<ChoreLoadEntry> entries) => choreShareLine(
        entries,
        nameFor: (id) => names[id]!,
        myUserId: 'me',
        youLabel: 'You',
      );

  test('says who did how many, most first, by first name', () {
    expect(
      line(const [
        ChoreLoadEntry(userId: 'b', completedCount: 2),
        ChoreLoadEntry(userId: 'me', completedCount: 3),
        ChoreLoadEntry(userId: 'a', completedCount: 6),
      ]),
      'Aylin 6 · You 3 · Theo 2',
    );
  });

  test('one person who did everything is a plain count, not a full bar', () {
    expect(
      line(const [
        ChoreLoadEntry(userId: 'a', completedCount: 6),
        ChoreLoadEntry(userId: 'b', completedCount: 0),
      ]),
      'Aylin 6',
    );
  });

  test('nothing done says nothing', () {
    expect(line(const [ChoreLoadEntry(userId: 'a', completedCount: 0)]), '');
  });
}
