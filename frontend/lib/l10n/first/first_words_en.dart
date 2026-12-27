// Written by tool/gen_first_words.dart. Do not edit.
import 'first_words.dart';

class FirstWordsEn extends FirstWords {
  const FirstWordsEn();

  @override
  String get authHidePassword => 'Hide password';

  @override
  String get authShowPassword => 'Show password';

  @override
  String get authSignupCreateAccount => 'Create account';

  @override
  String get checkToggleChecked => 'Checked';

  @override
  String get checkToggleNotChecked => 'Not checked';

  @override
  String get coldStartComposerHint => 'What do you need?';

  @override
  String get coldStartHaveInvite => 'Invite code';

  @override
  String get coldStartHouseholdName => 'Home';

  @override
  String get coldStartListName => 'Groceries';

  @override
  String get coldStartOffline =>
      'Saved on this phone. It reaches your household once you\'re online.';

  @override
  String get coldStartRefused =>
      'This list is only on this phone. With an account you keep it and can share it.';

  @override
  String get coldStartSignIn => 'Sign in';

  @override
  String get commonBack => 'Back';

  @override
  String get commonClear => 'Clear';

  @override
  String get commonClose => 'Close';

  @override
  String get commonDelete => 'Delete';

  @override
  String get commonUndo => 'Undo';

  @override
  String get composerAddItem => 'Add item';

  @override
  String get composerScanList => 'Scan list';

  @override
  String get composerSuggestionCheckedOff => 'Checked off';

  @override
  String get composerSuggestionOnList => 'On the list';

  @override
  String get groceryCategoryBaby => 'Baby';

  @override
  String get groceryCategoryBakery => 'Bakery';

  @override
  String get groceryCategoryBeverages => 'Drinks';

  @override
  String get groceryCategoryDairy => 'Dairy';

  @override
  String get groceryCategoryFish => 'Fish';

  @override
  String get groceryCategoryFlowers => 'Flowers';

  @override
  String get groceryCategoryFrozen => 'Frozen';

  @override
  String get groceryCategoryHealth => 'Health';

  @override
  String get groceryCategoryHousehold => 'Household';

  @override
  String get groceryCategoryInternational => 'International';

  @override
  String get groceryCategoryMeat => 'Meat';

  @override
  String get groceryCategoryPantry => 'Pantry';

  @override
  String get groceryCategoryPersonalCare => 'Personal care';

  @override
  String get groceryCategoryPet => 'Pet';

  @override
  String get groceryCategoryProduce => 'Fruit and veg';

  @override
  String get groceryCategorySnacks => 'Snacks';

  @override
  String get groceryCategorySpreads => 'Spreads';

  @override
  String get listDetailCheckAll => 'Check all';

  @override
  String get listDetailClearTitle => 'Clear list';

  @override
  String listDetailEditName(String name) {
    return 'Edit list name, $name';
  }

  @override
  String listDetailItemAlreadyOnList(String name) {
    return '$name is already on the list';
  }

  @override
  String listDetailProgress(int done, int total) {
    return '$done of $total done';
  }

  @override
  String listDetailProgressShort(int done, int total) {
    return '$done of $total';
  }

  @override
  String listItemMarkChecked(String name) {
    return 'Mark $name as checked';
  }

  @override
  String listItemMarkUnchecked(String name) {
    return 'Mark $name as unchecked';
  }

  @override
  String get listOptionsTooltip => 'List options';

  @override
  String listStapleAdd(String item) {
    return 'Add $item';
  }

  @override
  String get stapleBananas => 'Bananas';

  @override
  String get stapleBread => 'Bread';

  @override
  String get stapleButter => 'Butter';

  @override
  String get stapleCoffee => 'Coffee';

  @override
  String get stapleEggs => 'Eggs';

  @override
  String get stapleMilk => 'Milk';
}
