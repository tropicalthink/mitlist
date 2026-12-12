import '../l10n/app_localizations.dart';

/// "Anna, Ben and Chris" in the reader's language ("Anna, Ben und Chris",
/// "Ana, Ben e Inés"). One name comes back alone; none is empty.
String joinNames(List<String> names, AppLocalizations l10n) {
  if (names.isEmpty) return '';
  if (names.length == 1) return names.first;
  final last = names.last;
  final joined =
      l10n.commonNamesAnd(names.take(names.length - 1).join(', '), last);
  // Spanish writes "e" for "y" before a word that starts with an i sound.
  if (l10n.localeName.startsWith('es') &&
      RegExp(r'^h?[ií](?![aeouáéó])', caseSensitive: false).hasMatch(last)) {
    return joined.replaceFirst(RegExp(r' y (?=\S+$)'), ' e ');
  }
  return joined;
}
