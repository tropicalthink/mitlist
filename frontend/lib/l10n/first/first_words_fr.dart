// Written by tool/gen_first_words.dart. Do not edit.
import 'first_words.dart';

class FirstWordsFr extends FirstWords {
  const FirstWordsFr();

  @override
  String get authHidePassword => 'Masquer le mot de passe';

  @override
  String get authShowPassword => 'Afficher le mot de passe';

  @override
  String get authSignupCreateAccount => 'Créer un compte';

  @override
  String get checkToggleChecked => 'Coché';

  @override
  String get checkToggleNotChecked => 'Non coché';

  @override
  String get coldStartComposerHint => 'De quoi as-tu besoin ?';

  @override
  String get coldStartHaveInvite => 'Invitation';

  @override
  String get coldStartHouseholdName => 'Maison';

  @override
  String get coldStartListName => 'Courses';

  @override
  String get coldStartOffline =>
      'Enregistré sur ce téléphone. Il rejoindra ton foyer dès que tu seras en ligne.';

  @override
  String get coldStartRefused =>
      'Cette liste n\'est que sur ce téléphone. Avec un compte, tu la gardes et tu peux la partager.';

  @override
  String get coldStartSignIn => 'Connexion';

  @override
  String get commonBack => 'Retour';

  @override
  String get commonClear => 'Effacer';

  @override
  String get commonClose => 'Fermer';

  @override
  String get commonDelete => 'Supprimer';

  @override
  String get commonUndo => 'Annuler';

  @override
  String get composerAddItem => 'Ajouter un élément';

  @override
  String get composerScanList => 'Scanner la liste';

  @override
  String get composerSuggestionCheckedOff => 'Coché';

  @override
  String get composerSuggestionOnList => 'Dans la liste';

  @override
  String get groceryCategoryBaby => 'Bébé';

  @override
  String get groceryCategoryBakery => 'Boulangerie';

  @override
  String get groceryCategoryBeverages => 'Boissons';

  @override
  String get groceryCategoryDairy => 'Produits laitiers';

  @override
  String get groceryCategoryFish => 'Poisson';

  @override
  String get groceryCategoryFlowers => 'Fleurs';

  @override
  String get groceryCategoryFrozen => 'Surgelés';

  @override
  String get groceryCategoryHealth => 'Santé';

  @override
  String get groceryCategoryHousehold => 'Entretien';

  @override
  String get groceryCategoryInternational => 'Cuisine du monde';

  @override
  String get groceryCategoryMeat => 'Viande';

  @override
  String get groceryCategoryPantry => 'Épicerie';

  @override
  String get groceryCategoryPersonalCare => 'Hygiène et beauté';

  @override
  String get groceryCategoryPet => 'Animaux';

  @override
  String get groceryCategoryProduce => 'Fruits et légumes';

  @override
  String get groceryCategorySnacks => 'Snacks';

  @override
  String get groceryCategorySpreads => 'Pâtes à tartiner';

  @override
  String get listDetailCheckAll => 'Tout cocher';

  @override
  String get listDetailClearTitle => 'Vider la liste';

  @override
  String listDetailEditName(String name) {
    return 'Modifier le nom de la liste, $name';
  }

  @override
  String listDetailItemAlreadyOnList(String name) {
    return '$name est déjà dans la liste';
  }

  @override
  String listDetailProgress(int done, int total) {
    return '$done sur $total faits';
  }

  @override
  String listDetailProgressShort(int done, int total) {
    return '$done sur $total';
  }

  @override
  String listItemMarkChecked(String name) {
    return 'Marquer $name comme coché';
  }

  @override
  String listItemMarkUnchecked(String name) {
    return 'Marquer $name comme non coché';
  }

  @override
  String get listOptionsTooltip => 'Options de la liste';

  @override
  String listStapleAdd(String item) {
    return 'Ajouter $item';
  }

  @override
  String get stapleBananas => 'Bananes';

  @override
  String get stapleBread => 'Pain';

  @override
  String get stapleButter => 'Beurre';

  @override
  String get stapleCoffee => 'Café';

  @override
  String get stapleEggs => 'Œufs';

  @override
  String get stapleMilk => 'Lait';
}
