/// Why an item is offered, for the words under it.
enum RestockReason {
  /// Its own rhythm says it is time.
  due,

  /// Bought regularly, though not quite due (only while a list is written).
  usual,

  /// Bought together with what is on the list.
  goesWith,

  /// Bought around this time last year.
  lastYear,
}

class RestockSuggestion {
  const RestockSuggestion({
    required this.canonicalItemId,
    required this.name,
    required this.intervalDays,
    required this.daysSince,
    this.reason = RestockReason.usual,
  });

  final String canonicalItemId;

  /// As this household writes it.
  final String name;

  /// How long what was last bought usually lasts.
  final int intervalDays;

  final int daysSince;
  final RestockReason reason;
}
