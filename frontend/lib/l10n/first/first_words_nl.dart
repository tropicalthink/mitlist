// Written by tool/gen_first_words.dart. Do not edit.
import 'first_words.dart';

class FirstWordsNl extends FirstWords {
  const FirstWordsNl();

  @override
  String get authHidePassword => 'Wachtwoord verbergen';

  @override
  String get authShowPassword => 'Wachtwoord tonen';

  @override
  String get authSignupCreateAccount => 'Account aanmaken';

  @override
  String get checkToggleChecked => 'Aangevinkt';

  @override
  String get checkToggleNotChecked => 'Niet aangevinkt';

  @override
  String get coldStartComposerHint => 'Wat heb je nodig?';

  @override
  String get coldStartHaveInvite => 'Uitnodiging';

  @override
  String get coldStartHouseholdName => 'Thuis';

  @override
  String get coldStartListName => 'Boodschappen';

  @override
  String get coldStartOffline =>
      'Opgeslagen op deze telefoon. Het komt in je huishouden zodra je online bent.';

  @override
  String get coldStartRefused =>
      'Deze lijst staat alleen op deze telefoon. Met een account bewaar je hem en kun je hem delen.';

  @override
  String get coldStartSignIn => 'Inloggen';

  @override
  String get commonBack => 'Terug';

  @override
  String get commonClear => 'Wissen';

  @override
  String get commonClose => 'Sluiten';

  @override
  String get commonDelete => 'Verwijderen';

  @override
  String get commonUndo => 'Ongedaan maken';

  @override
  String get composerAddItem => 'Item toevoegen';

  @override
  String get composerScanList => 'Lijst scannen';

  @override
  String get composerSuggestionCheckedOff => 'Afgevinkt';

  @override
  String get composerSuggestionOnList => 'Op de lijst';

  @override
  String get groceryCategoryBaby => 'Baby';

  @override
  String get groceryCategoryBakery => 'Bakkerij';

  @override
  String get groceryCategoryBeverages => 'Dranken';

  @override
  String get groceryCategoryDairy => 'Zuivel';

  @override
  String get groceryCategoryFish => 'Vis';

  @override
  String get groceryCategoryFlowers => 'Bloemen';

  @override
  String get groceryCategoryFrozen => 'Diepvries';

  @override
  String get groceryCategoryHealth => 'Gezondheid';

  @override
  String get groceryCategoryHousehold => 'Huishouden';

  @override
  String get groceryCategoryInternational => 'Wereldkeuken';

  @override
  String get groceryCategoryMeat => 'Vlees';

  @override
  String get groceryCategoryPantry => 'Voorraadkast';

  @override
  String get groceryCategoryPersonalCare => 'Persoonlijke verzorging';

  @override
  String get groceryCategoryPet => 'Huisdier';

  @override
  String get groceryCategoryProduce => 'Groente en fruit';

  @override
  String get groceryCategorySnacks => 'Snacks';

  @override
  String get groceryCategorySpreads => 'Broodbeleg';

  @override
  String get listDetailCheckAll => 'Alles aanvinken';

  @override
  String get listDetailClearTitle => 'Lijst wissen';

  @override
  String listDetailEditName(String name) {
    return 'Lijstnaam bewerken, $name';
  }

  @override
  String listDetailItemAlreadyOnList(String name) {
    return '$name staat al op de lijst';
  }

  @override
  String listDetailProgress(int done, int total) {
    return '$done van $total klaar';
  }

  @override
  String listDetailProgressShort(int done, int total) {
    return '$done van $total';
  }

  @override
  String listItemMarkChecked(String name) {
    return '$name als afgevinkt markeren';
  }

  @override
  String listItemMarkUnchecked(String name) {
    return '$name als niet-afgevinkt markeren';
  }

  @override
  String get listOptionsTooltip => 'Lijstopties';

  @override
  String listStapleAdd(String item) {
    return '$item toevoegen';
  }

  @override
  String get stapleBananas => 'Bananen';

  @override
  String get stapleBread => 'Brood';

  @override
  String get stapleButter => 'Boter';

  @override
  String get stapleCoffee => 'Koffie';

  @override
  String get stapleEggs => 'Eieren';

  @override
  String get stapleMilk => 'Melk';
}
