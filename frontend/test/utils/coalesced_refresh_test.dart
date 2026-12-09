import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/utils/coalesced_refresh.dart';

void main() {
  const window = Duration(milliseconds: 50);
  Future<void> settle() => Future<void>.delayed(window * 4);

  test('a burst for one key runs one refresh', () async {
    final runs = <String>[];
    final refresh =
        CoalescedRefresh<String>((k) async => runs.add(k), window: window);

    for (var i = 0; i < 10; i++) {
      refresh.schedule('a');
    }
    refresh.schedule('b');
    await settle();

    expect(runs..sort(), ['a', 'b']);
  });

  test('a change during a refresh runs exactly one more after it', () async {
    final gate = Completer<void>();
    var runs = 0;
    final refresh = CoalescedRefresh<String>((_) async {
      runs++;
      if (runs == 1) await gate.future;
    }, window: window);

    refresh.schedule('a');
    await settle();
    expect(runs, 1);
    for (var i = 0; i < 5; i++) {
      refresh.schedule('a');
      await Future<void>.delayed(window * 2);
    }
    expect(runs, 1, reason: 'the first refresh is still in flight');
    gate.complete();
    await settle();

    expect(runs, 2);
  });

  test('cancel drops a waiting refresh', () async {
    var runs = 0;
    final refresh =
        CoalescedRefresh<String>((_) async => runs++, window: window);

    refresh.schedule('a');
    refresh.cancel();
    await settle();

    expect(runs, 0);
  });

  test('a failing refresh does not stop the next one', () async {
    var runs = 0;
    final refresh = CoalescedRefresh<String>((_) async {
      runs++;
      throw StateError('offline');
    }, window: window);

    refresh.schedule('a');
    await settle();
    refresh.schedule('a');
    await settle();

    expect(runs, 2);
  });
}
