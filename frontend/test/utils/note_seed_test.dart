import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/note_seed.dart';

void main() {
  test('a note has the look its phone always gave it, on every platform', () {
    // The VM's own hash: what installed apps pick a note's colour from. In a
    // browser String.hashCode is another number.
    for (final id in [
      '899c859f-5c84-44da-9383-ca7a34572339',
      '00000000-0000-0000-0000-000000000000',
      'p1',
      for (var i = 0; i < 200; i++) 'note-$i-${i * 7919}',
    ]) {
      expect(noteSeed(id), id.hashCode, reason: id);
    }
  });

  test('a note pinned here looks the same once it has its server id', () {
    keepNoteSeed(from: 'local-a', to: 'server-a');
    expect(noteSeed('server-a'), noteSeed('local-a'));
    expect(noteSeed('server-b'), 'server-b'.hashCode);
  });
}
