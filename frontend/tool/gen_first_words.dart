// Writes lib/l10n/first/: the few words the first list says, on their own.
//
//   dart run tool/gen_first_words.dart && dart format lib/l10n/first
//
// A browser draws the first list before it has the rest of the app
// (lib/first/rest.dart), so it cannot wait for all 2,500 texts of a language
// (70 KB). These are copies of what `flutter gen-l10n` made from the arb files:
// change a text there, then run this. A word the first list needs goes into
// [words]. test/l10n/first_words_test.dart fails when the copies are old.
import 'dart:io';

const languages = ['de', 'en', 'es', 'fr', 'nl'];

const words = [
  'authHidePassword',
  'authShowPassword',
  'authSignupCreateAccount',
  'checkToggleChecked',
  'checkToggleNotChecked',
  'coldStartComposerHint',
  'coldStartHaveInvite',
  'coldStartHouseholdName',
  'coldStartListName',
  'coldStartOffline',
  'coldStartRefused',
  'coldStartSignIn',
  'commonBack',
  'commonClear',
  'commonClose',
  'commonDelete',
  'commonUndo',
  'composerAddItem',
  'composerScanList',
  'composerSuggestionCheckedOff',
  'composerSuggestionOnList',
  'groceryCategoryBaby',
  'groceryCategoryBakery',
  'groceryCategoryBeverages',
  'groceryCategoryDairy',
  'groceryCategoryFish',
  'groceryCategoryFlowers',
  'groceryCategoryFrozen',
  'groceryCategoryHealth',
  'groceryCategoryHousehold',
  'groceryCategoryInternational',
  'groceryCategoryMeat',
  'groceryCategoryPantry',
  'groceryCategoryPersonalCare',
  'groceryCategoryPet',
  'groceryCategoryProduce',
  'groceryCategorySnacks',
  'groceryCategorySpreads',
  'listDetailCheckAll',
  'listDetailClearTitle',
  'listDetailEditName',
  'listDetailItemAlreadyOnList',
  'listDetailProgress',
  'listDetailProgressShort',
  'listItemMarkChecked',
  'listItemMarkUnchecked',
  'listOptionsTooltip',
  'listStapleAdd',
  'stapleBananas',
  'stapleBread',
  'stapleButter',
  'stapleCoffee',
  'stapleEggs',
  'stapleMilk',
];

const _made = '// Written by tool/gen_first_words.dart. Do not edit.';

/// The member [word] of a file of `flutter gen-l10n`: its signature and, in a
/// language's own file, what it says.
(String, String) _member(String source, String word) {
  final found = RegExp(
    '\n  (String (?:get $word|$word\\([^)]*\\)))(;| =>[\\s\\S]*?;| \\{[\\s\\S]*?\n  \\})\n',
  ).firstMatch(source);
  if (found == null) throw StateError('no word $word');
  return (found[1]!, found[2]!);
}

/// Every file of lib/l10n/first/ by its name.
Map<String, String> firstWords() {
  String read(String name) =>
      File('lib/l10n/app_localizations$name.dart').readAsStringSync();
  final app = read('');
  final signatures = [for (final word in words) _member(app, word).$1];
  return {
    'first_words.dart': '''
$_made

/// What the first list says ([AppLocalizations] says everything).
abstract class FirstWords {
  const FirstWords();

${signatures.map((s) => '  $s;').join('\n')}
}
''',
    'first_words_of_app.dart': '''
$_made
import '../app_localizations.dart';
import 'first_words.dart';

/// The first list's words, from all of the app's.
class FirstWordsOfApp extends FirstWords {
  const FirstWordsOfApp(this._app);

  final AppLocalizations _app;

${[
      for (final (i, word) in words.indexed)
        '  @override\n  ${signatures[i]} => _app.$word${_passed(signatures[i])};',
    ].join('\n\n')}
}
''',
    for (final language in languages)
      'first_words_$language.dart': '''
$_made
import 'first_words.dart';

class FirstWords${language[0].toUpperCase()}${language[1]} extends FirstWords {
  const FirstWords${language[0].toUpperCase()}${language[1]}();

${[
        for (final (i, word) in words.indexed)
          '  @override\n  ${signatures[i]}${_member(read('_$language'), word).$2}',
      ].join('\n\n')}
}
''',
  };
}

/// "(done, total)" for "(int done, int total)", nothing for a getter.
String _passed(String signature) {
  final given = RegExp(r'\((.*)\)').firstMatch(signature);
  if (given == null) return '';
  return '(${given[1]!.split(',').map((p) => p.trim().split(' ').last).join(', ')})';
}

void main() {
  Directory('lib/l10n/first').createSync(recursive: true);
  firstWords().forEach(
      (name, text) => File('lib/l10n/first/$name').writeAsStringSync(text));
}
