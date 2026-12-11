import '../models/chore_models.dart';
import 'chore_catalog.dart';

/// The starter set: common chores by room, to set a home up in a few taps.
/// Built from [ChoreCatalog], so a starter chore is recognised again later
/// (its icon, its supplies) like any other.
class ChoreStarter {
  const ChoreStarter._();

  /// Rooms in the order the page shows them.
  static const rooms = [
    ChoreRoom.kitchen,
    ChoreRoom.bathroom,
    ChoreRoom.living,
    ChoreRoom.bedroom,
    ChoreRoom.laundry,
    ChoreRoom.entrance,
    ChoreRoom.outside,
    ChoreRoom.pets,
  ];

  /// Ticked when the page opens: what nearly every shared home does. The
  /// rest is one tap away, so a first look is a short list, not a chore
  /// chart.
  static const preselected = {
    'dishes',
    'bins',
    'kitchen',
    'bathroom',
    'vacuum',
    'mop',
    'sheets',
    'laundry',
  };

  /// The starter chores of [room], in catalog order.
  static List<ChoreKind> kindsIn(ChoreRoom room) => [
        for (final kind in ChoreCatalog.kinds)
          if (kind.room == room && kind.names.isNotEmpty) kind,
      ];

  /// Starter chores the household already has (by what their names say),
  /// so the page does not offer "Take out the bins" twice.
  static Set<String> alreadyThere(Iterable<String> choreNames) => {
        for (final name in choreNames)
          if (ChoreCatalog.guess(name)?.kind case final kind?) kind.id,
      };

  /// The chores to create for [chosen] kind ids, in the household's
  /// language [lang]. Each is filed under the household's own zone for its
  /// room when there is one, else the room's name (returned in [zones] so
  /// the caller adds it). Weekly chores are spread over the coming week from
  /// [today] so they do not all fall due on one day; everyone takes turns.
  static ({List<CreateChoreRequest> chores, List<String> zones}) build({
    required String groupId,
    required Iterable<String> chosen,
    required String lang,
    required List<String> existingZones,
    required DateTime today,
  }) {
    final zones = [...existingZones];
    final chores = <CreateChoreRequest>[];
    var weekly = 0;
    for (final room in rooms) {
      for (final kind in kindsIn(room)) {
        if (!chosen.contains(kind.id)) continue;
        var zone = ChoreCatalog.zoneFor(room, zones);
        if (zone == null) {
          zone = ChoreCatalog.roomName(room, lang)!;
          zones.add(zone);
        }
        final cadence = kind.cadence;
        final days = <String>[];
        if (cadence.frequency == 'weekly') {
          days.add(_weekdays[(today.weekday + weekly) % 7]);
          weekly++;
        }
        chores.add(CreateChoreRequest(
          groupId: groupId,
          name: kind.nameIn(lang),
          frequency: cadence.frequency,
          periodInterval: cadence.interval,
          periodConfig: days,
          category: zone,
          effort: kind.effort,
        ));
      }
    }
    return (chores: chores, zones: zones);
  }

  /// Monday first, as DateTime.weekday counts (index weekday % 7 is the
  /// day after [DateTime.weekday]).
  static const _weekdays = [
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
  ];
}
