// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get commonCancel => 'Annuler';

  @override
  String get commonDelete => 'Supprimer';

  @override
  String get commonRetry => 'Réessayer';

  @override
  String get commonSave => 'Enregistrer';

  @override
  String get commonBack => 'Retour';

  @override
  String get commonClose => 'Fermer';

  @override
  String get commonNotNow => 'Pas maintenant';

  @override
  String get commonDone => 'Terminé';

  @override
  String get commonUndo => 'Annuler';

  @override
  String get commonAdd => 'Ajouter';

  @override
  String get commonConfirm => 'Confirmer';

  @override
  String get commonSearch => 'Rechercher';

  @override
  String get commonRemove => 'Retirer';

  @override
  String get commonDismiss => 'Ignorer';

  @override
  String get commonClear => 'Effacer';

  @override
  String get commonChange => 'Changer';

  @override
  String get commonCreate => 'Créer';

  @override
  String get commonRename => 'Renommer';

  @override
  String get commonArchive => 'Archiver';

  @override
  String get commonOptions => 'Options';

  @override
  String get commonName => 'Nom';

  @override
  String get commonDescription => 'Description';

  @override
  String get commonCopy => 'Copier';

  @override
  String get commonListName => 'Nom de la liste';

  @override
  String get commonSaving => 'Enregistrement…';

  @override
  String get commonAdding => 'Ajout…';

  @override
  String get commonDeleting => 'Suppression…';

  @override
  String get commonNoHousehold => 'Pas encore de foyer';

  @override
  String get commonCreateJoinHousehold =>
      'Crée ou rejoins un foyer avant d\'ajouter des éléments.';

  @override
  String get commonGoToHouseholds => 'Voir les foyers';

  @override
  String get commonSomethingWentWrong => 'Une erreur est survenue';

  @override
  String get commonFailedToLoad => 'Chargement impossible. Réessaie.';

  @override
  String get commonCheckConnection => 'Vérifie ta connexion et réessaie.';

  @override
  String get commonClearSearch => 'Effacer la recherche';

  @override
  String commonMember(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count membres',
      one: '$count membre',
    );
    return '$_temp0';
  }

  @override
  String commonItemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count éléments',
      one: '$count élément',
      zero: 'Aucun élément',
    );
    return '$_temp0';
  }

  @override
  String get integrationsTitle => 'Intégrations';

  @override
  String get homeAssistantTitle => 'Home Assistant';

  @override
  String get homeAssistantDescription =>
      'Connecte ton foyer à des tableaux de bord, à la commande vocale et à des automatisations.';

  @override
  String get homeAssistantConnections => 'Connexions';

  @override
  String get homeAssistantNoConnections =>
      'Aucune connexion Home Assistant pour l\'instant.';

  @override
  String get homeAssistantCreateConnection => 'Créer une connexion';

  @override
  String get homeAssistantConnectionName => 'Nom de la connexion';

  @override
  String get homeAssistantConnectionNameHint => 'Home Assistant';

  @override
  String get homeAssistantHouseholds => 'Foyers';

  @override
  String get homeAssistantPermissions => 'Autorisations';

  @override
  String get homeAssistantWriteAccess =>
      'Autoriser Home Assistant à faire des modifications';

  @override
  String get homeAssistantFinanceAccess => 'Inclure les données financières';

  @override
  String get homeAssistantTokenTitle => 'Jeton de connexion';

  @override
  String get homeAssistantTokenBody =>
      'Copie ce jeton dans Home Assistant maintenant. Pour des raisons de sécurité, mitlist ne pourra plus l\'afficher.';

  @override
  String get homeAssistantTokenCopied => 'Jeton de connexion copié';

  @override
  String get homeAssistantRevoke => 'Révoquer la connexion';

  @override
  String get homeAssistantRevokeConfirm =>
      'Cela déconnecte immédiatement Home Assistant. Tu pourras créer une nouvelle connexion plus tard.';

  @override
  String get homeAssistantRevoked => 'Révoquée';

  @override
  String get homeAssistantNeverUsed => 'Jamais utilisée';

  @override
  String homeAssistantLastUsed(String date) {
    return 'Dernière utilisation le $date';
  }

  @override
  String get homeAssistantSelectHousehold => 'Sélectionne au moins un foyer.';

  @override
  String get homeAssistantRevokedSuccess => 'Connexion Home Assistant révoquée';

  @override
  String get homeAssistantLoadFailed =>
      'Impossible de charger les connexions Home Assistant.';

  @override
  String get homeAssistantReadOnly => 'Lecture seule';

  @override
  String get homeAssistantReadWrite => 'Lecture et écriture';

  @override
  String get welcomeTagline => 'Vivre ensemble, avec astuce.';

  @override
  String get welcomeSignIn => 'Se connecter';

  @override
  String get welcomeGuestLoading => 'Préparation…';

  @override
  String get welcomeContinueAsGuest => 'Continuer en tant qu\'invité';

  @override
  String get welcomeInviteHeadline => 'On t’invite';

  @override
  String get welcomeInviteSubtitle =>
      'Rejoins le foyer pour partager listes, tâches et dépenses.';

  @override
  String get welcomeGuestFootnote =>
      'Pas d\'inscription nécessaire. Crée un compte plus tard pour garder tes données.';

  @override
  String get hubAppBarTitle => 'Accueil';

  @override
  String get hubHouseholdsSheetTitle => 'Foyers';

  @override
  String hubSwitchToHousehold(String name) {
    return 'Passer à $name';
  }

  @override
  String get hubCreateHousehold => 'Créer un foyer';

  @override
  String get hubJoinHousehold => 'Rejoindre un foyer';

  @override
  String get hubInviteToHousehold => 'Inviter au foyer';

  @override
  String get hubHouseholdSettings => 'Paramètres du foyer';

  @override
  String get hubQuickAdd => 'Ajout rapide';

  @override
  String get hubLoadErrorTitle => 'Impossible de charger ton foyer';

  @override
  String get hubCalendarTooltip => 'Calendrier';

  @override
  String get myHouseholdsTitle => 'Mes foyers';

  @override
  String get groupsJoinWithCode => 'Rejoindre avec un code';

  @override
  String get groupsFailedLoad => 'Impossible de charger les foyers';

  @override
  String get groupsFailedMore => 'Impossible de charger d\'autres foyers';

  @override
  String get groupsEmptyTitle => 'Pas encore de foyer';

  @override
  String get groupsEmptyDesc =>
      'Crées-en un pour commencer à organiser ton chez-toi.';

  @override
  String get groupsCreateHousehold => 'Créer un foyer';

  @override
  String get choreAppBarTitle => 'Tâches';

  @override
  String get choreManageZones => 'Gérer les zones';

  @override
  String get choreAddChore => 'Ajouter une tâche';

  @override
  String get choreAddHouseholds => 'Foyers';

  @override
  String get choreNoHouseholdTitle => 'Pas encore de foyer';

  @override
  String get choreNoHouseholdDesc =>
      'Crée ou rejoins un foyer avant d\'ajouter des tâches.';

  @override
  String get choreGoToHouseholds => 'Voir les foyers';

  @override
  String get choreNoChoresTitle => 'Pas encore de tâches';

  @override
  String get choreNoChoresDesc =>
      'Suis les tâches récurrentes de la maison. Attribue-les à qui tu veux dans le foyer.';

  @override
  String get choreAddAChore => 'Ajouter une tâche';

  @override
  String get choreSectionThisWeek => 'Cette semaine';

  @override
  String get choreSectionLater => 'Plus tard';

  @override
  String choreDoneSnackbar(String choreTitle) {
    return 'Fait : $choreTitle';
  }

  @override
  String get choreLedgerSomeone => 'Quelqu\'un';

  @override
  String choreMovedToTomorrowSnackbar(String choreTitle) {
    return 'Reportée à demain : $choreTitle';
  }

  @override
  String choreUndoneSnackbar(String choreTitle) {
    return '$choreTitle est de nouveau à faire';
  }

  @override
  String get choreWhoEveryone => 'Tout le monde';

  @override
  String choreWhoAlways(String name) {
    return 'Toujours $name';
  }

  @override
  String choreWhoAmongSelected(int count) {
    return 'Tourne entre les $count personnes que tu as choisies.';
  }

  @override
  String get choreWhoOrderLabel => 'Ordre';

  @override
  String get choreFailedComplete =>
      'Impossible de terminer la tâche. Réessaie.';

  @override
  String get choreFailedUndo =>
      'Impossible d\'annuler la réalisation de la tâche. Réessaie.';

  @override
  String get choreFailedUpdateSubtask =>
      'Impossible de modifier la sous-tâche. Réessaie.';

  @override
  String get choreFailedAddSubtask =>
      'Impossible d\'ajouter la sous-tâche. Réessaie.';

  @override
  String get choreCreateListFirst => 'Crée d\'abord une liste de courses.';

  @override
  String get choreFailedAddSupplies =>
      'Impossible d\'ajouter les fournitures. Réessaie.';

  @override
  String get choreFailedReschedule =>
      'Impossible de replanifier la tâche. Réessaie.';

  @override
  String get choreStatusDone => 'Terminée';

  @override
  String get choreYourTurn => 'À ton tour';

  @override
  String choreSomeonesTurn(String name) {
    return 'Au tour de $name';
  }

  @override
  String get choreRefreshFailed =>
      'Actualisation impossible. Voici les tâches enregistrées.';

  @override
  String choreSupplySingular(num count) {
    return '$count fourniture';
  }

  @override
  String choreSupplyPlural(num count) {
    return '$count fournitures';
  }

  @override
  String get choreFrequencyHourly => 'Toutes les heures';

  @override
  String get choreFrequencyDaily => 'Quotidienne';

  @override
  String get choreFrequencyWeekly => 'Hebdomadaire';

  @override
  String get choreFrequencyMonthly => 'Mensuelle';

  @override
  String get choreFrequencyYearly => 'Annuelle';

  @override
  String get choreFrequencyAsNeeded => 'Au besoin';

  @override
  String get choreFrequencyOneOff => 'Ponctuelle';

  @override
  String choreEveryHours(num count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Toutes les $countString heures',
      one: 'Toutes les heures',
    );
    return '$_temp0';
  }

  @override
  String choreEveryDays(num count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Tous les $countString jours',
      one: 'Tous les jours',
    );
    return '$_temp0';
  }

  @override
  String choreEveryWeeks(num count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Toutes les $countString semaines',
      one: 'Toutes les semaines',
    );
    return '$_temp0';
  }

  @override
  String choreEveryMonths(num count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Tous les $countString mois',
      one: 'Tous les mois',
    );
    return '$_temp0';
  }

  @override
  String choreEveryYears(num count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Tous les $countString ans',
      one: 'Tous les ans',
    );
    return '$_temp0';
  }

  @override
  String choreMarkDone(String title) {
    return 'Marquer $title comme faite';
  }

  @override
  String get choreCreationTitle => 'Ajouter une tâche';

  @override
  String get choreEditTitle => 'Modifier la tâche';

  @override
  String get choreEditSaved => 'Tâche mise à jour';

  @override
  String get choreCreationNameHint => 'Nom de la tâche';

  @override
  String get choreCreationZoneLabel => 'Zone';

  @override
  String get choreCreationZoneManageHint =>
      'Appuie longuement sur une zone pour la supprimer';

  @override
  String get choreCreationRemoveZoneTitle => 'Supprimer la zone ?';

  @override
  String choreCreationRemoveZoneBody(String zone) {
    return '$zone ne sera plus proposée lors de la création d’une tâche. Les tâches qui l’utilisent déjà la conservent.';
  }

  @override
  String get choreCreationMoreOptions => 'Plus d\'options';

  @override
  String get choreCreationAssignLabel => 'Qui';

  @override
  String get choreCreationAssignTakeTurns => 'À tour de rôle';

  @override
  String get choreCreationAssignLeastDone => 'Qui l\'a moins faite';

  @override
  String get choreCreationAssignAlphabetical => 'Alphabétique';

  @override
  String get choreCreationAssignRandom => 'Aléatoire';

  @override
  String get choreCreationAssignHintTurns =>
      'Passe à la personne suivante à chaque fois.';

  @override
  String get choreCreationAssignHintAlpha =>
      'Suit l\'ordre alphabétique des prénoms.';

  @override
  String get choreCreationAssignHintLeast =>
      'Va à la personne qui l\'a le moins faite.';

  @override
  String get choreCreationAssignHintRandom =>
      'Choisit quelqu\'un au hasard à chaque fois.';

  @override
  String get choreCreationLogWhenDone => 'Noter quand c\'est fait, sans cocher';

  @override
  String get choreCreationLogWhenDoneHelper =>
      'Enregistre la date sans la marquer comme terminée. Utile pour les tâches dont tu veux garder un historique.';

  @override
  String get choreCreationRollOver => 'Reporter si manquée';

  @override
  String get choreCreationRollOverHelper =>
      'Si personne ne s’en occupe, elle passe à la fois suivante au lieu d’attendre.';

  @override
  String get choreCreationNotesHint =>
      'Notes (facultatif) : étapes, rappels, tout ce qui est utile';

  @override
  String get choreCreationChoreAdded => 'Tâche ajoutée';

  @override
  String get choreCreationJoinFirst => 'Crée ou rejoins d\'abord un foyer.';

  @override
  String get choreDayMon => 'Lun';

  @override
  String get choreDayTue => 'Mar';

  @override
  String get choreDayWed => 'Mer';

  @override
  String get choreDayThu => 'Jeu';

  @override
  String get choreDayFri => 'Ven';

  @override
  String get choreDaySat => 'Sam';

  @override
  String get choreDaySun => 'Dim';

  @override
  String get choreDetailSubtasks => 'Sous-tâches';

  @override
  String get choreDetailNewSubtask => 'Nouvelle sous-tâche';

  @override
  String get choreDetailSupplies => 'Fournitures';

  @override
  String get choreDetailMarkDone => 'Marquer comme faite';

  @override
  String get choreDetailUndoLast => 'Annuler le dernier tour';

  @override
  String get choreDetailDeleteTitleDialog => 'Supprimer la tâche';

  @override
  String get choreDetailDeleteBody =>
      'Cela supprimera définitivement cette tâche et son historique.';

  @override
  String get choreDetailDeleteSubtask => 'Supprimer la sous-tâche';

  @override
  String get choreDetailSubtaskMarkNotDone =>
      'Marquer la sous-tâche comme non faite';

  @override
  String get choreDetailSubtaskMarkDone => 'Marquer la sous-tâche comme faite';

  @override
  String get recipeAppBarTitle => 'Cuisine';

  @override
  String get recipeSearchHint => 'Recette, étiquette, ingrédient';

  @override
  String get recipeSortLabel => 'Trier les recettes';

  @override
  String get recipeSortNewest => 'Plus récentes';

  @override
  String get recipeSortOldest => 'Plus anciennes';

  @override
  String get recipeSortAZ => 'A-Z';

  @override
  String get recipeSortMostCooked => 'Les plus cuisinées';

  @override
  String get recipeFavourite => 'Favorite';

  @override
  String recipeCookedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cuisiné $count fois',
      one: 'Cuisiné une fois',
    );
    return '$_temp0';
  }

  @override
  String recipeCookedLast(String when) {
    return 'la dernière fois $when';
  }

  @override
  String recipeCookedDaysAgo(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'il y a $days jours',
      one: 'hier',
      zero: 'aujourd’hui',
    );
    return '$_temp0';
  }

  @override
  String recipeCookedWeeksAgo(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'il y a $weeks semaines',
      one: 'il y a une semaine',
    );
    return '$_temp0';
  }

  @override
  String recipeCookedMonthsAgo(int months) {
    String _temp0 = intl.Intl.pluralLogic(
      months,
      locale: localeName,
      other: 'il y a $months mois',
      one: 'il y a un mois',
    );
    return '$_temp0';
  }

  @override
  String get recipeAddRecipe => 'Ajouter une recette';

  @override
  String get recipeFailedLoad => 'Ta cuisine n\'a pas pu être chargée';

  @override
  String get recipeFailedMore =>
      'Le reste de tes recettes n\'a pas pu être chargé';

  @override
  String get recipeBuildKitchen => 'Remplis ta cuisine';

  @override
  String get recipeBuildKitchenDesc =>
      'Importe des recettes, range-les en livres de recettes, planifie les repas et transforme la semaine en liste de courses.';

  @override
  String get recipeNoMatchTitle => 'Aucune recette ne correspond';

  @override
  String get recipeNoMatchDesc =>
      'Essaie une autre recherche ou un autre filtre.';

  @override
  String get recipeShowAllRecipes => 'Afficher toutes les recettes';

  @override
  String recipeCountLabel(num visible, num total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total recettes',
      one: '$total recette',
    );
    return '$visible sur $_temp0';
  }

  @override
  String get recipeFilterAll => 'Toutes';

  @override
  String get recipeFilterShared => 'Partagées';

  @override
  String get recipeFilterPrivate => 'Privées';

  @override
  String recipeImageSemantics(String title) {
    return 'Image de $title';
  }

  @override
  String recipeMinLabel(num minutes) {
    return '$minutes min';
  }

  @override
  String recipeServesLabel(num servings) {
    return 'Pour $servings pers.';
  }

  @override
  String get recipeAddToList => 'Ajouter à la liste';

  @override
  String get recipeAddOnlyMissing => 'Ajouter seulement ce qui manque';

  @override
  String recipeAddMissingAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count articles manquants ajoutés',
      one: '$count article manquant ajouté',
      zero: 'Rien ne manque, tout est là',
    );
    return '$_temp0';
  }

  @override
  String get cookbooksTitle => 'Livres de recettes';

  @override
  String get cookbooksEmptyTitle => 'Pas encore de livre de recettes';

  @override
  String get cookbooksEmptyDesc =>
      'Regroupe tes recettes dans des livres de recettes pour les retrouver plus vite.';

  @override
  String get cookbooksAdd => 'Nouveau livre de recettes';

  @override
  String get cookbooksSheetTitle => 'Nouveau livre de recettes';

  @override
  String get cookbooksFieldName => 'Nom';

  @override
  String get cookbooksValidationName => 'Saisis un nom de livre de recettes';

  @override
  String get cookbooksCouldNotCreate =>
      'Impossible de créer le livre de recettes';

  @override
  String get cookbooksCouldNotRename =>
      'Impossible de renommer le livre de recettes';

  @override
  String get cookbooksCouldNotDelete =>
      'Impossible de supprimer le livre de recettes';

  @override
  String get cookbooksDeleteTitle => 'Supprimer le livre de recettes ?';

  @override
  String get cookbooksDeleteBody =>
      'Cela supprime le livre de recettes. Tes recettes restent dans ta cuisine.';

  @override
  String cookbooksRecipeCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recettes',
      one: '$count recette',
      zero: 'Aucune recette',
    );
    return '$_temp0';
  }

  @override
  String get cookbooksNoHouseholdDesc =>
      'Rejoins ou crée un foyer pour créer des livres de recettes.';

  @override
  String get cookbookDetailEmptyTitle => 'Aucune recette ici pour l\'instant';

  @override
  String get cookbookDetailEmptyDesc =>
      'Ajoute des recettes à ce livre de recettes pour les voir ici.';

  @override
  String get cookbookDetailAddRecipes => 'Ajouter des recettes';

  @override
  String get cookbookAddRecipesSheetTitle => 'Ajouter des recettes';

  @override
  String get cookbookRemoveRecipe => 'Retirer du livre de recettes';

  @override
  String get cookbookRecipeRemoved => 'Retirée du livre de recettes';

  @override
  String cookbookRecipesAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recettes ajoutées',
      one: '$count recette ajoutée',
    );
    return '$_temp0';
  }

  @override
  String recipeRatingLabel(String rating, num count) {
    return '$rating ($count)';
  }

  @override
  String get recipeCreationTitle => 'Nouvelle recette';

  @override
  String get recipeCreationStartHeadline => 'Commence ta recette';

  @override
  String get recipeCreationMoreDetails => 'Plus de détails';

  @override
  String get recipeCreationImportURL => 'Coller un lien ou une recette';

  @override
  String get recipeCreationImportURLDesc =>
      'Colle un lien, la légende d’une vidéo ou une recette qu’on t’a envoyée';

  @override
  String get recipeCreationTypeItIn => 'Saisir à la main';

  @override
  String get recipeCreationTypeItInDesc =>
      'Commence avec un titre et ajoute les ingrédients plus tard';

  @override
  String get recipeCreationFromPhoto => 'Lire une photo';

  @override
  String get recipeCreationFromPhotoDesc =>
      'Photographie une fiche ou une page de livre de cuisine. Le texte est lu sur cet appareil et n\'est envoyé nulle part';

  @override
  String get recipePhotoTitle => 'Photographier la recette';

  @override
  String get recipePhotoReading => 'Lecture de la recette…';

  @override
  String get recipePhotoNothingFound =>
      'Aucune recette trouvée sur la photo. Essaie de plus près, bien de face.';

  @override
  String recipePhotoRead(int ingredients, int steps) {
    String _temp0 = intl.Intl.pluralLogic(
      ingredients,
      locale: localeName,
      other: '$ingredients ingrédients',
      one: '$ingredients ingrédient',
    );
    String _temp1 = intl.Intl.pluralLogic(
      steps,
      locale: localeName,
      other: '$steps étapes',
      one: '$steps étape',
    );
    return '$_temp0 et $_temp1 lus. Vérifie-les avant d’enregistrer.';
  }

  @override
  String get receiptScanTitle => 'Photographier le ticket';

  @override
  String get receiptScanReading => 'Lecture du ticket…';

  @override
  String get receiptScanNoTotal =>
      'Aucun total trouvé sur le ticket. Saisis le montant toi-même.';

  @override
  String get receiptScanCheckTotal =>
      'Les lignes du ticket ne correspondent pas à son total. Vérifie le montant et les notes.';

  @override
  String get receiptRememberPurchases => 'Retenir les achats';

  @override
  String receiptRememberPurchasesDesc(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count articles habituels',
      one: '$count article habituel',
    );
    return 'Compter $_temp0 comme achetés, pour le réassort et les suggestions';
  }

  @override
  String receiptTickListItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count articles',
      one: '$count article',
    );
    return 'Cocher $_temp0 sur tes listes';
  }

  @override
  String get recipeCreationURLInput => 'Lien ou texte de la recette';

  @override
  String get recipeCreationURLHint =>
      'Colle un lien, la légende d’une vidéo ou une recette entière';

  @override
  String get recipeCreationFetching => 'Récupération…';

  @override
  String get recipeCreationFetchDetails => 'Récupérer les détails';

  @override
  String get recipeCreationChooseImage => 'Choisir une image';

  @override
  String recipeCreationSelectImage(num index) {
    return 'Sélectionner l\'image $index';
  }

  @override
  String get recipeCreationTitleInput => 'Titre de la recette';

  @override
  String get recipeCreationTitleHint => 'Crêpes du dimanche';

  @override
  String get recipeCreationDiscardTitle => 'Abandonner la recette ?';

  @override
  String get recipeCreationDiscardBody =>
      'Cette recette contient des modifications non enregistrées.';

  @override
  String get recipeCreationKeepEditing => 'Continuer à modifier';

  @override
  String get recipeCreationDiscard => 'Abandonner';

  @override
  String recipeListItemNote(String title) {
    return 'De la recette : $title';
  }

  @override
  String recipeCreationImportedCounts(int ingredients, int steps) {
    String _temp0 = intl.Intl.pluralLogic(
      ingredients,
      locale: localeName,
      other: '$ingredients ingrédients',
      one: '$ingredients ingrédient',
      zero: 'aucun ingrédient',
    );
    String _temp1 = intl.Intl.pluralLogic(
      steps,
      locale: localeName,
      other: '$steps étapes',
      one: '$steps étape',
      zero: 'aucune étape',
    );
    return 'Importé : $_temp0 et $_temp1';
  }

  @override
  String get recipeImportWhenOnline => 'Importer plus tard';

  @override
  String recipeImportQueued(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count liens enregistrés. Les recettes seront importées dès que tu seras en ligne.',
      one:
          'Lien enregistré. La recette sera importée dès que tu seras en ligne.',
    );
    return '$_temp0';
  }

  @override
  String recipeImportQueueImported(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recettes importées depuis des liens enregistrés.',
      one: '$count recette importée depuis un lien enregistré.',
    );
    return '$_temp0';
  }

  @override
  String recipeImportQueueSavedAsLinks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count pages n’ont pas pu être lues, elles sont enregistrées comme liens.',
      one: '$count page n’a pas pu être lue, elle est enregistrée comme lien.',
    );
    return '$_temp0';
  }

  @override
  String get recipeCreationCouldNotFetch =>
      'Impossible de récupérer les détails depuis ce lien.';

  @override
  String get recipeImportVideoNoRecipe =>
      'Cette vidéo n’a pas de recette écrite. Copie sa légende, puis colle-la ici.';

  @override
  String get recipeImportPasteCaption => 'Coller la légende';

  @override
  String get recipeImportCopyCaptionFirst =>
      'Rien à coller pour l’instant. Copie d’abord la légende de la vidéo.';

  @override
  String get recipeImportTextNoRecipe =>
      'Aucune recette trouvée dans ce texte.';

  @override
  String get recipeImportTextUnsupported =>
      'Ce serveur ne sait pas encore lire les recettes collées. Colle un lien ou saisis la recette.';

  @override
  String get recipeImportTextReadOnDevice =>
      'Ce serveur ne sait pas encore lire les recettes collées, l’app l’a donc lue. Vérifie ce qu’elle a trouvé.';

  @override
  String get recipeImportTextReadOffline =>
      'Tu es hors ligne, l’app l’a donc lue. Vérifie ce qu’elle a trouvé.';

  @override
  String recipeImportQueueVideos(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count vidéos n’ont pas de recette écrite, elles sont enregistrées avec leurs liens.',
      one:
          '$count vidéo n’a pas de recette écrite, elle est enregistrée avec son lien.',
    );
    return '$_temp0';
  }

  @override
  String get recipeCreationCreated => 'Recette créée';

  @override
  String get recipeCreationCouldNotCreate => 'Impossible de créer la recette.';

  @override
  String get recipeCreationImportedTitle => 'Recette importée';

  @override
  String recipeCreationFromHost(String host) {
    return 'Recette de $host';
  }

  @override
  String get recipeCreationNotesInput => 'Notes';

  @override
  String get recipeCreationNotesHint => 'Ce qui rend cette recette mémorable';

  @override
  String get recipeCreationPrepLabel => 'Préparation (min)';

  @override
  String get recipeCreationCookLabel => 'Cuisson (min)';

  @override
  String get recipeCreationServingsLabel => 'Portions';

  @override
  String get recipeCreationTagsInput => 'Étiquettes';

  @override
  String get recipeCreationTagsHint => 'rapide, végétarien';

  @override
  String get recipeCreationSaveForHousehold => 'Enregistrer pour le foyer';

  @override
  String get recipeCreationSaveForHouseholdPrivate =>
      'Garde-la privée pour l\'instant. Tu pourras la partager plus tard.';

  @override
  String get recipeCreationIngredients => 'Ingrédients';

  @override
  String get recipeCreationIngredientsHelper =>
      'Ajoute un ingrédient par ligne.';

  @override
  String get recipeCreationAddIngredient => 'Ajouter un ingrédient';

  @override
  String get recipeCreationIngredientHint => '200 g de farine';

  @override
  String get recipeCreationSteps => 'Étapes';

  @override
  String get recipeCreationStepsHelper =>
      'Garde chaque étape assez courte pour la suivre en cuisinant.';

  @override
  String get recipeCreationAddStep => 'Ajouter une étape';

  @override
  String get recipeCreationStepHint => 'Mélanger la pâte';

  @override
  String get recipeCreationNutritionInput => 'Nutrition';

  @override
  String get recipeCreationNutritionHint =>
      '520 kcal, 24 g de protéines, riche en fibres';

  @override
  String get recipeCreationCreating => 'Création…';

  @override
  String get recipeCreationCreateRecipe => 'Créer la recette';

  @override
  String get recipeDetailEdit => 'Modifier';

  @override
  String get recipeEditTitle => 'Modifier la recette';

  @override
  String get recipeEditSaved => 'Recette enregistrée';

  @override
  String get recipeEditCouldNotSave => 'Impossible d\'enregistrer la recette.';

  @override
  String get recipeEditContentNeedsServerUpdate =>
      'Les ingrédients et les étapes pourront être modifiés une fois ce serveur mis à jour.';

  @override
  String recipeCreationRemoveIngredient(int index) {
    return 'Retirer l\'ingrédient $index';
  }

  @override
  String recipeCreationRemoveStep(int index) {
    return 'Retirer l\'étape $index';
  }

  @override
  String get recipeDetailTitle => 'Recette';

  @override
  String get recipeDetailDeleteTooltip => 'Supprimer la recette';

  @override
  String get recipeDetailAddToList => 'Ajouter à la liste';

  @override
  String get recipeDetailCook => 'Cuisson';

  @override
  String get recipeDetailGone => 'Cette recette n’existe plus';

  @override
  String get recipeDetailGoneDesc =>
      'Elle a été supprimée ou n’est pas partagée avec toi.';

  @override
  String get pageNotFoundTitle => 'Cette page n’existe pas';

  @override
  String get pageNotFoundDesc => 'Le lien est peut-être ancien ou mal écrit.';

  @override
  String get recipeDetailCouldNotLoad =>
      'Cette recette n\'a pas pu être chargée';

  @override
  String get recipeDetailDeleteTitle => 'Supprimer la recette';

  @override
  String get recipeDetailDeleteBody =>
      'Cela supprimera définitivement cette recette. Cette action est irréversible.';

  @override
  String get recipeDetailSharedLabel => 'Partagée';

  @override
  String get recipeDetailPrivateLabel => 'Seulement toi';

  @override
  String recipeDetailBy(String author) {
    return 'Par $author';
  }

  @override
  String get recipeDetailTotal => 'Total';

  @override
  String get recipeDetailPrep => 'Préparation';

  @override
  String get recipeDetailServings => 'Portions';

  @override
  String get recipeDetailUpdated => 'Mise à jour';

  @override
  String get recipeDetailNutrition => 'Nutrition';

  @override
  String get recipeNutritionPerServing => 'Nutrition par portion';

  @override
  String recipeNutritionPerServingSize(String size) {
    return 'Nutrition par portion ($size)';
  }

  @override
  String recipeNutritionPer(String size) {
    return 'Nutrition pour $size';
  }

  @override
  String recipeNutritionProtein(String amount) {
    return '$amount de protéines';
  }

  @override
  String recipeNutritionCarbs(String amount) {
    return '$amount de glucides';
  }

  @override
  String recipeNutritionFat(String amount) {
    return '$amount de lipides';
  }

  @override
  String recipeNutritionSaturated(String amount) {
    return '$amount d’acides gras saturés';
  }

  @override
  String recipeNutritionSugar(String amount) {
    return '$amount de sucres';
  }

  @override
  String recipeNutritionFiber(String amount) {
    return '$amount de fibres';
  }

  @override
  String recipeNutritionSodium(String amount) {
    return '$amount de sodium';
  }

  @override
  String recipeNutritionCholesterol(String amount) {
    return '$amount de cholestérol';
  }

  @override
  String get recipeDetailEquipment => 'Équipement';

  @override
  String get recipeDetailIngredients => 'Ingrédients';

  @override
  String get recipeDetailSteps => 'Étapes';

  @override
  String get recipeDetailWatchVideo => 'Voir la vidéo';

  @override
  String get recipeDetailWatchVideoSemantics => 'Voir la vidéo de la recette';

  @override
  String get recipeDetailViewOriginal => 'Voir la recette originale';

  @override
  String get recipeDetailViewOriginalSemantics =>
      'Voir la recette originale dans le navigateur';

  @override
  String get cookModeCouldNotLoad => 'Cette recette n\'a pas pu être chargée';

  @override
  String get cookModeClose => 'Fermer';

  @override
  String get cookModeDecreaseServings => 'Diminuer les portions';

  @override
  String get cookModeIncreaseServings => 'Augmenter les portions';

  @override
  String get cookModeStartCooking => 'Commencer à cuisiner';

  @override
  String get cookModeGathered => 'prêt';

  @override
  String get cookModeNotGathered => 'pas encore prêt';

  @override
  String cookModeStepOf(num step, num total) {
    return 'Étape $step sur $total';
  }

  @override
  String get cookModeExitTooltip => 'Quitter le mode cuisine';

  @override
  String get cookModeLeaveTitle => 'Arrêter de cuisiner ?';

  @override
  String get cookModeLeaveBody => 'Tes minuteurs en cours seront arrêtés.';

  @override
  String get cookModeLeaveConfirm => 'Arrêter';

  @override
  String get cookModeKeepCooking => 'Continuer';

  @override
  String get cookModeTimerDone => 'Minuteur terminé';

  @override
  String get cookModeDoneArrow => 'Étape suivante';

  @override
  String get cookModeFinish => 'Terminer';

  @override
  String cookModeStepLabel(num number) {
    return 'Étape $number';
  }

  @override
  String cookModeStepDone(num number) {
    return 'Étape $number terminée. Appuie pour revoir';
  }

  @override
  String cookModeCurrentStep(num number) {
    return 'Étape $number, en cours';
  }

  @override
  String cookModeStepJump(num number, String description) {
    return 'Étape $number : $description. Appuie pour aller à cette étape';
  }

  @override
  String cookModeBackToStep(num step) {
    return 'Retour à l\'étape $step';
  }

  @override
  String get cookModeShowIngredients => 'Afficher les ingrédients';

  @override
  String get cookModeIngredients => 'Ingrédients';

  @override
  String get cookModeFinished => 'Terminé. Bon appétit.';

  @override
  String get cookModeRecordedCooked => 'Noté comme cuisiné';

  @override
  String get cookModeCouldNotRecord =>
      'Impossible de noter que vous avez cuisiné.';

  @override
  String get cookModeFinishCooking => 'Terminer la cuisson';

  @override
  String get cookModeAdvanceStep => 'Fait, passer à l\'étape suivante';

  @override
  String get expenseAppBarTitle => 'Argent';

  @override
  String get expenseScanReceiptTooltip => 'Scanner un ticket';

  @override
  String get expenseAddExpense => 'Ajouter une dépense';

  @override
  String get expenseSettleUp => 'Régler';

  @override
  String get expenseYouAreOwed => 'On te doit';

  @override
  String get expenseYouOwe => 'Tu dois';

  @override
  String get expenseAllSquare => 'Tout est réglé';

  @override
  String expenseSuggestedPayments(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count paiements suggérés',
      one: '$count paiement suggéré',
    );
    return '$_temp0 pour tout régler';
  }

  @override
  String expenseOpenBalances(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count soldes à régler',
      one: '$count solde à régler',
    );
    return '$_temp0 dans le foyer';
  }

  @override
  String get expenseBalanceUncountedTitle => 'Ton solde';

  @override
  String get expenseBalanceUncounted =>
      'Tes derniers changements compteront une fois synchronisés';

  @override
  String get expenseNoOneOwes =>
      'Personne ne doit rien à personne pour le moment';

  @override
  String get expenseTabTimeline => 'Chronologie';

  @override
  String get expenseTabSettlements => 'Règlements';

  @override
  String get expenseToday => 'Aujourd\'hui';

  @override
  String get expenseYesterday => 'Hier';

  @override
  String get expenseNoExpensesTitle => 'Pas encore de dépenses';

  @override
  String get expenseNoExpensesDesc =>
      'Suis les dépenses partagées avec ton foyer.';

  @override
  String get expenseAddFirstExpense => 'Ajouter une première dépense';

  @override
  String get expenseLoadError =>
      'Impossible de charger les dépenses. Vérifie ta connexion.';

  @override
  String get expenseLoadMoreError => 'Impossible de charger plus de dépenses.';

  @override
  String expensePaidBy(String payer) {
    return 'Payé par $payer';
  }

  @override
  String expenseConvertedAmount(String amount) {
    return '≈ $amount';
  }

  @override
  String get expenseDeleteTitle => 'Supprimer la dépense';

  @override
  String get expenseDeleteBody =>
      'Cela supprimera définitivement cette dépense et tous les tickets joints. Cette action est irréversible.';

  @override
  String get expenseSettlementRecorded =>
      'Règlement enregistré, en attente de confirmation';

  @override
  String get expenseSettlementFailed =>
      'Impossible d\'enregistrer le règlement.';

  @override
  String get expenseSettlementNeedsYou => 'À toi de confirmer';

  @override
  String get expenseSettlementWaiting => 'En attente de confirmation';

  @override
  String get expenseSettlementHistory => 'Règlements récents';

  @override
  String expenseSettlementRow(String from, String to) {
    return '$from a payé $to';
  }

  @override
  String get expenseSettlementConfirmAction => 'Confirmer';

  @override
  String get expenseSettlementDeclineAction => 'Refuser';

  @override
  String get expenseSettlementCancelAction => 'Annuler la demande';

  @override
  String get expenseSettlementStatusConfirmed => 'Confirmé';

  @override
  String get expenseSettlementStatusDeclined => 'Refusé';

  @override
  String get expenseSettlementResponseFailed =>
      'Impossible de mettre à jour le règlement.';

  @override
  String get expenseSettlementCancelFailed =>
      'Impossible d\'annuler le règlement.';

  @override
  String get expenseSuggestedPaymentsTitle => 'Paiements suggérés';

  @override
  String get expenseSuggestedPaymentsDesc =>
      'Le moins de paiements possible pour tout régler. Enregistre chacun une fois payé.';

  @override
  String get expenseAllSettled => 'Tout est réglé';

  @override
  String get expenseNoOneOwesRight =>
      'Personne ne doit rien à personne pour le moment.';

  @override
  String get expenseRecordHelper =>
      'Enregistre ce règlement une fois le paiement fait.';

  @override
  String get expenseRecordSettlement => 'Enregistrer le règlement';

  @override
  String get expenseBalances => 'Soldes';

  @override
  String expenseBalancesOpen(num count) {
    return '$count à régler';
  }

  @override
  String get expenseNoBalances =>
      'Pas encore de soldes. Ajoute une dépense partagée pour commencer les comptes.';

  @override
  String get expenseIsOwed => 'doit recevoir';

  @override
  String get expenseOwes => 'doit';

  @override
  String get expenseSettled => 'réglé';

  @override
  String get recurringAppBarTitle => 'Dépenses récurrentes';

  @override
  String get recurringAddRecurring => 'Ajouter une dépense récurrente';

  @override
  String get recurringAddRecurringTooltip => 'Ajouter une dépense récurrente';

  @override
  String get recurringNoRecurringTitle => 'Pas de dépenses récurrentes';

  @override
  String get recurringNoRecurringDesc =>
      'Loyer, abonnements, facture internet : ajoute-les une fois, ils apparaissent dans la chronologie à chaque échéance.';

  @override
  String get recurringPauseTooltip => 'Mettre en pause';

  @override
  String get recurringResumeTooltip => 'Reprendre';

  @override
  String get recurringDeleteTooltip => 'Supprimer';

  @override
  String recurringNextDate(String date) {
    return 'Prochaine : $date';
  }

  @override
  String get recurringDeleteTitle => 'Supprimer la dépense récurrente';

  @override
  String get recurringDeleteBody =>
      'Cela empêchera la création de futures dépenses.';

  @override
  String get recurringFrequencyDaily => 'Quotidienne';

  @override
  String get recurringFrequencyWeekly => 'Hebdomadaire';

  @override
  String get recurringFrequencyBiweekly => 'Toutes les 2 semaines';

  @override
  String get recurringFrequencyMonthly => 'Mensuelle';

  @override
  String get recurringFrequencyQuarterly => 'Trimestrielle';

  @override
  String get recurringFrequencyYearly => 'Annuelle';

  @override
  String get recurringNoHouseholdDesc =>
      'Rejoins ou crée un foyer pour gérer les dépenses récurrentes';

  @override
  String get listAppBarTitle => 'Listes';

  @override
  String get listShoppingTripTooltip => 'Courses';

  @override
  String get listSearchLabel => 'Rechercher dans les listes';

  @override
  String get listSearchHint => 'Nom, ex. courses';

  @override
  String get listScanTooltip => 'Scanner un ticket ou une liste';

  @override
  String get listSortLabel => 'Trier';

  @override
  String get listSortNewest => 'Plus récentes';

  @override
  String get listSortOldest => 'Plus anciennes';

  @override
  String get listSortAZ => 'A–Z';

  @override
  String get listSortMostItems => 'Plus d\'éléments';

  @override
  String get listSortGridView => 'Vue grille';

  @override
  String get listNewList => 'Nouvelle liste';

  @override
  String get listFilterAll => 'Toutes';

  @override
  String get listFilterShopping => 'Courses';

  @override
  String get listFilterTodo => 'À faire';

  @override
  String get listFilterCustom => 'Personnalisées';

  @override
  String get listEmptyShopping => 'Pas de listes de courses';

  @override
  String get listEmptyTodo => 'Pas de listes de choses à faire';

  @override
  String get listEmptyCustom => 'Pas de listes personnalisées';

  @override
  String get listEmptyAll => 'Pas encore de listes';

  @override
  String get listEmptyShoppingDesc =>
      'Idéal pour les courses, la préparation des repas, les achats du week-end.';

  @override
  String get listEmptyTodoDesc => 'Tâches, corvées, tout ce qui se coche.';

  @override
  String get listEmptyCustomDesc => 'Forme libre : ta liste, tes règles.';

  @override
  String get listEmptyAllDesc =>
      'Un seul endroit pour les courses et les choses à faire, où toute la maison peut ajouter et cocher.';

  @override
  String get listCreateShopping => 'Créer une liste de courses';

  @override
  String get listCreateTodo => 'Créer une liste de choses à faire';

  @override
  String get listCreateCustom => 'Créer une liste personnalisée';

  @override
  String get listCreateFirst => 'Créer ta première liste';

  @override
  String get listStartShopping => 'Commencer une liste de courses';

  @override
  String get listNewShoppingName => 'Liste de courses';

  @override
  String listNoMatch(String query) {
    return 'Aucune liste ne correspond à « $query »';
  }

  @override
  String get listSearchDesc =>
      'La recherche porte sur les noms et les éléments des listes.';

  @override
  String get listRenameTitle => 'Renommer la liste';

  @override
  String get listCouldNotRename => 'Impossible de renommer la liste.';

  @override
  String get listDeleteTitle => 'Supprimer la liste';

  @override
  String get listDeleteBody =>
      'Cela supprimera définitivement cette liste et tous ses éléments.';

  @override
  String get listCouldNotDelete => 'Impossible de supprimer la liste.';

  @override
  String get listQuickAddItemTooltip => 'Ajout rapide';

  @override
  String listQuickAddItemSemantics(String name) {
    return 'Ajout rapide à $name';
  }

  @override
  String get listOptionsTooltip => 'Options de la liste';

  @override
  String listSharedWith(String name) {
    return 'Partagé avec $name';
  }

  @override
  String listDetailEditName(String name) {
    return 'Modifier le nom de la liste, $name';
  }

  @override
  String get listDetailAllCheckedOff => 'Tout est fait';

  @override
  String get listDetailClearChecked => 'Retirer les cochés';

  @override
  String get listDetailCheckedOff => 'Cochés';

  @override
  String get listDetailGone => 'Cette liste n’existe plus';

  @override
  String get listDetailGoneDesc =>
      'Elle a été supprimée ou n’est pas partagée avec toi.';

  @override
  String get listDetailCouldNotLoad => 'Cette liste n\'a pas pu être chargée';

  @override
  String get listDetailCouldNotUpdate =>
      'Impossible de mettre à jour. Réessaie.';

  @override
  String get listDetailCouldNotAddItem =>
      'Impossible d\'ajouter l\'élément. Réessaie.';

  @override
  String get listDetailCouldNotClear =>
      'Impossible d\'effacer les éléments. Réessaie.';

  @override
  String get listDetailCouldNotReorder =>
      'Impossible de réorganiser les éléments. Réessaie.';

  @override
  String listDetailItemsAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count éléments ajoutés à la liste',
      one: '$count élément ajouté à la liste',
    );
    return '$_temp0';
  }

  @override
  String get listDetailCouldNotStartScan =>
      'Impossible de lancer le scan. Réessaie.';

  @override
  String get listDetailPriceInput => 'Prix';

  @override
  String get listDetailPriceHint => '0,00';

  @override
  String get listDetailCouldNotSetPrice => 'Impossible de définir le prix.';

  @override
  String get listDetailClearTitle => 'Vider la liste';

  @override
  String listDetailClearBody(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'les $count éléments',
      one: 'l\'élément',
    );
    return 'Cela supprimera $_temp0. Tu peux l\'annuler avec la flèche d\'annulation tant que tu ne quittes pas la liste.';
  }

  @override
  String get listDetailClearConfirm => 'Vider la liste';

  @override
  String get listDetailArchiveTitle => 'Archiver la liste';

  @override
  String get listDetailArchiveBody =>
      'Cette liste ne sera plus visible dans ton foyer.';

  @override
  String get listDetailFailedArchive => 'Impossible d\'archiver la liste.';

  @override
  String get listDetailDeleteTitle => 'Supprimer la liste';

  @override
  String get listDetailDeleteBody =>
      'Cela supprimera définitivement cette liste et tous ses éléments. Cette action est irréversible.';

  @override
  String get listDetailCouldNotDelete => 'Impossible de supprimer la liste.';

  @override
  String get listDetailExpenseGenerated => 'Dépense créée';

  @override
  String listDetailExpenseAlreadyRecorded(String description) {
    return 'Déjà enregistrée : $description';
  }

  @override
  String listDetailExpenseGeneratedNewOnly(String amount) {
    return '$amount ajoutés : le reste est déjà dans une dépense';
  }

  @override
  String get listDetailCouldNotLoadCostSummary =>
      'Impossible de charger le récapitulatif des coûts.';

  @override
  String get listDetailCouldNotAddPhoto => 'Impossible d\'ajouter la photo.';

  @override
  String get listDetailCouldNotRemovePhoto => 'Impossible de retirer la photo.';

  @override
  String get listDetailListImage => 'Image de la liste';

  @override
  String get listDetailCheckAll => 'Tout cocher';

  @override
  String get listDetailCostSummary => 'Récapitulatif des coûts';

  @override
  String get calendarAppBarTitle => 'Calendrier';

  @override
  String get calendarViewWeek => 'Semaine';

  @override
  String get calendarViewMonth => 'Mois';

  @override
  String get calendarViewAgenda => 'Agenda';

  @override
  String get calendarWeekView => 'Vue semaine';

  @override
  String get calendarMonthView => 'Vue mois';

  @override
  String get calendarAgendaView => 'Vue agenda';

  @override
  String get calendarPreviousWeek => 'Semaine précédente';

  @override
  String get calendarNextWeek => 'Semaine suivante';

  @override
  String get calendarPreviousMonth => 'Mois précédent';

  @override
  String get calendarNextMonth => 'Mois suivant';

  @override
  String get calendarMonthJanuary => 'Janvier';

  @override
  String get calendarMonthFebruary => 'Février';

  @override
  String get calendarMonthMarch => 'Mars';

  @override
  String get calendarMonthApril => 'Avril';

  @override
  String get calendarMonthMay => 'Mai';

  @override
  String get calendarMonthJune => 'Juin';

  @override
  String get calendarMonthJuly => 'Juillet';

  @override
  String get calendarMonthAugust => 'Août';

  @override
  String get calendarMonthSeptember => 'Septembre';

  @override
  String get calendarMonthOctober => 'Octobre';

  @override
  String get calendarMonthNovember => 'Novembre';

  @override
  String get calendarMonthDecember => 'Décembre';

  @override
  String get calendarShortMon => 'Lun';

  @override
  String get calendarShortTue => 'Mar';

  @override
  String get calendarShortWed => 'Mer';

  @override
  String get calendarShortThu => 'Jeu';

  @override
  String get calendarShortFri => 'Ven';

  @override
  String get calendarShortSat => 'Sam';

  @override
  String get calendarShortSun => 'Dim';

  @override
  String get calendarToday => 'Aujourd\'hui';

  @override
  String calendarDayLabel(num day) {
    return 'Jour $day';
  }

  @override
  String calendarDayEvents(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count événements',
      one: '$count événement',
    );
    return '$_temp0';
  }

  @override
  String get calendarDayMenuHint => 'Ouvre les options du jour';

  @override
  String get calendarNothingPlanned => 'Rien de prévu';

  @override
  String get calendarNothingAhead => 'Rien à venir';

  @override
  String get calendarNothingAheadDesc =>
      'Les tâches, repas prévus et dépenses récurrentes à venir apparaîtront ici.';

  @override
  String get calendarAddChore => 'Ajouter une tâche';

  @override
  String get calendarAddExpense => 'Ajouter une dépense';

  @override
  String get calendarViewInWeek => 'Voir dans la semaine';

  @override
  String get calendarEventMeal => 'Repas';

  @override
  String get mealPlanSuggested => 'Suggestions';

  @override
  String get mealPlanAllRecipes => 'Toutes les recettes';

  @override
  String mealSuggestionUsuallyEvery(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'D\'habitude toutes les $weeks semaines',
      one: 'D\'habitude chaque semaine',
    );
    return '$_temp0';
  }

  @override
  String mealSuggestionNotHadInWeeks(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'Pas mangé depuis $weeks semaines',
      one: 'Pas mangé depuis une semaine',
    );
    return '$_temp0';
  }

  @override
  String get mealSuggestionNew => 'Nouvelle, jamais planifiée';

  @override
  String mealSuggestionFavourite(int count) {
    return 'Un classique, planifié $count fois';
  }

  @override
  String mealSuggestionFavouriteCooked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Un classique, cuisiné $count fois',
      one: 'Un classique, cuisiné une fois',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanFillDinners => 'Remplir les dîners libres';

  @override
  String mealPlanHomeCount(int home, int total) {
    return '$home sur $total à la maison';
  }

  @override
  String mealPlanHomeAway(num count, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$names ne sont pas là',
      one: '$names n\'est pas là',
    );
    return '$_temp0';
  }

  @override
  String mealPlanHomeNamesPair(String first, String second) {
    return '$first et $second';
  }

  @override
  String mealPlanOnlyHome(String name) {
    return 'Il n\'y a que $name à la maison';
  }

  @override
  String get mealPlanNobodyHome => 'Personne à la maison';

  @override
  String mealPlanMakeServings(int count) {
    return 'Passer à $count';
  }

  @override
  String mealPlanMakeServingsHint(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Prévoir pour les $count personnes à la maison',
      one: 'Prévoir pour la personne à la maison',
    );
    return '$_temp0';
  }

  @override
  String mealPlanFilledDinners(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dîners planifiés',
      one: '1 dîner planifié',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanNothingToFill =>
      'Plus aucune recette à proposer cette semaine';

  @override
  String get mealEntryLeftovers => 'Restes';

  @override
  String mealEntryLeftoversOf(String title) {
    return 'Restes : $title';
  }

  @override
  String get mealEntryEatingOut => 'Repas à l\'extérieur';

  @override
  String mealEntryCookedOn(String day) {
    return 'Cuisiné $day';
  }

  @override
  String get mealPlanChangeMeal => 'Changer le repas';

  @override
  String get mealPlanAddNote => 'Ajouter une note';

  @override
  String get mealPlanEditNote => 'Modifier la note';

  @override
  String get mealPlanNoteHint =>
      'Par exemple « chez Mira » ou « soirée pizza »';

  @override
  String get mealPlanEntriesUnsupported =>
      'Ce serveur ne peut pas encore enregistrer les restes ni les repas à l\'extérieur. Cela reste sur cet appareil jusqu\'à la mise à jour du serveur.';

  @override
  String get calendarPlanMeal => 'Planifier un repas';

  @override
  String get calendarEventChore => 'Tâche';

  @override
  String get calendarEventRecurring => 'Dépense récurrente';

  @override
  String get calendarEventExpense => 'Dépense';

  @override
  String get calendarEventListReminder => 'Rappel de liste';

  @override
  String get calendarEventReminder => 'Rappel';

  @override
  String calendarServingsPpl(num servings) {
    String _temp0 = intl.Intl.pluralLogic(
      servings,
      locale: localeName,
      other: '$servings portions',
      one: '$servings portion',
    );
    return '$_temp0';
  }

  @override
  String get calendarNoHouseholdDesc =>
      'Rejoins ou crée un foyer pour voir le calendrier';

  @override
  String get calendarCreateHousehold => 'Créer un foyer';

  @override
  String calendarWeekHeader(String weekStart, String weekEnd) {
    return '$weekStart – $weekEnd';
  }

  @override
  String calendarMonthHeader(String month, num year) {
    return '$month $year';
  }

  @override
  String get mealPlanAppBarTitle => 'Menu de la semaine';

  @override
  String get mealPlanPreviousWeek => 'Semaine précédente';

  @override
  String get mealPlanNextWeek => 'Semaine suivante';

  @override
  String get mealPlanBreakfast => 'Petit-déjeuner';

  @override
  String get mealPlanLunch => 'Déjeuner';

  @override
  String get mealPlanDinner => 'Dîner';

  @override
  String get mealPlanAddMeal => 'Ajouter un repas';

  @override
  String get mealPlanRecipeFallback => 'Recette';

  @override
  String mealPlanServings(num servings) {
    String _temp0 = intl.Intl.pluralLogic(
      servings,
      locale: localeName,
      other: '$servings portions',
      one: '$servings portion',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanCooked => 'Cuisiné';

  @override
  String get mealPlanMarkCooked => 'Marquer comme cuisiné';

  @override
  String get mealPlanUnmarkCooked => 'Marquer comme non cuisiné';

  @override
  String mealPlanShoppingListCreated(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Liste de courses créée avec $count articles',
      one: 'Liste de courses créée avec $count article',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanCouldNotAdd => 'Impossible d\'ajouter le repas.';

  @override
  String get mealPlanCouldNotRemove => 'Impossible de retirer le repas.';

  @override
  String mealPlanRemovedSnackbar(String title) {
    return 'Retiré : $title';
  }

  @override
  String get mealPlanCouldNotUpdate => 'Impossible de modifier le repas.';

  @override
  String get mealPlanPickRecipe => 'Choisir une recette';

  @override
  String get mealPlanCouldNotLoadRecipes =>
      'Impossible de charger les recettes';

  @override
  String get mealPlanNoRecipes => 'Pas encore de recettes';

  @override
  String get mealPlanAddRecipesDesc =>
      'Ajoute des recettes pour planifier les repas';

  @override
  String get mealPlanSearchRecipes => 'Rechercher des recettes…';

  @override
  String mealPlanNoMatch(String query) {
    return 'Aucune recette ne correspond à « $query »';
  }

  @override
  String get mealPlanServingsSheet => 'Portions';

  @override
  String get mealPlanFewerServings => 'Moins de portions';

  @override
  String get mealPlanMoreServings => 'Plus de portions';

  @override
  String get accountAppBarTitle => 'Moi';

  @override
  String get accountFailedLoadProfile =>
      'Impossible de charger le profil. Réessaie.';

  @override
  String get accountFailedSaveName => 'Impossible d\'enregistrer le nom';

  @override
  String get accountEditYourName => 'Modifier ton nom';

  @override
  String get accountChangePassword => 'Changer le mot de passe';

  @override
  String get accountFillPasswordFields =>
      'Remplis tous les champs du mot de passe.';

  @override
  String get accountPasswordMinLength =>
      'Le nouveau mot de passe doit contenir au moins 10 caractères.';

  @override
  String get accountPasswordsMismatch =>
      'Les nouveaux mots de passe ne correspondent pas.';

  @override
  String get accountPasswordChanged => 'Mot de passe modifié';

  @override
  String get accountCurrentPassword => 'Mot de passe actuel';

  @override
  String get accountNewPassword => 'Nouveau mot de passe';

  @override
  String get accountConfirmPassword => 'Confirmer le nouveau mot de passe';

  @override
  String get accountChangePasswordButton => 'Changer le mot de passe';

  @override
  String get accountTermsTitle => 'Conditions d\'utilisation';

  @override
  String get accountTermsBody =>
      'mitlist est fourni par tropicalthink selon les Conditions d\'utilisation publiées sur mitlist.me/terms. Les foyers de quatre membres au plus utilisent le service hébergé gratuitement ; les foyers plus grands ont besoin d\'un abonnement Premium. Utilise le service de manière responsable et respecte la vie privée des personnes avec qui tu partages un foyer.';

  @override
  String get accountDeleteAccount => 'Supprimer le compte';

  @override
  String get accountDeleteAccountBody =>
      'Cela supprime définitivement ton compte, ferme toutes tes sessions, efface tes identifiants et anonymise ton historique dans les foyers partagés. Cette action est irréversible.';

  @override
  String get accountLogOut => 'Se déconnecter';

  @override
  String get accountDeleteAppStoreWarning =>
      'Ton abonnement passe par l\'App Store. Supprimer ton compte ne l\'annule pas : annule-le d\'abord dans l\'App Store, sinon il continue de se renouveler.';

  @override
  String get accountDeletePlayWarning =>
      'Ton abonnement passe par Google Play. Supprimer ton compte ne l\'annule pas : annule-le d\'abord dans Google Play, sinon il continue de se renouveler.';

  @override
  String get accountDeleteAccountButton => 'Supprimer le compte';

  @override
  String get accountPreferencesSection => 'Préférences';

  @override
  String get accountProductEventsTitle => 'Partager ton utilisation de mitlist';

  @override
  String get accountProductEventsBody =>
      'Envoie au serveur de mitlist, avec ton compte, les étapes de configuration et les actions de l’accueil que tu utilises. Jamais de noms, de listes ni rien de ce que tu écris.';

  @override
  String get accountAboutSection => 'À propos';

  @override
  String get accountExportRow => 'Exporter';

  @override
  String get accountAdvancedRow => 'Avancé';

  @override
  String get accountHouseholdSection => 'Foyer';

  @override
  String accountSwitchToHousehold(String name) {
    return 'Passer à $name';
  }

  @override
  String get accountAppearance => 'Apparence';

  @override
  String get accountAppearanceSystem => 'Système';

  @override
  String get accountAppearanceLight => 'Clair';

  @override
  String get accountAppearanceDark => 'Sombre';

  @override
  String get accountTextSize => 'Taille du texte';

  @override
  String get accountTextSizeSmall => 'Petite';

  @override
  String get accountTextSizeDefault => 'Par défaut';

  @override
  String get accountTextSizeLarge => 'Grande';

  @override
  String get accountTextSizeExtraLarge => 'Très grande';

  @override
  String get accountBoldText => 'Texte en gras';

  @override
  String get accountBoldTextHint =>
      'Caractères plus gras dans toute l\'app pour une lecture plus facile';

  @override
  String get accountChangePasswordRow => 'Changer le mot de passe';

  @override
  String get accountVersion => 'Version';

  @override
  String get accountDisplayRow => 'Affichage et langue';

  @override
  String get accountTermsRow => 'Conditions d\'utilisation';

  @override
  String get accountOpenDataRow => 'Données ouvertes';

  @override
  String get accountSupportRow => 'Soutenir mitlist';

  @override
  String get accountServerRow => 'Serveur';

  @override
  String get accountOpenDataTitle => 'Attribution des données ouvertes';

  @override
  String get accountOpenDataBody =>
      'mitlist reconnaît les noms d’aliments sur ton appareil. Il les a appris de Wikidata (wikidata.org), libre pour tous (CC0), et de la liste d’aliments du ministère américain de l’Agriculture (USDA FoodData Central), qui est dans le domaine public.';

  @override
  String get accountGuestTitle => 'Tu utilises un compte invité';

  @override
  String get accountCreateFullAccount => 'Créer un compte complet';

  @override
  String get accountExportEverything => 'Toutes mes données (JSON)';

  @override
  String get accountExportUnsupported =>
      'Ce serveur ne propose pas encore l\'export de toutes tes données.';

  @override
  String get accountExportCSV => 'Exporter les dépenses (CSV)';

  @override
  String get accountShareJSON => 'Partager les dépenses (JSON)';

  @override
  String get accountCopyJSON => 'Copier les dépenses (JSON)';

  @override
  String get accountExportCalendar => 'Exporter le calendrier (.ics)';

  @override
  String get accountJSONCopied =>
      'JSON des dépenses copié dans le presse-papiers';

  @override
  String get accountCreateAccountTitle => 'Créer ton compte';

  @override
  String get accountFillAllFields => 'Remplis tous les champs.';

  @override
  String get accountYourName => 'Ton nom';

  @override
  String get accountYourNameHint => 'ex. Alex Dupont';

  @override
  String get accountEmail => 'E-mail';

  @override
  String get accountEmailHint => 'toi@exemple.com';

  @override
  String get accountPassword => 'Mot de passe';

  @override
  String get accountCreatingAccount => 'Création du compte…';

  @override
  String get accountCreateAccount => 'Créer le compte';

  @override
  String get accountCreatedWelcome => 'Compte créé. Bienvenue.';

  @override
  String get notificationsAppBarTitle => 'Notifications';

  @override
  String get notificationsMarkAllRead => 'Tout marquer comme lu';

  @override
  String get notificationsFailedLoad =>
      'Impossible de charger tes notifications. Vérifie la connexion et réessaie.';

  @override
  String get notificationsFailedLoadMore =>
      'Impossible de charger les notifications plus anciennes. Réessaie dans un instant.';

  @override
  String get notificationsFailedMarkAllRead =>
      'Impossible de les marquer comme lues. Réessaie dans un instant.';

  @override
  String get notificationsFailedMarkRead => 'Impossible de marquer comme lu.';

  @override
  String get notificationsNoHouseholdDesc =>
      'Crée ou rejoins un foyer pour recevoir des notifications.';

  @override
  String get notificationsNoNotifications => 'Pas encore de notifications';

  @override
  String get notificationsNoNotificationsDesc =>
      'Quand quelqu\'un ajoute une tâche, partage une dépense ou te mentionne, ça apparaîtra ici.';

  @override
  String notificationsUnreadLabel(String title) {
    return 'Non lu, $title';
  }

  @override
  String get notificationsSectionToday => 'Aujourd’hui';

  @override
  String get notificationsSectionYesterday => 'Hier';

  @override
  String get notificationsSectionEarlier => 'Plus ancien';

  @override
  String get notificationsTimeNow => 'à l’instant';

  @override
  String notificationsTimeMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String notificationsTimeHours(int hours) {
    return '$hours h';
  }

  @override
  String notificationsTimeDays(int days) {
    return '$days j';
  }

  @override
  String get notifPrefAppBarTitle => 'Réglages des alertes';

  @override
  String get notifPrefFailedLoad =>
      'Impossible de charger les préférences de notifications.';

  @override
  String get notifPrefFailedSave =>
      'Impossible d’enregistrer cette préférence. Vérifie ta connexion et réessaie.';

  @override
  String get notifPrefNoHouseholdDesc =>
      'Rejoins ou crée un foyer pour configurer les préférences de notifications.';

  @override
  String get notifPrefNoPreferences => 'Pas encore de préférences';

  @override
  String get notifPrefNoPreferencesDesc =>
      'Les préférences sont créées quand tu rejoins un foyer. Si tu viens d\'en rejoindre un, elles devraient apparaître bientôt.';

  @override
  String get notifPrefGroupName => 'Notifications';

  @override
  String get notifPrefChoreDueDayOf => 'Mes tâches, le matin du jour prévu';

  @override
  String get notifPrefListItemAdded => 'Élément ajouté à une liste';

  @override
  String get notifPrefExpenseCreated => 'Activité financière';

  @override
  String get notifPrefExpenseCreatedDesc =>
      'Dépenses, frais récurrents et règlements';

  @override
  String get notifPrefMealPlanChanged => 'Menu modifié';

  @override
  String get notifPrefWeeklyDigest => 'Résumé hebdomadaire';

  @override
  String get notifPrefPinwallReminders => 'Rappels';

  @override
  String get notifPrefPinwallRemindersDesc =>
      'Quand une note du tableau ou un rappel de liste arrive à échéance';

  @override
  String get notifPrefPushNotifications => 'Notifications push';

  @override
  String get notifPrefEmailNotifications => 'Notifications par e-mail';

  @override
  String get notifPrefEmailNotificationsDesc =>
      'Recevoir les rappels importants par e-mail';

  @override
  String get shoppingTripAppBarTitle => 'Courses';

  @override
  String get shoppingTripChooseStore => 'Choisir le magasin';

  @override
  String get shoppingTripNoLists => 'Pas encore de listes';

  @override
  String get shoppingTripNoListsDesc =>
      'Crée une liste de courses pour commencer';

  @override
  String get shoppingTripAllCaughtUp => 'Rien à acheter';

  @override
  String get shoppingTripAllCaughtUpDesc =>
      'Aucun article à acheter dans tes listes. Ajoute des articles à une liste pour les voir ici.';

  @override
  String get shoppingTripSortedByAisles => 'Trié par rayons du magasin';

  @override
  String shoppingTripSortedByStoreAisles(String store) {
    return 'Trié par les rayons de $store';
  }

  @override
  String get shoppingTripFinish => 'Terminer les courses';

  @override
  String shoppingTripBasketBar(num collected, String price) {
    return '/ $collected pris$price';
  }

  @override
  String shoppingTripItemsWorthDone(String amount) {
    return 'Courses faites, $amount dans le panier';
  }

  @override
  String get shoppingTripAddExpense => 'Ajouter une dépense';

  @override
  String get shoppingTripFallbackList => 'Liste';

  @override
  String get scannerAppBarTitle => 'Scanner';

  @override
  String get scannerListHint =>
      'Prends en photo une liste de courses, manuscrite ou imprimée. Elle est lue sur cet appareil.';

  @override
  String get scannerTakePhoto => 'Prendre une photo';

  @override
  String get scannerChooseFromGallery => 'Choisir dans la galerie';

  @override
  String get smartCaptureBack => 'Retour';

  @override
  String get smartCaptureShowEnhanced => 'Version améliorée';

  @override
  String get smartCaptureOriginal => 'Original';

  @override
  String get smartCaptureUseAnyway => 'Utiliser quand même';

  @override
  String get smartCaptureUseScan => 'Utiliser le scan';

  @override
  String get smartCaptureRetake => 'Reprendre';

  @override
  String get smartCaptureReady => 'Prêt';

  @override
  String get smartCaptureUsable => 'Utilisable';

  @override
  String get smartCaptureRetakeSuggested => 'À reprendre';

  @override
  String get liveSmartCaptureNoCamera => 'Aucun appareil photo disponible.';

  @override
  String get liveSmartCaptureCouldNotOpen =>
      'Impossible d\'ouvrir l\'appareil photo.';

  @override
  String get liveSmartCaptureFrameList => 'Cadre la liste';

  @override
  String get captureHintFindEdges => 'Montre les bords de la liste';

  @override
  String get captureHintMoveCloser => 'Rapproche-toi';

  @override
  String get captureHintEdgesFound => 'Bords repérés';

  @override
  String get captureHintLeaveRoom => 'Laisse un peu de marge autour';

  @override
  String get guestCheckNotConfigured =>
      'L\'accès invité n\'est pas disponible dans cette version de l\'app. Crée plutôt un compte.';

  @override
  String get guestCheckBlocked =>
      'La vérification d\'inscription n\'a pas pu se charger. Vérifie qu\'aucun bloqueur n\'est actif et réessaie.';

  @override
  String get guestCheckFailed =>
      'L\'accès invité n\'a pas pu être vérifié. Réessaie.';

  @override
  String get inviteScanTorchTooltip => 'Allumer ou éteindre la lampe';

  @override
  String get captureHintHoldSteady => 'Ne bouge plus';

  @override
  String get captureHintClearerPhoto => 'Essaie une photo plus nette';

  @override
  String get captureHintMoreLight => 'Cherche plus de lumière';

  @override
  String get captureHintReduceGlare => 'Évite les reflets';

  @override
  String get captureHintReadyToScan => 'Prêt à scanner';

  @override
  String get captureHintLooksUsable => 'Ça devrait aller';

  @override
  String get liveSmartCaptureCameraUnavailable => 'Appareil photo indisponible';

  @override
  String get liveSmartCaptureGallery => 'Galerie';

  @override
  String get liveSmartCaptureScan => 'Scanner';

  @override
  String get liveSmartCaptureCouldNotCapture =>
      'Impossible de prendre la photo.';

  @override
  String get scanCheckPick =>
      'Appuie sur ce qui est écrit. Une ligne laissée ouverte ne va pas dans la liste.';

  @override
  String get scanCheckRest => 'Bien lu';

  @override
  String get scanCheckMissing =>
      'Il manque quelque chose ? Appuie dessus sur la photo.';

  @override
  String get scanCheckAddLine => 'Ajouter une ligne';

  @override
  String get scanCheckAddPhoto => 'Ajouter une photo';

  @override
  String get scanCheckRetake => 'Reprendre la photo';

  @override
  String get scanCheckHard =>
      'Cette photo est difficile à lire. De plus près et bien éclairée, elle se lira peut-être mieux.';

  @override
  String get scanCheckNothing => 'Aucune liste trouvée sur cette photo.';

  @override
  String scanCheckProgress(int n, int count) {
    return 'Ligne $n sur $count';
  }

  @override
  String scanCheckOpenLines(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lignes ouvertes restent de côté',
      one: '$count ligne ouverte reste de côté',
    );
    return '$_temp0';
  }

  @override
  String get scanCheckOnList => 'Déjà dans la liste';

  @override
  String scanCheckTopsUp(String item) {
    return 'S’ajoute à $item dans la liste';
  }

  @override
  String get scanCheckTwice => 'Écrit deux fois, ajouté une seule fois';

  @override
  String scanCheckWhat(int n) {
    return 'Ligne $n : qu’est-ce qui est écrit ?';
  }

  @override
  String get scanCheckWhatField => 'Ce qui est écrit';

  @override
  String get scanCheckType => 'Écrire';

  @override
  String scanCheckPiece(int n) {
    return 'Photo de la ligne $n';
  }

  @override
  String get scanCheckPhoto => 'Photo de la liste';

  @override
  String scanCheckPhotoNumber(int n) {
    return 'Photo $n';
  }

  @override
  String scanCheckPutBack(String item) {
    return 'Remettre $item';
  }

  @override
  String get liveSmartCaptureRefused =>
      'L’appareil photo n’est pas autorisé. Autorise-le dans les réglages du téléphone ou choisis une photo.';

  @override
  String get scanReviewReviewItems => 'Vérifier la liste';

  @override
  String get scanReviewNotSure => 'Lecture incertaine';

  @override
  String scanReviewNotAddedYet(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lignes ne sont pas encore dans la liste',
      one: '$count ligne n\'est pas encore dans la liste',
    );
    return '$_temp0';
  }

  @override
  String get scanReviewLeaveOut => 'Laisser de côté';

  @override
  String get scanReviewIgnored => 'Laissé de côté';

  @override
  String get scanReviewNewList => 'Nouvelle liste';

  @override
  String get scanReviewAddToWhichList => 'Ajouter à quelle liste ?';

  @override
  String get scanReviewNewListOption => 'Nouvelle liste…';

  @override
  String get scanReviewScannedList => 'Liste scannée';

  @override
  String get scanReviewCreateList => 'Créer la liste';

  @override
  String scanReviewRemoveItem(String item) {
    return 'Retirer $item';
  }

  @override
  String get scanReviewEditItem => 'Modifier l\'élément';

  @override
  String get shareTargetAppBarTitle => 'Enregistrer dans mitlist';

  @override
  String get shareTargetSharedText => 'Texte partagé';

  @override
  String get shareTargetSharedLinkTitle => 'Lien partagé';

  @override
  String get shareTargetSharedItemsTitle => 'Articles partagés';

  @override
  String get shareTargetPasteHint => 'Colle ou saisis le texte partagé ici…';

  @override
  String get shareTargetAddPhotos => 'Ajouter des photos';

  @override
  String shareTargetPhotosAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos ajoutées',
      one: '$count photo ajoutée',
    );
    return '$_temp0';
  }

  @override
  String get shareTargetDestLists => 'Listes';

  @override
  String get shareTargetDestListsDesc =>
      'Enregistrer dans une liste de courses ou de choses à faire';

  @override
  String get shareTargetDestPinwall => 'Tableau';

  @override
  String get shareTargetDestPinwallDesc =>
      'Épingle une note pour ton foyer, avec des photos si tu veux';

  @override
  String get shareTargetDestRecipes => 'Recettes';

  @override
  String get shareTargetDestRecipesDesc => 'Ajouter aux recettes enregistrées';

  @override
  String get shareTargetSelectHousehold => 'Choisir le foyer';

  @override
  String get shareTargetSaved => 'Enregistré';

  @override
  String get shareTargetFailedSave => 'Impossible d\'enregistrer. Réessaie.';

  @override
  String get shareTargetValidationText =>
      'Colle ou saisis quelque chose à enregistrer.';

  @override
  String get shareTargetValidationNote =>
      'Ajoute une note ou au moins une photo.';

  @override
  String get shareTargetValidationHousehold =>
      'Crée ou rejoins d\'abord un foyer.';

  @override
  String get expenseCreationTitle => 'Ajouter une dépense';

  @override
  String get expenseCreationAmountHint => '0,00';

  @override
  String expenseCreationRateHint(String currency, String groupCurrency) {
    return 'Taux : 1 $currency = ? $groupCurrency';
  }

  @override
  String get expenseCreationWhatsItFor => 'C\'est pour quoi ?';

  @override
  String get expenseCreationCategoryLabel => 'Catégorie';

  @override
  String get expenseCreationDatePrefix => 'Date';

  @override
  String get expenseCategoryGroceries => 'Courses';

  @override
  String get expenseCategoryDining => 'Restaurants';

  @override
  String get expenseCategoryTransport => 'Transports';

  @override
  String get expenseCategoryUtilities => 'Charges';

  @override
  String get expenseCategoryHousehold => 'Maison';

  @override
  String get expenseCategoryEntertainment => 'Divertissement';

  @override
  String get expenseCategoryHealth => 'Santé';

  @override
  String get expenseCategoryOther => 'Autre';

  @override
  String get expenseCreationNotesHint => 'Notes (facultatif)';

  @override
  String expenseCreationStartsOn(String date) {
    return 'À partir du $date';
  }

  @override
  String get expenseCreationRepeatNever => 'Ne se répète pas';

  @override
  String get expenseCreationRepeatNeverOption => 'Jamais';

  @override
  String get expenseCreationRepeatDaily => 'Se répète chaque jour';

  @override
  String get expenseCreationRepeatWeekly => 'Se répète chaque semaine';

  @override
  String get expenseCreationRepeatBiweekly => 'Se répète toutes les 2 semaines';

  @override
  String get expenseCreationRepeatMonthly => 'Se répète chaque mois';

  @override
  String get expenseCreationRepeatQuarterly => 'Se répète chaque trimestre';

  @override
  String get expenseCreationRepeatYearly => 'Se répète chaque année';

  @override
  String expenseCreationRepeatCurrencyHint(String currency) {
    return 'Les dépenses récurrentes sont enregistrées en $currency.';
  }

  @override
  String get expenseCreationRecurringTitle => 'Nouvelle dépense récurrente';

  @override
  String get expenseCreationRecurringEditTitle =>
      'Modifier la dépense récurrente';

  @override
  String get expenseCreationRecurringAdded => 'Dépense récurrente ajoutée';

  @override
  String get expenseCreationRecurringSaved => 'Dépense récurrente mise à jour';

  @override
  String get recurringEditTooltip => 'Modifier';

  @override
  String get expenseCreationSplitMode => 'Mode de partage';

  @override
  String expenseCreationSplitTotal(String amount) {
    return 'Total $amount';
  }

  @override
  String get expenseCreationSplitEqual => 'Parts égales';

  @override
  String get expenseCreationSplitExact => 'Exact';

  @override
  String get expenseCreationSplitShares => 'Parts';

  @override
  String get expenseCreationSplitPercent => 'Pourcentage';

  @override
  String get expenseCreationSplitHintExact =>
      'Saisis le montant exact que chaque personne doit.';

  @override
  String get expenseCreationSplitHintPercent =>
      'Saisis la part de chacun ; le total doit faire 100 %.';

  @override
  String get expenseCreationSplitHintShares =>
      'Partage en parts : 2 parts paient le double.';

  @override
  String get expenseCreationSplitHintEqual =>
      'Partage le total à parts égales entre les membres choisis.';

  @override
  String get expenseCreationSplitSharesLabel => 'Parts';

  @override
  String get expenseCreationSplitValuesAmount => 'Montant';

  @override
  String get expenseCreationSplitValuesPercent => '%';

  @override
  String get expenseCreationPaidBy => 'Payé par';

  @override
  String get expenseCreationSplitWith => 'Partager avec';

  @override
  String get expenseCreationSelectSplitter =>
      'Sélectionne au moins une personne avec qui partager.';

  @override
  String get expenseCreationEnterAmount =>
      'Saisis un montant ci-dessus pour voir la part de chacun.';

  @override
  String get expenseCreationValidationAmount =>
      'Saisis un montant valide supérieur à zéro.';

  @override
  String expenseCreationAmountAmbiguous(String whole) {
    return 'Tu veux dire $whole ? Retire le séparateur de milliers.';
  }

  @override
  String get expenseCreationValidationRate =>
      'Saisis un taux de conversion supérieur à zéro.';

  @override
  String get expenseCreationRateAutoFilled =>
      'Taux rempli automatiquement, tu peux le modifier.';

  @override
  String get expenseCreationExpenseAdded => 'Dépense ajoutée';

  @override
  String expenseCreationSummaryPaidBySplit(String payer, String how) {
    return 'Payé par $payer · $how';
  }

  @override
  String get expenseCreationSummaryYou => 'toi';

  @override
  String get expenseCreationSplitHowEqual => 'à parts égales';

  @override
  String get expenseCreationSplitHowExact => 'par montants exacts';

  @override
  String get expenseCreationSplitHowShares => 'par parts';

  @override
  String get expenseCreationSplitHowPercent => 'par pourcentages';

  @override
  String get expenseCreationEditSplitSemantic =>
      'Modifier qui a payé et comment c\'est partagé';

  @override
  String get pinwallBoardLabel => 'Tableau';

  @override
  String get pinwallDragHint =>
      'Glisse les notes pour les déplacer  ·  Pince pour zoomer';

  @override
  String get pinwallAddNote => 'Ajouter une note';

  @override
  String pinwallPresenceHere(String names) {
    return '$names ici en ce moment';
  }

  @override
  String get pinwallCloseBoard => 'Fermer le tableau';

  @override
  String get pinwallEmptyBoard =>
      'Rien d’épinglé pour l’instant.\nLaisse une note pour la maison : le code Wi-Fi, un rappel, un merci.';

  @override
  String pinwallNoteSemantics(String user, String content) {
    return '$user · $content';
  }

  @override
  String pinwallReminderLabel(String text) {
    return 'Rappel · $text';
  }

  @override
  String pinwallRemindedLabel(String text) {
    return 'Rappel passé · $text';
  }

  @override
  String get pinwallChooseReminderDate => 'Choisir la date du rappel';

  @override
  String get pinwallChooseReminderTime => 'Choisir l\'heure du rappel';

  @override
  String get pinwallLinkTo => 'Lier à…';

  @override
  String get pinwallRemoveLink => 'Supprimer le lien';

  @override
  String get pinwallOpenBoard => 'Ouvrir le tableau';

  @override
  String get pinwallLinkToChore => 'Lier à une tâche, liste…';

  @override
  String get pinwallPickFutureTime => 'Choisis une heure à venir.';

  @override
  String get pinwallAllNotes => 'Toutes les notes';

  @override
  String get pinwallPostHint => 'Publier une note pour le foyer…';

  @override
  String get pinwallAddReminder => 'Ajouter un rappel';

  @override
  String pinwallReminderSet(String label) {
    return 'Rappel défini pour $label. Appuie pour modifier.';
  }

  @override
  String get pinwallClearReminder => 'Effacer le rappel';

  @override
  String get pinwallAttachPhoto => 'Joindre une photo';

  @override
  String get pinwallPinIt => 'Épingler';

  @override
  String get pinwallCouldNotLoadImage => 'Impossible de charger l\'image.';

  @override
  String get pinwallRemoveFromPost => 'Retirer de la note';

  @override
  String get pinwallCouldNotRemovePhoto => 'Impossible de retirer la photo.';

  @override
  String get pinwallLinkedList => 'Liste liée';

  @override
  String get pinwallLinkedChore => 'Tâche liée';

  @override
  String get pinwallLinkedExpense => 'Dépense liée';

  @override
  String get pinwallEditNote => 'Modifier la note';

  @override
  String get pinwallNoteColor => 'Couleur';

  @override
  String get pinwallNoteSize => 'Taille';

  @override
  String get pinwallNoteSizeSmall => 'Petite';

  @override
  String get pinwallNoteSizeMedium => 'Moyenne';

  @override
  String get pinwallNoteSizeLarge => 'Grande';

  @override
  String get pinwallColorYellow => 'Jaune';

  @override
  String get pinwallColorPeach => 'Pêche';

  @override
  String get pinwallColorMint => 'Menthe';

  @override
  String get pinwallColorSky => 'Ciel';

  @override
  String get pinwallColorBlush => 'Rose';

  @override
  String get pinwallColorLavender => 'Lavande';

  @override
  String get pinwallCouldNotSaveNote => 'Impossible d\'enregistrer la note.';

  @override
  String get sheetFailedChangesOpUpdatePinwallPost =>
      'Modifier la note du tableau';

  @override
  String get pinwallPhotoNote => 'Note photo';

  @override
  String get pinwallAddPhotoMenu => 'Ajouter une photo';

  @override
  String get tonightBreakfast => 'Aujourd\'hui · Petit-déjeuner';

  @override
  String get tonightLunch => 'Aujourd\'hui · Déjeuner';

  @override
  String get accountLanguage => 'Langue';

  @override
  String get accountLanguageSystem => 'Système';

  @override
  String get navHome => 'Accueil';

  @override
  String get navChores => 'Tâches';

  @override
  String get navMoney => 'Argent';

  @override
  String get navLists => 'Listes';

  @override
  String get navKitchen => 'Cuisine';

  @override
  String get offlineBannerTitle => 'Synchronisation';

  @override
  String get offlineBannerStatusOffline => 'Hors ligne';

  @override
  String get offlineBannerStatusPending => 'En attente';

  @override
  String get offlineBannerStatusFailed => 'Échec';

  @override
  String get offlineBannerRetryHint =>
      'Les modifications seront renvoyées automatiquement dès que la connexion reviendra.';

  @override
  String get offlineBannerOfflineHint =>
      'Tu peux continuer à modifier hors ligne. Tout se synchronisera à ta reconnexion.';

  @override
  String get offlineBannerBarOffline =>
      'Hors ligne, tes modifications se synchroniseront à la reconnexion';

  @override
  String offlineBannerSyncingCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Synchronisation de $count modifications…',
      one: 'Synchronisation de $count modification…',
    );
    return '$_temp0';
  }

  @override
  String get initialSyncFailed =>
      'Actualisation impossible. Appuie pour réessayer';

  @override
  String syncLastUpdated(String when) {
    return 'Dernière mise à jour : $when';
  }

  @override
  String initialSyncSavedCopy(String when) {
    return 'Copie enregistrée · dernière mise à jour : $when';
  }

  @override
  String offlineBannerFailedCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Impossible de synchroniser $count modifications',
      one: 'Impossible de synchroniser $count modification',
    );
    return '$_temp0';
  }

  @override
  String get offlineBannerFailedOne =>
      'Impossible de synchroniser une modification';

  @override
  String offlineBannerConflictCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count éléments modifiés deux fois. Choisis ce qui reste.',
      one: '$count élément modifié deux fois. Choisis ce qui reste.',
    );
    return '$_temp0';
  }

  @override
  String get offlineBannerConflictOne =>
      'Modifié à deux endroits. Choisis ce qui reste.';

  @override
  String get offlineBannerRetry => 'Réessayer';

  @override
  String get composerScanList => 'Scanner la liste';

  @override
  String get composerAddItem => 'Ajouter un élément';

  @override
  String get listItemViewPhoto => 'Voir la photo';

  @override
  String get listItemAddPhoto => 'Ajouter une photo';

  @override
  String get listItemRemovePhoto => 'Supprimer la photo';

  @override
  String get listItemQuantityAmount => 'Quantité';

  @override
  String get listItemNoteLabel => 'Note';

  @override
  String listDetailProgress(int done, int total) {
    return '$done sur $total faits';
  }

  @override
  String listOpenCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count restants',
      one: '$count restant',
      zero: 'Tout est fait',
    );
    return '$_temp0';
  }

  @override
  String get listSortListView => 'Vue liste';

  @override
  String listItemAddedBy(String name) {
    return 'Ajouté par $name';
  }

  @override
  String listItemMarkUnchecked(String name) {
    return 'Marquer $name comme non coché';
  }

  @override
  String listItemMarkChecked(String name) {
    return 'Marquer $name comme coché';
  }

  @override
  String listItemViewPhotoFor(String name) {
    return 'Voir la photo de $name';
  }

  @override
  String listItemRetryPhotoFor(String name) {
    return 'La photo de $name n\'a pas été envoyée. Réessayer';
  }

  @override
  String get listItemFailedSave =>
      'Échec de l\'enregistrement. Appuie sur la barre de synchronisation pour réessayer';

  @override
  String get listItemUnit => 'Unité';

  @override
  String get listItemMoveUp => 'Monter';

  @override
  String get listItemMoveDown => 'Descendre';

  @override
  String get pinwallMoveLeft => 'Déplacer à gauche';

  @override
  String get pinwallMoveRight => 'Déplacer à droite';

  @override
  String listEditDetailsFor(String name) {
    return 'Détails de $name';
  }

  @override
  String get listEditUnitAdd => 'Ajouter une unité';

  @override
  String listEditUnitValue(String unit) {
    return 'Unité : $unit';
  }

  @override
  String get listEditPriceAdd => 'Ajouter un prix';

  @override
  String listEditPriceValue(String price) {
    return 'Prix : $price';
  }

  @override
  String get listEditNoteAdd => 'Ajouter une note';

  @override
  String listEditNoteValue(String note) {
    return 'Note : $note';
  }

  @override
  String get listEditClearUnit => 'Effacer l\'unité';

  @override
  String get listEditClearPrice => 'Effacer le prix';

  @override
  String get listEditBack => 'Retour aux détails';

  @override
  String listEditDeleteItem(String name) {
    return 'Supprimer $name';
  }

  @override
  String get listEditUnitPieces => 'pce';

  @override
  String get listEditUnitPack => 'paquet';

  @override
  String get listEditUnitCan => 'boîte';

  @override
  String get listEditUnitBottle => 'bouteille';

  @override
  String get listItemOneLess => 'Un de moins';

  @override
  String get listItemOneMore => 'Un de plus';

  @override
  String get scanReadingList => 'Lecture de ta liste…';

  @override
  String get scanCouldNotProcess => 'Impossible de traiter l\'image. Réessaie.';

  @override
  String get scanSnapYourList => 'Prends ta liste en photo';

  @override
  String get scanTakePhoto => 'Prendre une photo';

  @override
  String get scanChooseFromGallery => 'Choisir dans la galerie';

  @override
  String get appDialogClose => 'Fermer';

  @override
  String get shellNotifications => 'Notifications';

  @override
  String get shellAccount => 'Compte';

  @override
  String get currencyDropdownLabel => 'Devise';

  @override
  String get passwordStrengthWeak => 'Faible';

  @override
  String get passwordStrengthFair => 'Moyen';

  @override
  String get passwordStrengthGood => 'Bon';

  @override
  String get passwordStrengthStrong => 'Fort';

  @override
  String get checkToggleChecked => 'Coché';

  @override
  String get checkToggleNotChecked => 'Non coché';

  @override
  String get calendarTomorrow => 'Demain';

  @override
  String get authLoginEmail => 'E-mail';

  @override
  String get authLoginYouExample => 'toi@exemple.com';

  @override
  String get authLoginPassword => 'Mot de passe';

  @override
  String get authLoginForgotPassword => 'Mot de passe oublié ?';

  @override
  String get authLoginFillAllFields => 'Remplis tous les champs.';

  @override
  String get authLoginEmailRequired => 'L\'e-mail est requis.';

  @override
  String get authLoginPasswordRequired => 'Le mot de passe est requis.';

  @override
  String get authLoginRememberMe => 'Se souvenir de moi';

  @override
  String get authLoginGoogle => 'Continuer avec Google';

  @override
  String get authLoginApple => 'Continuer avec Apple';

  @override
  String get authLoginNoMethods =>
      'Ce serveur n’a aucune méthode de connexion activée. La personne qui l’administre doit activer la connexion par e-mail ou connecter Google ou Apple.';

  @override
  String get authLoginWithEmailButton => 'Se connecter par e-mail';

  @override
  String get authSignupWithEmailButton => 'S\'inscrire par e-mail';

  @override
  String get authSignupGuestPrompt => 'Juste pour voir ?';

  @override
  String get authVerifyTitle => 'Vérifie ton e-mail';

  @override
  String authVerifyBody(String email) {
    return 'Saisis le code envoyé à $email.';
  }

  @override
  String get authVerifyCodeLabel => 'Code de vérification';

  @override
  String get authVerifyCodeHint => 'Code à 8 caractères de l’e-mail';

  @override
  String get authVerifyButton => 'Vérifier';

  @override
  String get authVerifyResend => 'Envoyer un nouveau code';

  @override
  String get authVerifySent =>
      'Un nouveau code est en route. Vérifie ta boîte de réception et tes spams.';

  @override
  String get authVerifyInvalid => 'Ce code est invalide ou expiré.';

  @override
  String get authVerifyCodeRequired => 'Saisis le code reçu par e-mail.';

  @override
  String get authLoginUnverified =>
      'Ton e-mail n’est pas encore vérifié. Vérifie-le pour te connecter.';

  @override
  String get accountVerifyPendingTitle =>
      'Termine la configuration de ton compte';

  @override
  String accountVerifyPendingBody(String email) {
    return 'Nous avons envoyé un code à $email. Saisis-le pour terminer la création de ton compte.';
  }

  @override
  String get accountVerifyEnterCode => 'Saisir le code';

  @override
  String get accountVerifyUseDifferentAddress => 'Utiliser une autre adresse';

  @override
  String get accountVerifyLater =>
      'Tu pourras saisir le code à tout moment depuis la page de ton compte.';

  @override
  String get accountUpgradeWithEmail => 'Utiliser un e-mail et un mot de passe';

  @override
  String get oauthBackToAccount => 'Retour au compte';

  @override
  String authLoginOAuthUnsupported(String provider) {
    return 'La connexion $provider n\'est disponible que sur le web, Android et iOS pour l\'instant.';
  }

  @override
  String get authLoginResetPasswordTitle => 'Réinitialiser le mot de passe';

  @override
  String get authLoginSendResetCode => 'Envoyer le code';

  @override
  String get authLoginResetCodeLabel => 'Code de réinitialisation';

  @override
  String get authLoginResetCodeHint => 'Colle le code de ton e-mail';

  @override
  String get authLoginResetPasswordButton => 'Réinitialiser le mot de passe';

  @override
  String get authServerLink => 'Choisir le serveur';

  @override
  String get authServerSheetTitle => 'Choisis ton serveur';

  @override
  String get authServerSheetBody =>
      'Saisis l’adresse à laquelle tu ouvres mitlist, ou scanne le code depuis l’appli web (mitlist sur ton téléphone). Laisse vide pour le serveur par défaut.';

  @override
  String get authServerUrlLabel => 'Adresse du serveur';

  @override
  String get authServerUrlHint => 'mitlist.example.com';

  @override
  String get authServerUrlInvalid =>
      'Saisis l’adresse à laquelle tu ouvres mitlist, par exemple mitlist.example.com. L’appli mobile a besoin de https.';

  @override
  String get authServerUnreachable =>
      'Aucun serveur mitlist n\'a répondu à cette adresse.';

  @override
  String get authServerSave => 'Utiliser ce serveur';

  @override
  String get authServerReset => 'Revenir au serveur par défaut';

  @override
  String get authServerNoDefault =>
      'Cette version n\'a pas de serveur par défaut. Saisis l\'adresse de ton serveur pour continuer.';

  @override
  String get authLoginResetCodeSent =>
      'Si cet e-mail existe, un code de réinitialisation a été envoyé.';

  @override
  String get authEmailDown =>
      'Impossible d\'envoyer des e-mails pour le moment. Réessaie plus tard.';

  @override
  String get authEmailDownOthers =>
      'Impossible d\'envoyer des e-mails pour le moment. Choisis une autre option ou réessaie plus tard.';

  @override
  String get authEmailDelayed =>
      'Les e-mails ne partent pas pour le moment. Ton code arrivera dès que ça remarche.';

  @override
  String get authLoginResetUnavailable =>
      'Ce serveur ne peut pas envoyer d\'e-mails, le mot de passe ne peut donc pas être réinitialisé ici. Demande de l\'aide à la personne qui l\'administre.';

  @override
  String get authSignupEmailTaken =>
      'Un compte existe déjà avec cet e-mail. Connecte-toi plutôt.';

  @override
  String get authLoginResetFillAllFields =>
      'Remplis le code et les deux champs de mot de passe.';

  @override
  String get authLoginResetSuccess =>
      'Mot de passe mis à jour. Connexion réussie.';

  @override
  String get authLinkOpenInApp => 'Ouvrir dans l\'app mitlist';

  @override
  String get authLinkContinueInBrowser => 'Continuer dans le navigateur';

  @override
  String get authLinkBackToLogin => 'Retour à la connexion';

  @override
  String get authVerifyLinkBody =>
      'Plus qu\'une étape. Vérifie dans l\'app installée ou directement ici, dans le navigateur.';

  @override
  String get authVerifyLinkMissing =>
      'Ce lien ne contient pas de code. Saisis plutôt le code reçu par e-mail.';

  @override
  String get authVerifyLinkVerifying => 'Vérification de ton e-mail…';

  @override
  String get authVerifyLinkSuccess => 'E-mail vérifié. Bienvenue.';

  @override
  String get authResetTitle => 'Choisis un nouveau mot de passe';

  @override
  String get authResetBody =>
      'Choisis un nouveau mot de passe pour ton compte. La connexion se fait dès qu\'il est enregistré.';

  @override
  String get authResetSubmit => 'Enregistrer et se connecter';

  @override
  String get authResetInvalidCode =>
      'Ce code est invalide ou expiré. Demandes-en un nouveau depuis l\'écran de connexion.';

  @override
  String get authSignupEmail => 'E-mail';

  @override
  String get authSignupEmailHint => 'toi@exemple.com';

  @override
  String get authSignupPassword => 'Mot de passe';

  @override
  String get authSignupCreateAccount => 'Créer un compte';

  @override
  String get authSignupHaveAccount => 'Tu as déjà un compte ?';

  @override
  String get authSignupClosedTitle =>
      'Ce serveur n\'accepte pas de nouveaux comptes';

  @override
  String get authSignupClosedBody =>
      'Connecte-toi si tu as déjà un compte, ou demande à la personne qui gère ce serveur.';

  @override
  String get authSignupInviteTitle =>
      'Ici, il faut une invitation pour créer un compte';

  @override
  String get authSignupInviteBody =>
      'Ouvre le lien d\'invitation qu\'une personne de ton foyer t\'a envoyé, puis inscris-toi depuis ce lien.';

  @override
  String get authSignupSignInLink => 'Se connecter';

  @override
  String get authSignupFillAllFields => 'Remplis tous les champs.';

  @override
  String get authSignupPasswordMinLength =>
      'Le mot de passe doit contenir au moins 10 caractères.';

  @override
  String get authPasswordTooLong =>
      'Le mot de passe est trop long. Utilise au plus 72 caractères, moins avec des accents ou des emojis.';

  @override
  String get authEmailInvalid => 'Saisis une adresse e-mail valide.';

  @override
  String get authSignupNameRequired => 'Le nom est requis.';

  @override
  String get authSignupEmailRequired => 'L\'e-mail est requis.';

  @override
  String get authSignupPasswordRequired => 'Le mot de passe est requis.';

  @override
  String get passwordRequirementLength => 'Au moins 10 caractères';

  @override
  String get authSignupNameHint => 'Ton nom';

  @override
  String get authSignupTermsPrefix => 'En créant un compte, tu acceptes nos ';

  @override
  String get authSignupAnd => ' et ';

  @override
  String get authSignupPeriod => '.';

  @override
  String get authSignupPrivacyPolicy => 'Politique de confidentialité';

  @override
  String get authSignupTermsP1 =>
      'Utilise mitlist de manière responsable. Le contenu partagé du foyer est visible par les membres de ce foyer.';

  @override
  String get authSignupTermsP2 =>
      'Ne téléverse pas de contenu illégal, n\'usurpe pas l\'identité d\'autrui et n\'abuse pas du service. Les comptes et données partagées peuvent être supprimés en cas d\'abus.';

  @override
  String get authSignupTermsP3 =>
      'Les foyers de quatre membres au plus utilisent le service hébergé gratuitement. Les foyers plus grands ont besoin d\'un abonnement Premium, résiliable à tout moment. Garde ton propre export de tout ce qui est important.';

  @override
  String get legalReadFullText => 'Lire le texte complet';

  @override
  String get authSignupPrivacyP1 =>
      'mitlist conserve les informations du compte et le contenu du foyer nécessaires au fonctionnement de l\'app.';

  @override
  String get authSignupPrivacyP2 =>
      'Les données partagées comme les listes, tâches, dépenses et recettes sont visibles par les autres membres du même foyer.';

  @override
  String get authSignupPrivacyP3 =>
      'Ne fournis que les informations que tu acceptes de garder dans un espace partagé par le foyer.';

  @override
  String get authJoinInvitedTo => 'On t\'invite à rejoindre';

  @override
  String authJoinMemberCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count membres',
      one: '$count membre',
    );
    return '$_temp0';
  }

  @override
  String get authJoinAccept => 'Accepter l\'invitation';

  @override
  String get authJoinDecline => 'Refuser';

  @override
  String get authJoinCheckingInvite => 'Vérification de l\'invitation…';

  @override
  String get authJoinExpired =>
      'Cette invitation a expiré. Demande-en une nouvelle.';

  @override
  String get authJoinTitle => 'Rejoindre un foyer';

  @override
  String get authJoinSignInToJoin => 'Connecte-toi pour rejoindre';

  @override
  String get authJoinCreateToJoin => 'Créer un compte pour rejoindre';

  @override
  String get authJoinCouldNotLoad =>
      'Impossible de charger les détails de l\'invitation.';

  @override
  String get authJoinJoining => 'Ajout au foyer…';

  @override
  String get authJoinYoureIn => 'Bienvenue dans le foyer.';

  @override
  String authJoinInviteCodeSemantic(String code) {
    return 'Code d\'invitation : $code';
  }

  @override
  String authJoinErrorWithHint(String error) {
    return '$error\n\nTu peux aussi saisir un code depuis le sélecteur de foyers.';
  }

  @override
  String get authOnboardingHaveCode => 'Tu as un code d\'invitation ?';

  @override
  String get authOnboardingNameTitle => 'Donne un nom à ton foyer';

  @override
  String get authOnboardingNameBody => 'Tu pourras le changer plus tard.';

  @override
  String get authOnboardingPinIt => 'Créer le foyer';

  @override
  String get authOnboardingInviteTitle => 'Invite tes colocs';

  @override
  String get authOnboardingInviteBody =>
      'Partage ce code. Qui le saisit rejoint ton foyer.';

  @override
  String get authOnboardingGoToBoard => 'Continuer';

  @override
  String get authOnboardingResolving => 'Ouverture de ton foyer…';

  @override
  String get hubStatsChores => 'Tâches';

  @override
  String get hubStatsDue => 'à faire';

  @override
  String get hubStatsBalance => 'Solde';

  @override
  String get hubStatsLists => 'Listes';

  @override
  String get hubStatsReminders => 'Rappels';

  @override
  String get hubStatsPinwallReminder => 'rappel du tableau';

  @override
  String get hubStatsPinwallReminders => 'rappels du tableau';

  @override
  String get hubQuickAddTitle => 'Ajout rapide';

  @override
  String get hubQuickAddChore => 'Ajouter une tâche';

  @override
  String get hubQuickAddExpense => 'Ajouter une dépense';

  @override
  String get hubQuickAddNote => 'Épingler une note';

  @override
  String get hubQuickAddList => 'Nouvelle liste';

  @override
  String get hubActivityTitle => 'Activité';

  @override
  String get hubActivityEmpty =>
      'Rien pour l\'instant.\nL\'activité de ton foyer apparaîtra ici.';

  @override
  String get hubActivityError =>
      'Impossible de charger l\'activité. Tire vers le bas pour réessayer.';

  @override
  String get storePickerTitle => 'Choisir un magasin';

  @override
  String get storePickerNoStore => 'Pas de magasin';

  @override
  String get storePickerNoStoreDesc =>
      'Trier par catégorie plutôt que par disposition du magasin';

  @override
  String get storePickerLoadError => 'Impossible de charger les magasins.';

  @override
  String get smartCaptureLaunchTitle => 'Vérifier la photo';

  @override
  String get hubQuickAddToList => 'Ajouter à une liste';

  @override
  String get hubQuickAddShoppingTrip => 'Lancer les courses';

  @override
  String get appBottomSheetDiscardTitle => 'Abandonner les modifications ?';

  @override
  String get appBottomSheetDiscardBody =>
      'Tu as des modifications non enregistrées.';

  @override
  String get appBottomSheetKeepEditing => 'Continuer à modifier';

  @override
  String get sheetExpenseDetailTitle => 'Détails de la dépense';

  @override
  String get sheetExpenseDetailSplits => 'Parts';

  @override
  String get sheetSettlementTitle => 'Enregistrer un règlement';

  @override
  String get sheetGroupSettingsTitle => 'Paramètres du foyer';

  @override
  String get sheetGroupSettingsName => 'Nom du foyer';

  @override
  String get sheetGroupSettingsSaved => 'Paramètres enregistrés';

  @override
  String get sheetGroupSettingsCurrencyLocked =>
      'La devise ne peut plus changer une fois que le foyer a enregistré une dépense, un paiement ou une dépense récurrente.';

  @override
  String get sheetGroupSettingsTimeZone => 'Fuseau horaire';

  @override
  String get sheetGroupSettingsTimeZoneDesc =>
      'Les tâches arrivent à échéance et les dépenses récurrentes tombent selon les jours de ce fuseau horaire.';

  @override
  String sheetGroupSettingsUseDeviceTimeZone(String zone) {
    return 'Utiliser le fuseau de ce téléphone ($zone)';
  }

  @override
  String get notificationRecurringExpensePausedTitle =>
      'Dépense récurrente en pause';

  @override
  String notificationRecurringExpensePausedMemberLeft(String expense) {
    return 'Dépense mise en pause : $expense. La personne qui la paie a quitté le foyer. Choisis qui la paie désormais pour la reprendre.';
  }

  @override
  String notificationRecurringExpensePausedCurrency(String expense) {
    return 'Dépense mise en pause : $expense. Elle n\'est pas dans la devise du foyer. Passe-la dans la devise du foyer pour la reprendre.';
  }

  @override
  String get sheetGroupSettingsLeave => 'Quitter le foyer';

  @override
  String get sheetGroupSettingsLeaveConfirm =>
      'Ce que tu as ajouté reste ici pour les autres. L’argent encore dû le reste : tu le retrouves sous « Moi ».';

  @override
  String get sheetGroupSettingsLeaveAction => 'Quitter';

  @override
  String sheetGroupSettingsLeftHousehold(String name) {
    return 'Tu as quitté $name';
  }

  @override
  String householdGoneNotice(String name) {
    return 'Tu ne fais plus partie de $name';
  }

  @override
  String get sheetGroupSettingsDelete => 'Supprimer le foyer';

  @override
  String get sheetGroupSettingsDeleteConfirm =>
      'Cela supprimera définitivement ce foyer et toutes les données associées. Cette action est irréversible.';

  @override
  String get sheetRecipeAddToListTitle => 'Ajouter à la liste';

  @override
  String sheetRecipeAddToListAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count éléments ajoutés',
      one: '$count élément ajouté',
    );
    return '$_temp0';
  }

  @override
  String get sheetJoinTitle => 'Rejoindre un foyer';

  @override
  String get sheetJoinCodeLabel => 'Code d\'invitation';

  @override
  String get sheetJoinJoin => 'Rejoindre';

  @override
  String get joinPasteButton => 'Coller';

  @override
  String get joinScanButton => 'Scanner';

  @override
  String get joinScanTitle => 'Scanner le code d\'invitation';

  @override
  String get joinScanHint =>
      'Pointe l\'appareil photo vers le code QR d\'invitation du foyer';

  @override
  String get joinScanCameraError =>
      'Impossible d\'ouvrir l\'appareil photo. Vérifie les autorisations et réessaie.';

  @override
  String get joinPasteFilled => 'Code d\'invitation collé';

  @override
  String get joinPasteNoCode =>
      'Aucun code ou lien d\'invitation trouvé dans ton presse-papiers';

  @override
  String get sheetCreateHouseholdTitle => 'Créer un foyer';

  @override
  String get sheetCreateHouseholdName => 'Nom du foyer';

  @override
  String get sheetCreateHouseholdNameHint => 'ex. Appart 4B';

  @override
  String get sheetInviteTitle => 'Inviter au foyer';

  @override
  String get sheetInviteCopy => 'Copier le lien';

  @override
  String get sheetInviteCopied => 'Lien d\'invitation copié';

  @override
  String get sheetInviteShare => 'Partager le lien';

  @override
  String get sheetCreateListTitle => 'Nouvelle liste';

  @override
  String get sheetCreateListName => 'Nom de la liste';

  @override
  String get sheetCreateListNameHint => 'ex. Courses hebdo';

  @override
  String get sheetCreateListType => 'Type';

  @override
  String get sheetCreateListTypeShopping => 'Courses';

  @override
  String get sheetCreateListTypeTodo => 'À faire';

  @override
  String get sheetCreateListTypeCustom => 'Personnalisée';

  @override
  String get sheetCostSummaryTitle => 'Récapitulatif des coûts';

  @override
  String get sheetCostSummaryTotal => 'Total';

  @override
  String get sheetConflictTitle => 'Qu’est-ce qui reste ?';

  @override
  String get sheetConflictKeep => 'Garder';

  @override
  String get sheetConflictNone => 'Rien à régler.';

  @override
  String get sheetConflictItemChanged => 'Un article a changé';

  @override
  String get sheetConflictExpenseChanged => 'Une dépense a changé';

  @override
  String sheetConflictField(String label, String value) {
    return '$label : $value';
  }

  @override
  String get sheetConflictNothingShown => 'Aucun changement visible';

  @override
  String get sheetConflictBought => 'Acheté';

  @override
  String get sheetConflictNotBought => 'Pas acheté';

  @override
  String get sheetConflictDescription =>
      'Quelque chose a changé ailleurs pendant que tu le modifiais.';

  @override
  String get sheetConflictLocal => 'De ton côté';

  @override
  String get sheetConflictServer => 'Ailleurs';

  @override
  String get sheetConflictKeepLocal => 'Garder ta modification';

  @override
  String get sheetConflictKeepServer => 'Garder l’autre modification';

  @override
  String get sheetFailedChangesTitle => 'Modifications en échec';

  @override
  String get sheetFailedChangesDescription =>
      'Ces modifications n\'ont pas pu être enregistrées. Tu peux réessayer ou les abandonner.';

  @override
  String get sheetFailedChangesRetryAll => 'Tout réessayer';

  @override
  String get sheetFailedChangesDiscard => 'Abandonner';

  @override
  String get sheetFailedChangesRetry => 'Réessayer';

  @override
  String get sheetFailedChangesEmpty =>
      'Aucune modification en échec. Tout est synchronisé ou sera renvoyé.';

  @override
  String get sheetFailedChangesOpAddItem => 'Ajouter un élément';

  @override
  String get sheetFailedChangesOpUpdateItem => 'Mettre à jour l\'élément';

  @override
  String get sheetFailedChangesOpDeleteItem => 'Supprimer l\'élément';

  @override
  String get sheetFailedChangesOpReorderItems => 'Réorganiser la liste';

  @override
  String get sheetFailedChangesOpCreateExpense => 'Ajouter une dépense';

  @override
  String get sheetFailedChangesOpUpdateExpense => 'Mettre à jour la dépense';

  @override
  String get sheetFailedChangesOpDeleteExpense => 'Supprimer la dépense';

  @override
  String get sheetFailedChangesOpCreateRecipe => 'Ajouter une recette';

  @override
  String get sheetFailedChangesOpUpdateRecipe => 'Mettre à jour la recette';

  @override
  String get sheetFailedChangesOpDeleteRecipe => 'Supprimer la recette';

  @override
  String get sheetFailedChangesOpCompleteChore => 'Terminer la tâche';

  @override
  String get sheetFailedChangesOpSkipChore => 'Passer la tâche';

  @override
  String get sheetFailedChangesOpRescheduleChore => 'Replanifier la tâche';

  @override
  String get sheetFailedChangesOpUndoChore => 'Remettre la tâche à faire';

  @override
  String get sheetFailedChangesOpCreatePinwallPost => 'Publier sur le tableau';

  @override
  String get sheetFailedChangesOpDeletePinwallPost =>
      'Supprimer la note du tableau';

  @override
  String get sheetFailedChangesOpChange => 'Modification';

  @override
  String get sheetGroupSettingsChoreZonesUpdated =>
      'Zones de tâches mises à jour';

  @override
  String get sheetGroupSettingsRemoveMember => 'Retirer le membre';

  @override
  String sheetGroupSettingsRemoveMemberConfirm(String name) {
    return 'Retirer $name de ce foyer ?';
  }

  @override
  String sheetGroupSettingsMemberRemoved(String name) {
    return 'Retiré du foyer : $name';
  }

  @override
  String get sheetGroupSettingsHouseholdDeleted => 'Foyer supprimé';

  @override
  String get sheetGroupSettingsDescriptionHint => 'Quelques mots sur ce foyer';

  @override
  String get sheetGroupSettingsChoreZonesLabel => 'Zones de tâches';

  @override
  String get sheetGroupSettingsChoreZonesDesc =>
      'Zones de ton logement pour regrouper les tâches. Elles apparaissent lors de l\'ajout d\'une tâche.';

  @override
  String get sheetGroupSettingsAddZone => 'Ajouter une zone';

  @override
  String get sheetGroupSettingsZoneHint => 'Cuisine, Salle de bain…';

  @override
  String get sheetGroupSettingsSaveZones => 'Enregistrer les zones';

  @override
  String get sheetGroupSettingsMembersLabel => 'Membres';

  @override
  String get sheetGroupSettingsFormerMembersLabel => 'Anciens membres';

  @override
  String get sheetGroupSettingsFormerMember => 'Ne fait plus partie du foyer';

  @override
  String sheetGroupSettingsVeryBigNote(int count) {
    return '$count personnes vivent ici. mitlist est conçu pour des foyers d’environ 300 personnes au plus, certains écrans peuvent donc prendre un peu plus de temps.';
  }

  @override
  String get listSectionMenu => 'Section';

  @override
  String get listSectionPickTitle => 'À qui est cette liste?';

  @override
  String get listSectionWholeHousehold => 'Tout le foyer';

  @override
  String get sectionsTitle => 'Sections';

  @override
  String get sectionsHint =>
      'Étages ou cuisines d’un grand foyer. Les listes et les partages peuvent concerner une section.';

  @override
  String get sectionsAdd => 'Ajouter une section';

  @override
  String get sectionsJoin => 'Rejoindre';

  @override
  String get sectionsLeave => 'Quitter';

  @override
  String get sectionsChange => 'Modifier la section';

  @override
  String get sectionsDelete => 'Supprimer la section';

  @override
  String get sectionsNameHint => 'Cuisine 2';

  @override
  String sectionsPeople(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count personnes',
      one: '1 personne',
      zero: 'Personne pour l’instant',
    );
    return '$_temp0';
  }

  @override
  String get sheetGroupSettingsInvite => 'Inviter';

  @override
  String sheetGroupSettingsRemoveMemberTooltip(String name) {
    return 'Retirer $name';
  }

  @override
  String get tonightRecipe => 'Recette';

  @override
  String get tonightHeader => 'Ce soir';

  @override
  String get tonightCook => 'Cuisiner';

  @override
  String get tonightNothingPlanned => 'Rien de prévu pour ce soir';

  @override
  String get tonightPlanDinner => 'Planifier le dîner';

  @override
  String activityAddedToList(String name, String when) {
    return 'Ajouté à une liste : $name · $when';
  }

  @override
  String activityAddedToNamedList(String name, String list, String when) {
    return 'Ajouté à $list : $name · $when';
  }

  @override
  String activityAddedItemToList(String when) {
    return 'Un article ajouté à une liste · $when';
  }

  @override
  String activityLoggedExpense(String name, String when) {
    return 'Dépense ajoutée : $name · $when';
  }

  @override
  String activityChangedExpenseAmount(
      String name, String before, String after, String when) {
    return 'Dépense modifiée : $name, de $before à $after · $when';
  }

  @override
  String activityEditedExpense(String name, String when) {
    return 'Dépense modifiée : $name · $when';
  }

  @override
  String activityEditedExpenseGeneric(String when) {
    return 'Une dépense modifiée · $when';
  }

  @override
  String activityLoggedExpenseGeneric(String when) {
    return 'Une dépense ajoutée · $when';
  }

  @override
  String activityCompletedChore(String name, String when) {
    return 'Fait : $name · $when';
  }

  @override
  String activityCompletedChoreGeneric(String when) {
    return 'Une tâche faite · $when';
  }

  @override
  String activitySavedRecipe(String name, String when) {
    return 'Recette enregistrée : $name · $when';
  }

  @override
  String activitySavedRecipeGeneric(String when) {
    return 'Une recette enregistrée · $when';
  }

  @override
  String activityPlannedMeal(String name, String when) {
    return 'Repas prévu : $name · $when';
  }

  @override
  String activityUpdatedMealPlan(String when) {
    return 'Menu mis à jour · $when';
  }

  @override
  String get activityYou => 'Toi';

  @override
  String get activityMember => 'Membre';

  @override
  String inviteLinkShareText(String link, String code) {
    return 'Rejoins mon foyer sur mitlist.\nAppuie ici : $link\nOu ouvre mitlist et saisis le code : $code';
  }

  @override
  String get recurringTomorrow => 'Demain';

  @override
  String get recurringCouldNotUpdate =>
      'Impossible de mettre à jour la dépense récurrente.';

  @override
  String get recurringCouldNotDelete =>
      'Impossible de supprimer la dépense récurrente.';

  @override
  String get recipeAddToListNoLists => 'Pas de listes';

  @override
  String get recipeAddToListCreateListFirst =>
      'Crée d\'abord une liste pour ajouter des ingrédients';

  @override
  String get costSummaryNoPrices =>
      'Aucun prix pour l\'instant. Touche un article et ajoute son prix pour voir ce que coûtent les courses.';

  @override
  String get costSummaryNotAvailable => 'N/D';

  @override
  String get costSummaryEqualShare => 'Part égale par personne';

  @override
  String get costSummaryItemsWithPrices => 'Éléments avec prix';

  @override
  String get costSummaryNone => 'Aucun';

  @override
  String get costSummaryGenerateExpense => 'Créer une dépense';

  @override
  String get createListShoppingDesc =>
      'Idéal pour les courses et les achats avec quantités.';

  @override
  String get createListNameRequired => 'Le nom de la liste est requis';

  @override
  String get createListCreated => 'Liste créée';

  @override
  String get joinCodeFormatHint =>
      'Les codes ressemblent à MOT-MOT-X7WM2K9PQ6R8S. Demande-le à qui t\'a envoyé l\'invitation.';

  @override
  String get joinCodeFormatHintSpoken =>
      'Les quatre lettres, ou le code de l’invitation.';

  @override
  String inviteCodeLabel(String code) {
    return 'Code d\'invitation : $code';
  }

  @override
  String get inviteQrTitle => 'Code QR d\'invitation au foyer';

  @override
  String get inviteQrSemantic => 'QR d\'invitation au foyer';

  @override
  String get inviteQrHint =>
      'Scanne avec l\'appareil photo pour rejoindre, ou partage le code ci-dessous.';

  @override
  String get inviteGenerating => 'Génération…';

  @override
  String get inviteNewCode => 'Nouveau code';

  @override
  String get createHouseholdCreated => 'Foyer créé';

  @override
  String get createHouseholdDescriptionOptional => 'Description (facultatif)';

  @override
  String get oauthMissingParams => 'Paramètres de retour OAuth manquants.';

  @override
  String get oauthSigningYouIn => 'Connexion en cours';

  @override
  String get expenseCreationSharesNegative =>
      'Les parts ne peuvent pas être négatives.';

  @override
  String get expenseCreationSharesWhole =>
      'Les parts sont des nombres entiers, comme 1 ou 2.';

  @override
  String get expenseCreationAssignShare => 'Attribue au moins une part.';

  @override
  String get expenseCreationCouldNotLoadMembers =>
      'Impossible de charger les membres du foyer.';

  @override
  String get expenseCreationJoinHouseholdSplit =>
      'Rejoins ou crée un foyer pour partager cette dépense.';

  @override
  String get expenseDetailFailedLoadReceipt =>
      'Impossible de charger le ticket';

  @override
  String get expenseDetailReceipt => 'Ticket';

  @override
  String get expenseDetailView => 'Voir';

  @override
  String get expenseDetailNotSplitYet =>
      'Cette dépense n\'est pas encore partagée.';

  @override
  String get expenseDetailAddReceipt => 'Ajouter une photo du ticket';

  @override
  String pinwallLinkedTo(String entity) {
    return 'Lié à $entity';
  }

  @override
  String get commonView => 'Voir';

  @override
  String get notificationsOpenList => 'Ouvrir la liste';

  @override
  String get notificationsOpenChore => 'Ouvrir la tâche';

  @override
  String get notificationsOpenMoney => 'Voir les dépenses';

  @override
  String get notificationsOpenRecipes => 'Ouvrir les recettes';

  @override
  String get notificationsOpenHousehold => 'Ouvrir le foyer';

  @override
  String get notificationChoreDueSoonTitle => 'Tâche à faire bientôt';

  @override
  String notificationChoreDueSoonBody(String choreName) {
    return '$choreName arrive bientôt à échéance';
  }

  @override
  String get notificationChoreDueTodayTitle => 'Ta tâche du jour';

  @override
  String notificationChoreDueTodayBody(String choreName) {
    return '$choreName';
  }

  @override
  String get notificationChoreOverdueTitle => 'Tâche en retard';

  @override
  String notificationChoreOverdueBody(String choreName) {
    return '$choreName est en retard';
  }

  @override
  String notificationListUpdatedTitle(String listName) {
    return '$listName mise à jour';
  }

  @override
  String notificationListUpdatedManyBody(
      String actorName, num count, String listName, String groupName) {
    return '$actorName a ajouté $count éléments à $listName dans $groupName.';
  }

  @override
  String get notificationExpenseCreatedTitle => 'Dépense ajoutée';

  @override
  String notificationExpenseCreatedBody(
      String actorName, String expenseName, String groupName) {
    return '$actorName a ajouté $expenseName dans $groupName.';
  }

  @override
  String get notificationRecurringExpenseTitle => 'Dépense récurrente ajoutée';

  @override
  String notificationRecurringExpenseBody(String expenseName) {
    return 'Dépense ajoutée : $expenseName.';
  }

  @override
  String get notificationSettlementRequestTitle => 'Un paiement à confirmer';

  @override
  String notificationSettlementMemberLeftBody(
      String actorName, String otherName, String amount, String groupName) {
    return '$actorName indique avoir payé $amount à $otherName dans $groupName. $otherName a quitté le foyer, tu peux donc le confirmer.';
  }

  @override
  String notificationSettlementConfirmedTitle(String actorName, String amount) {
    return '$actorName a confirmé $amount';
  }

  @override
  String get notificationSettlementConfirmedBody =>
      'Le paiement compte maintenant et vos soldes sont à jour.';

  @override
  String notificationSettlementDeclinedTitle(String actorName, String amount) {
    return '$actorName n’a pas confirmé $amount';
  }

  @override
  String notificationSettlementDeclinedBody(String actorName) {
    return 'Le paiement ne compte pas, ton solde reste comme avant. Demande à $actorName ou enregistre-le à nouveau.';
  }

  @override
  String get notificationMealPlanTitle => 'Menu mis à jour';

  @override
  String notificationMealPlanBody(String actorName, String groupName) {
    return '$actorName a mis à jour le menu dans $groupName.';
  }

  @override
  String notificationMealPlanDigestBody(
      String actorName, num count, String groupName) {
    return '$actorName a apporté $count modifications au menu dans $groupName.';
  }

  @override
  String notificationMealPlanDigestNamesBody(
      String actorName, num count, String groupName, String itemNames) {
    return '$actorName a apporté $count modifications au menu dans $groupName : $itemNames';
  }

  @override
  String get notificationExpensesDigestTitle => 'Dépenses ajoutées';

  @override
  String notificationExpensesDigestBody(
      String actorName, num count, String groupName) {
    return '$actorName a ajouté $count dépenses dans $groupName.';
  }

  @override
  String notificationListAddedTitle(String actorName, String listName) {
    return 'Nouveau dans $listName, par $actorName';
  }

  @override
  String notificationListAddedSeveralTitle(
      String actorName, int others, String listName) {
    String _temp0 = intl.Intl.pluralLogic(
      others,
      locale: localeName,
      other: '$others autres personnes',
      one: 'une autre personne',
    );
    return 'Nouveau dans $listName, par $actorName et $_temp0';
  }

  @override
  String notificationExpenseNewTitle(String actorName, String expenseName) {
    return '$actorName a ajouté $expenseName';
  }

  @override
  String notificationExpensePaidTitle(
      String payerName, String amount, String expenseName) {
    return '$payerName a payé $amount pour $expenseName';
  }

  @override
  String notificationExpenseShareBody(String share) {
    return 'Ta part : $share.';
  }

  @override
  String notificationExpenseYouPaidBody(String amount, String owed) {
    return 'Tu as payé $amount et on te doit $owed.';
  }

  @override
  String notificationExpensesNewTitle(String actorName, int count) {
    return '$actorName a ajouté $count dépenses';
  }

  @override
  String notificationExpensesShareBody(String share, String expenseNames) {
    return 'Ta part est de $share : $expenseNames';
  }

  @override
  String notificationBillTitle(String expenseName) {
    return 'À payer aujourd’hui : $expenseName';
  }

  @override
  String notificationBillShareBody(
      String payerName, String amount, String share) {
    return '$payerName paie $amount. Ta part de $share est déjà dans le solde.';
  }

  @override
  String notificationBillYouPayBody(String amount, String owed) {
    return 'Tu paies $amount. Les $owed des autres sont déjà dans le solde.';
  }

  @override
  String notificationSettlementPaidYouTitle(String actorName, String amount) {
    return '$actorName t’a payé $amount ?';
  }

  @override
  String notificationSettlementYouPaidTitle(String actorName, String amount) {
    return 'As-tu payé $amount à $actorName ?';
  }

  @override
  String get notificationSettlementAskBody =>
      'Confirme, et vos soldes sont à jour.';

  @override
  String notificationMealsTitle(String actorName) {
    return '$actorName a modifié le menu';
  }

  @override
  String notificationMemberJoinedTitle(String actorName, String groupName) {
    return '$actorName a rejoint $groupName';
  }

  @override
  String get notificationMemberJoinedBody =>
      'Vous voyez maintenant ce que chacun ajoute.';

  @override
  String get notificationWeeklyDigestTitle => 'Résumé de la semaine';

  @override
  String notificationWeeklyDigestBody(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count activités dans ton foyer cette semaine',
      one: '$count activité dans ton foyer cette semaine',
      zero: 'Aucune activité dans le foyer cette semaine',
    );
    return '$_temp0';
  }

  @override
  String notificationWeeklyDigestGroupBody(String groupName, num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count activités dans $groupName cette semaine',
      one: '1 activité dans $groupName cette semaine',
      zero: 'Aucune activité dans $groupName cette semaine',
    );
    return '$_temp0';
  }

  @override
  String get notificationPinwallReminderTitle => 'Rappel';

  @override
  String get notificationListReminderTitle => 'Rappel de liste';

  @override
  String notificationListReminderBody(String listName, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$listName · $count éléments restants',
      one: '$listName · $count élément restant',
      zero: '$listName',
    );
    return '$_temp0';
  }

  @override
  String get listReminderMenuSet => 'Ajouter un rappel';

  @override
  String get listReminderMenuChange => 'Modifier le rappel';

  @override
  String get listReminderMenuClear => 'Supprimer le rappel';

  @override
  String listReminderSaved(String label) {
    return 'Rappel défini pour $label.';
  }

  @override
  String get listReminderCleared => 'Rappel supprimé.';

  @override
  String get listReminderCouldNotSave =>
      'Impossible d\'enregistrer le rappel. Réessaie.';

  @override
  String get commonPhoto => 'Photo';

  @override
  String cookModeTimerSeconds(String seconds) {
    return '$seconds s';
  }

  @override
  String cookModeTimerMinutes(String minutes) {
    return '$minutes min';
  }

  @override
  String cookModeTimerHours(String hours) {
    return '$hours h';
  }

  @override
  String cookModeTimerHoursMinutes(String hours, String minutes) {
    return '$hours h $minutes';
  }

  @override
  String cookModeTimerRange(String low, String high) {
    return '$low–$high';
  }

  @override
  String cookModeTimerGlance(int step, String time) {
    return 'É$step · $time';
  }

  @override
  String cookModeTimerStart(String label) {
    return 'Minuteur : $label. Appuie pour démarrer';
  }

  @override
  String get errorServerHiccup =>
      'Petit souci du serveur. Réessaie dans un instant.';

  @override
  String get errorWifiSignIn =>
      'Ce réseau te demande peut-être de te connecter d\'abord. Ouvre une page web pour le faire, puis réessaie.';

  @override
  String get errorConflict =>
      'Quelqu\'un d\'autre a modifié ceci. Actualise et réessaie.';

  @override
  String get errorNotFound =>
      'Introuvable. L\'élément a peut-être été supprimé.';

  @override
  String get errorNoPermission => 'Tu n\'as pas l\'autorisation de faire ça.';

  @override
  String get errorInviteCodeInvalid =>
      'Ce code d\'invitation ne fonctionne pas. Vérifie-le et réessaie.';

  @override
  String get errorSignInAgain => 'Reconnecte-toi.';

  @override
  String get errorGenericRetry => 'Une erreur est survenue. Réessaie.';

  @override
  String get syncErrorRejected =>
      'Le serveur n\'a pas accepté cette modification.';

  @override
  String commonNamesAnd(String names, String last) {
    return '$names et $last';
  }

  @override
  String get errorCheckInput =>
      'Quelque chose ne va pas. Vérifie ta saisie et réessaie.';

  @override
  String get errorTooManyTries =>
      'Trop de tentatives. Attends un peu, puis réessaie.';

  @override
  String get errorManyFromHere =>
      'Beaucoup de personnes ont commencé depuis ce réseau. Essaie avec un autre (données mobiles ou Wi-Fi), ou réessaie plus tard.';

  @override
  String get errorWrongEmailOrPassword =>
      'L\'e-mail et le mot de passe ne correspondent pas.';

  @override
  String get errorEmailInvalid =>
      'Cette adresse e-mail ne semble pas correcte.';

  @override
  String get errorCurrentPasswordWrong =>
      'Ton mot de passe actuel n\'est pas le bon.';

  @override
  String get errorInviteInvalid =>
      'Ce code d\'invitation ne marche pas. Vérifie-le ou demande-en un nouveau.';

  @override
  String get errorAlreadyMember => 'Tu fais déjà partie de ce foyer.';

  @override
  String get errorHouseholdFull =>
      'Ce foyer est complet. D\'autres personnes pourront le rejoindre quand l\'un de ses membres aura Premium.';

  @override
  String get householdRoleAdmin => 'Administrateur';

  @override
  String get householdRoleMember => 'Membre';

  @override
  String get errorLeaveLastMember =>
      'Il n\'y a personne d\'autre dans ce foyer. Supprime-le au lieu de le quitter.';

  @override
  String get errorLastAdmin => 'Un foyer a besoin d\'au moins un admin.';

  @override
  String get errorCurrencyLocked =>
      'La devise ne peut changer qu\'avant la première dépense ou le premier règlement.';

  @override
  String get errorAccountInactive => 'Ce compte n\'est plus actif.';

  @override
  String get errorGuestsDisabled =>
      'Ce serveur n\'autorise pas les comptes invités.';

  @override
  String get errorPasswordSignInDisabled =>
      'Ce serveur n\'autorise pas la connexion par e-mail et mot de passe.';

  @override
  String get createListTodoDesc => 'Une simple liste de choses à faire.';

  @override
  String get createListCustomDesc =>
      'Une liste flexible pour tout ce qui ne rentre pas dans les cases.';

  @override
  String get createListHouseholdLabel => 'Foyer';

  @override
  String get createListNoHousehold => 'Aucun foyer disponible.';

  @override
  String get authOnboardingCodeHint => 'ex. SUNNY-TACO-…';

  @override
  String get sheetJoinCodeExample => 'SUNNY-TACO-X7WM2K9PQ6R8S';

  @override
  String get inviteQrUnavailable => 'QR indisponible';

  @override
  String expenseCreationSplitAssignedOf(String assigned, String total) {
    return '$assigned sur $total';
  }

  @override
  String expenseCreationSplitAmountsNegative(String assigned) {
    return '$assigned · les montants ne peuvent pas être négatifs';
  }

  @override
  String expenseCreationSplitLeftToAssign(String assigned, String remaining) {
    return '$assigned · $remaining restant à attribuer';
  }

  @override
  String get expenseCreationSplitTooSmall =>
      'Montant trop faible pour être partagé entre ces personnes';

  @override
  String expenseCreationSplitOver(String assigned, String over) {
    return '$assigned · $over en trop';
  }

  @override
  String expenseCreationSplitPercentRange(String sum) {
    return '$sum % attribué · chaque part doit être entre 0 et 100 %';
  }

  @override
  String expenseCreationSplitPercentOf100(String sum) {
    return '$sum % de 100 %';
  }

  @override
  String expenseCreationSplitSharesPerShare(num count, String perShare) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count parts · $perShare par part',
      one: '$count part · $perShare par part',
    );
    return '$_temp0';
  }

  @override
  String expenseCreationSplitEach(String amount) {
    return '$amount chacun';
  }

  @override
  String expenseCreationSplitApproxEach(String amount) {
    return '≈ $amount chacun';
  }

  @override
  String expenseCreationRemoveFromSplit(String name) {
    return 'Retirer $name du partage';
  }

  @override
  String expenseCreationAddToSplit(String name) {
    return 'Ajouter $name au partage';
  }

  @override
  String get expenseDetailCouldNotLoadSplits =>
      'Impossible de charger les parts.';

  @override
  String get expenseDetailCouldNotLoadReceipts =>
      'Impossible de charger les tickets.';

  @override
  String get expenseDetailCouldNotRemoveReceipt =>
      'Impossible de supprimer le ticket.';

  @override
  String get expenseDetailRemoving => 'Suppression…';

  @override
  String get recipeAddToListTargetList => 'Liste';

  @override
  String get recipeAddToListNoIngredients => 'Pas d\'ingrédients';

  @override
  String get recipeAddToListNoIngredientsDesc =>
      'Cette recette n\'a pas d\'ingrédients reconnus';

  @override
  String recipeAddToListNoteFrom(String title) {
    return 'De la recette : $title';
  }

  @override
  String recipeAddToListRemoveFromSelection(String name) {
    return 'Retirer $name de la sélection';
  }

  @override
  String recipeAddToListAddToSelection(String name) {
    return 'Ajouter $name à la sélection';
  }

  @override
  String get pinwallCouldNotLoad => 'Impossible de charger le tableau.';

  @override
  String get aisleOther => 'Autre';

  @override
  String hubHouseholdsCurrent(String name) {
    return 'Foyers, actuel : $name';
  }

  @override
  String recipeDetailStepCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count étapes',
      one: '$count étape',
    );
    return '$_temp0';
  }

  @override
  String get currencyUsd => 'USD - Dollar américain';

  @override
  String get currencyEur => 'EUR - Euro';

  @override
  String get currencyGbp => 'GBP - Livre sterling';

  @override
  String get currencyJpy => 'JPY - Yen japonais';

  @override
  String get currencyCad => 'CAD - Dollar canadien';

  @override
  String get currencyAud => 'AUD - Dollar australien';

  @override
  String get currencyChf => 'CHF - Franc suisse';

  @override
  String get currencySek => 'SEK - Couronne suédoise';

  @override
  String get currencyNok => 'NOK - Couronne norvégienne';

  @override
  String get currencyDkk => 'DKK - Couronne danoise';

  @override
  String get currencyPln => 'PLN - Złoty polonais';

  @override
  String get currencyCzk => 'CZK - Couronne tchèque';

  @override
  String get currencyHuf => 'HUF - Forint hongrois';

  @override
  String restockEveryDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Environ tous les $count jours',
      one: 'Environ chaque jour',
    );
    return '$_temp0';
  }

  @override
  String restockEveryWeeks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Environ toutes les $count semaines',
      one: 'Environ chaque semaine',
    );
    return '$_temp0';
  }

  @override
  String restockEveryMonths(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Environ tous les $count mois',
      one: 'Environ chaque mois',
    );
    return '$_temp0';
  }

  @override
  String restockReasonRhythm(String rhythm, int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$rhythm, dernier achat il y a $days jours',
      one: '$rhythm, dernier achat hier',
      zero: '$rhythm, acheté aujourd’hui',
    );
    return '$_temp0';
  }

  @override
  String get restockReasonLastYear => 'Acheté à la même période l’an dernier';

  @override
  String get restockReasonGoesWith => 'Va avec cette liste';

  @override
  String get householdStorageTitle => 'Stockage du foyer';

  @override
  String householdStorageUsedOf(String used, String limit) {
    return '$used utilisés sur $limit';
  }

  @override
  String householdStorageUsedUnlimited(String used) {
    return '$used utilisés · sans limite';
  }

  @override
  String householdStoragePending(String pending) {
    return '$pending sont réservés pour les envois en cours.';
  }

  @override
  String get householdStorageProgressLabel => 'Stockage du foyer utilisé';

  @override
  String get accountSendFeedback => 'Envoyer un avis';

  @override
  String get feedbackSheetTitle => 'Envoyer un avis';

  @override
  String get feedbackSheetIntro =>
      'Propose une fonctionnalité, signale un bug ou dis-nous ce qui pourrait mieux marcher. Nous lisons chaque message.';

  @override
  String get feedbackFieldLabel => 'Ton message';

  @override
  String get feedbackFieldHint => 'J\'aimerais que mitlist puisse…';

  @override
  String get feedbackSend => 'Envoyer';

  @override
  String get feedbackSending => 'Envoi…';

  @override
  String get feedbackSent => 'Merci, ton message est envoyé.';

  @override
  String get feedbackEmpty => 'Écris d\'abord un court message.';

  @override
  String get feedbackFailed =>
      'Impossible d\'envoyer ta demande pour le moment. Réessaie plus tard.';

  @override
  String get accountTipsEmailsTitle => 'Conseils par e-mail';

  @override
  String get accountTipsEmailsDescription =>
      'Quelques e-mails durant tes premières semaines pour tirer le meilleur de mitlist. Les e-mails liés au compte arrivent dans tous les cas.';

  @override
  String get accountOcrTrainingTitle => 'Améliorer l’OCR manuscrit hors ligne';

  @override
  String get accountOcrTrainingDescription =>
      'Les lignes vérifiées manuellement restent sur cet appareil jusqu’à leur exportation ou suppression. Rien n’est envoyé.';

  @override
  String get accountOcrTrainingExport =>
      'Exporter les données d’entraînement OCR';

  @override
  String accountOcrTrainingSamples(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lignes corrigées',
      one: '$count ligne corrigée',
      zero: 'Aucune ligne corrigée',
    );
    return '$_temp0';
  }

  @override
  String get accountOcrTrainingClear =>
      'Supprimer les données d’entraînement OCR';

  @override
  String get accountOcrTrainingExportEmpty =>
      'Il n’y a pas encore de lignes OCR corrigées à exporter.';

  @override
  String get accountOcrTrainingClearTitle =>
      'Supprimer les données d’entraînement OCR ?';

  @override
  String get accountOcrTrainingClearBody =>
      'Cette action supprime définitivement toutes les lignes enregistrées sur cet appareil.';

  @override
  String get billingCoversOneHousehold =>
      'Premium s’applique à un seul foyer à la fois. Tu choisis lequel et peux en changer quand tu veux.';

  @override
  String billingCoveredBy(String name) {
    return 'Premium sur ce foyer, payé par $name.';
  }

  @override
  String get billingPremiumActive => 'Premium est actif ici';

  @override
  String get billingMoveHereTitle => 'Déplacer ton Premium ici';

  @override
  String get billingMoveHereBody =>
      'Tu as déjà Premium sur un autre foyer. Déplace-le ici au lieu de payer deux fois : l’autre foyer garde tous ses membres, mais ne pourra plus en ajouter.';

  @override
  String get billingMoveHereAction => 'Déplacer Premium ici';

  @override
  String get billingMoved => 'Premium couvre maintenant ce foyer.';

  @override
  String get billingMoveFailed =>
      'Impossible de déplacer ton Premium. Réessaie.';

  @override
  String get billingMonthly => 'Mensuel';

  @override
  String get billingYearly => 'Annuel';

  @override
  String get billingYearlyBadge => 'Meilleure offre';

  @override
  String get billingSubscribe => 'Passer à Premium';

  @override
  String get billingOpeningCheckout => 'Ouverture du paiement…';

  @override
  String get premiumCannotBuyHere =>
      'Premium ne s’achète pas dans l’app sur cet appareil. Prends-le sur la version web de mitlist, ou demande à la personne qui paie Premium de le déplacer vers ce foyer.';

  @override
  String get iapNothingToRestore =>
      'Aucun achat à restaurer pour ce compte de la boutique.';

  @override
  String get billingCheckoutFailed =>
      'Impossible de démarrer le paiement. Réessaie.';

  @override
  String get billingManage => 'Gérer l’abonnement';

  @override
  String get billingPortalFailed =>
      'Impossible d’ouvrir le portail de facturation.';

  @override
  String get billingReturnHint =>
      'Termine dans ton navigateur, puis reviens. Premium s’active automatiquement.';

  @override
  String get billingProcessing => 'Traitement de ton achat…';

  @override
  String get billingRestore => 'Restaurer les achats';

  @override
  String get billingAutoRenewDisclosure =>
      'Le paiement est débité sur ton compte de la boutique. L\'abonnement se renouvelle automatiquement, sauf annulation au moins 24 heures avant la fin de la période en cours. Gère-le ou annule-le dans ton compte App Store ou Google Play.';

  @override
  String get billingPurchased => 'Premium est actif. Merci.';

  @override
  String get billingAccountCardTitle => 'Premium';

  @override
  String billingAccountCardFree(num limit) {
    return 'Tu as l’offre gratuite. Les foyers jusqu’à $limit personnes sont gratuits.';
  }

  @override
  String billingAccountCardActive(String household) {
    return 'Premium est actif sur $household.';
  }

  @override
  String get billingAccountCardUnassigned =>
      'Premium est actif mais n’est encore attribué à aucun foyer.';

  @override
  String billingRenewsOn(String date) {
    return 'Renouvellement le $date';
  }

  @override
  String billingEndsOn(String date) {
    return 'Se termine le $date';
  }

  @override
  String billingMemberUsage(num count, num limit) {
    return 'Places gratuites utilisées : $count sur $limit';
  }

  @override
  String get billingUnlimitedMembers => 'Membres illimités';

  @override
  String get premiumSeatsEyebrow => 'Ton foyer';

  @override
  String get premiumSeatsHeadline => 'De la place pour une personne de plus';

  @override
  String premiumSeatsBody(int limit) {
    return 'Les foyers jusqu’à $limit personnes sont gratuits. Premium ouvre la place suivante et toutes celles d’après, et couvre tout le monde ici, pas seulement la personne qui paie.';
  }

  @override
  String get premiumSeatsOpenPlace => 'Place libre';

  @override
  String get premiumListsEyebrow => 'Listes';

  @override
  String get premiumListsHeadline => 'Personne n’achète le lait deux fois';

  @override
  String get premiumListsBody =>
      'Une seule liste, toutes les mains. Coche un élément et il est coché pour tout le foyer d’un coup, y compris pour la personne que tu essaies d’ajouter.';

  @override
  String get premiumMoneyEyebrow => 'Argent';

  @override
  String get premiumMoneyHeadline =>
      'Une personne de plus, une part plus petite';

  @override
  String get premiumMoneyBody =>
      'Retire un nom du partage et regarde la part de chacun augmenter. Voilà ce que vaut une personne de plus, chaque semaine.';

  @override
  String get premiumMoneyExpense => 'Les grosses courses';

  @override
  String premiumMoneySplitLine(int ways, String each) {
    return '$ways parts · $each chacun';
  }

  @override
  String get premiumChoresEyebrow => 'Tâches';

  @override
  String get premiumChoresHeadline => 'Ton tour revient moins souvent';

  @override
  String premiumChoresBody(int count) {
    return 'Le roulement se partage entre tous les membres du foyer. Coche une tâche pour la passer : à $count, ton nom revient dans $count tours.';
  }

  @override
  String premiumChoresTurnEvery(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'À toi de nouveau dans $count tours',
      one: 'À toi de nouveau dans $count tour',
    );
    return '$_temp0';
  }

  @override
  String get premiumPlanEyebrow => 'Premium';

  @override
  String get premiumPlanHeadline => 'Ouvrir le foyer';

  @override
  String get premiumSeeThePlan => 'Voir l’offre';

  @override
  String listDetailItemRestored(String name) {
    return '$name est de retour dans la liste';
  }

  @override
  String listDetailItemAlreadyOnList(String name) {
    return '$name est déjà dans la liste';
  }

  @override
  String scanAllAlreadyOnList(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Les $count éléments sont déjà dans la liste',
      one: 'Cet élément est déjà dans la liste',
    );
    return '$_temp0';
  }

  @override
  String get composerSuggestionCheckedOff => 'Coché';

  @override
  String get composerSuggestionOnList => 'Dans la liste';

  @override
  String get featureBoardTitle => 'Tableau des fonctionnalités';

  @override
  String get featureBoardBannerTitle => 'Que construire ensuite ?';

  @override
  String get featureBoardBannerBody =>
      'Découvre nos projets, propose une idée et vote pour les fonctionnalités qui comptent.';

  @override
  String get featureBoardBannerAction => 'Ouvrir le tableau';

  @override
  String get featureBoardAdd => 'Ajouter une demande';

  @override
  String get featureBoardIntroTitle => 'Créé avec tes idées';

  @override
  String get featureBoardIntroBody =>
      'Vote pour tes idées préférées, signale ce qui ne va pas et suis ce sur quoi nous travaillons.';

  @override
  String get featureBoardLoadFailed => 'Impossible de charger le tableau';

  @override
  String get featureBoardTryAgain => 'Vérifie ta connexion et réessaie.';

  @override
  String get featureBoardNoFeaturesTitle => 'Aucune idée pour le moment';

  @override
  String get featureBoardNoFeaturesBody =>
      'Sois la première personne à proposer une amélioration pour mitlist.';

  @override
  String get featureBoardNewTitle => 'Nouvelle demande';

  @override
  String get featureBoardNewIntro =>
      'Décris une amélioration pour laquelle d’autres foyers pourront aussi voter.';

  @override
  String get featureBoardTitleLabel => 'Titre de la fonctionnalité';

  @override
  String get featureBoardTitleHint => 'Modèles de listes de courses partagées';

  @override
  String get featureBoardDescriptionLabel =>
      'Pourquoi serait-ce utile ? (facultatif)';

  @override
  String get featureBoardDescriptionHint =>
      'Explique-nous comment tu l’utiliserais…';

  @override
  String get featureBoardEmpty => 'Ajoute un titre court à ton idée.';

  @override
  String get featureBoardSubmit => 'Ajouter au tableau';

  @override
  String get featureBoardSubmitting => 'Ajout…';

  @override
  String get featureBoardCreated => 'Ton idée est sur le tableau.';

  @override
  String get featureBoardFailed =>
      'Impossible de mettre à jour le tableau. Réessaie.';

  @override
  String get featureBoardInProgress => 'En cours';

  @override
  String get featureBoardShipped => 'Disponible';

  @override
  String get featureBoardUpvote => 'Voter pour la fonctionnalité';

  @override
  String get featureBoardRemoveUpvote => 'Retirer le vote';

  @override
  String featureBoardVotes(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count votes',
      one: '$count vote',
    );
    return '$_temp0';
  }

  @override
  String get featureBoardUnderReview => 'En cours d\'examen';

  @override
  String get featureBoardFilterAll => 'Tout';

  @override
  String get featureBoardFilterFeatures => 'Fonctionnalités';

  @override
  String get featureBoardFilterBugs => 'Bugs';

  @override
  String get featureBoardSortTop => 'Populaires';

  @override
  String get featureBoardSortNew => 'Récents';

  @override
  String get featureBoardAllShippedTitle => 'Tout est déjà disponible';

  @override
  String get featureBoardAllShippedBody =>
      'Rien n\'est ouvert pour le moment. Vois ce qui est déjà disponible ou propose quelque chose de nouveau.';

  @override
  String get featureBoardShowShipped => 'Voir les disponibles';

  @override
  String get featureBoardKindLabel => 'De quoi s\'agit-il ?';

  @override
  String get featureBoardKindFeature => 'Demande de fonctionnalité';

  @override
  String get featureBoardKindBug => 'Rapport de bug';

  @override
  String get featureBoardBugChip => 'Bug';

  @override
  String get featureBoardNewBugIntro =>
      'Dis-nous ce qui ne marche pas. Les personnes qui ont le même problème pourront voter.';

  @override
  String get featureBoardBugTitleLabel =>
      'Qu\'est-ce qui n\'a pas fonctionné ?';

  @override
  String get featureBoardBugTitleHint =>
      'Les totaux ne correspondent plus après le partage d\'une dépense';

  @override
  String get featureBoardBugDescriptionLabel =>
      'Étapes pour reproduire (facultatif)';

  @override
  String get featureBoardBugDescriptionHint =>
      'Qu\'as-tu fait, et que s\'est-il passé à la place ?';

  @override
  String get featureBoardBugEmpty => 'Ajoute un bref résumé du bug.';

  @override
  String get featureBoardBugCreated =>
      'Merci, ton signalement est sur le tableau.';

  @override
  String featureBoardComments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count commentaires',
      one: '$count commentaire',
      zero: 'Aucun commentaire',
    );
    return '$_temp0';
  }

  @override
  String get featureBoardCommentsHeading => 'Conversation';

  @override
  String get featureBoardTeamBadge => 'Équipe mitlist';

  @override
  String get featureBoardYou => 'Toi';

  @override
  String get featureBoardAnonymous => 'Quelqu\'un sur mitlist';

  @override
  String get featureBoardCommentHint => 'Ajouter un commentaire…';

  @override
  String get featureBoardCommentSend => 'Publier le commentaire';

  @override
  String get featureBoardCommentFailed =>
      'Impossible de publier ton commentaire. Réessaie.';

  @override
  String get featureBoardNoComments =>
      'Pas encore de commentaires. Une question ou un cas d\'usage ? Lance la conversation.';

  @override
  String get featureBoardDetailLoadFailed =>
      'Impossible de charger cette demande';

  @override
  String get featureBoardTimeJustNow => 'À l\'instant';

  @override
  String featureBoardTimeMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'il y a $count min',
      one: 'il y a $count min',
    );
    return '$_temp0';
  }

  @override
  String featureBoardTimeHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'il y a $count heures',
      one: 'il y a $count heure',
    );
    return '$_temp0';
  }

  @override
  String featureBoardTimeDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'il y a $count jours',
      one: 'Hier',
    );
    return '$_temp0';
  }

  @override
  String get featureBoardStatusInProgressHint =>
      'Nous y travaillons en ce moment.';

  @override
  String get featureBoardStatusUnderReviewHint =>
      'Nous l\'avons vu et l\'étudions. Les votes et commentaires aident.';

  @override
  String get featureBoardStatusShippedHint =>
      'C\'est en ligne. Mets l\'app à jour si tu ne le vois pas encore.';

  @override
  String get weeklySummaryTitle => 'Bilan de la semaine';

  @override
  String get weeklySummaryOpenHousehold => 'Ouvrir le foyer';

  @override
  String get weeklySummaryEmptyTitle => 'Une semaine calme';

  @override
  String get weeklySummaryEmptyBody =>
      'Rien n\'a été enregistré ces sept derniers jours. Ajoute quelque chose et cela apparaîtra ici la semaine prochaine.';

  @override
  String get weeklySummaryLoadFailed => 'Impossible de charger ta semaine';

  @override
  String get weeklySummaryTryAgain => 'Vérifie ta connexion et réessaie.';

  @override
  String recipeCreationSharedWithHousehold(String name) {
    return 'Tout le monde dans $name peut trouver et utiliser cette recette.';
  }

  @override
  String get recipeCreationNoHousehold =>
      'Rejoins un foyer pour partager des recettes avec les personnes avec qui tu cuisines.';

  @override
  String get recipeDetailShareTooltip => 'Partager la recette';

  @override
  String recipeShareText(String title, String url) {
    return '$title, à cuisiner ensemble sur mitlist : $url';
  }

  @override
  String get sharedRecipeTitle => 'Recette partagée';

  @override
  String sharedRecipeBy(String author) {
    return 'par $author';
  }

  @override
  String get sharedRecipeSavePersonal => 'Ajouter à ma cuisine';

  @override
  String sharedRecipeSaveHousehold(String name) {
    return 'Ajouter à la cuisine de $name';
  }

  @override
  String get sharedRecipeSaved => 'Recette enregistrée';

  @override
  String get sharedRecipeSignInToSave =>
      'Connecte-toi pour enregistrer cette recette';

  @override
  String get sharedRecipeNotFoundTitle => 'Ce lien ne fonctionne plus';

  @override
  String get sharedRecipeNotFoundBody =>
      'La personne qui l\'a partagé l\'a peut-être désactivé. Demande-lui un nouveau lien.';

  @override
  String get sharedRecipeGetAppTitle => 'Cuisine-la avec mitlist';

  @override
  String get sharedRecipeGetAppBody =>
      'Télécharge l\'app pour enregistrer des recettes, planifier les repas et préparer la liste de courses avec ton foyer.';

  @override
  String get recipeQuickCookbooks => 'Livres de recettes';

  @override
  String recipeQuickCookbooksDesc(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count livres',
      one: '$count livre',
      zero: 'Regroupe tes recettes',
    );
    return '$_temp0';
  }

  @override
  String get recipeQuickMealPlan => 'Menu de la semaine';

  @override
  String recipeQuickMealPlanDesc(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count repas cette semaine',
      one: '$count repas cette semaine',
      zero: 'Planifie la semaine',
    );
    return '$_temp0';
  }

  @override
  String recipeSortChip(String label) {
    return 'Tri : $label';
  }

  @override
  String get recipeFiltersClear => 'Effacer les filtres';

  @override
  String get cookbooksShareWithHousehold => 'Partager avec le foyer';

  @override
  String cookbooksShareWithHouseholdDesc(String name) {
    return 'Tout le monde dans $name peut voir et compléter ce livre.';
  }

  @override
  String get cookbooksPersonalDesc => 'Visible uniquement par toi.';

  @override
  String get cookbooksEditSheetTitle => 'Modifier le livre';

  @override
  String get cookbooksEdit => 'Modifier';

  @override
  String get cookbookAddRecipesSearchHint => 'Rechercher des recettes';

  @override
  String cookbookAddRecipesSubmit(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ajouter $count recettes',
      one: 'Ajouter $count recette',
      zero: 'Sélectionne des recettes',
    );
    return '$_temp0';
  }

  @override
  String get cookbookAddRecipesNoMatch => 'Aucune recette ne correspond';

  @override
  String get cookbookAddRecipesAlreadyIn => 'Déjà dans ce livre';

  @override
  String get cookbookDetailPersonal => 'Livre personnel';

  @override
  String get recipeDetailAddToCookbook => 'Ajouter à un livre';

  @override
  String get recipeAddToCookbookEmptyTitle => 'Aucun livre pour l’instant';

  @override
  String get recipeAddToCookbookEmptyDesc =>
      'Crée un livre pour regrouper tes recettes.';

  @override
  String get recipeAddToCookbookNewName => 'Nom du nouveau livre';

  @override
  String recipeAddedToCookbook(String name) {
    return 'Ajoutée à $name';
  }

  @override
  String get recipeAddToCookbookFailed => 'Impossible d’ajouter au livre';

  @override
  String get sharedRecipeOpenInApp => 'Ouvrir dans mitlist';

  @override
  String get openInAppButton => 'Ouvrir dans mitlist';

  @override
  String get recipeShareCopied => 'Lien copié';

  @override
  String recipeShareSubject(String title) {
    return '$title sur mitlist';
  }

  @override
  String get welcomeGetStarted => 'Commencer';

  @override
  String get welcomeHaveAccount => 'J\'ai déjà un compte';

  @override
  String get tourSkip => 'Passer';

  @override
  String get tourNext => 'Suivant';

  @override
  String get tourBack => 'Retour';

  @override
  String tourStepOf(int step, int total) {
    return 'Étape $step sur $total';
  }

  @override
  String get tourSampleTag => 'Exemple';

  @override
  String tourListsAddedBy(String name) {
    return 'Ajouté par $name';
  }

  @override
  String get tourMoneyPaidByYou => 'payé par toi';

  @override
  String get tourMoneySplitBetween => 'Partagé entre';

  @override
  String get tourChoresYourTurn => 'À toi';

  @override
  String tourChoresTurnOf(String name) {
    return 'Au tour de $name';
  }

  @override
  String get tourSampleYou => 'Toi';

  @override
  String get tourSampleListName => 'Courses du week-end';

  @override
  String get tourSampleItemOatMilk => 'Lait d\'avoine';

  @override
  String get tourSampleItemCoffeeBeans => 'Café en grains';

  @override
  String get tourSampleItemDishSoap => 'Liquide vaisselle';

  @override
  String get tourSampleChoreBins => 'Sortir les poubelles';

  @override
  String get tourSampleChoreBathroom => 'Nettoyer la salle de bain';

  @override
  String get premiumSampleItemBinBags => 'Sacs poubelle';

  @override
  String get premiumSampleItemWashingPowder => 'Lessive';

  @override
  String get premiumSampleChoreShop => 'Faire les grosses courses';

  @override
  String get supporterTitle => 'Pack soutien';

  @override
  String get supporterCardTitle => 'Soutenir mitlist';

  @override
  String get supporterCardBody =>
      'mitlist est gratuit et le restera. Une contribution unique aide à payer les serveurs, et tu reçois quelques petits remerciements.';

  @override
  String get supporterCardActiveBody =>
      'Tu soutiens mitlist. Merci de le faire vivre.';

  @override
  String get supporterBuy => 'Soutenir mitlist';

  @override
  String supporterBuyWithPrice(String price) {
    return 'Soutenir mitlist · $price';
  }

  @override
  String get supporterOnce =>
      'Achat unique. Pas d\'abonnement, rien à résilier.';

  @override
  String get supporterPerkBadge =>
      'Un badge de soutien à côté de ton nom, visible par ton foyer';

  @override
  String get supporterPerkAccent =>
      'Des couleurs d\'accent pour personnaliser l\'app';

  @override
  String get supporterPerkHosting => 'Finance les serveurs du service hébergé';

  @override
  String get supporterBadgeLabel => 'Soutien';

  @override
  String get supporterPurchased => 'Tu soutiens maintenant mitlist. Merci.';

  @override
  String get supporterSheetHeadline => 'Faire vivre mitlist';

  @override
  String get accountAccent => 'Couleur d\'accent';

  @override
  String get accentClementine => 'Clémentine';

  @override
  String get accentMoss => 'Mousse';

  @override
  String get accentSky => 'Ciel';

  @override
  String get accentBerry => 'Baie';

  @override
  String get accentViolet => 'Violet';

  @override
  String get accentLockedHint =>
      'Les couleurs autres que Clémentine font partie du pack soutien.';

  @override
  String get accentUnlock => 'Débloquer avec le pack soutien';

  @override
  String get pushPromptDeniedHint =>
      'Les notifications de mitlist sont désactivées. Tu peux les activer dans les réglages de ton téléphone.';

  @override
  String get pushPromptDeniedHintBrowser =>
      'Les notifications de mitlist sont bloquées. Tu peux les autoriser dans les réglages de ton navigateur.';

  @override
  String get notifPrefBrowserCannot =>
      'Ce navigateur ne peut pas afficher de notifications. Sur iPhone ou iPad, ajoute mitlist à l\'écran d\'accueil (Partager, puis « Sur l\'écran d\'accueil ») et ouvre-le depuis là.';

  @override
  String get notifPrefDeviceOffTitle =>
      'Les notifications sont désactivées sur cet appareil';

  @override
  String get notifPrefDeviceOffBody =>
      'Les réglages du foyer ci-dessous ne s\'appliqueront que lorsque cet appareil pourra afficher des notifications.';

  @override
  String get notifPrefDeviceOffAction => 'Activer';

  @override
  String get choreZoneAll => 'Toutes les zones';

  @override
  String get outboxOpAddItemAmount => 'Ajouter une quantité';

  @override
  String get outboxOpClearItems => 'Vider la liste';

  @override
  String get outboxOpClearCheckedItems => 'Retirer les éléments cochés';

  @override
  String get outboxOpLearn => 'Retenir une correction';

  @override
  String get outboxOpRecordPurchase => 'Enregistrer l\'achat';

  @override
  String get outboxOpCreateChore => 'Ajouter une tâche';

  @override
  String get outboxOpCreateSettlement => 'Enregistrer un règlement';

  @override
  String get outboxOpMovePinwallPost => 'Déplacer la note du tableau';

  @override
  String get outboxOpSetLanguage => 'Mettre à jour la langue des e-mails';

  @override
  String get outboxOpCheckItem => 'Cocher';

  @override
  String get outboxOpUncheckItem => 'Décocher';

  @override
  String get outboxOpCreateList => 'Créer une liste';

  @override
  String get outboxOpUpdateList => 'Modifier la liste';

  @override
  String get outboxOpArchiveList => 'Archiver la liste';

  @override
  String get outboxOpDeleteList => 'Supprimer la liste';

  @override
  String get outboxOpSetListReminder => 'Définir un rappel de liste';

  @override
  String get outboxOpAddProduct => 'Ajouter un produit';

  @override
  String get outboxOpAddShoppingLocation => 'Ajouter un magasin';

  @override
  String get outboxOpUpdateChore => 'Modifier la tâche';

  @override
  String get outboxOpDeleteChore => 'Supprimer la tâche';

  @override
  String get outboxOpAddSubtask => 'Ajouter une sous-tâche';

  @override
  String get outboxOpUpdateSubtask => 'Modifier la sous-tâche';

  @override
  String get outboxOpDeleteSubtask => 'Supprimer la sous-tâche';

  @override
  String get outboxOpCreateRecurringExpense => 'Ajouter une dépense récurrente';

  @override
  String get outboxOpUpdateRecurringExpense => 'Modifier la dépense récurrente';

  @override
  String get outboxOpDeleteRecurringExpense =>
      'Supprimer la dépense récurrente';

  @override
  String get outboxOpCancelSettlement => 'Annuler le règlement';

  @override
  String get outboxOpConfirmSettlement => 'Confirmer le paiement';

  @override
  String get outboxOpDeclineSettlement => 'Refuser le paiement';

  @override
  String get outboxOpAddMeal => 'Planifier un repas';

  @override
  String get outboxOpUpdateMeal => 'Modifier le repas';

  @override
  String get outboxOpRemoveMeal => 'Retirer le repas';

  @override
  String get outboxOpRecordCook => 'Marquer comme cuisiné';

  @override
  String get outboxOpUndoCook => 'Marquer comme non cuisiné';

  @override
  String get outboxOpCreateCookbook => 'Créer un livre de recettes';

  @override
  String get outboxOpUpdateCookbook => 'Modifier le livre de recettes';

  @override
  String get outboxOpDeleteCookbook => 'Supprimer le livre de recettes';

  @override
  String get outboxOpAddToCookbook => 'Ajouter au livre de recettes';

  @override
  String get outboxOpRemoveFromCookbook => 'Retirer du livre de recettes';

  @override
  String get outboxOpUpdateHousehold => 'Modifier le foyer';

  @override
  String get outboxOpUpdateProfile => 'Modifier le profil';

  @override
  String get outboxOpMarkNotificationRead =>
      'Marquer la notification comme lue';

  @override
  String get outboxOpMarkAllNotificationsRead => 'Tout marquer comme lu';

  @override
  String get outboxOpDeleteNotification => 'Supprimer la notification';

  @override
  String get outboxOpUpdateNotificationPreference =>
      'Modifier un réglage de notification';

  @override
  String get offlineBannerQueueHeading => 'En attente de synchronisation';

  @override
  String get offlineBannerQueueEmpty => 'Rien en attente';

  @override
  String offlineBannerQueueMore(int count) {
    return 'et $count de plus';
  }

  @override
  String offlineBannerQueueAttempt(int count) {
    return 'tentative $count';
  }

  @override
  String get shortcutAddItem => 'Ajouter un élément';

  @override
  String get shortcutScan => 'Scanner';

  @override
  String get shortcutLogExpense => 'Ajouter une dépense';

  @override
  String get shortcutChoresToday => 'Tâches du jour';

  @override
  String get hubStatsNothingOnYou => 'Rien pour toi';

  @override
  String hubBalanceYouOwe(String amount) {
    return 'Tu dois $amount';
  }

  @override
  String get hubBalanceSettledUp => 'Tout est réglé';

  @override
  String get hubBalanceNoExpenses => 'Pas encore de dépenses';

  @override
  String get hubBalanceYouOweLabel => 'Tu dois';

  @override
  String get hubBalanceOwedToYouLabel => 'On te doit';

  @override
  String hubStatsItemsLeft(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count éléments restants',
      one: '$count élément restant',
    );
    return '$_temp0';
  }

  @override
  String hubStatsItemsLeftLabel(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'éléments restants',
      one: 'élément restant',
    );
    return '$_temp0';
  }

  @override
  String get hubStatsListsEmpty => 'Les listes sont vides';

  @override
  String settlementAlreadySettled(String name) {
    return '$name a déjà réglé';
  }

  @override
  String get settlementConfirming => 'Confirmation…';

  @override
  String get listItemClaimed => 'réservé';

  @override
  String get hubQuickAddScan => 'Scanner un ticket ou une liste';

  @override
  String get shoppingTripCreateList => 'Créer une liste de courses';

  @override
  String get mealPlanAddRecipe => 'Ajouter une recette';

  @override
  String get mealPlanImportRecipe => 'Importer depuis un lien';

  @override
  String get calendarLongPressHint =>
      'En vue Mois, appuie longuement sur un jour pour y ajouter quelque chose.';

  @override
  String get emptyStateSuggestionsTitle =>
      'Ou commence par l\'une de celles-ci';

  @override
  String choreGuessedFromName(String what) {
    return 'D’après le nom : $what';
  }

  @override
  String get choreEffortLabel => 'Effort';

  @override
  String get choreEffortQuick => 'Rapide';

  @override
  String get choreEffortMedium => 'Moyenne';

  @override
  String get choreEffortBig => 'Grosse';

  @override
  String choreMorePeople(int count) {
    return '$count de plus';
  }

  @override
  String get choreAwayMenu => 'Je serai absent…';

  @override
  String get choreAwayPickerTitle => 'Quand es-tu absent ?';

  @override
  String get choreAwaySaved =>
      'Tes tours pendant ton absence passent aux autres';

  @override
  String get choreAwayOffline => 'Connecte-toi à Internet pour l’enregistrer';

  @override
  String choreAwayYouUntil(String date) {
    return 'Tu es absent jusqu’au $date';
  }

  @override
  String choreAwayYouFrom(String start, String end) {
    return 'Tu es absent du $start au $end';
  }

  @override
  String get choreAwayBack => 'Je suis rentré';

  @override
  String choreAwayOne(String name, String date) {
    return '$name est absent jusqu’au $date';
  }

  @override
  String choreAwayMany(String names) {
    return 'Absents : $names';
  }

  @override
  String get listSuggestionGroceries => 'Courses';

  @override
  String get listSuggestionSupplies => 'Produits ménagers';

  @override
  String get listSuggestionTodo => 'À faire';

  @override
  String get needsYouTitle => 'Pour toi';

  @override
  String get needsYouKindChore => 'Tâche';

  @override
  String get needsYouKindMoney => 'Argent';

  @override
  String get needsYouKindList => 'Liste';

  @override
  String get needsYouKindReminder => 'Rappel';

  @override
  String get needsYouDueToday => 'À faire aujourd\'hui';

  @override
  String needsYouReminderAt(String time) {
    return 'Aujourd\'hui à $time';
  }

  @override
  String get needsYouSettle => 'Régler';

  @override
  String get needsYouOpen => 'Ouvrir';

  @override
  String get needsYouAllCaughtUp => 'Tout est à jour';

  @override
  String get needsYouAllCaughtUpDesc => 'Rien ne t\'attend pour l\'instant.';

  @override
  String get needsYouLoadError => 'Impossible de charger ce qui t\'attend.';

  @override
  String authOnboardingCurrency(String code) {
    return 'Devise : $code';
  }

  @override
  String authOnboardingNameSuggestion(String name) {
    return 'Chez $name';
  }

  @override
  String get authOnboardingCurrencyChange => 'Modifier';

  @override
  String get authOnboardingInviteLater => 'Plus tard';

  @override
  String get authShowPassword => 'Afficher le mot de passe';

  @override
  String get authHidePassword => 'Masquer le mot de passe';

  @override
  String get needsYouNothingYet => 'Rien pour toi pour l\'instant';

  @override
  String get needsYouNothingYetDesc => 'Voici ce qui se passe à la maison.';

  @override
  String joinLandingOpen(String name) {
    return 'Ouvrir $name';
  }

  @override
  String welcomeInviteFrom(String name) {
    return '$name t\'invite';
  }

  @override
  String welcomeInviteTo(String household, num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'à $household · $count personnes',
      one: 'à $household · $count personne',
    );
    return '$_temp0';
  }

  @override
  String welcomeInviteJoin(String household) {
    return 'Rejoins $household pour partager listes, tâches et argent.';
  }

  @override
  String get welcomeInviteExpiredTitle => 'Cette invitation a expiré';

  @override
  String get welcomeInviteExpiredBody =>
      'Demande un nouveau lien à la personne qui te l\'a envoyé.';

  @override
  String welcomeInviteExpiredAsk(String name) {
    return 'Demande un nouveau lien à $name.';
  }

  @override
  String inviteLinkTitle(String name, String household) {
    return '$name t’invite dans $household';
  }

  @override
  String inviteLinkTitlePlain(String household) {
    return 'Invitation dans $household';
  }

  @override
  String get inviteJoinNameLabel => 'Ton nom';

  @override
  String get inviteJoinNameHint => 'Comme on t’appelle à la maison';

  @override
  String inviteJoinHousehold(String household) {
    return 'Rejoindre $household';
  }

  @override
  String get inviteJoinGuestNote =>
      'Ni e-mail ni mot de passe. Tu pourras les ajouter plus tard.';

  @override
  String activityMemberJoined(String when) {
    return 'Arrivée dans le foyer · $when';
  }

  @override
  String activityMemberRejoined(String when) {
    return 'De retour dans le foyer · $when';
  }

  @override
  String activityMemberLeft(String when) {
    return 'Départ du foyer · $when';
  }

  @override
  String get appAreasTitle => 'Ce que tu utilises';

  @override
  String get appAreasBody =>
      'Masquer une partie ne supprime rien. Si quelqu\'un ajoute une dépense avec toi ou si c\'est ton tour pour une tâche, elle s\'affiche quand même.';

  @override
  String get appAreasAll => 'Tout';

  @override
  String get widgetsPageTitle => 'Widgets de l\'écran d\'accueil';

  @override
  String get widgetsPageAccountRowValue =>
      'La liste et les tâches en un coup d\'œil';

  @override
  String get widgetsPageIntro =>
      'Consulte la liste de courses et les tâches du jour sans ouvrir l\'app, et coche-les directement depuis l\'écran d\'accueil.';

  @override
  String get widgetsPageStepsTitle => 'Comment ajouter un widget';

  @override
  String get widgetsPageIosStep1 =>
      'Maintiens le doigt sur un espace vide de l\'écran d\'accueil, puis touche Modifier et Ajouter un widget.';

  @override
  String get widgetsPageIosStep2 => 'Recherche « mitlist ».';

  @override
  String get widgetsPageIosStep3 =>
      'Choisis un widget, balaie jusqu’à la taille voulue et touche Ajouter un widget.';

  @override
  String get widgetsPageIosStep4 =>
      'Pour choisir le foyer ou la liste, maintiens le doigt sur le widget et touche Modifier le widget.';

  @override
  String get widgetsPageAndroidStep1 =>
      'Maintiens le doigt sur un espace vide de l\'écran d\'accueil.';

  @override
  String get widgetsPageAndroidStep2 => 'Appuie sur Widgets et trouve mitlist.';

  @override
  String get widgetsPageAndroidStep3 =>
      'Maintiens le doigt sur un widget et fais-le glisser à l\'endroit voulu.';

  @override
  String get widgetsPageAdd => 'Ajouter à l\'écran d\'accueil';

  @override
  String get widgetsPageAdded => 'Ajouté';

  @override
  String get widgetsPagePinFailed =>
      'Ton écran d\'accueil n\'a pas pu l\'ajouter directement. Suis les étapes ci-dessous.';

  @override
  String get widgetsPageShoppingListName => 'Liste de courses';

  @override
  String get widgetsPageShoppingListDesc =>
      'Coche les articles au magasin et ajoutes-en avec +.';

  @override
  String get widgetsPageChoresName => 'Tâches du jour';

  @override
  String get widgetsPageChoresDesc =>
      'Ce qui est à faire aujourd\'hui et à qui c\'est le tour. Marque une tâche faite d\'un geste.';

  @override
  String get widgetsPageQuickAddName => 'Ajout rapide';

  @override
  String get widgetsPageQuickAddDesc =>
      'Un geste pour ajouter quelque chose à la liste.';

  @override
  String get widgetsPageHouseholdName => 'Le foyer aujourd\'hui';

  @override
  String get widgetsPageHouseholdDesc =>
      'Les tâches du jour, la liste de courses et le dîner de ce soir au même endroit.';

  @override
  String widgetsPagePreviewLabel(String name) {
    return 'Aperçu du widget $name';
  }

  @override
  String get widgetsPageSampleHousehold => 'Notre maison';

  @override
  String get widgetsPageSampleListName => 'Courses';

  @override
  String get widgetsPageSampleItem1 => 'Lait d\'avoine';

  @override
  String get widgetsPageSampleItem2 => 'Bananes';

  @override
  String get widgetsPageSampleItem3 => 'Café en grains';

  @override
  String get widgetsPageSampleItem4 => 'Riz';

  @override
  String get widgetsPageSampleChore1 => 'Sortir les poubelles';

  @override
  String get widgetsPageSampleChore2 => 'Arroser les plantes';

  @override
  String get widgetsPageSampleMeal => 'Ce soir : gratin de pâtes';

  @override
  String get widgetsPageSampleAddHint => 'Ajouter à la liste';

  @override
  String get widgetsPageSampleAddTo => 'Ajouter à';

  @override
  String widgetsPageSampleLeft(int count) {
    return '$count restants';
  }

  @override
  String widgetsPageSampleDue(int count) {
    return '$count à faire';
  }

  @override
  String get widgetPromoHeadline =>
      'Ta liste de courses, sur l\'écran d\'accueil';

  @override
  String get widgetPromoBody =>
      'Coche tes achats au magasin sans ouvrir l\'app. Toute la maison le voit aussitôt.';

  @override
  String get widgetPromoAdd => 'Ajouter à l\'écran d\'accueil';

  @override
  String get widgetPromoShowMe => 'Montre-moi comment';

  @override
  String get widgetPromoNotNow => 'Pas maintenant';

  @override
  String get listUndoUndoTooltip => 'Annuler';

  @override
  String get listUndoChangedElsewhere =>
      'Quelqu\'un d\'autre a modifié cet élément, il n\'a donc pas été annulé';

  @override
  String get listUndoRedoChangedElsewhere =>
      'Quelqu\'un d\'autre a modifié cet élément, il n\'a donc pas été rétabli';

  @override
  String listUndoRestoredItems(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count éléments restaurés',
      one: '$count élément restauré',
    );
    return '$_temp0';
  }

  @override
  String get listUndoCouldNotUndo => 'Impossible d\'annuler. Réessaie.';

  @override
  String get listUndoCouldNotRedo => 'Impossible de rétablir. Réessaie.';

  @override
  String get listUndoOutboxRestoreItem => 'Restaurer l\'élément';

  @override
  String get calendarExternalBusy => 'Occupé';

  @override
  String get calendarExternalAllDay => 'Toute la journée';

  @override
  String calendarExternalTimeRange(String start, String end) {
    return '$start – $end';
  }

  @override
  String calendarExternalFrom(String time) {
    return 'à partir de $time';
  }

  @override
  String calendarExternalUntil(String time) {
    return 'jusqu\'à $time';
  }

  @override
  String get calendarExternalFree => 'libre';

  @override
  String get calendarExternalYou => 'Toi';

  @override
  String get calendarExternalSomeone => 'Quelqu\'un du foyer';

  @override
  String calendarExternalSemantics(String person, String what, String when) {
    return '$person : $what, $when';
  }

  @override
  String calendarExternalSemanticsFree(
      String person, String what, String when) {
    return '$person : $what, $when, marqué libre';
  }

  @override
  String calendarWhosAroundTitle(String day) {
    return 'Qui est là · $day';
  }

  @override
  String get calendarWhosAroundAway => 'Pas là de la journée';

  @override
  String calendarWhosAroundBusy(String times) {
    return 'Occupé $times';
  }

  @override
  String get calendarWhosAroundSelectDay => 'Voir qui est là ce jour-là';

  @override
  String get calendarShareHintAction => 'Partager mon agenda';

  @override
  String get sharedCalendarsTitle => 'Agendas partagés';

  @override
  String get sharedCalendarsAccountRowValue =>
      'Montre au foyer tes créneaux occupés';

  @override
  String get sharedCalendarsIntro =>
      'Connecte tes agendas pour que ton foyer voie tes créneaux occupés et tes absences. Rien n\'est partagé tant que tu ne le choisis pas ci-dessous pour un foyer.';

  @override
  String get sharedCalendarsNoHouseholds =>
      'Rejoins ou crée un foyer pour y partager un agenda.';

  @override
  String get sharedCalendarsEmpty => 'Aucun agenda connecté pour l\'instant.';

  @override
  String get sharedCalendarsKindThisPhone => 'Sur ce téléphone';

  @override
  String get sharedCalendarsKindOtherPhone => 'Sur un autre téléphone';

  @override
  String get sharedCalendarsKindLink => 'Lien d\'agenda';

  @override
  String get sharedCalendarsSyncing => 'Synchronisation…';

  @override
  String get sharedCalendarsNeverSynced => 'Pas encore synchronisé';

  @override
  String sharedCalendarsSyncedAt(String time) {
    return 'Synchronisé $time';
  }

  @override
  String get sharedCalendarsSyncNow => 'Synchroniser';

  @override
  String get sharedCalendarsSyncTooSoon =>
      'Déjà à jour. Réessaie dans une minute.';

  @override
  String get sharedCalendarsSyncFailed =>
      'Impossible de mettre à jour les agendas de ce téléphone. Nous réessaierons plus tard.';

  @override
  String get sharedCalendarsOtherPhoneNote =>
      'Lu sur un autre téléphone. Tes choix s\'appliquent tout de suite ; ses événements se mettent à jour quand ce téléphone ouvre mitlist.';

  @override
  String get sharedCalendarsNoCalendars =>
      'Aucun agenda trouvé pour l\'instant.';

  @override
  String get sharedCalendarsUnnamed => 'Agenda';

  @override
  String get sharedCalendarsShareBusy => 'Occupé seulement';

  @override
  String get sharedCalendarsShareDetails => 'Avec les titres';

  @override
  String get sharedCalendarsShareNone => 'Non partagé';

  @override
  String sharedCalendarsExplainBusy(String household) {
    return '$household voit tes créneaux occupés, jamais leur contenu.';
  }

  @override
  String sharedCalendarsExplainDetails(String household) {
    return '$household voit les titres et horaires de tes événements. Les événements marqués privés restent affichés comme occupés.';
  }

  @override
  String sharedCalendarsExplainNone(String household) {
    return '$household ne voit rien de cet agenda.';
  }

  @override
  String get sharedCalendarsAdd => 'Ajouter un agenda';

  @override
  String get sharedCalendarsAddPhone => 'Agendas de ce téléphone';

  @override
  String get sharedCalendarsAddPhoneDesc =>
      'Tous les comptes de ce téléphone : Google, iCloud, Outlook et plus. Lus sur le téléphone ; seul ce que tu partages en sort.';

  @override
  String get sharedCalendarsAddLinkDesc =>
      'Colle un lien iCal privé de Google, iCloud ou Outlook. Fonctionne sur tous les appareils.';

  @override
  String get sharedCalendarsAddedNotShared =>
      'Agenda ajouté. Choisis ci-dessous ce que voit chaque foyer.';

  @override
  String get sharedCalendarsPhoneDefaultName => 'Ce téléphone';

  @override
  String get sharedCalendarsPermissionDeniedTitle =>
      'L\'accès à l\'agenda est désactivé';

  @override
  String get sharedCalendarsPermissionDeniedBody =>
      'Pour partager les agendas de ce téléphone, autorise mitlist à lire tes agendas dans les Réglages. Ou ajoute plutôt un lien d\'agenda.';

  @override
  String get sharedCalendarsPermissionRestricted =>
      'L\'accès à l\'agenda est bloqué sur ce téléphone (par exemple par Temps d\'écran ou la gestion de l\'appareil). Tu peux ajouter un lien d\'agenda à la place.';

  @override
  String get sharedCalendarsOpenSettings => 'Ouvrir les Réglages';

  @override
  String get sharedCalendarsRenameTitle => 'Renommer l\'agenda';

  @override
  String sharedCalendarsRemoveTitle(String name) {
    return 'Retirer $name ?';
  }

  @override
  String get sharedCalendarsRemoveBody =>
      'Ses événements disparaissent du calendrier de chaque foyer. Ton agenda lui-même n\'est pas modifié.';

  @override
  String get sharedCalendarsUpcomingTitle => 'Événements à venir';

  @override
  String get sharedCalendarsUpcomingIntro =>
      'Ce que le foyer voit de tes deux prochaines semaines. Appuie sur un événement pour le masquer ou en montrer plus ou moins. Un événement récurrent compte pour un seul.';

  @override
  String get sharedCalendarsUpcomingFailed =>
      'Impossible de charger les événements à venir.';

  @override
  String get sharedCalendarsUpcomingEmpty =>
      'Aucun événement à venir dans tes agendas partagés.';

  @override
  String sharedCalendarsSeesDetails(String households) {
    return '$households : titre et horaire';
  }

  @override
  String sharedCalendarsSeesBusy(String households) {
    return '$households : occupé seulement';
  }

  @override
  String get sharedCalendarsSeesNothing => 'Le foyer ne le voit pas';

  @override
  String get sharedCalendarsOverrideCalendar => 'Réglage de l\'agenda';

  @override
  String get sharedCalendarsOverrideHidden => 'Masqué';

  @override
  String get sharedCalendarsOverrideBusy => 'Occupé';

  @override
  String get sharedCalendarsOverrideDetails => 'Avec le titre';

  @override
  String get sharedCalendarsOverrideCalendarDesc =>
      'Selon le partage de l\'agenda avec chaque foyer.';

  @override
  String get sharedCalendarsOverrideHiddenDesc => 'Aucun foyer ne le voit.';

  @override
  String get sharedCalendarsOverrideBusyDesc =>
      'Les foyers qui voient cet agenda voient un créneau occupé, sans titre.';

  @override
  String get sharedCalendarsOverrideDetailsDesc =>
      'Les foyers qui voient cet agenda voient le titre, même s\'il est privé dans ton agenda.';

  @override
  String get sharedCalendarsEventNoTitle => '(Sans titre)';

  @override
  String sharedCalendarsEventChoice(String choice) {
    return 'Réglage : $choice';
  }

  @override
  String get calendarConnectionErrorFetchFailed =>
      'Impossible de charger cet agenda la dernière fois. Nous continuons d\'essayer.';

  @override
  String get calendarConnectionErrorNotCalendar =>
      'Ce lien ne renvoie plus d\'agenda. Retire-le et ajoute le lien actuel.';

  @override
  String get calendarConnectionErrorTooLarge =>
      'Cet agenda est trop volumineux pour être synchronisé. Essaie un agenda plus petit.';

  @override
  String get calendarConnectionErrorUnauthorized =>
      'Ce lien ne fonctionne plus. Il a peut-être été réinitialisé ou supprimé ; ajoute le nouveau lien.';

  @override
  String get calendarConnectionErrorOther =>
      'Cet agenda n\'a pas pu être synchronisé.';

  @override
  String get calendarLinkSheetTitle => 'Ajouter un lien d\'agenda';

  @override
  String get calendarLinkAddAction => 'Lien d\'agenda';

  @override
  String get calendarLinkNameHint => 'Facultatif, p. ex. Travail';

  @override
  String get calendarLinkUrlLabel => 'Lien iCal privé';

  @override
  String get calendarLinkUrlHint => 'https:// ou webcal://';

  @override
  String get calendarLinkPrivacyNote =>
      'Traite ce lien comme un mot de passe : quiconque l\'a peut lire l\'agenda. mitlist le conserve chiffré et ne l\'affiche plus jamais.';

  @override
  String get calendarLinkErrorUrl =>
      'Saisis un lien qui commence par https:// ou webcal://.';

  @override
  String get calendarLinkErrorNotCalendar =>
      'Ce lien n\'est pas un agenda. Copie l\'adresse iCal (.ics), pas le lien vers la page web de l\'agenda.';

  @override
  String get calendarLinkErrorFetch =>
      'Impossible de charger cet agenda. Vérifie le lien et que l\'agenda est toujours partagé ou publié.';

  @override
  String get calendarLinkStepsTitle => 'Où trouver le lien';

  @override
  String get calendarLinkStepsGoogleTitle => 'Google Agenda';

  @override
  String get calendarLinkStepsGoogle =>
      'Sur un ordinateur, ouvre Paramètres, choisis ton agenda sous « Paramètres de mes agendas », puis copie l\'« Adresse secrète au format iCal » sous Intégrer l\'agenda.';

  @override
  String get calendarLinkStepsAppleTitle => 'Calendrier Apple iCloud';

  @override
  String get calendarLinkStepsApple =>
      'Dans l\'app Calendrier, touche Calendriers, puis le bouton d\'information à côté du calendrier. Active Calendrier public et copie le lien. Toute personne ayant le lien peut le voir ; sur ce téléphone, « Agendas de ce téléphone » est plus privé.';

  @override
  String get calendarLinkStepsOutlookTitle => 'Outlook';

  @override
  String get calendarLinkStepsOutlook =>
      'Dans Outlook sur le web, ouvre Paramètres > Calendrier > Calendriers partagés, publie le calendrier (« Peut afficher tous les détails » ou « Peut voir quand je suis occupé ») et copie le lien ICS.';

  @override
  String get sharedCalendarsLimitReached =>
      'Tu as connecté 10 agendas, le maximum. Retires-en un pour en ajouter un autre.';

  @override
  String get calendarWhosAroundFreeAllDay => 'Libre toute la journée';

  @override
  String calendarWhosAroundFreeFrom(String time) {
    return 'Libre à partir de $time';
  }

  @override
  String calendarWhosAroundBusyUntil(String time) {
    return 'Occupé jusqu\'à $time';
  }

  @override
  String calendarWhosAroundBusyFrom(String time) {
    return 'Occupé à partir de $time';
  }

  @override
  String get calendarWhosAroundNotSharing => 'Ne partage pas d\'agenda';

  @override
  String get calendarWhosAroundEveningAll =>
      'Tout le monde est libre toute la soirée';

  @override
  String get calendarWhosAroundSharersEveningAll =>
      'Tous ceux qui partagent sont libres toute la soirée';

  @override
  String calendarWhosAroundEveningFrom(String time) {
    return 'Tout le monde est libre à partir de $time';
  }

  @override
  String calendarWhosAroundSharersEveningFrom(String time) {
    return 'Tous ceux qui partagent sont libres à partir de $time';
  }

  @override
  String calendarWhosAroundEveningBetween(String start, String end) {
    return 'Tout le monde est libre de $start à $end';
  }

  @override
  String calendarWhosAroundSharersEveningBetween(String start, String end) {
    return 'Tous ceux qui partagent sont libres de $start à $end';
  }

  @override
  String get calendarWhosAroundEveningNone =>
      'Tout le monde n\'est pas libre en soirée';

  @override
  String get calendarWhosAroundSharersEveningNone =>
      'Parmi ceux qui partagent, tout le monde n\'est pas libre en soirée';

  @override
  String get calendarWhosAroundTapHint =>
      'Appuie sur un jour pour voir qui est là.';

  @override
  String get calendarTourHome =>
      'Nouveau : vois quand tout le monde est là. Ouvre le calendrier.';

  @override
  String get calendarTourShare =>
      'Partage ton agenda ici pour que le foyer voie tes créneaux occupés.';

  @override
  String get calendarTourAdd =>
      'Ajoute les agendas de ton téléphone ou un lien. Rien n\'est partagé avant ton choix.';

  @override
  String get calendarTourChoices =>
      'Choisis ce que voit chaque foyer : occupé seulement ou avec les titres.';

  @override
  String get calendarTourUpcoming =>
      'Masque ce qui est privé, un événement à la fois.';

  @override
  String get coachMarkNext => 'Suivant';

  @override
  String get coachMarkSkip => 'Passer';

  @override
  String get coachMarkDone => 'Compris';

  @override
  String get sharedCalendarsShowMeHow => 'Montre-moi';

  @override
  String get sharedCalendarsIosPrivateNote =>
      'L\'iPhone ne sait pas quels événements sont privés : ils peuvent apparaître avec leur titre. Masque ceux que tu veux ci-dessous.';

  @override
  String get sharedCalendarsHideEvent => 'Masquer pour le foyer';

  @override
  String get sharedCalendarsShowAgain => 'Afficher à nouveau';

  @override
  String get sharedCalendarsEventPrivateNote => 'Privé dans ton agenda';

  @override
  String get sharedCalendarsEventFreeNote => 'Marqué libre dans ton agenda';

  @override
  String get sharedCalendarsNotSharedAnywhere =>
      'Aucun foyer ne voit cet agenda.';

  @override
  String get sharedCalendarsSyncedJustNow => 'Synchronisé à l\'instant';

  @override
  String get sharedCalendarsSyncedYesterday => 'Synchronisé hier';

  @override
  String coachMarkStepLabel(int step, int total) {
    return 'Astuce $step sur $total';
  }

  @override
  String sharedCalendarsSyncedMinutes(int minutes) {
    return 'Synchronisé il y a $minutes min';
  }

  @override
  String sharedCalendarsSyncedHours(int hours) {
    return 'Synchronisé il y a $hours h';
  }

  @override
  String sharedCalendarsExplainDetailsNoPrivate(String household) {
    return '$household voit les titres et horaires de tes événements.';
  }

  @override
  String get calendarWhosAroundExpand => 'Voir les horaires de chacun';

  @override
  String get calendarWhosAroundCollapse => 'Afficher moins';

  @override
  String sharedCalendarsSummaryBusy(String household) {
    return '$household : occupé seulement';
  }

  @override
  String sharedCalendarsSummaryDetails(String household) {
    return '$household : avec les titres';
  }

  @override
  String sharedCalendarsSummaryNone(String household) {
    return '$household : non partagé';
  }

  @override
  String get sharedCalendarsSummaryNotShared => 'Non partagé';

  @override
  String get sharedCalendarsShowChoices => 'Afficher les choix de partage';

  @override
  String get sharedCalendarsHideChoices => 'Masquer les choix de partage';

  @override
  String get pinwallPhotoUploading => 'Envoi de la photo…';

  @override
  String get pinwallPhotoUploadFailed =>
      'La photo n\'a pas été envoyée. Appuie pour réessayer.';

  @override
  String get expenseReceiptUploading => 'Envoi du ticket…';

  @override
  String get expenseReceiptUploadFailed => 'Le ticket n\'a pas été envoyé';

  @override
  String needsYouPaidYou(String name, String amount) {
    return '$name t’a payé $amount';
  }

  @override
  String get needsYouPaidYouDetail => 'Confirme une fois reçu';

  @override
  String needsYouPaidYouConfirmed(String name, String amount) {
    return 'Confirmé : $name t’a payé $amount';
  }

  @override
  String shoppingTripItemsDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Courses faites, $count articles',
      one: 'Courses faites, $count article',
    );
    return '$_temp0';
  }

  @override
  String scanReviewAddItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ajouter $count articles',
      one: 'Ajouter $count article',
    );
    return '$_temp0';
  }

  @override
  String scanReviewAddItemsToList(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ajouter $count articles à une liste',
      one: 'Ajouter $count article à une liste',
    );
    return '$_temp0';
  }

  @override
  String get accountDeleteNeedsSync =>
      'Certaines modifications ne sont pas encore synchronisées. Reconnecte-toi à internet, laisse-les se synchroniser, puis supprime ton compte.';

  @override
  String get accountLogoutNeedsSync =>
      'Certaines modifications ne sont pas encore synchronisées. Reconnecte-toi à internet, laisse-les se synchroniser, puis déconnecte-toi.';

  @override
  String accountFailedChangesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count modifications n’ont pas pu être enregistrées',
      one: '1 modification n’a pas pu être enregistrée',
    );
    return '$_temp0';
  }

  @override
  String get accountLogoutFailedChangesBody =>
      'Si tu te déconnectes maintenant, ce qui n’a pas pu être enregistré sera perdu. Vérifie-le pour réessayer ou l’abandonner.';

  @override
  String get accountDeleteFailedChangesBody =>
      'Si tu supprimes ton compte maintenant, ce qui n’a pas pu être enregistré sera perdu. Vérifie-le pour réessayer ou l’abandonner.';

  @override
  String get accountReviewFailedChanges => 'Vérifier les modifications';

  @override
  String get accountLogOutAnyway => 'Se déconnecter quand même';

  @override
  String get accountGuestLogoutTitle => 'Se déconnecter du compte invité ?';

  @override
  String get accountGuestLogoutBody =>
      'Tu ne pourras pas te reconnecter à un compte invité. Crée d\'abord un compte pour garder tes foyers et tout ce qu\'ils contiennent.';

  @override
  String get accountDeleteAnyway => 'Supprimer quand même';

  @override
  String get pinwallCouldNotMoveNote => 'Impossible de déplacer la note.';

  @override
  String get pinwallDeleteNote => 'Supprimer la note';

  @override
  String pinwallPhotosAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos ajoutées',
      one: '$count photo ajoutée',
    );
    return '$_temp0';
  }

  @override
  String get relativeToday => 'aujourd\'hui';

  @override
  String get relativeYesterday => 'hier';

  @override
  String relativeDaysAgo(int count) {
    return 'il y a $count jours';
  }

  @override
  String get notifPrefSectionHow => 'Comment te joindre';

  @override
  String get notifPrefSectionWhat => 'De quoi t\'informer';

  @override
  String get authLoginHeading => 'Content de te revoir';

  @override
  String get authSignupHeading => 'Crée ton compte';

  @override
  String get mealPlanChangeRecipe => 'Changer de recette';

  @override
  String scanReviewAddItemsTo(int count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ajouter $count articles à $list',
      one: 'Ajouter $count article à $list',
    );
    return '$_temp0';
  }

  @override
  String get expenseRowYouPaid => 'Tu as payé';

  @override
  String expenseRowYouOwe(String amount) {
    return 'Tu dois $amount';
  }

  @override
  String expenseRowYouLent(String amount) {
    return 'Tu as avancé $amount';
  }

  @override
  String expenseSettlementPaidYou(String name) {
    return '$name t’a payé';
  }

  @override
  String expenseSettlementYouPaid(String name) {
    return 'Tu as payé $name';
  }

  @override
  String expenseSuggestYouPay(String name) {
    return 'Tu paies $name';
  }

  @override
  String expenseSuggestPaysYou(String name) {
    return '$name te paie';
  }

  @override
  String expenseSuggestPays(String payer, String payee) {
    return '$payer paie $payee';
  }

  @override
  String recipeDetailIngredientCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ingrédients',
      one: '$count ingrédient',
    );
    return '$_temp0';
  }

  @override
  String get expenseRecordShort => 'Enregistrer';

  @override
  String get recurringPaused => 'En pause';

  @override
  String get loadErrorExpenses => 'Impossible de charger les dépenses';

  @override
  String get loadErrorRecurring =>
      'Impossible de charger les dépenses récurrentes';

  @override
  String get loadErrorChores => 'Impossible de charger les tâches';

  @override
  String get loadErrorCalendar => 'Impossible de charger le calendrier';

  @override
  String get authLoginWrongCredentials => 'E-mail ou mot de passe incorrect.';

  @override
  String get authTooManyAttempts =>
      'Trop de tentatives. Attends quelques minutes, puis réessaie.';

  @override
  String get oauthCancelled => 'La connexion a été annulée.';

  @override
  String oauthFailed(String provider) {
    return 'Impossible de se connecter avec $provider. Réessaie ou connecte-toi autrement.';
  }

  @override
  String get oauthEmailUnconfirmed =>
      'Un compte existe déjà avec cette adresse e-mail, mais l\'adresse n\'a jamais été confirmée. Connecte-toi plutôt avec son e-mail et son mot de passe.';

  @override
  String oauthAccountTaken(String provider) {
    return 'Ce compte $provider est déjà lié à un autre compte mitlist. Essaie avec un autre compte $provider.';
  }

  @override
  String get sharedCalendarsUnsupported =>
      'Ce serveur ne propose pas encore les agendas partagés.';

  @override
  String listItemCheckedToast(String name) {
    return 'Coché : $name';
  }

  @override
  String listItemRemovedToast(String name) {
    return 'Retiré : $name';
  }

  @override
  String runningLowCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count choses bientôt épuisées',
      one: '$count chose bientôt épuisée',
    );
    return '$_temp0';
  }

  @override
  String listDetailProgressShort(int done, int total) {
    return '$done sur $total';
  }

  @override
  String get pinwallLinkExpenses => 'Dépenses';

  @override
  String get pinwallDeleteNoteBody => 'Plus personne du foyer ne la verra.';

  @override
  String get notificationsRemoved => 'Notification supprimée';

  @override
  String get choreStarterOpen => 'Choisir parmi les tâches courantes';

  @override
  String get choreStarterTitle => 'Tâches ménagères';

  @override
  String get choreStarterIntro =>
      'Cochez ce dont votre maison a besoin. Chacun son tour, réparti sur la semaine, et tout reste modifiable.';

  @override
  String choreStarterAdd(num count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ajouter $countString tâches',
      one: 'Ajouter 1 tâche',
    );
    return '$_temp0';
  }

  @override
  String choreStarterAdded(num count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString tâches ajoutées',
      one: '1 tâche ajoutée',
    );
    return '$_temp0';
  }

  @override
  String get choreAnyoneTitle => 'Pour qui peut';

  @override
  String get choreDoneLatelyTitle => 'Fait récemment';

  @override
  String get choreComingTitle => 'À venir';

  @override
  String get choreWhenNeeded => 'Quand il le faut';

  @override
  String get chorePutAwayTitle => 'Mises de côté';

  @override
  String get choreNothingToday => 'Rien pour toi aujourd’hui';

  @override
  String choreNothingTodayNext(String chore, String day) {
    return 'Ensuite pour toi : $chore, $day';
  }

  @override
  String choreLastDoneBy(String name, num days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Par $name il y a $daysString jours',
      one: 'Par $name hier',
      zero: 'Par $name aujourd’hui',
    );
    return '$_temp0';
  }

  @override
  String choreLastDoneByWeeks(String name, num weeks) {
    final intl.NumberFormat weeksNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String weeksString = weeksNumberFormat.format(weeks);

    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'Par $name il y a $weeksString semaines',
      one: 'Par $name il y a une semaine',
    );
    return '$_temp0';
  }

  @override
  String choreLastDoneByLong(String name) {
    return 'Par $name il y a longtemps';
  }

  @override
  String choreLastDoneYou(num days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Par toi il y a $daysString jours',
      one: 'Par toi hier',
      zero: 'Par toi aujourd’hui',
    );
    return '$_temp0';
  }

  @override
  String choreLastDoneYouWeeks(num weeks) {
    final intl.NumberFormat weeksNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String weeksString = weeksNumberFormat.format(weeks);

    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'Par toi il y a $weeksString semaines',
      one: 'Par toi il y a une semaine',
    );
    return '$_temp0';
  }

  @override
  String get choreLastDoneYouLong => 'Par toi il y a longtemps';

  @override
  String get choreNotDoneYet => 'Pas encore fait';

  @override
  String get choreWhyAlwaysYou => 'Celle-ci est toujours pour toi.';

  @override
  String choreWhyAlways(String name) {
    return 'C’est toujours $name qui la fait.';
  }

  @override
  String choreWhyRound(String name) {
    return 'On tourne, et c’est au tour de $name.';
  }

  @override
  String get choreWhyLeastYou =>
      'Elle va à qui a eu le moins à faire ces derniers temps. Cette fois, c’est toi.';

  @override
  String choreWhyLeast(String name) {
    return 'Elle va à qui a eu le moins à faire ces derniers temps. Cette fois, c’est $name.';
  }

  @override
  String get choreWhyLotYou => 'C’est tiré au sort, et c’est tombé sur toi.';

  @override
  String choreWhyLot(String name) {
    return 'C’est tiré au sort, et c’est tombé sur $name.';
  }

  @override
  String choreWhyGivenYou(String name) {
    return 'C’était le tour de $name, qui te l’a passé.';
  }

  @override
  String choreWhyGiven(String name, String from) {
    return 'C’était le tour de $from, maintenant c’est celui de $name.';
  }

  @override
  String choreWhyTakenYou(String name) {
    return 'Tu as repris ce tour à $name.';
  }

  @override
  String get choreWhyNobody => 'À personne en particulier. Qui a un moment.';

  @override
  String get choreWhyWaiting =>
      'Elle attend depuis un moment : elle est pour qui peut.';

  @override
  String get choreTurnNotToday => 'Pas aujourd’hui ?';

  @override
  String get choreTurnTomorrow => 'Demain';

  @override
  String get choreTurnNextTime => 'Pas cette fois';

  @override
  String choreTurnDidItBy(String name) {
    return '$name l’a fait';
  }

  @override
  String choreTurnTakesBy(String name) {
    return '$name s’en charge';
  }

  @override
  String get choreTurnTake => 'Je m’en charge';

  @override
  String get choreTurnPlanLabel => 'Rythme';

  @override
  String get chorePutAwayAction => 'Mettre de côté';

  @override
  String get choreTakeUpAction => 'La reprendre';

  @override
  String get chorePutAwayWhy =>
      'Mise de côté pour l’instant. Ce n’est le tour de personne tant que vous ne la reprenez pas.';

  @override
  String choreToastGiven(String chore, String name) {
    return '$chore : $name s’en charge';
  }

  @override
  String choreToastTaken(String chore) {
    return '$chore : tu t’en charges';
  }

  @override
  String choreToastMoved(String chore, String day) {
    return '$chore : $day';
  }

  @override
  String choreToastPutAway(String chore) {
    return '$chore : mise de côté';
  }

  @override
  String choreToastTakenUp(String chore) {
    return '$chore : de retour dans le plan';
  }

  @override
  String choreToastDoneBy(String chore, String name) {
    return '$chore : fait par $name';
  }

  @override
  String get choreSuppliesRunOut =>
      'Il manque quelque chose ? Touche-le et il est sur la liste.';

  @override
  String choreSupplyAdded(String supply, String list) {
    return '$supply est sur $list';
  }

  @override
  String chorePiledUp(num count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString tâches attendent depuis un moment.',
      one: '1 tâche attend depuis un moment.',
    );
    return '$_temp0';
  }

  @override
  String get choreStartAgain => 'Repartir d’aujourd’hui';

  @override
  String get choreStartedAgain => 'Réparties sur les prochains jours';

  @override
  String choreOfferRhythm(String chore, num days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other:
          '$chore : fait à peu près tous les $daysString jours ces temps-ci.',
      one: '$chore : fait à peu près tous les jours ces temps-ci.',
    );
    return '$_temp0';
  }

  @override
  String choreOfferWeekday(String chore, String day, num times) {
    final intl.NumberFormat timesNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String timesString = timesNumberFormat.format(times);

    String _temp0 = intl.Intl.pluralLogic(
      times,
      locale: localeName,
      other: '$chore : fait un $day les $timesString dernières fois.',
      one: '$chore : fait un $day la dernière fois.',
    );
    return '$_temp0';
  }

  @override
  String choreOfferWeekdayYes(String day) {
    return 'La passer au $day';
  }

  @override
  String choreOfferMine(String chore, num times) {
    final intl.NumberFormat timesNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String timesString = timesNumberFormat.format(times);

    String _temp0 = intl.Intl.pluralLogic(
      times,
      locale: localeName,
      other: '$chore : tu l’as fait les $timesString dernières fois.',
      one: '$chore : tu l’as fait la dernière fois.',
    );
    return '$_temp0';
  }

  @override
  String get choreOfferMineYes => 'Toujours moi';

  @override
  String choreOfferPutAway(String chore, num weeks) {
    final intl.NumberFormat weeksNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String weeksString = weeksNumberFormat.format(weeks);

    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: '$chore : personne n’en a eu besoin depuis $weeksString semaines.',
      one: '$chore : personne n’en a eu besoin depuis une semaine.',
    );
    return '$_temp0';
  }

  @override
  String get choreOfferNo => 'Laisser comme ça';

  @override
  String choreOfferTaken(String chore) {
    return '$chore : rythme modifié';
  }

  @override
  String get choreWeeksTitle => 'Les quatre dernières semaines';

  @override
  String get choreWeeksThis => 'Cette semaine';

  @override
  String get choreWeeksEmpty =>
      'Rien pour l’instant. Ce qui est fait s’affiche ici, avec qui l’a fait.';

  @override
  String get choreHowOften => 'Fréquence';

  @override
  String get choreOtherRhythm => 'Autre rythme';

  @override
  String get choreWhichDay => 'Jour';

  @override
  String get choreCollectionDay => 'À sortir le';

  @override
  String choreDidTimes(String chore, num times) {
    final intl.NumberFormat timesNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String timesString = timesNumberFormat.format(times);

    return '$chore ×$timesString';
  }

  @override
  String choreWhyGivenAway(String name) {
    return 'C’était ton tour, maintenant c’est celui de $name.';
  }

  @override
  String choreAxisWeeks(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'il y a $weeks sem.',
      one: 'il y a 1 sem.',
    );
    return '$_temp0';
  }

  @override
  String get choreAxisToday => 'aujourd’hui';

  @override
  String choreShowAll(int count) {
    return 'Tout afficher ($count)';
  }

  @override
  String get choreTurnOtherDay => 'Un autre jour ?';

  @override
  String get choreAroundTitle => 'Dans la maison';

  @override
  String get choreGiveTo => 'Passer le tour à';

  @override
  String get choreDoneByOther => 'Déjà fait par';

  @override
  String get choreEveryHowMany => 'Tous les combien';

  @override
  String get expenseEditTitle => 'Modifier la dépense';

  @override
  String get expenseEditAction => 'Modifier';

  @override
  String get expenseEditSaved => 'Dépense mise à jour';

  @override
  String get expenseEditSplitNeedsServerUpdate =>
      'La répartition pourra être modifiée une fois ce serveur mis à jour.';

  @override
  String get balanceExplainTitle => 'Le détail de ton solde';

  @override
  String get balanceExplainLink => 'Voir le détail';

  @override
  String get balanceExplainEarlier => 'Dépenses et paiements antérieurs';

  @override
  String get balanceExplainWaiting => 'Compté après la synchronisation';

  @override
  String balanceExplainYouPaidOn(String date) {
    return 'Tu as payé · $date';
  }

  @override
  String balanceExplainPaidOn(String name, String date) {
    return '$name a payé · $date';
  }

  @override
  String get balanceExplainEmpty => 'Rien n\'a encore changé ton solde.';

  @override
  String get balanceExplainPooled =>
      'Les soldes sont mis en commun dans le foyer : le moins de paiements possible peut envoyer ton argent à quelqu\'un avec qui tu n\'as jamais partagé de frais. Tout le monde finit quand même à zéro.';

  @override
  String get expenseCreationSplitLikeLastTime =>
      'Partagé comme la dernière fois';

  @override
  String get splitByItemTitle => 'Partager par article';

  @override
  String splitByItemLine(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count articles',
      one: '1 article',
    );
    return 'Partager par article · $_temp0';
  }

  @override
  String splitByItemLineParts(String parts) {
    return 'Par article · $parts';
  }

  @override
  String get splitByItemHint =>
      'Touche les noms pour dire à qui est chaque article. Un article est partagé par tous tant que tu ne le changes pas.';

  @override
  String get monthSpendingTitle => 'Dépenses';

  @override
  String monthSpendingLink(String amount) {
    return 'Dépensé ce mois-ci · $amount';
  }

  @override
  String get monthSpendingLinkPlain => 'Dépenses du mois';

  @override
  String monthSpendingLastMonth(String amount) {
    return '$amount le mois précédent';
  }

  @override
  String monthSpendingNothing(String month) {
    return 'Aucune dépense en $month';
  }

  @override
  String get monthSpendingPrevious => 'Mois précédent';

  @override
  String get monthSpendingNext => 'Mois suivant';

  @override
  String repeatingRow(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Récurrent · $count factures',
      one: 'Récurrent · 1 facture',
    );
    return '$_temp0';
  }

  @override
  String get splitByItemEveryone => 'Tout le monde';

  @override
  String splitByItemSomeMore(String names, int more) {
    return '$names +$more';
  }

  @override
  String get repeatOfferMonthly => 'Ajouté chaque mois ces derniers temps';

  @override
  String get repeatOfferWeekly => 'Ajouté chaque semaine ces derniers temps';

  @override
  String get repeatOfferAction => 'Répéter';

  @override
  String get repeatOfferDismiss => 'Ne plus suggérer ici';

  @override
  String repeatOfferDoneMonthly(String date) {
    return 'Se répète chaque mois à partir du $date';
  }

  @override
  String repeatOfferDoneWeekly(String date) {
    return 'Se répète chaque semaine à partir du $date';
  }

  @override
  String get splitByItemHintMany =>
      'Touche un article pour choisir à qui il est. Un article est partagé par tous tant que tu ne le changes pas.';

  @override
  String get listDetailStartShopping => 'Faire les courses';

  @override
  String listShoppingNow(String name) {
    return '$name fait les courses';
  }

  @override
  String listShoppingNowMore(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count autres personnes',
      one: '1 autre personne',
    );
    return '$name et $_temp0 font les courses';
  }

  @override
  String get groceryCategoryPantry => 'Épicerie';

  @override
  String get groceryCategoryMeat => 'Viande';

  @override
  String get groceryCategoryDairy => 'Produits laitiers';

  @override
  String get groceryCategoryBeverages => 'Boissons';

  @override
  String get groceryCategoryInternational => 'Cuisine du monde';

  @override
  String get groceryCategoryBakery => 'Boulangerie';

  @override
  String get groceryCategoryProduce => 'Fruits et légumes';

  @override
  String get groceryCategorySpreads => 'Pâtes à tartiner';

  @override
  String get groceryCategoryHealth => 'Santé';

  @override
  String get groceryCategoryFlowers => 'Fleurs';

  @override
  String get groceryCategoryPersonalCare => 'Hygiène et beauté';

  @override
  String get groceryCategoryFrozen => 'Surgelés';

  @override
  String get groceryCategoryBaby => 'Bébé';

  @override
  String get groceryCategoryHousehold => 'Entretien';

  @override
  String get groceryCategoryFish => 'Poisson';

  @override
  String get groceryCategorySnacks => 'Snacks';

  @override
  String get groceryCategoryPet => 'Animaux';

  @override
  String get mealPlanShopForWeek => 'Faire les courses de la semaine';

  @override
  String get mealPlanNewListName => 'Courses';

  @override
  String listPlanItemsInto(int count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count articles dans $list',
      one: '1 article dans $list',
    );
    return '$_temp0';
  }

  @override
  String listPlanAlreadyOn(int count) {
    return '$count déjà dans la liste';
  }

  @override
  String get listPlanProbablyHave => 'Sans doute à la maison';

  @override
  String get listPlanBoughtToday => 'Acheté aujourd\'hui';

  @override
  String get listPlanBoughtYesterday => 'Acheté hier';

  @override
  String listPlanBoughtOn(String weekday) {
    return 'Acheté $weekday';
  }

  @override
  String get listPlanStaple => 'Souvent dans le placard';

  @override
  String listPlanSkipped(String recipes) {
    return 'Non lues sur cet appareil, donc omises : $recipes';
  }

  @override
  String listPlanAddButton(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ajouter $count articles',
      one: 'Ajouter 1 article',
      zero: 'Rien à ajouter',
    );
    return '$_temp0';
  }

  @override
  String listPlanAdded(int count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ajoutés à $list',
      one: '1 ajouté à $list',
    );
    return '$_temp0';
  }

  @override
  String listPlanAddedAlready(int count, String list, int already) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ajoutés à $list, $already déjà dedans',
      one: '1 ajouté à $list, $already déjà dedans',
    );
    return '$_temp0';
  }

  @override
  String listPlanAllThere(String list) {
    return 'Tout est déjà dans $list';
  }

  @override
  String get commonOpen => 'Ouvrir';

  @override
  String get recipePlanForDinner => 'Prévoir pour le dîner';

  @override
  String recipePlanOn(String day) {
    return 'Prévoir pour $day';
  }

  @override
  String get recipePlanDinnerPlanned => 'Dîner prévu';

  @override
  String recipePlannedFor(String day) {
    return 'Prévu pour $day';
  }

  @override
  String get cookModeTimerAlarmChannel => 'Minuteurs du mode cuisine';

  @override
  String cookModeTimerDoneStep(int step, String time) {
    return 'Étape $step : minuteur de $time terminé';
  }

  @override
  String recipeSuggestedTagsFrom(String words) {
    return 'Suggérées d’après $words';
  }

  @override
  String recipeSuggestedTagSemantics(String tag, String words) {
    return 'Étiquette suggérée $tag, d’après $words';
  }

  @override
  String get recipeSuggestedTagRemove => 'Retirer';

  @override
  String recipeDuplicateFound(String title) {
    return '« $title » est déjà dans vos recettes.';
  }

  @override
  String get recipeDuplicateOpen => 'L’ouvrir';

  @override
  String get needsYouDueTomorrow => 'À faire demain';

  @override
  String get needsYouTomorrow => 'Demain';

  @override
  String get needsYouKindBill => 'Facture';

  @override
  String needsYouBillDueToday(String amount) {
    return '$amount · à payer aujourd’hui';
  }

  @override
  String needsYouBillDueTomorrow(String amount) {
    return '$amount · à payer demain';
  }

  @override
  String needsYouBillDueOn(String amount, String weekday) {
    return '$amount · à payer $weekday';
  }

  @override
  String get notificationChoresTodayTitle => 'Tes tâches du jour';

  @override
  String notificationChoresTodayBody(String chores) {
    return '$chores';
  }

  @override
  String get aisleVegetables => 'Légumes';

  @override
  String get aisleFruit => 'Fruits';

  @override
  String get aisleHerbs => 'Herbes aromatiques';

  @override
  String get aisleMeatAndFish => 'Boucherie et poissonnerie';

  @override
  String get memberSearchHint => 'Trouver une personne';

  @override
  String get memberSearchNoMatch => 'Personne de ce nom';

  @override
  String memberListShowAll(int count) {
    return 'Afficher les $count';
  }

  @override
  String get memberListShowFewer => 'Afficher moins';

  @override
  String sheetGroupSettingsFormerMembersCount(int count) {
    return 'Anciens membres ($count)';
  }

  @override
  String get expenseCreationSplitEveryone => 'Tout le monde';

  @override
  String get expenseCreationSplitNoOne => 'Personne';

  @override
  String calendarWhosAroundOthersNotSharing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count autres ne partagent pas d\'agenda',
      one: '1 autre ne partage pas d\'agenda',
    );
    return '$_temp0';
  }

  @override
  String get weekStoryTitle => 'Ta semaine à la maison';

  @override
  String weekStoryLastWeek(String parts) {
    return 'La semaine dernière : $parts.';
  }

  @override
  String weekStoryThisWeek(String parts) {
    return 'Cette semaine : $parts.';
  }

  @override
  String weekStoryChoresDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tâches faites',
      one: '1 tâche faite',
    );
    return '$_temp0';
  }

  @override
  String weekStoryItemsBought(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count articles achetés',
      one: '1 article acheté',
    );
    return '$_temp0';
  }

  @override
  String weekStoryMealsHad(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count repas au menu',
      one: '1 repas au menu',
    );
    return '$_temp0';
  }

  @override
  String weekStoryBillToday(String name) {
    return '$name à payer aujourd’hui';
  }

  @override
  String weekStoryBillTomorrow(String name) {
    return '$name à payer demain';
  }

  @override
  String weekStoryBillOn(String name, String day) {
    return '$name à payer $day';
  }

  @override
  String weekStoryChoresAhead(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tâches prévues',
      one: '1 tâche prévue',
    );
    return '$_temp0';
  }

  @override
  String weekStoryMealsAhead(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count repas prévus',
      one: '1 repas prévu',
    );
    return '$_temp0';
  }

  @override
  String get weekStoryLastWeekHeader => 'La semaine dernière';

  @override
  String get weekStoryThisWeekHeader => 'Cette semaine';

  @override
  String get weekStoryQuietWeek => 'Une semaine calme.';

  @override
  String get weekStoryNothingAhead => 'Rien de prévu pour l’instant.';

  @override
  String get listNotifyMe => 'Me prévenir';

  @override
  String listNotifyMeOn(String listName) {
    return 'Tu seras prévenu quand quelqu’un ajoute quelque chose à $listName';
  }

  @override
  String listNotifyMeOff(String listName) {
    return 'Plus de notifications pour $listName';
  }

  @override
  String get listNotifyMeFailed => 'Impossible de modifier. Réessaie.';

  @override
  String notificationListUpdatedSeveralBody(String actorName, int others,
      int count, String listName, String groupName) {
    String _temp0 = intl.Intl.pluralLogic(
      others,
      locale: localeName,
      other: '$others autres personnes',
      one: 'une autre personne',
    );
    return '$actorName et $_temp0 ont ajouté $count éléments à $listName dans $groupName.';
  }

  @override
  String weekStoryGroupTitle(String groupName) {
    return 'Ta semaine dans $groupName';
  }

  @override
  String memberStayTooltip(String name) {
    return 'Quand $name part';
  }

  @override
  String get memberStayTitle => 'Reste jusqu’au';

  @override
  String get memberStayExplain =>
      'Pour un invité ou un sous-locataire. Après son dernier jour, il quitte le foyer comme toute personne qui part : ce qu’il doit ou ce qu’on lui doit reste et peut être réglé, et ses tâches passent aux autres.';

  @override
  String get memberStayPick => 'Choisir un jour';

  @override
  String get memberStayChange => 'Changer le jour';

  @override
  String get memberStayKeep => 'Ne part plus';

  @override
  String memberLeavesOn(String date) {
    return 'Part le $date';
  }

  @override
  String memberStaySet(String name, String date) {
    return '$name part le $date';
  }

  @override
  String memberStaySetYou(String date) {
    return 'Tu pars le $date';
  }

  @override
  String memberStayCleared(String name) {
    return '$name reste';
  }

  @override
  String get memberStayClearedYou => 'Tu restes';

  @override
  String memberStayMany(String names) {
    return 'Partent bientôt : $names';
  }

  @override
  String moneyStaySettleYou(String date) {
    return 'Tu pars le $date. Règle ce qui reste avant de partir.';
  }

  @override
  String moneyStaySettleOne(String name, String date) {
    return '$name part le $date. Réglez ce qui reste avant son départ.';
  }

  @override
  String get notificationStayEndingYouTitle => 'Règle tout avant de partir';

  @override
  String notificationStayEndingYouBody(String groupName) {
    return 'Ton séjour dans $groupName se termine bientôt. Vérifie ton solde et règle ce qui reste.';
  }

  @override
  String notificationStayEndingHousemateTitle(String actorName) {
    return 'Régler avec $actorName';
  }

  @override
  String notificationStayEndingHousemateBody(
      String actorName, String groupName) {
    return '$actorName quitte $groupName bientôt. Réglez ce qui reste avant son départ.';
  }

  @override
  String notificationMovedOutTitle(String groupName) {
    return 'Tu as quitté $groupName ?';
  }

  @override
  String notificationMovedOutBody(
      String actorName, String groupName, String date) {
    return '$actorName indique que tu as quitté $groupName. Tu pars le $date, sauf si tu y vis encore.';
  }

  @override
  String notificationMemberClaimTitle(String actorName) {
    return '$actorName est ici deux fois ?';
  }

  @override
  String notificationMemberClaimBody(
      String actorName, String guestName, String groupName) {
    return '$actorName dit que le compte invité $guestName dans $groupName était le sien, sur un autre téléphone. Dis si c’est vrai dans les réglages du foyer.';
  }

  @override
  String get notificationMemberClaimYouTitle => 'C’est encore toi ?';

  @override
  String notificationMemberClaimYouBody(String actorName, String groupName) {
    return '$actorName dit que ce compte invité dans $groupName était le sien. S’il est à toi, ouvre mitlist et il reste à toi.';
  }

  @override
  String get recurringSplitEveryone => 'Partagé entre tous ceux qui vivent ici';

  @override
  String activityAddedManyToList(int count, String list, String when) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count articles ajoutés',
      one: '1 article ajouté',
    );
    return '$_temp0 à $list · $when';
  }

  @override
  String activityTickedOff(String name, String list, String when) {
    return 'Coché sur $list : $name · $when';
  }

  @override
  String activityTickedOffMany(int count, String list, String when) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count articles cochés',
      one: '1 article coché',
    );
    return '$_temp0 sur $list · $when';
  }

  @override
  String activityDeletedExpense(String name, String amount, String when) {
    return 'Dépense supprimée : $name ($amount) · $when';
  }

  @override
  String activityDeletedExpenseGeneric(String when) {
    return 'Une dépense supprimée · $when';
  }

  @override
  String activityPaid(String name, String amount, String when) {
    return 'Payé $amount à $name · $when';
  }

  @override
  String activityConfirmedPaymentFrom(String amount, String name, String when) {
    return 'Confirmé : $amount de $name · $when';
  }

  @override
  String activityConfirmedPaymentTo(String name, String amount, String when) {
    return 'Confirmé : $amount payés à $name · $when';
  }

  @override
  String activityDeclinedPaymentFrom(String amount, String name, String when) {
    return 'Refusé : $amount de $name · $when';
  }

  @override
  String activityDeclinedPaymentTo(String name, String amount, String when) {
    return 'Contesté : $amount payés à $name · $when';
  }

  @override
  String get activityYouObject => 'toi';

  @override
  String activitySkippedChore(String name, String when) {
    return 'Tour passé : $name · $when';
  }

  @override
  String activityMovedChore(String name, String day, String when) {
    return 'Déplacé au $day : $name · $when';
  }

  @override
  String activityHandedOnChore(String name, String person, String when) {
    return 'Confié à $person : $name · $when';
  }

  @override
  String activityHandedOnChoreToYou(String name, String when) {
    return 'T\'a confié $name · $when';
  }

  @override
  String activityPinnedNote(String text, String when) {
    return 'Note épinglée : $text · $when';
  }

  @override
  String activityPinnedNoteGeneric(String when) {
    return 'Une note épinglée · $when';
  }

  @override
  String get hubActivitySeeAll => 'Tout voir';

  @override
  String get activityFeedLoadMoreError => 'Impossible de charger la suite.';

  @override
  String get tabIntroChoresTurns =>
      'Les tâches tournent. À qui le tour de sortir les poubelles ?';

  @override
  String get tabIntroChoresSolo =>
      'Les tâches reviennent toutes seules. On commence par les poubelles ?';

  @override
  String get tabIntroChoresSoloAction => 'Poubelles chaque semaine';

  @override
  String tabIntroChoresAdded(String chore, String name) {
    return 'Tâche ajoutée : $chore. $name commence.';
  }

  @override
  String tabIntroChoresAddedYou(String chore) {
    return 'Tâche ajoutée : $chore. Tu commences.';
  }

  @override
  String get tabIntroMoney =>
      'Tu as payé quelque chose pour la maison ? Ajoute-le, le partage se fait tout seul.';

  @override
  String get tabIntroKitchen =>
      'Commence par un plat que tu cuisines souvent : le menu de la semaine et la liste de courses en découlent.';

  @override
  String get tabIntroCalendar =>
      'Partage ton agenda pour voir quand tout le monde est là. Tu choisis ce que les autres voient.';

  @override
  String get coldStartHouseholdName => 'Maison';

  @override
  String get coldStartListName => 'Courses';

  @override
  String get coldStartComposerHint => 'De quoi as-tu besoin ?';

  @override
  String get coldStartHaveInvite => 'Invitation';

  @override
  String get coldStartSignIn => 'Connexion';

  @override
  String get coldStartOffline =>
      'Enregistré sur ce téléphone. Il rejoindra ton foyer dès que tu seras en ligne.';

  @override
  String get coldStartRefused =>
      'Cette liste n\'est que sur ce téléphone. Avec un compte, tu la gardes et tu peux la partager.';

  @override
  String get stapleMilk => 'Lait';

  @override
  String get stapleBread => 'Pain';

  @override
  String get stapleEggs => 'Œufs';

  @override
  String get stapleButter => 'Beurre';

  @override
  String get stapleBananas => 'Bananes';

  @override
  String get stapleCoffee => 'Café';

  @override
  String listStapleAdd(String item) {
    return 'Ajouter $item';
  }

  @override
  String get haveInviteTitle => 'J\'ai une invitation';

  @override
  String get haveInviteContinue => 'Continuer';

  @override
  String joinPreviewHousehold(String household, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count personnes',
      one: '1 personne',
    );
    return 'Tu vas rejoindre $household · $_temp0';
  }

  @override
  String joinPreviewInviter(String inviter, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count personnes',
      one: '1 personne',
    );
    return 'Tu vas rejoindre le foyer de $inviter · $_temp0';
  }

  @override
  String get shareCopied => 'Copié. Colle-le dans un message.';

  @override
  String get shareCopyByHand => 'À copier et envoyer';

  @override
  String listShareHeader(String list) {
    return 'Sur notre liste « $list » :';
  }

  @override
  String listShareMore(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '…et $count autres',
      one: '…et 1 autre',
    );
    return '$_temp0';
  }

  @override
  String listShareJoin(String link) {
    return 'Ajoute des choses avec moi sur mitlist : $link';
  }

  @override
  String listShareSpokenCode(String code) {
    return 'Ou ouvre mitlist et saisis le code $code.';
  }

  @override
  String get yourNameTitle => 'Comment veux-tu qu\'on t\'appelle ?';

  @override
  String get yourNameBody =>
      'Tes colocataires voient ce nom à côté de ce que tu ajoutes.';

  @override
  String get yourNameSave => 'Continuer';

  @override
  String inviteCodeScreenTitle(String household) {
    return 'Rejoindre $household';
  }

  @override
  String get inviteCodeScreenSay =>
      'Scanne ceci ou saisis ces lettres dans mitlist :';

  @override
  String get inviteCodeScreenType =>
      'Scanne ceci ou saisis ce code dans mitlist :';

  @override
  String get inviteCodeScreenValid => 'Valable 48 heures.';

  @override
  String saveAccountTitle(String household) {
    return 'Garde $household en sécurité';
  }

  @override
  String get saveAccountBody =>
      'Enregistre ton compte pour pouvoir revenir sur un nouveau téléphone. Tes listes restent telles quelles.';

  @override
  String get handoverTitle => 'mitlist sur un autre appareil';

  @override
  String get handoverPageTitle => 'Autre appareil';

  @override
  String handoverRowValue(String name) {
    return 'Ton téléphone ou ton ordinateur, et tu restes $name';
  }

  @override
  String handoverIntroPhoneBrowser(String name) {
    return 'Installe l’application, reviens ici et ouvre-la. Tu continues en tant que $name, avec tout ce que tu as ici.';
  }

  @override
  String handoverIntroScan(String name) {
    return 'Scanne ceci avec l’appareil photo de ton téléphone. Tu y continues en tant que $name, avec tout ce que tu as ici.';
  }

  @override
  String handoverIntroApp(String address, String signIn, String device) {
    return 'Sur un ordinateur, ouvre $address, choisis « $signIn », puis « $device », et tape ce code.';
  }

  @override
  String get handoverOtherPhone =>
      'Avec un autre téléphone, scanne-le avec l’appareil photo.';

  @override
  String get handoverGetApp => 'Installer l’application';

  @override
  String handoverOpenApp(String name) {
    return 'Ouvrir l’application en tant que $name';
  }

  @override
  String handoverTypeCode(String signIn, String device) {
    return 'Ou ouvre l’application, choisis « $signIn », puis « $device », et tape ce code :';
  }

  @override
  String handoverOnce(String time) {
    return 'Il sert une fois, jusqu’à $time. Ne le montre à personne : qui l’utilise devient toi.';
  }

  @override
  String get handoverRanOut => 'Ce code a expiré.';

  @override
  String get handoverNewCode => 'Nouveau code';

  @override
  String handoverTaken(String name) {
    return 'Tu es aussi $name sur ton autre appareil.';
  }

  @override
  String handoverNotYou(String button) {
    return 'Ce n’était pas toi ? Choisis « $button ».';
  }

  @override
  String get signOutOthers => 'Se déconnecter partout ailleurs';

  @override
  String get signOutOthersBody =>
      'Tous les autres téléphones et navigateurs où tu utilises mitlist sont déconnectés aussitôt. Ici, tu restes connecté.';

  @override
  String get signOutOthersGuest =>
      'Pour y revenir, il te faudra un nouveau code d’ici.';

  @override
  String get signOutOthersDone => 'Déconnecté partout ailleurs';

  @override
  String handoverAskTitle(String name) {
    return 'Continuer en tant que $name ?';
  }

  @override
  String get handoverAskTitlePlain => 'Continuer ici ?';

  @override
  String handoverAskWith(String households) {
    return 'Avec $households, exactement comme sur ton autre appareil.';
  }

  @override
  String handoverAskButton(String name) {
    return 'Continuer en tant que $name';
  }

  @override
  String get handoverAskButtonPlain => 'Continuer ici';

  @override
  String handoverNotYours(String name) {
    return 'Tu n’es pas $name ? Alors ne continue pas : demande une invitation à $name.';
  }

  @override
  String get handoverLeavesList =>
      'La liste commencée sur cet appareil disparaît : elle n’a jamais été liée à un compte.';

  @override
  String handoverLeavesAccount(String other) {
    return '$other est connecté ici en ce moment et sera déconnecté.';
  }

  @override
  String handoverAlready(String name) {
    return 'Ici, tu es déjà $name.';
  }

  @override
  String get handoverOpen => 'Ouvrir mitlist';

  @override
  String get handoverGoneTitle => 'Ce code ne marche plus';

  @override
  String handoverGoneBody(String page) {
    return 'Un code sert une fois, pendant dix minutes. Prends-en un nouveau sur l’autre appareil : ouvre ton profil, puis « $page ».';
  }

  @override
  String get handoverUseCode => 'Code de ton autre appareil';

  @override
  String handoverUseCodeHint(String page) {
    return 'Sur l’appareil où tu utilises mitlist, ouvre ton profil, puis « $page ».';
  }

  @override
  String get saveAccountInApp => 'Continuer dans l’application';

  @override
  String saveAccountLine(String household) {
    return 'Garde $household en sécurité : enregistre ton compte';
  }

  @override
  String get saveAccountAction => 'Enregistrer le compte';

  @override
  String get inviteExpiredNewCode => 'J’ai un code plus récent';

  @override
  String get inviteExpiredOwnList => 'Commencer ma propre liste';

  @override
  String guestBackTitle(String name) {
    return 'Content de te revoir, $name';
  }

  @override
  String get guestBackBody =>
      'Tu étais ici sans compte, donc cet appareil ne peut pas te reconnecter. Ouvre une invitation de ton foyer, ou saisis un code d’un autre appareil où tu utilises mitlist.';

  @override
  String get guestBackEnterCode => 'Saisir un code';

  @override
  String sameNameAsk(String name) {
    return 'Il y a déjà $name ici. C’était toi, sur un autre appareil ?';
  }

  @override
  String get sameNameNo => 'Non, quelqu’un d’autre';

  @override
  String saveAccountLineBrowser(String name) {
    return 'Seul ce navigateur sait que tu es $name. Enregistre ton compte pour pouvoir toujours revenir.';
  }

  @override
  String get saveAccountBodyBrowser =>
      'Un navigateur peut t’oublier, par exemple quand ses données sont effacées. Avec un compte enregistré, tu peux toujours revenir. Tes listes restent telles quelles.';

  @override
  String listShareWaiting(String day) {
    return 'Personne n’a encore rejoint. Le lien que tu as envoyé marche jusqu’au $day.';
  }

  @override
  String get listShareRanOut =>
      'Personne n’a rejoint, et le lien que tu as envoyé a expiré. En envoyer un nouveau ?';

  @override
  String get listShareAgain => 'Partager à nouveau';

  @override
  String listPeopleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count personnes partagent cette liste',
      one: 'Il n\'y a que toi',
    );
    return '$_temp0';
  }

  @override
  String get listStartedJustNow => 'à l\'instant';

  @override
  String listStartedMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'il y a $count min',
      one: 'il y a 1 min',
    );
    return '$_temp0';
  }

  @override
  String listStartedHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count heures',
      one: '1 heure',
    );
    return 'il y a $_temp0';
  }

  @override
  String listStartedDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'il y a $count jours',
      one: 'hier',
    );
    return '$_temp0';
  }

  @override
  String listStartedWhen(String when) {
    return 'Créée $when';
  }

  @override
  String listStartedBy(String name, String when) {
    return '$name a créé la liste · $when';
  }

  @override
  String listStartedByYou(String when) {
    return 'Tu as créé la liste · $when';
  }

  @override
  String get listSomeone => 'Quelqu\'un';

  @override
  String listMemberJoined(String name) {
    return '$name a rejoint le foyer';
  }

  @override
  String listMemberJoinedAdded(String name, String item) {
    return '$name a rejoint le foyer · a ajouté $item';
  }

  @override
  String listNotifyAsk(String name, String item) {
    return '$name a ajouté $item. Être prévenu de ce genre de changement ?';
  }

  @override
  String listNotifyAskSomeone(String item) {
    return 'Quelqu\'un a ajouté $item. Être prévenu de ce genre de changement ?';
  }

  @override
  String get listNotifyAskYes => 'Activer les notifications';

  @override
  String get listShareLine => 'Avec qui vis-tu ? Partage-leur cette liste.';

  @override
  String get listShareAction => 'Partager la liste';

  @override
  String get listShowCodeAction => 'Afficher un code';

  @override
  String get listShareJustMe => 'Juste moi';

  @override
  String get listShareJustMeDone =>
      'C\'est noté. Pour la partager plus tard, ouvre le menu de la liste.';

  @override
  String get listSignInInsteadTitle => 'Se connecter à un autre compte ?';

  @override
  String get listSignInInsteadBody =>
      'Cette liste appartient au compte invité que tu utilises. En te connectant, tu la laisses derrière toi.';

  @override
  String get listSplitShopLine => 'Partager ces courses avec le foyer ?';

  @override
  String get listSplitShopAction => 'Partager';

  @override
  String listNameAsk(String name) {
    return 'Tes colocataires te voient comme $name.';
  }

  @override
  String get listNameAskAction => 'Ajouter ton nom';

  @override
  String movedOutAskLine(String name, String date) {
    return '$name dit que tu as déménagé. Tu pars le $date';
  }

  @override
  String get movedOutAskStillHere => 'J’habite toujours ici';

  @override
  String get movedOutAskConfirm => 'C’est exact';

  @override
  String get movedOutStillHereDone => 'C’est noté : tu habites toujours ici';

  @override
  String movedOutSheetTitle(String name) {
    return '$name a déménagé ?';
  }

  @override
  String movedOutSheetBody(String name, String date) {
    return 'On prévient $name, qui a 7 jours pour répondre « J’habite toujours ici ». Sans réponse, son dernier jour sera le $date.';
  }

  @override
  String get movedOutSheetMoney =>
      'Ses comptes restent visibles et peuvent toujours être réglés.';

  @override
  String get movedOutSheetConfirm => 'Oui, c’est le cas';

  @override
  String movedOutAskedToast(String name, String date) {
    return '$name a jusqu’au $date pour répondre';
  }

  @override
  String get movedOutWithdraw => 'Retirer';

  @override
  String movedOutWithdrawnToast(String name) {
    return '$name reste';
  }

  @override
  String get memberRestoreAction => 'Réintégrer';

  @override
  String memberRestoredToast(String name) {
    return '$name est de retour';
  }

  @override
  String memberLastHere(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Dernière visite il y a $count jours',
      one: 'Dernière visite hier',
    );
    return '$_temp0';
  }

  @override
  String memberMovedIn(String month) {
    return 'Ici depuis $month';
  }

  @override
  String memberAskedMovedOut(String date) {
    return 'A déménagé ? Part le $date';
  }

  @override
  String get memberMovedOutAction => 'A déménagé';

  @override
  String formerMoneyTitle(String name) {
    return 'Tes comptes avec $name';
  }

  @override
  String get formerMoneyIntro =>
      'Tu n’habites plus ici. Tu vois toujours ce que tu dois et ce qu’on te doit, et tu peux régler.';

  @override
  String get formerMoneyPayments => 'Paiements';

  @override
  String get formerMoneyExpenses => 'Dépenses qui te concernent';

  @override
  String get formerHouseholdsSection => 'Foyers que tu as quittés';

  @override
  String activityRemovedMember(String person, String when) {
    return '$person ne fait plus partie du foyer · $when';
  }

  @override
  String activityRestoredMember(String person, String when) {
    return '$person fait de nouveau partie du foyer · $when';
  }

  @override
  String activityAskedMovedOut(String person, String when) {
    return 'Signalé : $person a déménagé · $when';
  }

  @override
  String activityAskedMovedOutYou(String when) {
    return 'Dit que tu as déménagé · $when';
  }

  @override
  String activityStillLivesHere(String when) {
    return 'Toujours là · $when';
  }

  @override
  String activityMovedOutWithdrawn(String person, String when) {
    return '$person reste finalement · $when';
  }

  @override
  String activityHouseholdRenamed(String name, String when) {
    return 'Foyer renommé : $name · $when';
  }

  @override
  String activityHouseholdEdited(String when) {
    return 'Réglages du foyer modifiés · $when';
  }

  @override
  String activitySectionEdited(String name, String when) {
    return 'Section modifiée : $name · $when';
  }

  @override
  String get memberClaimAction => 'C’était moi';

  @override
  String get memberClaimTakeBack => 'Annuler';

  @override
  String get memberClaimReview => 'Voir';

  @override
  String get memberClaimMineWaiting =>
      'Tu as dit que c’était toi, un colocataire le confirme';

  @override
  String memberClaimMineOn(String date) {
    return 'Tu as dit que c’était toi, à toi le $date';
  }

  @override
  String memberClaimTheirs(String person) {
    return '$person dit que c’était son compte';
  }

  @override
  String memberClaimLine(String person, String guest) {
    return '$person dit que le compte invité $guest était le sien, sur un autre téléphone.';
  }

  @override
  String thatWasMeTitle(String guest) {
    return '$guest, c’était toi ?';
  }

  @override
  String thatWasMeConfirmTitle(String person) {
    return '$person est ici deux fois ?';
  }

  @override
  String thatWasMeIntro(String guest) {
    return 'Si tu as utilisé mitlist en tant que $guest sur un autre téléphone, tout ce que $guest a fait ici devient à toi.';
  }

  @override
  String thatWasMeConfirmIntro(String person, String guest) {
    return '$person dit que le compte invité $guest était le sien, sur un autre téléphone. Si c’est vrai, tout ce qui a été fait ici avec ce compte revient à $person.';
  }

  @override
  String get thatWasMeMovesLabel => 'Ce qui passe';

  @override
  String thatWasMeItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count articles sur des listes',
      one: '1 article sur une liste',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeExpenses(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dépenses',
      one: '1 dépense',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeChores(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tâches à faire',
      one: '1 tâche à faire',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeRecipes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recettes',
      one: '1 recette',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeNotes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count notes',
      one: '1 note',
    );
    return '$_temp0';
  }

  @override
  String get thatWasMeNothing => 'Rien d’autre que sa place ici';

  @override
  String thatWasMeBalanceOwed(String guest, String amount) {
    return 'On doit $amount à $guest';
  }

  @override
  String thatWasMeBalanceOwes(String guest, String amount) {
    return '$guest doit $amount';
  }

  @override
  String thatWasMeBalanceEven(String guest) {
    return '$guest est à jour';
  }

  @override
  String get thatWasMeBalanceNoteYou =>
      'Cela s’ajoute à ton solde. Les paiements entre vous deux sont supprimés.';

  @override
  String thatWasMeBalanceNoteThem(String person) {
    return 'Cela s’ajoute au solde de $person. Les paiements entre les deux sont supprimés.';
  }

  @override
  String thatWasMeMovedInYou(String date) {
    return 'Ton arrivée compte à partir de $date.';
  }

  @override
  String thatWasMeMovedInThem(String person, String date) {
    return 'L’arrivée de $person compte à partir de $date.';
  }

  @override
  String thatWasMeWaits(String guest) {
    return 'Un colocataire le confirme. Si $guest utilise de nouveau mitlist, c’est annulé.';
  }

  @override
  String thatWasMeCompletesOn(String date, String guest) {
    return 'Cela se fait le $date, sauf si $guest utilise de nouveau mitlist.';
  }

  @override
  String thatWasMeEarlier(String name) {
    return '$name (avant)';
  }

  @override
  String get thatWasMeNoUndo => 'C’est définitif.';

  @override
  String get thatWasMeYes => 'Oui, c’était moi';

  @override
  String thatWasMeConfirmYes(String person) {
    return 'Oui, c’était $person';
  }

  @override
  String get thatWasMeConfirmNo => 'Non';

  @override
  String get thatWasMeAskedToast => 'Tes colocataires sont prévenus';

  @override
  String thatWasMePairToast(String date) {
    return 'Cela se fait le $date';
  }

  @override
  String thatWasMeMergedToast(String person) {
    return 'Un seul compte maintenant : $person';
  }

  @override
  String get thatWasMeRefusedToast => 'Rien ne change';

  @override
  String get thatWasMeTakenBackToast => 'Annulé';

  @override
  String thatWasMeSeenRecently(String guest) {
    return '$guest a utilisé mitlist dans la dernière heure : ce compte sert encore.';
  }

  @override
  String thatWasMeReturned(String guest) {
    return '$guest a utilisé mitlist depuis : c’est quelqu’un d’autre.';
  }

  @override
  String thatWasMeRefusedRecently(String guest) {
    return 'Un colocataire a dit non pour $guest récemment. Tu pourras redemander dans un mois.';
  }

  @override
  String activityClaimedMember(String person, String when) {
    return '« C’était moi » : $person · $when';
  }

  @override
  String activityMergedMember(String person, String when) {
    return 'La même personne que $person · $when';
  }

  @override
  String get accountGuestSaveRow => 'Enregistrer ton compte';

  @override
  String get accountSwitchHousehold => 'Changer de foyer';

  @override
  String get accountNotificationsRow => 'Notifications';

  @override
  String get accountConnectionsRow => 'Connexions';

  @override
  String get accountAccountSection => 'Compte';

  @override
  String get accountYourDataRow => 'Tes données';

  @override
  String get accountYourDataRowValue =>
      'Export, confidentialité, suppression du compte';

  @override
  String get accountYourDataTitle => 'Tes données';

  @override
  String get accountAboutSupportRow => 'À propos et aide';

  @override
  String householdChoreZonesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count zones',
      one: '1 zone',
      zero: 'Aucune pour l’instant',
    );
    return '$_temp0';
  }

  @override
  String householdSectionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sections',
      one: '1 section',
      zero: 'Aucune pour l’instant',
    );
    return '$_temp0';
  }

  @override
  String momentListFinished(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Tout y est, les $count.',
      one: 'Tout y est.',
    );
    return '$_temp0';
  }

  @override
  String momentListFinishedWith(num count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Tout y est, les $count, avec $name.',
      one: 'Tout y est, avec $name.',
    );
    return '$_temp0';
  }

  @override
  String momentListFinishedTogether(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Tout y est, les $count, grâce à vous tous.',
      one: 'Tout y est, grâce à vous tous.',
    );
    return '$_temp0';
  }

  @override
  String momentTripFinished(num count, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count choses',
      one: 'Une chose',
    );
    return 'Voilà les courses. $_temp0, $total.';
  }

  @override
  String momentTripFinishedNoTotal(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count choses prises.',
      one: 'Une chose prise.',
    );
    return 'Voilà les courses. $_temp0';
  }

  @override
  String momentScanAdded(num count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count choses ajoutées à $list.',
      one: 'Une chose ajoutée à $list.',
    );
    return '$_temp0';
  }

  @override
  String momentTickedBy(String item, String name) {
    return '$item, coché par $name';
  }

  @override
  String get momentDayToday => 'aujourd’hui';

  @override
  String get momentDayTomorrow => 'demain';

  @override
  String get momentChoresWeekDone => 'Tout est fait pour cette semaine.';

  @override
  String momentChoreDoneBy(String chore, String name) {
    return '$chore, fait par $name';
  }

  @override
  String momentBalanceEven(String name) {
    return '$name et toi, vous êtes quittes.';
  }

  @override
  String get momentBalanceEvenAll => 'Tu es quitte avec tout le monde.';

  @override
  String momentPaidYou(String name, String amount) {
    return '$name t’a payé $amount';
  }

  @override
  String get momentCookFirst => 'Cuisiné ici pour la première fois.';

  @override
  String momentCookTimes(String nth) {
    return 'Cuisiné ici pour la $nth fois.';
  }

  @override
  String momentCookedOn(String date) {
    return 'Cuisiné le $date';
  }

  @override
  String momentDinnersPlanned(String day) {
    return 'Dîners prévus jusqu’à $day.';
  }

  @override
  String get momentKeepsakeMonth => 'Ici depuis un mois.';

  @override
  String momentKeepsakeYears(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ici depuis $count ans.',
      one: 'Ici depuis un an.',
    );
    return '$_temp0';
  }

  @override
  String momentKeepsakeCooks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cuisiné ici $count fois.',
      one: 'Cuisiné ici une fois.',
    );
    return '$_temp0';
  }

  @override
  String get momentKeepsakeTakeDown => 'Retirer';

  @override
  String get momentPinned => 'Épinglée.';

  @override
  String momentPinnedBy(String name) {
    return '$name l’a épinglée.';
  }

  @override
  String momentMovedBy(String name) {
    return '$name l’a déplacée.';
  }

  @override
  String momentLineForMeal(String day, String recipe) {
    return 'pour $day : $recipe';
  }

  @override
  String momentLineForMealToday(String recipe) {
    return 'pour aujourd’hui : $recipe';
  }

  @override
  String momentMealAllIn(String day, String recipe) {
    return 'Tout est là pour $day : $recipe.';
  }

  @override
  String momentMealAllInToday(String recipe) {
    return 'Tout est là pour aujourd’hui : $recipe.';
  }

  @override
  String get momentMealAllInLabel => 'Tout est là';

  @override
  String momentLeftoversOffer(String recipe) {
    return 'Les restes de $recipe pour midi ?';
  }

  @override
  String get momentLeftoversPlan => 'Prévoir pour midi';

  @override
  String momentShopInBalance(String list, String day) {
    return '+ $list, $day';
  }

  @override
  String momentReceiptTicked(num count, String list, String amount) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Le ticket a coché $count articles dans $list et partagé $amount.',
      one: 'Le ticket a coché un article dans $list et partagé $amount.',
    );
    return '$_temp0';
  }

  @override
  String momentReceiptTickedLists(num count, String amount) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Le ticket a coché $count articles dans les listes et partagé $amount.',
      one: 'Le ticket a coché un article dans les listes et partagé $amount.',
    );
    return '$_temp0';
  }

  @override
  String get momentSuppliesIn => 'Fournitures achetées';

  @override
  String momentRippleRotaFrom(String name, String day) {
    return '$name rejoint le roulement dès $day.';
  }

  @override
  String momentRippleRotaNow(String name) {
    return '$name rejoint le roulement.';
  }

  @override
  String momentRippleTurnsPassed(String name) {
    return 'Les tours de $name passent maintenant aux autres.';
  }

  @override
  String momentRippleAwayLater(String name, String start, String end) {
    return '$name s’absente du $start au $end ; ses tours passent aux autres.';
  }

  @override
  String momentRippleAway(String name, String date) {
    return '$name s’absente jusqu’au $date ; ses tours passent aux autres.';
  }

  @override
  String momentRippleBillsJoin(String name) {
    return 'Les factures récurrentes incluent $name dès la prochaine.';
  }

  @override
  String momentRippleBillsLeave(String name) {
    return 'Les factures récurrentes continuent sans $name dès la prochaine.';
  }

  @override
  String get listItemTickedByReceipt => 'Coché par le ticket';

  @override
  String get listItemReceiptOpen => 'Ouvrir la dépense';

  @override
  String momentAwayHandedDay(String name, String day) {
    return '$name s’absente : ce tour-ci est pour toi jusqu’à $day.';
  }

  @override
  String momentAwayHandedDate(String name, String date) {
    return '$name s’absente : ce tour-ci est pour toi jusqu’au $date.';
  }

  @override
  String get momentAwayBack => 'Tes tours te reviennent.';

  @override
  String get errorServerOlder =>
      'Ce serveur utilise une version de mitlist plus ancienne que l’appli. Demande à la personne qui le gère de le mettre à jour.';

  @override
  String get errorAppOlder =>
      'Ce serveur utilise une version de mitlist plus récente que l’appli. Mets l’appli à jour.';

  @override
  String get serverOlderNote =>
      'Plus ancien que cette appli : il manque des choses jusqu’à sa mise à jour';

  @override
  String get serverAppOlderNote =>
      'Plus récent que cette appli : mets l’appli à jour';

  @override
  String connectTitle(String host) {
    return 'Utiliser $host ?';
  }

  @override
  String get connectInvite => 'On t’y invite dans un foyer.';

  @override
  String connectBody(String current) {
    return 'C’est un serveur mitlist. L’appli l’utilisera à la place de $current.';
  }

  @override
  String get connectBodyFirst =>
      'C’est un serveur mitlist. L’appli l’utilisera.';

  @override
  String connectSignedIn(String current) {
    return 'Ta session sur $current se ferme sur ce téléphone. Ce que tu y as y reste.';
  }

  @override
  String connectGuest(String current) {
    return 'Tu utilises $current sans compte : tu ne pourras plus retrouver tes listes là-bas.';
  }

  @override
  String connectNeedsHttps(String url) {
    return 'L’appli mobile n’utilise que des adresses en https://. Ouvre plutôt $url dans le navigateur de ton téléphone.';
  }

  @override
  String get connectButton => 'Se connecter';

  @override
  String get connectPhoneTitle => 'mitlist sur ton téléphone';

  @override
  String get connectPhoneScan =>
      'Installe l’appli mitlist depuis l’App Store ou Google Play. Scanne ensuite ce code avec l’appareil photo du téléphone.';

  @override
  String get connectPhoneScanHttp =>
      'Scanne ce code avec l’appareil photo du téléphone pour ouvrir mitlist dans son navigateur. L’appli mobile a besoin d’une adresse en https://.';

  @override
  String get connectPhoneHere =>
      'Installe l’appli mitlist depuis l’App Store ou Google Play, puis reviens ici et ouvre-la. Elle utilisera ce serveur.';

  @override
  String get connectStayInBrowser => 'Continuer dans le navigateur';

  @override
  String get serverScanButton => 'Scanner un code';

  @override
  String get serverStatusTitle => 'Ton serveur';

  @override
  String get serverStatusAllWell => 'Tout va bien.';

  @override
  String serverStatusToLookAt(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count choses demandent ton attention.',
      one: 'Une chose demande ton attention.',
    );
    return '$_temp0';
  }

  @override
  String get serverStatusOnlyYou => 'Personne d’autre ne voit cette page.';

  @override
  String get serverStatusFailed => 'Impossible d’interroger le serveur.';

  @override
  String get serverBackupNow => 'Sauvegarder maintenant';

  @override
  String get serverBackupStarted => 'Sauvegarde lancée.';

  @override
  String get serverBackupRefused =>
      'La sauvegarde n’a pas pu démarrer. ./mitlist backup sur le serveur dit pourquoi.';

  @override
  String get serverCheckAddress => 'Adresse';

  @override
  String serverAddressOk(String url) {
    return 'On ouvre mitlist à l’adresse $url.';
  }

  @override
  String serverAddressUnreachable(String url) {
    return 'Le serveur ne peut pas ouvrir $url lui-même. Si un téléphone sans Wi-Fi y arrive, tout va bien. Sinon, vérifie MITLIST_URL.';
  }

  @override
  String serverAddressOther(String url) {
    return 'Autre chose répond à $url. Vérifie MITLIST_URL et vers où pointe l’adresse.';
  }

  @override
  String get serverCheckHttps => 'HTTPS';

  @override
  String get serverHttpsNone =>
      'Désactivé. L’appli mobile, l’appareil photo et les notifications en ont besoin. Tailscale est le plus rapide.';

  @override
  String get serverHttpsBad =>
      'Le certificat n’est pas valide. Regarde du côté du proxy ou du tunnel qui le crée.';

  @override
  String serverHttpsSoon(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other:
          'Le certificat expire dans $days jours et n’a pas été renouvelé. Regarde ce qui le crée.',
      one:
          'Le certificat expire demain et n’a pas été renouvelé. Regarde ce qui le crée.',
    );
    return '$_temp0';
  }

  @override
  String get serverCheckLive => 'Mises à jour en direct';

  @override
  String get serverLiveOk =>
      'Les changements arrivent aussitôt sur les autres téléphones.';

  @override
  String get serverLiveBuffered =>
      'Le proxy placé devant retient les changements. Désactive sa mise en tampon des réponses.';

  @override
  String get serverCheckDatabase => 'Base de données';

  @override
  String serverDatabaseOk(String size) {
    return 'En marche, $size.';
  }

  @override
  String get serverDatabaseDown =>
      'En panne. Lance ./mitlist doctor sur le serveur.';

  @override
  String get serverCheckStorage => 'Photos et disque';

  @override
  String serverStorageOk(String size) {
    return '$size libres.';
  }

  @override
  String serverStorageLow(String size) {
    return 'Plus que $size libres. Fais de la place sur le serveur.';
  }

  @override
  String get serverStorageS3 => 'Dans ton stockage S3.';

  @override
  String get serverStorageOff =>
      'Les photos ne peuvent pas être enregistrées. Lance ./mitlist doctor sur le serveur.';

  @override
  String get serverCheckBackup => 'Sauvegardes';

  @override
  String serverBackupOk(String when, String size) {
    return 'Dernière le $when, $size. Copie de temps en temps le dossier backups sur une autre machine.';
  }

  @override
  String get serverBackupRunning => 'En cours.';

  @override
  String get serverBackupNone =>
      'Aucune pour l’instant. La première se fera cette nuit.';

  @override
  String serverBackupOld(String when) {
    return 'La dernière date du $when. Lances-en une pour voir ce qui ne va pas.';
  }

  @override
  String get serverBackupFailed =>
      'La dernière a échoué. ./mitlist backup sur le serveur dit pourquoi.';

  @override
  String get serverBackupOff =>
      'Désactivées. Si le disque lâche, tout est perdu.';

  @override
  String get serverCheckVersion => 'Version';

  @override
  String serverVersionCurrent(String version) {
    return '$version, la plus récente.';
  }

  @override
  String serverVersionNewer(String version, String latest) {
    return '$version. La $latest est sortie : lance ./mitlist update sur le serveur.';
  }

  @override
  String get serverCheckClock => 'Horloge';

  @override
  String serverClockWrong(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other:
          '$minutes minutes d’écart : connexions et rappels se passent mal. Active l’heure automatique sur le serveur.',
      one:
          'Une minute d’écart : connexions et rappels se passent mal. Active l’heure automatique sur le serveur.',
    );
    return '$_temp0';
  }

  @override
  String get serverCheckMail => 'E-mail';

  @override
  String get serverMailOff =>
      'Désactivé. Un mot de passe oublié ne se réinitialise que sur le serveur.';

  @override
  String get serverMailFailed =>
      'Le serveur de messagerie refuse. Vérifie les lignes SMTP dans .env.';

  @override
  String get serverCheckPhonePush => 'Notifications sur téléphone';

  @override
  String get serverPhonePushOff =>
      'Désactivées. PUSH_RELAY_URL dans .env les active, le guide explique comment.';

  @override
  String get serverPhonePushDown =>
      'Le relais ne répond pas pour l’instant. Rien à faire, sauf si ça dure.';

  @override
  String get serverCheckWebPush => 'Notifications du navigateur';

  @override
  String get serverNeedsHttps => 'Désactivées tant qu’il n’y a pas de HTTPS.';

  @override
  String serverMailDown(String when, String why) {
    return 'Aucun e-mail n\'est parti depuis le $when. $why';
  }

  @override
  String serverPushDown(String when, String why) {
    return 'Les notifications ne partent plus depuis le $when. $why';
  }

  @override
  String serverStorageDown(String when, String why) {
    return 'Les photos ne sont plus enregistrées depuis le $when. $why';
  }

  @override
  String get serverCheckSignin => 'Google et Apple';

  @override
  String serverSigninDown(String provider, String when, String why) {
    return 'Personne ne peut se connecter avec $provider depuis le $when. $why';
  }

  @override
  String get serverCheckPeople => 'Accès';

  @override
  String serverPeopleGuests(String when) {
    return 'Depuis le $when, presque personne n\'entre comme invité. Essaie sur un téléphone.';
  }

  @override
  String serverPeopleSignin(String when) {
    return 'Depuis le $when, presque personne n\'arrive à se connecter. Essaie toi-même.';
  }

  @override
  String serverPeopleCodes(String when) {
    return 'Depuis le $when, presque personne n\'aboutit avec un code reçu par e-mail. Vérifie que les e-mails arrivent, même dans les spams.';
  }

  @override
  String serverPeoplePhotos(String when) {
    return 'Depuis le $when, presque aucune photo n\'arrive. Essaie d\'en ajouter une.';
  }

  @override
  String serverPeoplePushes(String when) {
    return 'Depuis le $when, presque aucune notification n\'atteint un téléphone. Lance ./mitlist doctor sur le serveur.';
  }

  @override
  String get serverCheckJobs => 'Ce qu\'il fait tout seul';

  @override
  String serverJobFailing(String job, String when) {
    return '$job ne fonctionne plus depuis le $when. Le journal du serveur dit pourquoi.';
  }

  @override
  String get serverCheckHelpers => 'Autres services';

  @override
  String serverHelperGuestCheck(String when, String why) {
    return 'Les nouveaux invités ne peuvent plus être vérifiés depuis le $when, donc aucun n\'entre. $why';
  }

  @override
  String serverHelperRecipes(String when, String why) {
    return 'Certains liens de recettes ne se lisent plus depuis le $when. $why';
  }

  @override
  String serverHelperRates(String when, String why) {
    return 'Pas de taux de change depuis le $when. $why';
  }

  @override
  String serverHelperReports(String when, String why) {
    return 'Les rapports d\'erreur n\'arrivent plus depuis le $when. $why';
  }

  @override
  String serverHelperWidgets(String when, String why) {
    return 'Les widgets iPhone ne s\'actualisent plus depuis le $when. $why';
  }

  @override
  String get serverWhyKey =>
      'Sa clé ou son mot de passe est refusé : mets-en un nouveau dans .env.';

  @override
  String get serverWhyAccount =>
      'Le compte y est suspendu ou n\'en a pas le droit : va voir.';

  @override
  String get serverWhyLimit =>
      'La limite est atteinte, ou le disque est plein.';

  @override
  String get serverWhySilent =>
      'Il ne répond pas. Rien à faire, sauf si ça dure.';

  @override
  String get serverWhyDoctor => 'Lance ./mitlist doctor sur le serveur.';

  @override
  String get serverCheckSignup => 'Nouveaux comptes';

  @override
  String get serverSignupOpen =>
      'Toute personne qui ouvre l’adresse peut en créer un.';

  @override
  String get serverSignupInvite => 'Seulement pour les personnes invitées.';

  @override
  String get serverSignupClosed => 'Personne d’autre ne peut en créer.';

  @override
  String get serverCheckOn => 'Activé.';

  @override
  String get serverCheckOff => 'Désactivé.';

  @override
  String get serverCheckUnknown => 'Impossible à vérifier pour l’instant.';

  @override
  String get outboxOpThankForChore => 'Dire merci';

  @override
  String get choreNoteEmpty => 'Qu’y a-t-il à faire à la maison ?';

  @override
  String choreNoteMine(String chores) {
    return 'Pour toi aujourd’hui : $chores.';
  }

  @override
  String choreNoteStill(String chores) {
    return 'Il te reste : $chores.';
  }

  @override
  String choreNoteJust(String chores) {
    return 'Il ne reste plus que : $chores.';
  }

  @override
  String get choreNoteFinished => 'C’est fini pour toi aujourd’hui.';

  @override
  String get choreNoteNothing => 'Rien pour toi aujourd’hui.';

  @override
  String get choreNoteCalm => 'Rien à faire aujourd’hui.';

  @override
  String choreNoteHas(String name, String chores) {
    return 'Pour $name : $chores.';
  }

  @override
  String choreNoteOn(String name, String chores) {
    return '$name s’en occupe : $chores.';
  }

  @override
  String choreNoteDid(String name, String chores) {
    return 'Fait par $name : $chores.';
  }

  @override
  String choreNoteFree(String name) {
    return '$name n’a rien aujourd’hui.';
  }

  @override
  String choreNoteAnyone(String chores) {
    return 'Pour qui veut : $chores.';
  }

  @override
  String choreNoteAwayDay(int count, String name, String day, String chores) {
    return '$name n’est pas là jusqu’à $day. Tu prends le relais : $chores.';
  }

  @override
  String choreNoteAwayDate(int count, String name, String date, String chores) {
    return '$name n’est pas là jusqu’au $date. Tu prends le relais : $chores.';
  }

  @override
  String choreNoteOthers(int open, int done) {
    String _temp0 = intl.Intl.pluralLogic(
      done,
      locale: localeName,
      other: '$done faites',
      one: '1 faite',
    );
    return 'Les autres : $open à faire, $_temp0.';
  }

  @override
  String choreNoteOthersOpen(int open) {
    return 'Les autres : $open à faire.';
  }

  @override
  String get choreNoteOthersDone => 'Les autres ont tout fini.';

  @override
  String get choreNoteOthersFree => 'Les autres n’ont rien aujourd’hui.';

  @override
  String choreNoteThanks(String name, String chores) {
    return '$name te remercie : $chores';
  }

  @override
  String choreNoteAnd(String first, String last, String sound) {
    return '$first et $last';
  }

  @override
  String choreNoteMore(int count) {
    return '$count autres';
  }

  @override
  String get choreNoteHint =>
      'Touche pour barrer. Glisse pour passer. Maintiens pour plus.';

  @override
  String get choreNoteHintAlone => 'Touche pour barrer. Maintiens pour plus.';

  @override
  String get choreThanks => 'Merci';

  @override
  String choreThanksFor(String name, String chore) {
    return 'Remercier $name : $chore';
  }

  @override
  String choreNoteParts(int done, int total) {
    return '$done sous-tâches sur $total faites';
  }

  @override
  String choreNoteGive(String name) {
    return 'Passer à $name';
  }

  @override
  String get choreNoteOpen => 'Plus';

  @override
  String get chorePiled => 'Ça s’est un peu accumulé.';

  @override
  String choreDidFor(String name, String other) {
    return '$name, pour $other';
  }

  @override
  String choreDidForYou(String name) {
    return '$name, pour toi';
  }

  @override
  String choreYouDidFor(String other) {
    return 'Toi, pour $other';
  }

  @override
  String choreThanksFrom(String names) {
    return 'Remerciements : $names';
  }

  @override
  String get choreLatelyEmpty => 'Rien pour l’instant.';

  @override
  String get choreWhyRoundYou => 'On tourne, et c’est à ton tour.';

  @override
  String get choreComingEmpty => 'Rien d’autre de prévu.';

  @override
  String get choreWhoAlwaysYou => 'Toujours toi';

  @override
  String chorePutOutOn(String day) {
    return 'À sortir le $day';
  }

  @override
  String get choreSuppliesLead => 'Fournitures :';

  @override
  String get choreAddSupply => 'Ajouter une fourniture';
}
