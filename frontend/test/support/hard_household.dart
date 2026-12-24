import 'fake_network.dart';
import 'full_household.dart';

/// How the household's own words and numbers are written.
enum Hard {
  /// One unbroken word as long as a name may be, and the largest amounts.
  long,

  /// Everything a keyboard can put in a name: lines, joined emoji, a
  /// right-to-left word, and nothing that breaks where it should.
  odd,
}

/// [FullHousehold], but every name a person gave starts with the one it has
/// there and goes on the way [hard] says. The screens have to hold it.
class HardHousehold extends FullHousehold {
  HardHousehold(this.hard);

  final Hard hard;

  static const _names = {
    'name',
    'title',
    'description',
    'content',
    'display_name',
    'from_display_name',
    'to_display_name',
    'user_name',
    'context',
    'raw_text',
    'zone',
  };
  static const _money = {'amount', 'paid', 'owed', 'total', 'price_cents'};

  String _word(String s) => switch (hard) {
        Hard.long => '$s${'donaudampfschiff' * 6}',
        Hard.odd =>
          '$s\n\n👨‍👩‍👧‍👦👍🏽 مرحبا بالعالم 9,99 € {0} %s <b>${'é' * 40}',
      };

  Object? _harden(Object? v, [String key = '']) => switch (v) {
        Map() => {
            for (final e in v.entries)
              e.key as String: _harden(e.value, e.key as String),
          },
        List() => [for (final x in v) _harden(x, key)],
        String() when _names.contains(key) || key == 'item_preview' => _word(v),
        int() when hard == Hard.long && _money.contains(key) => v * 200000,
        _ => v,
      };

  @override
  Map<String, FakeRoute> routes() => {
        for (final MapEntry(key: route, value: answer)
            in super.routes().entries)
          route: route.startsWith('GET ') &&
                  !route.contains('providers') &&
                  !route.contains('preferences')
              ? (request) async {
                  final reply = await answer(request);
                  return reply.text != null
                      ? reply
                      : FakeReply(reply.status, _harden(reply.body));
                }
              : answer,
      };
}
