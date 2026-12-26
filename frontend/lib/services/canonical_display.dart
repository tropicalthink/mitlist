import '../storage/app_database.dart';
import 'scan/everyday_groceries.dart' show everydayName;
import 'words/display_lang.dart';

export 'words/display_lang.dart';

/// Picks the best raw display name for [item] in [lang] (defaults to the
/// app-wide [groceryDisplayLang]), falling back across the shipped markets so a
/// non-empty label is always returned when one exists. Casing is the caller's
/// responsibility (sites differ: capitalise-first vs. title-case).
String canonicalDisplayName(CanonicalItemsTableData item, {String? lang}) {
  final ordered = _orderFor(lang ?? groceryDisplayLang, item);
  for (final name in ordered) {
    if (name.isNotEmpty) return name;
  }
  return item.id;
}

List<String> _orderFor(String lang, CanonicalItemsTableData i) {
  switch (lang) {
    case 'fr':
      return [i.nameFr, i.nameEn, i.nameDe, i.nameEs];
    case 'es':
      return [i.nameEs, i.nameEn, i.nameDe, i.nameFr];
    case 'de':
      return [i.nameDe, i.nameEn, i.nameFr, i.nameEs];
    case 'en':
      return [i.nameEn, i.nameDe, i.nameFr, i.nameEs];
    case 'nl':
      // The rows have no Dutch: the word list's name, else the most universal.
      return [
        everydayName(i.id, 'nl') ?? '',
        i.nameEn, i.nameDe, i.nameFr, i.nameEs, //
      ];
    default:
      // Unshipped UI languages get the most universal label.
      return [i.nameEn, i.nameDe, i.nameFr, i.nameEs];
  }
}
