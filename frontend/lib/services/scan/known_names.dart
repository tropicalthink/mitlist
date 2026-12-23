import 'line_decoder.dart' show WeightedName;

/// Weighs [names], commonest first, by their place: a word near the top of a
/// list of groceries is written far more often than one near its end.
///
/// The first [everyday] fall off like word counts do; the long tail behind
/// them is flat, because its order says nothing.
List<WeightedName> weighedByPlace(Iterable<String> names,
    {int everyday = 3000}) {
  final seen = <String>{};
  final out = <WeightedName>[];
  for (final name in names) {
    if (!seen.add(name.toLowerCase())) continue;
    final place = out.length < everyday ? out.length : everyday;
    out.add((name, 1 / (place + 60)));
  }
  return out;
}
