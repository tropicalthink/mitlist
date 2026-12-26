// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Dutch Flemish (`nl`).
class AppLocalizationsNl extends AppLocalizations {
  AppLocalizationsNl([String locale = 'nl']) : super(locale);

  @override
  String get commonCancel => 'Annuleren';

  @override
  String get commonDelete => 'Verwijderen';

  @override
  String get commonRetry => 'Opnieuw';

  @override
  String get commonSave => 'Opslaan';

  @override
  String get commonBack => 'Terug';

  @override
  String get commonClose => 'Sluiten';

  @override
  String get commonNotNow => 'Niet nu';

  @override
  String get commonDone => 'Klaar';

  @override
  String get commonUndo => 'Ongedaan maken';

  @override
  String get commonAdd => 'Toevoegen';

  @override
  String get commonConfirm => 'Bevestigen';

  @override
  String get commonSearch => 'Zoeken';

  @override
  String get commonRemove => 'Verwijderen';

  @override
  String get commonDismiss => 'Negeren';

  @override
  String get commonClear => 'Wissen';

  @override
  String get commonChange => 'Wijzigen';

  @override
  String get commonCreate => 'Aanmaken';

  @override
  String get commonRename => 'Hernoemen';

  @override
  String get commonArchive => 'Archiveren';

  @override
  String get commonOptions => 'Opties';

  @override
  String get commonName => 'Naam';

  @override
  String get commonDescription => 'Beschrijving';

  @override
  String get commonCopy => 'Kopiëren';

  @override
  String get commonListName => 'Lijstnaam';

  @override
  String get commonSaving => 'Opslaan…';

  @override
  String get commonAdding => 'Toevoegen…';

  @override
  String get commonDeleting => 'Verwijderen…';

  @override
  String get commonNoHousehold => 'Nog geen huishouden';

  @override
  String get commonCreateJoinHousehold =>
      'Maak een huishouden aan of sluit je aan bij een bestaand huishouden voordat je items toevoegt.';

  @override
  String get commonGoToHouseholds => 'Ga naar huishoudens';

  @override
  String get commonSomethingWentWrong => 'Er is iets misgegaan';

  @override
  String get commonFailedToLoad => 'Laden mislukt. Probeer het opnieuw.';

  @override
  String get commonCheckConnection =>
      'Controleer je verbinding en probeer het opnieuw.';

  @override
  String get commonClearSearch => 'Zoekopdracht wissen';

  @override
  String commonMember(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count leden',
      one: '$count lid',
    );
    return '$_temp0';
  }

  @override
  String commonItemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '$count item',
    );
    return '$_temp0';
  }

  @override
  String get integrationsTitle => 'Integraties';

  @override
  String get homeAssistantTitle => 'Home Assistant';

  @override
  String get homeAssistantDescription =>
      'Verbind je huishouden met dashboards, spraakbesturing en automatiseringen.';

  @override
  String get homeAssistantConnections => 'Verbindingen';

  @override
  String get homeAssistantNoConnections =>
      'Nog geen Home Assistant-verbindingen.';

  @override
  String get homeAssistantCreateConnection => 'Verbinding maken';

  @override
  String get homeAssistantConnectionName => 'Naam van de verbinding';

  @override
  String get homeAssistantConnectionNameHint => 'Home Assistant';

  @override
  String get homeAssistantHouseholds => 'Huishoudens';

  @override
  String get homeAssistantPermissions => 'Machtigingen';

  @override
  String get homeAssistantWriteAccess =>
      'Home Assistant mag wijzigingen aanbrengen';

  @override
  String get homeAssistantFinanceAccess => 'Financiële gegevens meenemen';

  @override
  String get homeAssistantTokenTitle => 'Verbindingstoken';

  @override
  String get homeAssistantTokenBody =>
      'Kopieer dit token nu naar Home Assistant. Uit veiligheidsoverwegingen kan mitlist het niet opnieuw tonen.';

  @override
  String get homeAssistantTokenCopied => 'Verbindingstoken gekopieerd';

  @override
  String get homeAssistantRevoke => 'Verbinding intrekken';

  @override
  String get homeAssistantRevokeConfirm =>
      'Hiermee wordt Home Assistant direct losgekoppeld. Je kunt later een nieuwe verbinding maken.';

  @override
  String get homeAssistantRevoked => 'Ingetrokken';

  @override
  String get homeAssistantNeverUsed => 'Nooit gebruikt';

  @override
  String homeAssistantLastUsed(String date) {
    return 'Laatst gebruikt op $date';
  }

  @override
  String get homeAssistantSelectHousehold =>
      'Selecteer minstens één huishouden.';

  @override
  String get homeAssistantRevokedSuccess =>
      'Home Assistant-verbinding ingetrokken';

  @override
  String get homeAssistantLoadFailed =>
      'Kan de Home Assistant-verbindingen niet laden.';

  @override
  String get homeAssistantReadOnly => 'Alleen lezen';

  @override
  String get homeAssistantReadWrite => 'Lezen en schrijven';

  @override
  String get welcomeTagline => 'De lijst met een list.';

  @override
  String get welcomeSignIn => 'Inloggen';

  @override
  String get welcomeGuestLoading => 'Instellen...';

  @override
  String get welcomeContinueAsGuest => 'Doorgaan als gast';

  @override
  String get welcomeInviteHeadline => 'Je bent uitgenodigd';

  @override
  String get welcomeInviteSubtitle =>
      'Word lid van het huishouden om lijsten, klusjes en kosten te delen.';

  @override
  String get welcomeGuestFootnote =>
      'Geen registratie nodig. Maak later een account aan om je gegevens te bewaren.';

  @override
  String get hubAppBarTitle => 'Start';

  @override
  String get hubHouseholdsSheetTitle => 'Huishoudens';

  @override
  String hubSwitchToHousehold(String name) {
    return 'Wissel naar $name';
  }

  @override
  String get hubCreateHousehold => 'Huishouden aanmaken';

  @override
  String get hubJoinHousehold => 'Lid worden van huishouden';

  @override
  String get hubInviteToHousehold => 'Uitnodigen voor huishouden';

  @override
  String get hubHouseholdSettings => 'Huishoudinstellingen';

  @override
  String get hubQuickAdd => 'Snel toevoegen';

  @override
  String get hubLoadErrorTitle => 'Kon je huishouden niet laden';

  @override
  String get hubCalendarTooltip => 'Agenda';

  @override
  String get myHouseholdsTitle => 'Mijn huishoudens';

  @override
  String get groupsJoinWithCode => 'Lid worden met code';

  @override
  String get groupsFailedLoad => 'Huishoudens laden mislukt';

  @override
  String get groupsFailedMore => 'Meer huishoudens laden mislukt';

  @override
  String get groupsEmptyTitle => 'Nog geen huishoudens';

  @override
  String get groupsEmptyDesc => 'Maak er een aan om je huis te organiseren.';

  @override
  String get groupsCreateHousehold => 'Huishouden aanmaken';

  @override
  String get choreAppBarTitle => 'Klusjes';

  @override
  String get choreManageZones => 'Zones beheren';

  @override
  String get choreAddChore => 'Klusje toevoegen';

  @override
  String get choreAddHouseholds => 'Huishoudens';

  @override
  String get choreNoHouseholdTitle => 'Nog geen huishouden';

  @override
  String get choreNoHouseholdDesc =>
      'Maak een huishouden aan of sluit je aan bij een bestaand huishouden voordat je klusjes toevoegt.';

  @override
  String get choreGoToHouseholds => 'Ga naar huishoudens';

  @override
  String get choreNoChoresTitle => 'Nog geen klusjes';

  @override
  String get choreNoChoresDesc =>
      'Houd terugkerende klusjes in huis bij. Wijs ze toe aan wie je wilt in je huishouden.';

  @override
  String get choreAddAChore => 'Voeg een klusje toe';

  @override
  String get choreSectionThisWeek => 'Deze week';

  @override
  String get choreSectionLater => 'Later';

  @override
  String choreDoneSnackbar(String choreTitle) {
    return '$choreTitle gedaan';
  }

  @override
  String get choreLedgerSomeone => 'Iemand';

  @override
  String choreMovedToTomorrowSnackbar(String choreTitle) {
    return '$choreTitle verplaatst naar morgen';
  }

  @override
  String choreUndoneSnackbar(String choreTitle) {
    return '$choreTitle staat weer open';
  }

  @override
  String get choreWhoEveryone => 'Iedereen';

  @override
  String choreWhoAlways(String name) {
    return 'Altijd $name';
  }

  @override
  String choreWhoAmongSelected(int count) {
    return 'Wisselt tussen de $count mensen die je koos.';
  }

  @override
  String get choreWhoOrderLabel => 'Volgorde';

  @override
  String get choreFailedComplete =>
      'Klusje kon niet worden afgerond. Probeer het opnieuw.';

  @override
  String get choreFailedUndo =>
      'Klusje kon niet ongedaan worden gemaakt. Probeer het opnieuw.';

  @override
  String get choreFailedUpdateSubtask =>
      'Subtaak kon niet worden bijgewerkt. Probeer het opnieuw.';

  @override
  String get choreFailedAddSubtask =>
      'Subtaak kon niet worden toegevoegd. Probeer het opnieuw.';

  @override
  String get choreCreateListFirst => 'Maak eerst een boodschappenlijst.';

  @override
  String get choreFailedAddSupplies =>
      'Benodigdheden toevoegen mislukt. Probeer het opnieuw.';

  @override
  String get choreFailedReschedule =>
      'Klusje opnieuw inplannen mislukt. Probeer het opnieuw.';

  @override
  String get choreStatusDone => 'Klaar';

  @override
  String get choreYourTurn => 'Jouw beurt';

  @override
  String choreSomeonesTurn(String name) {
    return '$name is aan de beurt';
  }

  @override
  String get choreRefreshFailed =>
      'Vernieuwen lukte niet. Je ziet de opgeslagen klusjes.';

  @override
  String choreSupplySingular(num count) {
    return '$count benodigdheid';
  }

  @override
  String choreSupplyPlural(num count) {
    return '$count benodigdheden';
  }

  @override
  String get choreFrequencyHourly => 'Elk uur';

  @override
  String get choreFrequencyDaily => 'Dagelijks';

  @override
  String get choreFrequencyWeekly => 'Wekelijks';

  @override
  String get choreFrequencyMonthly => 'Maandelijks';

  @override
  String get choreFrequencyYearly => 'Jaarlijks';

  @override
  String get choreFrequencyAsNeeded => 'Naar behoefte';

  @override
  String get choreFrequencyOneOff => 'Eenmalig';

  @override
  String choreEveryHours(num count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Om de $countString uur',
      one: 'Elk uur',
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
      other: 'Om de $countString dagen',
      one: 'Elke dag',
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
      other: 'Om de $countString weken',
      one: 'Elke week',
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
      other: 'Om de $countString maanden',
      one: 'Elke maand',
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
      other: 'Om de $countString jaar',
      one: 'Elk jaar',
    );
    return '$_temp0';
  }

  @override
  String choreMarkDone(String title) {
    return 'Markeer $title als gedaan';
  }

  @override
  String get choreCreationTitle => 'Klusje toevoegen';

  @override
  String get choreEditTitle => 'Klusje bewerken';

  @override
  String get choreEditSaved => 'Klusje bijgewerkt';

  @override
  String get choreCreationNameHint => 'Klusnaam';

  @override
  String get choreCreationZoneLabel => 'Zone';

  @override
  String get choreCreationZoneManageHint =>
      'Houd een zone ingedrukt om hem te verwijderen';

  @override
  String get choreCreationRemoveZoneTitle => 'Zone verwijderen?';

  @override
  String choreCreationRemoveZoneBody(String zone) {
    return '$zone wordt niet meer aangeboden bij een nieuw klusje. Klusjes die al in deze zone staan, houden hem.';
  }

  @override
  String get choreCreationMoreOptions => 'Meer opties';

  @override
  String get choreCreationAssignLabel => 'Wie';

  @override
  String get choreCreationAssignTakeTurns => 'Om de beurt';

  @override
  String get choreCreationAssignLeastDone => 'Minst gedaan';

  @override
  String get choreCreationAssignAlphabetical => 'Alfabetisch';

  @override
  String get choreCreationAssignRandom => 'Willekeurig';

  @override
  String get choreCreationAssignHintTurns =>
      'Rouleert elke keer naar de volgende persoon.';

  @override
  String get choreCreationAssignHintAlpha =>
      'Gaat in alfabetische volgorde van namen.';

  @override
  String get choreCreationAssignHintLeast =>
      'Gaat naar wie het het minst heeft gedaan.';

  @override
  String get choreCreationAssignHintRandom =>
      'Kiest elke keer willekeurig iemand.';

  @override
  String get choreCreationLogWhenDone =>
      'Noteren wanneer gedaan, niet afvinken';

  @override
  String get choreCreationLogWhenDoneHelper =>
      'Legt de datum vast zonder het af te vinken. Handig als je wilt bijhouden wanneer iets gedaan is.';

  @override
  String get choreCreationRollOver => 'Doorschuiven als het blijft liggen';

  @override
  String get choreCreationRollOverHelper =>
      'Komt niemand eraan toe, dan schuift het door naar de volgende keer in plaats van te blijven liggen.';

  @override
  String get choreCreationNotesHint =>
      'Notities (optioneel): stappen, herinneringen, alles wat nuttig is';

  @override
  String get choreCreationChoreAdded => 'Klusje toegevoegd';

  @override
  String get choreCreationJoinFirst =>
      'Maak eerst een huishouden aan of sluit je aan bij een bestaand huishouden.';

  @override
  String get choreDayMon => 'Ma';

  @override
  String get choreDayTue => 'Di';

  @override
  String get choreDayWed => 'Wo';

  @override
  String get choreDayThu => 'Do';

  @override
  String get choreDayFri => 'Vr';

  @override
  String get choreDaySat => 'Za';

  @override
  String get choreDaySun => 'Zo';

  @override
  String get choreDetailSubtasks => 'Subtaken';

  @override
  String get choreDetailNewSubtask => 'Nieuwe subtaak';

  @override
  String get choreDetailSupplies => 'Benodigdheden';

  @override
  String get choreDetailMarkDone => 'Markeren als gedaan';

  @override
  String get choreDetailUndoLast => 'Laatste beurt ongedaan maken';

  @override
  String get choreDetailDeleteTitleDialog => 'Klusje verwijderen';

  @override
  String get choreDetailDeleteBody =>
      'Dit klusje en de geschiedenis ervan worden definitief verwijderd.';

  @override
  String get choreDetailDeleteSubtask => 'Subtaak verwijderen';

  @override
  String get choreDetailSubtaskMarkNotDone =>
      'Subtaak markeren als niet gedaan';

  @override
  String get choreDetailSubtaskMarkDone => 'Subtaak markeren als gedaan';

  @override
  String get recipeAppBarTitle => 'Keuken';

  @override
  String get recipeSearchHint => 'Recept, tag, ingrediënt';

  @override
  String get recipeSortLabel => 'Recepten sorteren';

  @override
  String get recipeSortNewest => 'Nieuwste';

  @override
  String get recipeSortOldest => 'Oudste';

  @override
  String get recipeSortAZ => 'A-Z';

  @override
  String get recipeSortMostCooked => 'Vaakst gekookt';

  @override
  String get recipeFavourite => 'Favoriet';

  @override
  String recipeCookedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count keer gekookt',
      one: 'Eén keer gekookt',
    );
    return '$_temp0';
  }

  @override
  String recipeCookedLast(String when) {
    return 'laatst $when';
  }

  @override
  String recipeCookedDaysAgo(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days dagen geleden',
      one: 'gisteren',
      zero: 'vandaag',
    );
    return '$_temp0';
  }

  @override
  String recipeCookedWeeksAgo(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: '$weeks weken geleden',
      one: 'een week geleden',
    );
    return '$_temp0';
  }

  @override
  String recipeCookedMonthsAgo(int months) {
    String _temp0 = intl.Intl.pluralLogic(
      months,
      locale: localeName,
      other: '$months maanden geleden',
      one: 'een maand geleden',
    );
    return '$_temp0';
  }

  @override
  String get recipeAddRecipe => 'Recept toevoegen';

  @override
  String get recipeFailedLoad => 'Je keuken kon niet worden geladen';

  @override
  String get recipeFailedMore =>
      'De rest van je recepten kon niet worden geladen';

  @override
  String get recipeBuildKitchen => 'Richt je keuken in';

  @override
  String get recipeBuildKitchenDesc =>
      'Importeer recepten, orden ze in kookboeken, plan maaltijden en maak van de week een boodschappenlijst.';

  @override
  String get recipeNoMatchTitle => 'Geen recepten gevonden';

  @override
  String get recipeNoMatchDesc => 'Probeer een andere zoekopdracht of filter.';

  @override
  String get recipeShowAllRecipes => 'Alle recepten tonen';

  @override
  String recipeCountLabel(num visible, num total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total recepten',
      one: '$total recept',
    );
    return '$visible van $_temp0';
  }

  @override
  String get recipeFilterAll => 'Alle';

  @override
  String get recipeFilterShared => 'Gedeeld';

  @override
  String get recipeFilterPrivate => 'Privé';

  @override
  String recipeImageSemantics(String title) {
    return 'Afbeelding van $title';
  }

  @override
  String recipeMinLabel(num minutes) {
    return '$minutes min';
  }

  @override
  String recipeServesLabel(num servings) {
    String _temp0 = intl.Intl.pluralLogic(
      servings,
      locale: localeName,
      other: 'Voor $servings personen',
      one: 'Voor $servings persoon',
    );
    return '$_temp0';
  }

  @override
  String get recipeAddToList => 'Aan lijst toevoegen';

  @override
  String get recipeAddOnlyMissing => 'Alleen wat ontbreekt toevoegen';

  @override
  String recipeAddMissingAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ontbrekende items toegevoegd',
      one: '$count ontbrekend item toegevoegd',
      zero: 'Er ontbreekt niets, je hebt alles al',
    );
    return '$_temp0';
  }

  @override
  String get cookbooksTitle => 'Kookboeken';

  @override
  String get cookbooksEmptyTitle => 'Nog geen kookboeken';

  @override
  String get cookbooksEmptyDesc =>
      'Groepeer je recepten in kookboeken om ze sneller terug te vinden.';

  @override
  String get cookbooksAdd => 'Nieuw kookboek';

  @override
  String get cookbooksSheetTitle => 'Nieuw kookboek';

  @override
  String get cookbooksFieldName => 'Naam';

  @override
  String get cookbooksValidationName => 'Voer een kookboeknaam in';

  @override
  String get cookbooksCouldNotCreate => 'Kon kookboek niet aanmaken';

  @override
  String get cookbooksCouldNotRename => 'Kon kookboek niet hernoemen';

  @override
  String get cookbooksCouldNotDelete => 'Kon kookboek niet verwijderen';

  @override
  String get cookbooksDeleteTitle => 'Kookboek verwijderen?';

  @override
  String get cookbooksDeleteBody =>
      'Dit verwijdert het kookboek. Je recepten blijven in je keuken.';

  @override
  String cookbooksRecipeCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recepten',
      one: '$count recept',
      zero: 'Geen recepten',
    );
    return '$_temp0';
  }

  @override
  String get cookbooksNoHouseholdDesc =>
      'Sluit je aan bij een huishouden of maak er een aan om kookboeken samen te stellen.';

  @override
  String get cookbookDetailEmptyTitle => 'Hier nog geen recepten';

  @override
  String get cookbookDetailEmptyDesc =>
      'Voeg recepten toe aan dit kookboek om ze hier te zien.';

  @override
  String get cookbookDetailAddRecipes => 'Recepten toevoegen';

  @override
  String get cookbookAddRecipesSheetTitle => 'Recepten toevoegen';

  @override
  String get cookbookRemoveRecipe => 'Uit kookboek verwijderen';

  @override
  String get cookbookRecipeRemoved => 'Uit kookboek verwijderd';

  @override
  String cookbookRecipesAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recepten toegevoegd',
      one: '$count recept toegevoegd',
    );
    return '$_temp0';
  }

  @override
  String recipeRatingLabel(String rating, num count) {
    return '$rating ($count)';
  }

  @override
  String get recipeCreationTitle => 'Nieuw recept';

  @override
  String get recipeCreationStartHeadline => 'Begin je recept';

  @override
  String get recipeCreationMoreDetails => 'Meer details';

  @override
  String get recipeCreationImportURL => 'Link of recept plakken';

  @override
  String get recipeCreationImportURLDesc =>
      'Plak een link, een videobeschrijving of een recept dat iemand je stuurde';

  @override
  String get recipeCreationTypeItIn => 'Zelf typen';

  @override
  String get recipeCreationTypeItInDesc =>
      'Begin met een titel en voeg later ingrediënten toe';

  @override
  String get recipeCreationFromPhoto => 'Foto lezen';

  @override
  String get recipeCreationFromPhotoDesc =>
      'Maak een foto van een receptkaart of kookboekpagina. De tekst wordt op dit apparaat gelezen en nergens heen gestuurd';

  @override
  String get recipePhotoTitle => 'Fotografeer het recept';

  @override
  String get recipePhotoReading => 'Recept wordt gelezen…';

  @override
  String get recipePhotoNothingFound =>
      'Geen recept gevonden op de foto. Probeer het van dichterbij en recht van boven.';

  @override
  String recipePhotoRead(int ingredients, int steps) {
    String _temp0 = intl.Intl.pluralLogic(
      ingredients,
      locale: localeName,
      other: '$ingredients ingrediënten',
      one: '$ingredients ingrediënt',
    );
    String _temp1 = intl.Intl.pluralLogic(
      steps,
      locale: localeName,
      other: '$steps stappen',
      one: '$steps stap',
    );
    return '$_temp0 en $_temp1 gelezen. Controleer ze voor het opslaan.';
  }

  @override
  String get receiptScanTitle => 'Fotografeer de bon';

  @override
  String get receiptScanReading => 'Bon wordt gelezen…';

  @override
  String get receiptScanNoTotal =>
      'Geen totaal gevonden op de bon. Vul het bedrag zelf in.';

  @override
  String get receiptScanCheckTotal =>
      'De regels van de bon tellen niet op tot het totaal. Controleer bedrag en notities.';

  @override
  String get receiptRememberPurchases => 'Aankopen onthouden';

  @override
  String receiptRememberPurchasesDesc(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items die je vaak koopt',
      one: '$count item dat je vaak koopt',
    );
    return '$_temp0 als gekocht tellen, voor aanvullen en suggesties';
  }

  @override
  String receiptTickListItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '$count item',
    );
    return '$_temp0 op je lijsten afvinken';
  }

  @override
  String get recipeCreationURLInput => 'Link of recepttekst';

  @override
  String get recipeCreationURLHint =>
      'Plak een link, een videobeschrijving of een heel recept';

  @override
  String get recipeCreationFetching => 'Ophalen…';

  @override
  String get recipeCreationFetchDetails => 'Details ophalen';

  @override
  String get recipeCreationChooseImage => 'Kies een afbeelding';

  @override
  String recipeCreationSelectImage(num index) {
    return 'Selecteer afbeelding $index';
  }

  @override
  String get recipeCreationTitleInput => 'Recepttitel';

  @override
  String get recipeCreationTitleHint => 'Zondagpannenkoeken';

  @override
  String get recipeCreationDiscardTitle => 'Recept weggooien?';

  @override
  String get recipeCreationDiscardBody =>
      'Dit recept heeft wijzigingen die nog niet zijn opgeslagen.';

  @override
  String get recipeCreationKeepEditing => 'Doorgaan met bewerken';

  @override
  String get recipeCreationDiscard => 'Weggooien';

  @override
  String recipeListItemNote(String title) {
    return 'Uit het recept: $title';
  }

  @override
  String recipeCreationImportedCounts(int ingredients, int steps) {
    String _temp0 = intl.Intl.pluralLogic(
      ingredients,
      locale: localeName,
      other: '$ingredients ingrediënten',
      one: '$ingredients ingrediënt',
      zero: 'geen ingrediënten',
    );
    String _temp1 = intl.Intl.pluralLogic(
      steps,
      locale: localeName,
      other: '$steps stappen',
      one: '$steps stap',
      zero: 'geen stappen',
    );
    return 'Geïmporteerd: $_temp0 en $_temp1';
  }

  @override
  String get recipeImportWhenOnline => 'Later importeren';

  @override
  String recipeImportQueued(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count links opgeslagen. De recepten worden geïmporteerd zodra je online bent.',
      one:
          'Link opgeslagen. Het recept wordt geïmporteerd zodra je online bent.',
    );
    return '$_temp0';
  }

  @override
  String recipeImportQueueImported(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recepten geïmporteerd uit opgeslagen links.',
      one: '$count recept geïmporteerd uit een opgeslagen link.',
    );
    return '$_temp0';
  }

  @override
  String recipeImportQueueSavedAsLinks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count pagina’s konden niet worden gelezen en zijn als links opgeslagen.',
      one: '$count pagina kon niet worden gelezen en is als link opgeslagen.',
    );
    return '$_temp0';
  }

  @override
  String get recipeCreationCouldNotFetch =>
      'Kon geen details ophalen van die link.';

  @override
  String get recipeImportVideoNoRecipe =>
      'Deze video heeft geen uitgeschreven recept. Kopieer de beschrijving en plak die hier.';

  @override
  String get recipeImportPasteCaption => 'Beschrijving plakken';

  @override
  String get recipeImportCopyCaptionFirst =>
      'Nog niets om te plakken. Kopieer eerst de beschrijving van de video.';

  @override
  String get recipeImportTextNoRecipe => 'Geen recept gevonden in die tekst.';

  @override
  String get recipeImportTextUnsupported =>
      'Deze server kan geplakte recepten nog niet lezen. Plak een link of typ het recept in.';

  @override
  String get recipeImportTextReadOnDevice =>
      'Deze server kan geplakte recepten nog niet lezen, dus de app heeft het zelf gelezen. Controleer wat er gevonden is.';

  @override
  String get recipeImportTextReadOffline =>
      'Je bent offline, dus de app heeft het zelf gelezen. Controleer wat er gevonden is.';

  @override
  String recipeImportQueueVideos(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count video’s hebben geen uitgeschreven recept en zijn met hun links opgeslagen.',
      one:
          '$count video heeft geen uitgeschreven recept en is met de link opgeslagen.',
    );
    return '$_temp0';
  }

  @override
  String get recipeCreationCreated => 'Recept aangemaakt';

  @override
  String get recipeCreationCouldNotCreate => 'Kon recept niet aanmaken.';

  @override
  String get recipeCreationImportedTitle => 'Geïmporteerd recept';

  @override
  String recipeCreationFromHost(String host) {
    return 'Recept van $host';
  }

  @override
  String get recipeCreationNotesInput => 'Notities';

  @override
  String get recipeCreationNotesHint =>
      'Wat dit recept de moeite waard maakt om te bewaren';

  @override
  String get recipeCreationPrepLabel => 'Voorbereiding (min)';

  @override
  String get recipeCreationCookLabel => 'Koken (min)';

  @override
  String get recipeCreationServingsLabel => 'Porties';

  @override
  String get recipeCreationTagsInput => 'Tags';

  @override
  String get recipeCreationTagsHint => 'snel, vegetarisch';

  @override
  String get recipeCreationSaveForHousehold => 'Opslaan voor huishouden';

  @override
  String get recipeCreationSaveForHouseholdPrivate =>
      'Houd het voor nu privé. Je kunt het later delen.';

  @override
  String get recipeCreationIngredients => 'Ingrediënten';

  @override
  String get recipeCreationIngredientsHelper =>
      'Voeg één ingrediënt per regel toe.';

  @override
  String get recipeCreationAddIngredient => 'Ingrediënt toevoegen';

  @override
  String get recipeCreationIngredientHint => '200 g bloem';

  @override
  String get recipeCreationSteps => 'Stappen';

  @override
  String get recipeCreationStepsHelper =>
      'Houd elke stap kort, zodat je hem tijdens het koken kunt volgen.';

  @override
  String get recipeCreationAddStep => 'Stap toevoegen';

  @override
  String get recipeCreationStepHint => 'Beslag mengen';

  @override
  String get recipeCreationNutritionInput => 'Voedingswaarde';

  @override
  String get recipeCreationNutritionHint => '520 kcal, 24 g eiwit, veel vezels';

  @override
  String get recipeCreationCreating => 'Aanmaken…';

  @override
  String get recipeCreationCreateRecipe => 'Recept aanmaken';

  @override
  String get recipeDetailEdit => 'Bewerken';

  @override
  String get recipeEditTitle => 'Recept bewerken';

  @override
  String get recipeEditSaved => 'Recept opgeslagen';

  @override
  String get recipeEditCouldNotSave => 'Recept kon niet worden opgeslagen.';

  @override
  String get recipeEditContentNeedsServerUpdate =>
      'Ingrediënten en stappen kun je wijzigen zodra deze server is bijgewerkt.';

  @override
  String recipeCreationRemoveIngredient(int index) {
    return 'Ingrediënt $index verwijderen';
  }

  @override
  String recipeCreationRemoveStep(int index) {
    return 'Stap $index verwijderen';
  }

  @override
  String get recipeDetailTitle => 'Recept';

  @override
  String get recipeDetailDeleteTooltip => 'Recept verwijderen';

  @override
  String get recipeDetailAddToList => 'Aan lijst toevoegen';

  @override
  String get recipeDetailCook => 'Koken';

  @override
  String get recipeDetailGone => 'Dit recept is er niet meer';

  @override
  String get recipeDetailGoneDesc =>
      'Het is verwijderd of niet met je gedeeld.';

  @override
  String get pageNotFoundTitle => 'Deze pagina bestaat niet';

  @override
  String get pageNotFoundDesc => 'De link is misschien oud of verkeerd getypt.';

  @override
  String get recipeDetailCouldNotLoad => 'Dit recept kon niet worden geladen';

  @override
  String get recipeDetailDeleteTitle => 'Recept verwijderen';

  @override
  String get recipeDetailDeleteBody =>
      'Dit recept wordt definitief verwijderd. Dit kan niet ongedaan worden gemaakt.';

  @override
  String get recipeDetailSharedLabel => 'Gedeeld';

  @override
  String get recipeDetailPrivateLabel => 'Alleen jij';

  @override
  String recipeDetailBy(String author) {
    return 'Van $author';
  }

  @override
  String get recipeDetailTotal => 'Totaal';

  @override
  String get recipeDetailPrep => 'Voorbereiding';

  @override
  String get recipeDetailServings => 'Porties';

  @override
  String get recipeDetailUpdated => 'Bijgewerkt';

  @override
  String get recipeDetailNutrition => 'Voedingswaarde';

  @override
  String get recipeNutritionPerServing => 'Voedingswaarde per portie';

  @override
  String recipeNutritionPerServingSize(String size) {
    return 'Voedingswaarde per portie ($size)';
  }

  @override
  String recipeNutritionPer(String size) {
    return 'Voedingswaarde per $size';
  }

  @override
  String recipeNutritionProtein(String amount) {
    return '$amount eiwit';
  }

  @override
  String recipeNutritionCarbs(String amount) {
    return '$amount koolhydraten';
  }

  @override
  String recipeNutritionFat(String amount) {
    return '$amount vet';
  }

  @override
  String recipeNutritionSaturated(String amount) {
    return '$amount verzadigd vet';
  }

  @override
  String recipeNutritionSugar(String amount) {
    return '$amount suikers';
  }

  @override
  String recipeNutritionFiber(String amount) {
    return '$amount vezels';
  }

  @override
  String recipeNutritionSodium(String amount) {
    return '$amount natrium';
  }

  @override
  String recipeNutritionCholesterol(String amount) {
    return '$amount cholesterol';
  }

  @override
  String get recipeDetailEquipment => 'Keukengerei';

  @override
  String get recipeDetailIngredients => 'Ingrediënten';

  @override
  String get recipeDetailSteps => 'Stappen';

  @override
  String get recipeDetailWatchVideo => 'Video bekijken';

  @override
  String get recipeDetailWatchVideoSemantics => 'Receptvideo bekijken';

  @override
  String get recipeDetailViewOriginal => 'Origineel recept bekijken';

  @override
  String get recipeDetailViewOriginalSemantics =>
      'Origineel recept in de browser bekijken';

  @override
  String get cookModeCouldNotLoad => 'Dit recept kon niet worden geladen';

  @override
  String get cookModeClose => 'Sluiten';

  @override
  String get cookModeDecreaseServings => 'Minder porties';

  @override
  String get cookModeIncreaseServings => 'Meer porties';

  @override
  String get cookModeStartCooking => 'Beginnen met koken';

  @override
  String get cookModeGathered => 'klaargezet';

  @override
  String get cookModeNotGathered => 'niet klaargezet';

  @override
  String cookModeStepOf(num step, num total) {
    return 'Stap $step van $total';
  }

  @override
  String get cookModeExitTooltip => 'Kookmodus verlaten';

  @override
  String get cookModeLeaveTitle => 'Stoppen met koken?';

  @override
  String get cookModeLeaveBody => 'Je lopende timers stoppen dan.';

  @override
  String get cookModeLeaveConfirm => 'Stoppen';

  @override
  String get cookModeKeepCooking => 'Doorgaan';

  @override
  String get cookModeTimerDone => 'Timer is afgelopen';

  @override
  String get cookModeDoneArrow => 'Volgende stap';

  @override
  String get cookModeFinish => 'Afronden';

  @override
  String cookModeStepLabel(num number) {
    return 'Stap $number';
  }

  @override
  String cookModeStepDone(num number) {
    return 'Stap $number gedaan. Tik om terug te gaan';
  }

  @override
  String cookModeCurrentStep(num number) {
    return 'Huidige stap $number';
  }

  @override
  String cookModeStepJump(num number, String description) {
    return 'Stap $number: $description. Tik om naar deze stap te springen';
  }

  @override
  String cookModeBackToStep(num step) {
    return 'Terug naar stap $step';
  }

  @override
  String get cookModeShowIngredients => 'Ingrediënten tonen';

  @override
  String get cookModeIngredients => 'Ingrediënten';

  @override
  String get cookModeFinished => 'Klaar. Eet smakelijk.';

  @override
  String get cookModeRecordedCooked => 'Genoteerd als gekookt';

  @override
  String get cookModeCouldNotRecord =>
      'Kon niet noteren dat je dit gekookt hebt.';

  @override
  String get cookModeFinishCooking => 'Koken afronden';

  @override
  String get cookModeAdvanceStep => 'Klaar, ga naar volgende stap';

  @override
  String get expenseAppBarTitle => 'Geld';

  @override
  String get expenseScanReceiptTooltip => 'Bon scannen';

  @override
  String get expenseAddExpense => 'Uitgave toevoegen';

  @override
  String get expenseSettleUp => 'Verrekenen';

  @override
  String get expenseYouAreOwed => 'Je krijgt nog';

  @override
  String get expenseYouOwe => 'Je moet nog betalen';

  @override
  String get expenseAllSquare => 'Alles is verrekend';

  @override
  String expenseSuggestedPayments(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count voorgestelde betalingen',
      one: '$count voorgestelde betaling',
    );
    return '$_temp0 om alles te verrekenen';
  }

  @override
  String expenseOpenBalances(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count openstaande saldi',
      one: '$count openstaand saldo',
    );
    return '$_temp0 in het huishouden';
  }

  @override
  String get expenseBalanceUncountedTitle => 'Je saldo';

  @override
  String get expenseBalanceUncounted =>
      'Je laatste wijzigingen tellen mee zodra ze gesynchroniseerd zijn';

  @override
  String get expenseNoOneOwes => 'Niemand hoeft nu iemand te betalen';

  @override
  String get expenseTabTimeline => 'Tijdlijn';

  @override
  String get expenseTabSettlements => 'Verrekeningen';

  @override
  String get expenseToday => 'Vandaag';

  @override
  String get expenseYesterday => 'Gisteren';

  @override
  String get expenseNoExpensesTitle => 'Nog geen uitgaven';

  @override
  String get expenseNoExpensesDesc =>
      'Houd samen met je huishouden de gedeelde kosten bij.';

  @override
  String get expenseAddFirstExpense => 'Eerste uitgave toevoegen';

  @override
  String get expenseLoadError =>
      'Kon uitgaven niet laden. Controleer je verbinding.';

  @override
  String get expenseLoadMoreError => 'Meer uitgaven laden mislukt.';

  @override
  String expensePaidBy(String payer) {
    return 'Betaald door $payer';
  }

  @override
  String expenseConvertedAmount(String amount) {
    return '≈ $amount';
  }

  @override
  String get expenseDeleteTitle => 'Uitgave verwijderen';

  @override
  String get expenseDeleteBody =>
      'Deze uitgave en alle bijbehorende bonnen worden definitief verwijderd. Dit kan niet ongedaan worden gemaakt.';

  @override
  String get expenseSettlementRecorded =>
      'Verrekening vastgelegd, wacht op bevestiging';

  @override
  String get expenseSettlementFailed => 'Kon verrekening niet vastleggen.';

  @override
  String get expenseSettlementNeedsYou => 'Wacht op jouw bevestiging';

  @override
  String get expenseSettlementWaiting => 'Wacht op bevestiging';

  @override
  String get expenseSettlementHistory => 'Recente verrekeningen';

  @override
  String expenseSettlementRow(String from, String to) {
    return '$from heeft $to betaald';
  }

  @override
  String get expenseSettlementConfirmAction => 'Bevestigen';

  @override
  String get expenseSettlementDeclineAction => 'Afwijzen';

  @override
  String get expenseSettlementCancelAction => 'Verzoek intrekken';

  @override
  String get expenseSettlementStatusConfirmed => 'Bevestigd';

  @override
  String get expenseSettlementStatusDeclined => 'Afgewezen';

  @override
  String get expenseSettlementResponseFailed =>
      'Verrekening kon niet worden bijgewerkt.';

  @override
  String get expenseSettlementCancelFailed =>
      'Verrekening kon niet worden ingetrokken.';

  @override
  String get expenseSuggestedPaymentsTitle => 'Voorgestelde betalingen';

  @override
  String get expenseSuggestedPaymentsDesc =>
      'Zo min mogelijk betalingen om alles te verrekenen. Leg er een vast zodra die betaald is.';

  @override
  String get expenseAllSettled => 'Alles is verrekend';

  @override
  String get expenseNoOneOwesRight =>
      'Niemand hoeft nu iemand iets te betalen.';

  @override
  String get expenseRecordHelper =>
      'Leg deze verrekening vast nadat de betaling is gedaan.';

  @override
  String get expenseRecordSettlement => 'Verrekening vastleggen';

  @override
  String get expenseBalances => 'Saldi';

  @override
  String expenseBalancesOpen(num count) {
    return '$count openstaand';
  }

  @override
  String get expenseNoBalances =>
      'Nog geen saldi. Voeg een uitgave toe die je verdeelt, dan begint het overzicht.';

  @override
  String get expenseIsOwed => 'krijgt nog';

  @override
  String get expenseOwes => 'moet nog betalen';

  @override
  String get expenseSettled => 'verrekend';

  @override
  String get recurringAppBarTitle => 'Terugkerend';

  @override
  String get recurringAddRecurring => 'Terugkerend toevoegen';

  @override
  String get recurringAddRecurringTooltip => 'Terugkerende uitgave toevoegen';

  @override
  String get recurringNoRecurringTitle => 'Geen terugkerende uitgaven';

  @override
  String get recurringNoRecurringDesc =>
      'Huur, abonnementen, de internetrekening: voeg ze één keer toe en ze verschijnen op de tijdlijn als ze betaald moeten worden.';

  @override
  String get recurringPauseTooltip => 'Pauzeren';

  @override
  String get recurringResumeTooltip => 'Hervatten';

  @override
  String get recurringDeleteTooltip => 'Verwijderen';

  @override
  String recurringNextDate(String date) {
    return 'Volgende: $date';
  }

  @override
  String get recurringDeleteTitle => 'Terugkerende uitgave verwijderen';

  @override
  String get recurringDeleteBody =>
      'Er worden dan geen nieuwe uitgaven meer van aangemaakt.';

  @override
  String get recurringFrequencyDaily => 'Dagelijks';

  @override
  String get recurringFrequencyWeekly => 'Wekelijks';

  @override
  String get recurringFrequencyBiweekly => 'Elke 2 weken';

  @override
  String get recurringFrequencyMonthly => 'Maandelijks';

  @override
  String get recurringFrequencyQuarterly => 'Per kwartaal';

  @override
  String get recurringFrequencyYearly => 'Jaarlijks';

  @override
  String get recurringNoHouseholdDesc =>
      'Sluit je aan bij een huishouden of maak er een aan om terugkerende uitgaven te beheren';

  @override
  String get listAppBarTitle => 'Lijsten';

  @override
  String get listShoppingTripTooltip => 'Boodschappen doen';

  @override
  String get listSearchLabel => 'Lijsten doorzoeken';

  @override
  String get listSearchHint => 'Naam, bijv. boodschappen';

  @override
  String get listScanTooltip => 'Bon of lijst scannen';

  @override
  String get listSortLabel => 'Sorteren';

  @override
  String get listSortNewest => 'Nieuwste';

  @override
  String get listSortOldest => 'Oudste';

  @override
  String get listSortAZ => 'A–Z';

  @override
  String get listSortMostItems => 'Meeste items';

  @override
  String get listSortGridView => 'Rasterweergave';

  @override
  String get listNewList => 'Nieuwe lijst';

  @override
  String get listFilterAll => 'Alle';

  @override
  String get listFilterShopping => 'Boodschappen';

  @override
  String get listFilterTodo => 'Te doen';

  @override
  String get listFilterCustom => 'Aangepast';

  @override
  String get listEmptyShopping => 'Geen boodschappenlijsten';

  @override
  String get listEmptyTodo => 'Geen takenlijsten';

  @override
  String get listEmptyCustom => 'Geen aangepaste lijsten';

  @override
  String get listEmptyAll => 'Nog geen lijsten';

  @override
  String get listEmptyShoppingDesc =>
      'Handig voor boodschappen, maaltijden voorbereiden en weekendklusjes.';

  @override
  String get listEmptyTodoDesc => 'Taken, klusjes, alles wat je wilt afvinken.';

  @override
  String get listEmptyCustomDesc => 'Vrije vorm: jouw lijst, jouw regels.';

  @override
  String get listEmptyAllDesc =>
      'Eén plek voor boodschappen en to-do\'s, waar iedereen in huis aan kan toevoegen en afvinken.';

  @override
  String get listCreateShopping => 'Maak een boodschappenlijst';

  @override
  String get listCreateTodo => 'Maak een takenlijst';

  @override
  String get listCreateCustom => 'Maak een aangepaste lijst';

  @override
  String get listCreateFirst => 'Maak je eerste lijst';

  @override
  String get listStartShopping => 'Begin een boodschappenlijst';

  @override
  String get listNewShoppingName => 'Boodschappenlijst';

  @override
  String listNoMatch(String query) {
    return 'Geen lijsten gevonden voor \"$query\"';
  }

  @override
  String get listSearchDesc => 'Namen en lijstitems worden doorzocht.';

  @override
  String get listRenameTitle => 'Lijst hernoemen';

  @override
  String get listCouldNotRename => 'Kon lijst niet hernoemen.';

  @override
  String get listDeleteTitle => 'Lijst verwijderen';

  @override
  String get listDeleteBody =>
      'Deze lijst en alle items erop worden definitief verwijderd.';

  @override
  String get listCouldNotDelete => 'Kon lijst niet verwijderen.';

  @override
  String get listQuickAddItemTooltip => 'Snel item toevoegen';

  @override
  String listQuickAddItemSemantics(String name) {
    return 'Snel item toevoegen aan $name';
  }

  @override
  String get listOptionsTooltip => 'Lijstopties';

  @override
  String listSharedWith(String name) {
    return 'Gedeeld met $name';
  }

  @override
  String listDetailEditName(String name) {
    return 'Lijstnaam bewerken, $name';
  }

  @override
  String get listDetailAllCheckedOff => 'Alles gedaan';

  @override
  String get listDetailClearChecked => 'Afgevinkte wissen';

  @override
  String get listDetailCheckedOff => 'Afgevinkt';

  @override
  String get listDetailGone => 'Deze lijst is er niet meer';

  @override
  String get listDetailGoneDesc => 'Hij is verwijderd of niet met je gedeeld.';

  @override
  String get listDetailCouldNotLoad => 'Deze lijst kon niet worden geladen';

  @override
  String get listDetailCouldNotUpdate =>
      'Kon niet bijwerken. Probeer het opnieuw.';

  @override
  String get listDetailCouldNotAddItem =>
      'Kon item niet toevoegen. Probeer het opnieuw.';

  @override
  String get listDetailCouldNotClear =>
      'Kon items niet wissen. Probeer het opnieuw.';

  @override
  String get listDetailCouldNotReorder =>
      'Kon items niet herordenen. Probeer het opnieuw.';

  @override
  String listDetailItemsAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items toegevoegd aan lijst',
      one: '$count item toegevoegd aan lijst',
    );
    return '$_temp0';
  }

  @override
  String get listDetailCouldNotStartScan =>
      'Kon scan niet starten. Probeer het opnieuw.';

  @override
  String get listDetailPriceInput => 'Prijs';

  @override
  String get listDetailPriceHint => '0,00';

  @override
  String get listDetailCouldNotSetPrice => 'Kon prijs niet instellen.';

  @override
  String get listDetailClearTitle => 'Lijst wissen';

  @override
  String listDetailClearBody(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'alle $count items',
      one: 'het item',
    );
    return 'Dit verwijdert $_temp0. Met de pijl Ongedaan maken zet je het terug zolang je de lijst niet verlaat.';
  }

  @override
  String get listDetailClearConfirm => 'Lijst wissen';

  @override
  String get listDetailArchiveTitle => 'Lijst archiveren';

  @override
  String get listDetailArchiveBody =>
      'Deze lijst wordt verborgen voor je huishouden.';

  @override
  String get listDetailFailedArchive => 'Lijst archiveren mislukt.';

  @override
  String get listDetailDeleteTitle => 'Lijst verwijderen';

  @override
  String get listDetailDeleteBody =>
      'Deze lijst en alle items erop worden definitief verwijderd. Dit kan niet ongedaan worden gemaakt.';

  @override
  String get listDetailCouldNotDelete => 'Kon lijst niet verwijderen.';

  @override
  String get listDetailExpenseGenerated => 'Uitgave aangemaakt';

  @override
  String listDetailExpenseAlreadyRecorded(String description) {
    return 'Al vastgelegd: $description';
  }

  @override
  String listDetailExpenseGeneratedNewOnly(String amount) {
    return '$amount toegevoegd: de rest staat al in een uitgave';
  }

  @override
  String get listDetailCouldNotLoadCostSummary =>
      'Kon kostenoverzicht niet laden.';

  @override
  String get listDetailCouldNotAddPhoto => 'Kon foto niet toevoegen.';

  @override
  String get listDetailCouldNotRemovePhoto => 'Kon foto niet verwijderen.';

  @override
  String get listDetailListImage => 'Lijstafbeelding';

  @override
  String get listDetailCheckAll => 'Alles aanvinken';

  @override
  String get listDetailCostSummary => 'Kostenoverzicht';

  @override
  String get calendarAppBarTitle => 'Agenda';

  @override
  String get calendarViewWeek => 'Week';

  @override
  String get calendarViewMonth => 'Maand';

  @override
  String get calendarViewAgenda => 'Planning';

  @override
  String get calendarWeekView => 'Weekweergave';

  @override
  String get calendarMonthView => 'Maandweergave';

  @override
  String get calendarAgendaView => 'Planningweergave';

  @override
  String get calendarPreviousWeek => 'Vorige week';

  @override
  String get calendarNextWeek => 'Volgende week';

  @override
  String get calendarPreviousMonth => 'Vorige maand';

  @override
  String get calendarNextMonth => 'Volgende maand';

  @override
  String get calendarMonthJanuary => 'januari';

  @override
  String get calendarMonthFebruary => 'februari';

  @override
  String get calendarMonthMarch => 'maart';

  @override
  String get calendarMonthApril => 'april';

  @override
  String get calendarMonthMay => 'mei';

  @override
  String get calendarMonthJune => 'juni';

  @override
  String get calendarMonthJuly => 'juli';

  @override
  String get calendarMonthAugust => 'augustus';

  @override
  String get calendarMonthSeptember => 'september';

  @override
  String get calendarMonthOctober => 'oktober';

  @override
  String get calendarMonthNovember => 'november';

  @override
  String get calendarMonthDecember => 'december';

  @override
  String get calendarShortMon => 'Ma';

  @override
  String get calendarShortTue => 'Di';

  @override
  String get calendarShortWed => 'Wo';

  @override
  String get calendarShortThu => 'Do';

  @override
  String get calendarShortFri => 'Vr';

  @override
  String get calendarShortSat => 'Za';

  @override
  String get calendarShortSun => 'Zo';

  @override
  String get calendarToday => 'Vandaag';

  @override
  String calendarDayLabel(num day) {
    return 'Dag $day';
  }

  @override
  String calendarDayEvents(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count afspraken',
      one: '$count afspraak',
    );
    return '$_temp0';
  }

  @override
  String get calendarDayMenuHint => 'Opent dagopties';

  @override
  String get calendarNothingPlanned => 'Niets gepland';

  @override
  String get calendarNothingAhead => 'Nog niets gepland';

  @override
  String get calendarNothingAheadDesc =>
      'Aankomende klusjes, geplande maaltijden en terugkerende uitgaven verschijnen hier.';

  @override
  String get calendarAddChore => 'Klusje toevoegen';

  @override
  String get calendarAddExpense => 'Uitgave toevoegen';

  @override
  String get calendarViewInWeek => 'Bekijk in week';

  @override
  String get calendarEventMeal => 'Maaltijd';

  @override
  String get mealPlanSuggested => 'Suggesties';

  @override
  String get mealPlanAllRecipes => 'Alle recepten';

  @override
  String mealSuggestionUsuallyEvery(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'Meestal om de $weeks weken',
      one: 'Meestal elke week',
    );
    return '$_temp0';
  }

  @override
  String mealSuggestionNotHadInWeeks(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: '$weeks weken niet gegeten',
      one: 'Een week niet gegeten',
    );
    return '$_temp0';
  }

  @override
  String get mealSuggestionNew => 'Nieuw, nog niet gepland';

  @override
  String mealSuggestionFavourite(int count) {
    return 'Favoriet, $count keer gepland';
  }

  @override
  String mealSuggestionFavouriteCooked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Favoriet, $count keer gekookt',
      one: 'Favoriet, één keer gekookt',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanFillDinners => 'Lege avondeten invullen';

  @override
  String mealPlanHomeCount(int home, int total) {
    return '$home van $total thuis';
  }

  @override
  String mealPlanHomeAway(num count, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$names niet thuis',
    );
    return '$_temp0';
  }

  @override
  String mealPlanHomeNamesPair(String first, String second) {
    return '$first en $second';
  }

  @override
  String mealPlanOnlyHome(String name) {
    return 'Alleen $name thuis';
  }

  @override
  String get mealPlanNobodyHome => 'Niemand thuis';

  @override
  String mealPlanMakeServings(int count) {
    return 'Maak er $count van';
  }

  @override
  String mealPlanMakeServingsHint(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Plannen voor de $count mensen thuis',
      one: 'Plannen voor de ene persoon thuis',
    );
    return '$_temp0';
  }

  @override
  String mealPlanFilledDinners(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count avondeten gepland',
      one: '1 avondeten gepland',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanNothingToFill =>
      'Geen recept meer om voor te stellen deze week';

  @override
  String get mealEntryLeftovers => 'Restjes';

  @override
  String mealEntryLeftoversOf(String title) {
    return 'Restjes: $title';
  }

  @override
  String get mealEntryEatingOut => 'Uit eten';

  @override
  String mealEntryCookedOn(String day) {
    return 'Gekookt op $day';
  }

  @override
  String get mealPlanChangeMeal => 'Maaltijd wijzigen';

  @override
  String get mealPlanAddNote => 'Notitie toevoegen';

  @override
  String get mealPlanEditNote => 'Notitie bewerken';

  @override
  String get mealPlanNoteHint => 'Bijvoorbeeld ‘bij Mira’ of ‘pizza-avond’';

  @override
  String get mealPlanEntriesUnsupported =>
      'Deze server kan restjes en uit eten nog niet opslaan. Het blijft op dit apparaat tot de server is bijgewerkt.';

  @override
  String get calendarPlanMeal => 'Maaltijd plannen';

  @override
  String get calendarEventChore => 'Klusje';

  @override
  String get calendarEventRecurring => 'Terugkerend';

  @override
  String get calendarEventExpense => 'Uitgave';

  @override
  String get calendarEventListReminder => 'Lijstherinnering';

  @override
  String get calendarEventReminder => 'Herinnering';

  @override
  String calendarServingsPpl(num servings) {
    String _temp0 = intl.Intl.pluralLogic(
      servings,
      locale: localeName,
      other: '$servings porties',
      one: '$servings portie',
    );
    return '$_temp0';
  }

  @override
  String get calendarNoHouseholdDesc =>
      'Sluit je aan bij een huishouden of maak er een aan om de agenda te bekijken';

  @override
  String get calendarCreateHousehold => 'Huishouden aanmaken';

  @override
  String calendarWeekHeader(String weekStart, String weekEnd) {
    return '$weekStart – $weekEnd';
  }

  @override
  String calendarMonthHeader(String month, num year) {
    return '$month $year';
  }

  @override
  String get mealPlanAppBarTitle => 'Maaltijdplanning';

  @override
  String get mealPlanPreviousWeek => 'Vorige week';

  @override
  String get mealPlanNextWeek => 'Volgende week';

  @override
  String get mealPlanBreakfast => 'Ontbijt';

  @override
  String get mealPlanLunch => 'Lunch';

  @override
  String get mealPlanDinner => 'Avondeten';

  @override
  String get mealPlanAddMeal => 'Maaltijd toevoegen';

  @override
  String get mealPlanRecipeFallback => 'Recept';

  @override
  String mealPlanServings(num servings) {
    String _temp0 = intl.Intl.pluralLogic(
      servings,
      locale: localeName,
      other: '$servings porties',
      one: '$servings portie',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanCooked => 'Gekookt';

  @override
  String get mealPlanMarkCooked => 'Markeren als gekookt';

  @override
  String get mealPlanUnmarkCooked => 'Markeren als niet gekookt';

  @override
  String mealPlanShoppingListCreated(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Boodschappenlijst gemaakt met $count items',
      one: 'Boodschappenlijst gemaakt met $count item',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanCouldNotAdd => 'Kon maaltijd niet toevoegen.';

  @override
  String get mealPlanCouldNotRemove => 'Kon maaltijd niet verwijderen.';

  @override
  String mealPlanRemovedSnackbar(String title) {
    return '$title verwijderd';
  }

  @override
  String get mealPlanCouldNotUpdate => 'Kon maaltijd niet bijwerken.';

  @override
  String get mealPlanPickRecipe => 'Kies een recept';

  @override
  String get mealPlanCouldNotLoadRecipes => 'Kon recepten niet laden';

  @override
  String get mealPlanNoRecipes => 'Nog geen recepten';

  @override
  String get mealPlanAddRecipesDesc =>
      'Voeg recepten toe om maaltijden te plannen';

  @override
  String get mealPlanSearchRecipes => 'Recepten zoeken...';

  @override
  String mealPlanNoMatch(String query) {
    return 'Geen recepten gevonden voor \"$query\"';
  }

  @override
  String get mealPlanServingsSheet => 'Porties';

  @override
  String get mealPlanFewerServings => 'Minder porties';

  @override
  String get mealPlanMoreServings => 'Meer porties';

  @override
  String get accountAppBarTitle => 'Profiel';

  @override
  String get accountFailedLoadProfile =>
      'Profiel laden mislukt. Probeer het opnieuw.';

  @override
  String get accountFailedSaveName => 'Naam opslaan mislukt';

  @override
  String get accountEditYourName => 'Je naam bewerken';

  @override
  String get accountChangePassword => 'Wachtwoord wijzigen';

  @override
  String get accountFillPasswordFields => 'Vul alle wachtwoordvelden in.';

  @override
  String get accountPasswordMinLength =>
      'Nieuw wachtwoord moet minstens 10 tekens bevatten.';

  @override
  String get accountPasswordsMismatch =>
      'Nieuwe wachtwoorden komen niet overeen.';

  @override
  String get accountPasswordChanged => 'Wachtwoord gewijzigd';

  @override
  String get accountCurrentPassword => 'Huidig wachtwoord';

  @override
  String get accountNewPassword => 'Nieuw wachtwoord';

  @override
  String get accountConfirmPassword => 'Nieuw wachtwoord bevestigen';

  @override
  String get accountChangePasswordButton => 'Wachtwoord wijzigen';

  @override
  String get accountTermsTitle => 'Gebruiksvoorwaarden';

  @override
  String get accountTermsBody =>
      'mitlist wordt door tropicalthink aangeboden onder de Gebruiksvoorwaarden op mitlist.me/terms. Huishoudens met maximaal vier leden gebruiken de gehoste dienst gratis; grotere huishoudens hebben een Premium-abonnement nodig. Gebruik de dienst verantwoord en respecteer de privacy van de mensen met wie je een huishouden deelt.';

  @override
  String get accountDeleteAccount => 'Account verwijderen';

  @override
  String get accountDeleteAccountBody =>
      'Dit verwijdert je account definitief, meldt je op alle apparaten af, wist je inloggegevens en anonimiseert je gedeelde huishoudgeschiedenis. Dit kan niet ongedaan worden gemaakt.';

  @override
  String get accountLogOut => 'Uitloggen';

  @override
  String get accountDeleteAppStoreWarning =>
      'Je abonnement loopt via de App Store. Je account verwijderen zegt het niet op: zeg het eerst op in de App Store, anders wordt het steeds verlengd.';

  @override
  String get accountDeletePlayWarning =>
      'Je abonnement loopt via Google Play. Je account verwijderen zegt het niet op: zeg het eerst op in Google Play, anders wordt het steeds verlengd.';

  @override
  String get accountDeleteAccountButton => 'Account verwijderen';

  @override
  String get accountPreferencesSection => 'Voorkeuren';

  @override
  String get accountProductEventsTitle => 'Delen hoe je mitlist gebruikt';

  @override
  String get accountProductEventsBody =>
      'Stuurt met je account naar de eigen server van mitlist welke instelstappen en acties op het startscherm je gebruikt. Nooit namen, lijsten of iets wat je schrijft.';

  @override
  String get accountAboutSection => 'Over';

  @override
  String get accountExportRow => 'Exporteren';

  @override
  String get accountAdvancedRow => 'Geavanceerd';

  @override
  String get accountHouseholdSection => 'Huishouden';

  @override
  String accountSwitchToHousehold(String name) {
    return 'Wissel naar $name';
  }

  @override
  String get accountAppearance => 'Weergave';

  @override
  String get accountAppearanceSystem => 'Systeem';

  @override
  String get accountAppearanceLight => 'Licht';

  @override
  String get accountAppearanceDark => 'Donker';

  @override
  String get accountTextSize => 'Tekstgrootte';

  @override
  String get accountTextSizeSmall => 'Klein';

  @override
  String get accountTextSizeDefault => 'Standaard';

  @override
  String get accountTextSizeLarge => 'Groot';

  @override
  String get accountTextSizeExtraLarge => 'Extra groot';

  @override
  String get accountBoldText => 'Vette tekst';

  @override
  String get accountBoldTextHint =>
      'Zwaardere letters in de hele app, zodat alles beter leesbaar is';

  @override
  String get accountChangePasswordRow => 'Wachtwoord wijzigen';

  @override
  String get accountVersion => 'Versie';

  @override
  String get accountDisplayRow => 'Weergave en taal';

  @override
  String get accountTermsRow => 'Gebruiksvoorwaarden';

  @override
  String get accountOpenDataRow => 'Open data';

  @override
  String get accountSupportRow => 'Steun mitlist';

  @override
  String get accountServerRow => 'Server';

  @override
  String get accountOpenDataTitle => 'Open data-bronvermelding';

  @override
  String get accountOpenDataBody =>
      'mitlist herkent boodschappenwoorden op je toestel. Het leerde ze van Wikidata (wikidata.org), dat voor iedereen vrij is (CC0), en van de voedingslijst van het Amerikaanse ministerie van Landbouw (USDA FoodData Central), die in het publieke domein is.';

  @override
  String get accountGuestTitle => 'Je gebruikt een gastaccount';

  @override
  String get accountCreateFullAccount => 'Volledig account aanmaken';

  @override
  String get accountExportEverything => 'Al mijn gegevens (JSON)';

  @override
  String get accountExportUnsupported =>
      'Deze server biedt nog geen export van al je gegevens.';

  @override
  String get accountExportCSV => 'Uitgaven exporteren (CSV)';

  @override
  String get accountShareJSON => 'Uitgaven delen (JSON)';

  @override
  String get accountCopyJSON => 'Uitgaven kopiëren (JSON)';

  @override
  String get accountExportCalendar => 'Agenda exporteren (.ics)';

  @override
  String get accountJSONCopied =>
      'Uitgaven (JSON) gekopieerd naar het klembord';

  @override
  String get accountCreateAccountTitle => 'Maak je account aan';

  @override
  String get accountFillAllFields => 'Vul alle velden in.';

  @override
  String get accountYourName => 'Je naam';

  @override
  String get accountYourNameHint => 'bijv. Jan Jansen';

  @override
  String get accountEmail => 'E-mail';

  @override
  String get accountEmailHint => 'jij@voorbeeld.nl';

  @override
  String get accountPassword => 'Wachtwoord';

  @override
  String get accountCreatingAccount => 'Account aanmaken…';

  @override
  String get accountCreateAccount => 'Account aanmaken';

  @override
  String get accountCreatedWelcome => 'Account aangemaakt. Welkom.';

  @override
  String get notificationsAppBarTitle => 'Meldingen';

  @override
  String get notificationsMarkAllRead => 'Alles als gelezen markeren';

  @override
  String get notificationsFailedLoad =>
      'Je meldingen konden niet worden geladen. Controleer de verbinding en probeer het opnieuw.';

  @override
  String get notificationsFailedLoadMore =>
      'Oudere meldingen konden niet worden geladen. Probeer het zo opnieuw.';

  @override
  String get notificationsFailedMarkAllRead =>
      'Markeren als gelezen is niet gelukt. Probeer het zo opnieuw.';

  @override
  String get notificationsFailedMarkRead => 'Als gelezen markeren mislukt.';

  @override
  String get notificationsNoHouseholdDesc =>
      'Maak een huishouden aan of sluit je aan bij een bestaand huishouden om meldingen te ontvangen.';

  @override
  String get notificationsNoNotifications => 'Nog geen meldingen';

  @override
  String get notificationsNoNotificationsDesc =>
      'Als iemand een klusje toevoegt, een rekening verdeelt of je noemt, zie je dat hier.';

  @override
  String notificationsUnreadLabel(String title) {
    return 'Ongelezen, $title';
  }

  @override
  String get notificationsSectionToday => 'Vandaag';

  @override
  String get notificationsSectionYesterday => 'Gisteren';

  @override
  String get notificationsSectionEarlier => 'Eerder';

  @override
  String get notificationsTimeNow => 'nu';

  @override
  String notificationsTimeMinutes(int minutes) {
    return '$minutes m';
  }

  @override
  String notificationsTimeHours(int hours) {
    return '$hours u';
  }

  @override
  String notificationsTimeDays(int days) {
    return '$days d';
  }

  @override
  String get notifPrefAppBarTitle => 'Meldingsvoorkeuren';

  @override
  String get notifPrefFailedLoad => 'Meldingsvoorkeuren laden mislukt.';

  @override
  String get notifPrefFailedSave =>
      'Kan deze voorkeur niet opslaan. Controleer je verbinding en probeer het opnieuw.';

  @override
  String get notifPrefNoHouseholdDesc =>
      'Sluit je aan bij een huishouden of maak er een aan om je meldingsvoorkeuren in te stellen.';

  @override
  String get notifPrefNoPreferences => 'Nog geen voorkeuren';

  @override
  String get notifPrefNoPreferencesDesc =>
      'Voorkeuren worden aangemaakt wanneer je lid wordt van een huishouden. Ben je net lid geworden, dan verschijnen ze zo.';

  @override
  String get notifPrefGroupName => 'Meldingen';

  @override
  String get notifPrefChoreDueDayOf =>
      'Mijn klusjes, op de ochtend dat ze aan de beurt zijn';

  @override
  String get notifPrefListItemAdded => 'Lijstitem toegevoegd';

  @override
  String get notifPrefExpenseCreated => 'Geldactiviteit';

  @override
  String get notifPrefExpenseCreatedDesc =>
      'Uitgaven, terugkerende kosten en verrekeningen';

  @override
  String get notifPrefMealPlanChanged => 'Maaltijdplanning gewijzigd';

  @override
  String get notifPrefWeeklyDigest => 'Wekelijkse samenvatting';

  @override
  String get notifPrefPinwallReminders => 'Herinneringen';

  @override
  String get notifPrefPinwallRemindersDesc =>
      'Wanneer een prikbordnotitie of lijstherinnering afgaat';

  @override
  String get notifPrefPushNotifications => 'Pushmeldingen';

  @override
  String get notifPrefEmailNotifications => 'E-mailmeldingen';

  @override
  String get notifPrefEmailNotificationsDesc =>
      'Belangrijke herinneringen per e-mail ontvangen';

  @override
  String get shoppingTripAppBarTitle => 'Boodschappen doen';

  @override
  String get shoppingTripChooseStore => 'Winkel kiezen';

  @override
  String get shoppingTripNoLists => 'Nog geen lijsten';

  @override
  String get shoppingTripNoListsDesc =>
      'Maak een boodschappenlijst om boodschappen te gaan doen';

  @override
  String get shoppingTripAllCaughtUp => 'Niets meer te halen';

  @override
  String get shoppingTripAllCaughtUpDesc =>
      'Geen open items in je lijsten. Voeg items toe aan een lijst om ze hier te zien.';

  @override
  String get shoppingTripSortedByAisles => 'Gesorteerd op winkelpaden';

  @override
  String shoppingTripSortedByStoreAisles(String store) {
    return 'Gesorteerd op de paden van $store';
  }

  @override
  String get shoppingTripFinish => 'Boodschappen afronden';

  @override
  String shoppingTripBasketBar(num collected, String price) {
    return '/ $collected gepakt$price';
  }

  @override
  String shoppingTripItemsWorthDone(String amount) {
    return 'Boodschappen klaar, $amount in de mand';
  }

  @override
  String get shoppingTripAddExpense => 'Uitgave toevoegen';

  @override
  String get shoppingTripFallbackList => 'Lijst';

  @override
  String get scannerAppBarTitle => 'Scanner';

  @override
  String get scannerListHint =>
      'Maak een foto van een boodschappenlijst, met de hand geschreven of geprint. Die wordt op dit apparaat gelezen.';

  @override
  String get scannerTakePhoto => 'Foto maken';

  @override
  String get scannerChooseFromGallery => 'Kiezen uit galerij';

  @override
  String get smartCaptureBack => 'Terug';

  @override
  String get smartCaptureShowEnhanced => 'Verbeterd tonen';

  @override
  String get smartCaptureOriginal => 'Origineel';

  @override
  String get smartCaptureUseAnyway => 'Toch gebruiken';

  @override
  String get smartCaptureUseScan => 'Scan gebruiken';

  @override
  String get smartCaptureRetake => 'Opnieuw maken';

  @override
  String get smartCaptureReady => 'Klaar';

  @override
  String get smartCaptureUsable => 'Bruikbaar';

  @override
  String get smartCaptureRetakeSuggested => 'Liever opnieuw maken';

  @override
  String get liveSmartCaptureNoCamera => 'Geen camera beschikbaar.';

  @override
  String get liveSmartCaptureCouldNotOpen => 'Kon de camera niet openen.';

  @override
  String get liveSmartCaptureFrameList => 'Zet de lijst in beeld';

  @override
  String get captureHintFindEdges =>
      'Zorg dat de randen van de lijst te zien zijn';

  @override
  String get captureHintMoveCloser => 'Ga dichterbij';

  @override
  String get captureHintEdgesFound => 'Randen gevonden';

  @override
  String get captureHintLeaveRoom => 'Laat wat ruimte rond de randen';

  @override
  String get guestCheckNotConfigured =>
      'Gasttoegang is niet beschikbaar in deze versie van de app. Maak in plaats daarvan een account aan.';

  @override
  String get guestCheckBlocked =>
      'De aanmeldcontrole kon niet laden. Controleer of er een blocker actief is en probeer het opnieuw.';

  @override
  String get guestCheckFailed =>
      'Gasttoegang kon niet worden gecontroleerd. Probeer het opnieuw.';

  @override
  String get inviteScanTorchTooltip => 'Lamp aan- of uitzetten';

  @override
  String get captureHintHoldSteady => 'Houd stil';

  @override
  String get captureHintClearerPhoto => 'Probeer een scherpere foto';

  @override
  String get captureHintMoreLight => 'Zoek meer licht';

  @override
  String get captureHintReduceGlare => 'Vermijd schittering';

  @override
  String get captureHintReadyToScan => 'Klaar om te scannen';

  @override
  String get captureHintLooksUsable => 'Lijkt bruikbaar';

  @override
  String get liveSmartCaptureCameraUnavailable => 'Camera niet beschikbaar';

  @override
  String get liveSmartCaptureGallery => 'Galerij';

  @override
  String get liveSmartCaptureScan => 'Scannen';

  @override
  String get liveSmartCaptureCouldNotCapture => 'Kon die foto niet maken.';

  @override
  String get scanCheckPick =>
      'Tik aan wat er staat. Een regel die open blijft, komt niet op de lijst.';

  @override
  String get scanCheckRest => 'Duidelijk gelezen';

  @override
  String get scanCheckMissing => 'Mist er iets? Tik het aan op de foto.';

  @override
  String get scanCheckAddLine => 'Regel toevoegen';

  @override
  String get scanCheckAddPhoto => 'Nog een foto';

  @override
  String get scanCheckRetake => 'Nieuwe foto maken';

  @override
  String get scanCheckHard =>
      'Deze foto is lastig te lezen. Van dichterbij en met goed licht lukt het misschien beter.';

  @override
  String get scanCheckNothing => 'Geen lijst gevonden op deze foto.';

  @override
  String scanCheckProgress(int n, int count) {
    return 'Regel $n van $count';
  }

  @override
  String scanCheckOpenLines(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count open regels blijven weg',
      one: '$count open regel blijft weg',
    );
    return '$_temp0';
  }

  @override
  String get scanCheckOnList => 'Staat al op de lijst';

  @override
  String scanCheckTopsUp(String item) {
    return 'Komt bij $item op de lijst';
  }

  @override
  String get scanCheckTwice => 'Staat er dubbel, komt er één keer op';

  @override
  String scanCheckWhat(int n) {
    return 'Regel $n: wat staat er?';
  }

  @override
  String get scanCheckWhatField => 'Wat er staat';

  @override
  String get scanCheckType => 'Typen';

  @override
  String scanCheckPiece(int n) {
    return 'Foto van regel $n';
  }

  @override
  String get scanCheckPhoto => 'Foto van de lijst';

  @override
  String scanCheckPhotoNumber(int n) {
    return 'Foto $n';
  }

  @override
  String scanCheckPutBack(String item) {
    return '$item terugzetten';
  }

  @override
  String get liveSmartCaptureRefused =>
      'De camera mag niet gebruikt worden. Sta het toe in de instellingen van de telefoon of kies een foto.';

  @override
  String get scanReviewReviewItems => 'Lijst nakijken';

  @override
  String get scanReviewNotSure => 'Niet zeker gelezen';

  @override
  String scanReviewNotAddedYet(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count regels staan nog niet op de lijst',
      one: '$count regel staat nog niet op de lijst',
    );
    return '$_temp0';
  }

  @override
  String get scanReviewLeaveOut => 'Weglaten';

  @override
  String get scanReviewIgnored => 'Weggelaten';

  @override
  String get scanReviewNewList => 'Nieuwe lijst';

  @override
  String get scanReviewAddToWhichList => 'Aan welke lijst toevoegen?';

  @override
  String get scanReviewNewListOption => 'Nieuwe lijst…';

  @override
  String get scanReviewScannedList => 'Gescande lijst';

  @override
  String get scanReviewCreateList => 'Lijst aanmaken';

  @override
  String scanReviewRemoveItem(String item) {
    return '$item verwijderen';
  }

  @override
  String get scanReviewEditItem => 'Item bewerken';

  @override
  String get shareTargetAppBarTitle => 'Opslaan in mitlist';

  @override
  String get shareTargetSharedText => 'Gedeelde tekst';

  @override
  String get shareTargetSharedLinkTitle => 'Gedeelde link';

  @override
  String get shareTargetSharedItemsTitle => 'Gedeelde items';

  @override
  String get shareTargetPasteHint => 'Plak of typ de gedeelde tekst hier…';

  @override
  String get shareTargetAddPhotos => 'Foto\'s toevoegen';

  @override
  String shareTargetPhotosAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count foto\'s toegevoegd',
      one: '$count foto toegevoegd',
    );
    return '$_temp0';
  }

  @override
  String get shareTargetDestLists => 'Lijsten';

  @override
  String get shareTargetDestListsDesc =>
      'Opslaan in een boodschappen- of takenlijst';

  @override
  String get shareTargetDestPinwall => 'Prikbord';

  @override
  String get shareTargetDestPinwallDesc =>
      'Plaats een notitie (eventueel met foto\'s) voor je huishouden';

  @override
  String get shareTargetDestRecipes => 'Recepten';

  @override
  String get shareTargetDestRecipesDesc => 'Toevoegen aan opgeslagen recepten';

  @override
  String get shareTargetSelectHousehold => 'Huishouden kiezen';

  @override
  String get shareTargetSaved => 'Opgeslagen';

  @override
  String get shareTargetFailedSave => 'Opslaan mislukt. Probeer het opnieuw.';

  @override
  String get shareTargetValidationText => 'Plak of typ iets om op te slaan.';

  @override
  String get shareTargetValidationNote =>
      'Voeg een notitie of minstens één foto toe.';

  @override
  String get shareTargetValidationHousehold =>
      'Maak eerst een huishouden aan of sluit je aan bij een bestaand huishouden.';

  @override
  String get expenseCreationTitle => 'Uitgave toevoegen';

  @override
  String get expenseCreationAmountHint => '0,00';

  @override
  String expenseCreationRateHint(String currency, String groupCurrency) {
    return 'Koers: 1 $currency = ? $groupCurrency';
  }

  @override
  String get expenseCreationWhatsItFor => 'Waar is dit voor?';

  @override
  String get expenseCreationCategoryLabel => 'Categorie';

  @override
  String get expenseCreationDatePrefix => 'Datum';

  @override
  String get expenseCategoryGroceries => 'Boodschappen';

  @override
  String get expenseCategoryDining => 'Uit eten';

  @override
  String get expenseCategoryTransport => 'Vervoer';

  @override
  String get expenseCategoryUtilities => 'Gas, water, licht';

  @override
  String get expenseCategoryHousehold => 'Huishouden';

  @override
  String get expenseCategoryEntertainment => 'Vrije tijd';

  @override
  String get expenseCategoryHealth => 'Gezondheid';

  @override
  String get expenseCategoryOther => 'Overig';

  @override
  String get expenseCreationNotesHint => 'Notities (optioneel)';

  @override
  String expenseCreationStartsOn(String date) {
    return 'Vanaf $date';
  }

  @override
  String get expenseCreationRepeatNever => 'Herhaalt niet';

  @override
  String get expenseCreationRepeatNeverOption => 'Nooit';

  @override
  String get expenseCreationRepeatDaily => 'Herhaalt dagelijks';

  @override
  String get expenseCreationRepeatWeekly => 'Herhaalt wekelijks';

  @override
  String get expenseCreationRepeatBiweekly => 'Herhaalt elke 2 weken';

  @override
  String get expenseCreationRepeatMonthly => 'Herhaalt maandelijks';

  @override
  String get expenseCreationRepeatQuarterly => 'Herhaalt per kwartaal';

  @override
  String get expenseCreationRepeatYearly => 'Herhaalt jaarlijks';

  @override
  String expenseCreationRepeatCurrencyHint(String currency) {
    return 'Terugkerende uitgaven worden vastgelegd in $currency.';
  }

  @override
  String get expenseCreationRecurringTitle => 'Nieuwe terugkerende uitgave';

  @override
  String get expenseCreationRecurringEditTitle =>
      'Terugkerende uitgave bewerken';

  @override
  String get expenseCreationRecurringAdded => 'Terugkerende uitgave toegevoegd';

  @override
  String get expenseCreationRecurringSaved => 'Terugkerende uitgave bijgewerkt';

  @override
  String get recurringEditTooltip => 'Bewerken';

  @override
  String get expenseCreationSplitMode => 'Verdeelmodus';

  @override
  String expenseCreationSplitTotal(String amount) {
    return 'Totaal $amount';
  }

  @override
  String get expenseCreationSplitEqual => 'Gelijk';

  @override
  String get expenseCreationSplitExact => 'Exact';

  @override
  String get expenseCreationSplitShares => 'Aandelen';

  @override
  String get expenseCreationSplitPercent => 'Percentage';

  @override
  String get expenseCreationSplitHintExact =>
      'Vul per persoon het exacte bedrag in.';

  @override
  String get expenseCreationSplitHintPercent =>
      'Vul ieders aandeel in, samen 100%.';

  @override
  String get expenseCreationSplitHintShares =>
      'Verdeel naar aandelen, bijv. wie 2 aandelen heeft, betaalt dubbel.';

  @override
  String get expenseCreationSplitHintEqual =>
      'Verdeel het totaal gelijk over de gekozen leden.';

  @override
  String get expenseCreationSplitSharesLabel => 'Aandelen';

  @override
  String get expenseCreationSplitValuesAmount => 'Bedrag';

  @override
  String get expenseCreationSplitValuesPercent => '%';

  @override
  String get expenseCreationPaidBy => 'Betaald door';

  @override
  String get expenseCreationSplitWith => 'Verdelen met';

  @override
  String get expenseCreationSelectSplitter =>
      'Selecteer minstens één persoon om mee te verdelen.';

  @override
  String get expenseCreationEnterAmount =>
      'Voer een bedrag in om elk aandeel te bekijken.';

  @override
  String get expenseCreationValidationAmount =>
      'Voer een geldig bedrag groter dan nul in.';

  @override
  String expenseCreationAmountAmbiguous(String whole) {
    return 'Bedoel je $whole? Laat het scheidingsteken voor duizendtallen weg.';
  }

  @override
  String get expenseCreationValidationRate =>
      'Voer een wisselkoers groter dan nul in.';

  @override
  String get expenseCreationRateAutoFilled =>
      'Koers automatisch ingevuld. Je kunt hem aanpassen.';

  @override
  String get expenseCreationExpenseAdded => 'Uitgave toegevoegd';

  @override
  String expenseCreationSummaryPaidBySplit(String payer, String how) {
    return 'Betaald door $payer · $how verdeeld';
  }

  @override
  String get expenseCreationSummaryYou => 'jou';

  @override
  String get expenseCreationSplitHowEqual => 'gelijk';

  @override
  String get expenseCreationSplitHowExact => 'in exacte bedragen';

  @override
  String get expenseCreationSplitHowShares => 'naar aandelen';

  @override
  String get expenseCreationSplitHowPercent => 'in percentages';

  @override
  String get expenseCreationEditSplitSemantic =>
      'Bewerken wie betaald heeft en hoe het verdeeld is';

  @override
  String get pinwallBoardLabel => 'Prikbord';

  @override
  String get pinwallDragHint =>
      'Sleep notities om te verplaatsen  ·  Knijp om te zoomen';

  @override
  String get pinwallAddNote => 'Notitie toevoegen';

  @override
  String pinwallPresenceHere(String names) {
    return '$names nu hier';
  }

  @override
  String get pinwallCloseBoard => 'Prikbord sluiten';

  @override
  String get pinwallEmptyBoard =>
      'Nog niets opgeprikt.\nLaat een notitie achter voor het huis: de wifi-code, een herinnering, een bedankje.';

  @override
  String pinwallNoteSemantics(String user, String content) {
    return '$user · $content';
  }

  @override
  String pinwallReminderLabel(String text) {
    return 'Herinnering · $text';
  }

  @override
  String pinwallRemindedLabel(String text) {
    return 'Herinnerd · $text';
  }

  @override
  String get pinwallChooseReminderDate => 'Datum voor herinnering kiezen';

  @override
  String get pinwallChooseReminderTime => 'Tijd voor herinnering kiezen';

  @override
  String get pinwallLinkTo => 'Koppelen aan…';

  @override
  String get pinwallRemoveLink => 'Koppeling verwijderen';

  @override
  String get pinwallOpenBoard => 'Prikbord openen';

  @override
  String get pinwallLinkToChore => 'Koppelen aan klusje, lijst…';

  @override
  String get pinwallPickFutureTime => 'Kies een tijd in de toekomst.';

  @override
  String get pinwallAllNotes => 'Alle notities';

  @override
  String get pinwallPostHint => 'Plaats een notitie voor het huishouden…';

  @override
  String get pinwallAddReminder => 'Herinnering toevoegen';

  @override
  String pinwallReminderSet(String label) {
    return 'Herinnering ingesteld voor $label. Tik om te wijzigen.';
  }

  @override
  String get pinwallClearReminder => 'Herinnering wissen';

  @override
  String get pinwallAttachPhoto => 'Foto bijvoegen';

  @override
  String get pinwallPinIt => 'Opprikken';

  @override
  String get pinwallCouldNotLoadImage => 'Kon afbeelding niet laden.';

  @override
  String get pinwallRemoveFromPost => 'Uit notitie verwijderen';

  @override
  String get pinwallCouldNotRemovePhoto => 'Kon foto niet verwijderen.';

  @override
  String get pinwallLinkedList => 'Gekoppelde lijst';

  @override
  String get pinwallLinkedChore => 'Gekoppeld klusje';

  @override
  String get pinwallLinkedExpense => 'Gekoppelde uitgave';

  @override
  String get pinwallEditNote => 'Notitie bewerken';

  @override
  String get pinwallNoteColor => 'Kleur';

  @override
  String get pinwallNoteSize => 'Formaat';

  @override
  String get pinwallNoteSizeSmall => 'Klein';

  @override
  String get pinwallNoteSizeMedium => 'Middelgroot';

  @override
  String get pinwallNoteSizeLarge => 'Groot';

  @override
  String get pinwallColorYellow => 'Geel';

  @override
  String get pinwallColorPeach => 'Perzik';

  @override
  String get pinwallColorMint => 'Mint';

  @override
  String get pinwallColorSky => 'Lichtblauw';

  @override
  String get pinwallColorBlush => 'Roze';

  @override
  String get pinwallColorLavender => 'Lavendel';

  @override
  String get pinwallCouldNotSaveNote => 'Kon de notitie niet opslaan.';

  @override
  String get sheetFailedChangesOpUpdatePinwallPost =>
      'Prikbordnotitie bewerken';

  @override
  String get pinwallPhotoNote => 'Fotonotitie';

  @override
  String get pinwallAddPhotoMenu => 'Foto toevoegen';

  @override
  String get tonightBreakfast => 'Vandaag · Ontbijt';

  @override
  String get tonightLunch => 'Vandaag · Lunch';

  @override
  String get accountLanguage => 'Taal';

  @override
  String get accountLanguageSystem => 'Systeem';

  @override
  String get navHome => 'Start';

  @override
  String get navChores => 'Klusjes';

  @override
  String get navMoney => 'Geld';

  @override
  String get navLists => 'Lijsten';

  @override
  String get navKitchen => 'Keuken';

  @override
  String get offlineBannerTitle => 'Synchronisatie';

  @override
  String get offlineBannerStatusOffline => 'Offline';

  @override
  String get offlineBannerStatusPending => 'In afwachting';

  @override
  String get offlineBannerStatusFailed => 'Mislukt';

  @override
  String get offlineBannerRetryHint =>
      'Wijzigingen worden automatisch opnieuw geprobeerd zodra de verbinding is hersteld.';

  @override
  String get offlineBannerOfflineHint =>
      'Je kunt offline gewoon wijzigingen blijven maken. Alles wordt gesynchroniseerd zodra je weer verbinding hebt.';

  @override
  String get offlineBannerBarOffline =>
      'Offline, wijzigingen worden gesynchroniseerd zodra je weer online bent';

  @override
  String offlineBannerSyncingCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count wijzigingen synchroniseren…',
      one: '$count wijziging synchroniseren…',
    );
    return '$_temp0';
  }

  @override
  String get initialSyncFailed =>
      'Vernieuwen mislukt — tik om opnieuw te proberen';

  @override
  String syncLastUpdated(String when) {
    return 'Laatst bijgewerkt: $when';
  }

  @override
  String initialSyncSavedCopy(String when) {
    return 'Opgeslagen kopie · laatst bijgewerkt: $when';
  }

  @override
  String offlineBannerFailedCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Kon $count wijzigingen niet synchroniseren',
      one: 'Kon $count wijziging niet synchroniseren',
    );
    return '$_temp0';
  }

  @override
  String get offlineBannerFailedOne => 'Kon een wijziging niet synchroniseren';

  @override
  String offlineBannerConflictCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dingen zijn twee keer gewijzigd. Kies wat blijft.',
      one: '$count ding is twee keer gewijzigd. Kies wat blijft.',
    );
    return '$_temp0';
  }

  @override
  String get offlineBannerConflictOne =>
      'Op twee plekken gewijzigd. Kies wat blijft.';

  @override
  String get offlineBannerRetry => 'Opnieuw';

  @override
  String get composerScanList => 'Lijst scannen';

  @override
  String get composerAddItem => 'Item toevoegen';

  @override
  String get listItemViewPhoto => 'Foto bekijken';

  @override
  String get listItemAddPhoto => 'Foto toevoegen';

  @override
  String get listItemRemovePhoto => 'Foto verwijderen';

  @override
  String get listItemQuantityAmount => 'Aantal';

  @override
  String get listItemNoteLabel => 'Notitie';

  @override
  String listDetailProgress(int done, int total) {
    return '$done van $total klaar';
  }

  @override
  String listOpenCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count te gaan',
      one: '$count te gaan',
      zero: 'Alles klaar',
    );
    return '$_temp0';
  }

  @override
  String get listSortListView => 'Lijstweergave';

  @override
  String listItemAddedBy(String name) {
    return 'Toegevoegd door $name';
  }

  @override
  String listItemMarkUnchecked(String name) {
    return '$name als niet-afgevinkt markeren';
  }

  @override
  String listItemMarkChecked(String name) {
    return '$name als afgevinkt markeren';
  }

  @override
  String listItemViewPhotoFor(String name) {
    return 'Foto voor $name bekijken';
  }

  @override
  String listItemRetryPhotoFor(String name) {
    return 'Foto voor $name niet verstuurd. Opnieuw proberen';
  }

  @override
  String get listItemFailedSave =>
      'Opslaan mislukt. Tik op de synchronisatiebalk om het opnieuw te proberen';

  @override
  String get listItemUnit => 'Eenheid';

  @override
  String get listItemMoveUp => 'Omhoog';

  @override
  String get listItemMoveDown => 'Omlaag';

  @override
  String get pinwallMoveLeft => 'Naar links';

  @override
  String get pinwallMoveRight => 'Naar rechts';

  @override
  String listEditDetailsFor(String name) {
    return 'Details van $name';
  }

  @override
  String get listEditUnitAdd => 'Eenheid toevoegen';

  @override
  String listEditUnitValue(String unit) {
    return 'Eenheid: $unit';
  }

  @override
  String get listEditPriceAdd => 'Prijs toevoegen';

  @override
  String listEditPriceValue(String price) {
    return 'Prijs: $price';
  }

  @override
  String get listEditNoteAdd => 'Notitie toevoegen';

  @override
  String listEditNoteValue(String note) {
    return 'Notitie: $note';
  }

  @override
  String get listEditClearUnit => 'Eenheid wissen';

  @override
  String get listEditClearPrice => 'Prijs wissen';

  @override
  String get listEditBack => 'Terug naar details';

  @override
  String listEditDeleteItem(String name) {
    return '$name verwijderen';
  }

  @override
  String get listEditUnitPieces => 'st.';

  @override
  String get listEditUnitPack => 'pak';

  @override
  String get listEditUnitCan => 'blik';

  @override
  String get listEditUnitBottle => 'fles';

  @override
  String get listItemOneLess => 'Eentje minder';

  @override
  String get listItemOneMore => 'Eentje meer';

  @override
  String get scanReadingList => 'Je lijst wordt gelezen…';

  @override
  String get scanCouldNotProcess =>
      'Kon de afbeelding niet verwerken. Probeer het opnieuw.';

  @override
  String get scanSnapYourList => 'Maak een foto van je lijst';

  @override
  String get scanTakePhoto => 'Foto maken';

  @override
  String get scanChooseFromGallery => 'Kiezen uit galerij';

  @override
  String get appDialogClose => 'Sluiten';

  @override
  String get shellNotifications => 'Meldingen';

  @override
  String get shellAccount => 'Account';

  @override
  String get currencyDropdownLabel => 'Valuta';

  @override
  String get passwordStrengthWeak => 'Zwak';

  @override
  String get passwordStrengthFair => 'Redelijk';

  @override
  String get passwordStrengthGood => 'Goed';

  @override
  String get passwordStrengthStrong => 'Sterk';

  @override
  String get checkToggleChecked => 'Aangevinkt';

  @override
  String get checkToggleNotChecked => 'Niet aangevinkt';

  @override
  String get calendarTomorrow => 'Morgen';

  @override
  String get authLoginEmail => 'E-mail';

  @override
  String get authLoginYouExample => 'jij@voorbeeld.nl';

  @override
  String get authLoginPassword => 'Wachtwoord';

  @override
  String get authLoginForgotPassword => 'Wachtwoord vergeten?';

  @override
  String get authLoginFillAllFields => 'Vul alle velden in.';

  @override
  String get authLoginEmailRequired => 'E-mail is verplicht.';

  @override
  String get authLoginPasswordRequired => 'Wachtwoord is verplicht.';

  @override
  String get authLoginRememberMe => 'Ingelogd blijven';

  @override
  String get authLoginGoogle => 'Doorgaan met Google';

  @override
  String get authLoginApple => 'Doorgaan met Apple';

  @override
  String get authLoginNoMethods =>
      'Op deze server staat geen manier om in te loggen aan. De beheerder moet inloggen met e-mail aanzetten of Google of Apple koppelen.';

  @override
  String get authLoginWithEmailButton => 'Inloggen met e-mail';

  @override
  String get authSignupWithEmailButton => 'Registreren met e-mail';

  @override
  String get authSignupGuestPrompt => 'Eerst even rondkijken?';

  @override
  String get authVerifyTitle => 'Bevestig je e-mail';

  @override
  String authVerifyBody(String email) {
    return 'Voer de code in die we naar $email hebben gestuurd.';
  }

  @override
  String get authVerifyCodeLabel => 'Verificatiecode';

  @override
  String get authVerifyCodeHint => 'Code van 8 tekens uit de e-mail';

  @override
  String get authVerifyButton => 'Bevestigen';

  @override
  String get authVerifyResend => 'Nieuwe code sturen';

  @override
  String get authVerifySent =>
      'Er is een nieuwe code onderweg. Kijk in je inbox en je spam-map.';

  @override
  String get authVerifyInvalid => 'Die code is ongeldig of verlopen.';

  @override
  String get authVerifyCodeRequired => 'Voer de code uit je e-mail in.';

  @override
  String get authLoginUnverified =>
      'Je e-mail is nog niet bevestigd. Bevestig hem om in te loggen.';

  @override
  String get accountVerifyPendingTitle => 'Maak je account af';

  @override
  String accountVerifyPendingBody(String email) {
    return 'We hebben een code naar $email gestuurd. Voer hem in om je account af te maken.';
  }

  @override
  String get accountVerifyEnterCode => 'Code invoeren';

  @override
  String get accountVerifyUseDifferentAddress => 'Ander adres gebruiken';

  @override
  String get accountVerifyLater =>
      'Je kunt de code op elk moment invoeren via je accountpagina.';

  @override
  String get accountUpgradeWithEmail => 'E-mail en wachtwoord gebruiken';

  @override
  String get oauthBackToAccount => 'Terug naar account';

  @override
  String authLoginOAuthUnsupported(String provider) {
    return '$provider-inloggen is momenteel alleen beschikbaar op web, Android en iOS.';
  }

  @override
  String get authLoginResetPasswordTitle => 'Wachtwoord herstellen';

  @override
  String get authLoginSendResetCode => 'Code versturen';

  @override
  String get authLoginResetCodeLabel => 'Herstelcode';

  @override
  String get authLoginResetCodeHint => 'Plak de code uit je e-mail';

  @override
  String get authLoginResetPasswordButton => 'Wachtwoord herstellen';

  @override
  String get authServerLink => 'Kies je server';

  @override
  String get authServerSheetTitle => 'Kies je server';

  @override
  String get authServerSheetBody =>
      'Vul het adres in waarop je mitlist opent, of scan de code uit de webapp (mitlist op je telefoon). Laat leeg voor de standaardserver.';

  @override
  String get authServerUrlLabel => 'Serveradres';

  @override
  String get authServerUrlHint => 'mitlist.example.com';

  @override
  String get authServerUrlInvalid =>
      'Vul het adres in waarop je mitlist opent, bijvoorbeeld mitlist.example.com. De telefoonapp heeft https nodig.';

  @override
  String get authServerUnreachable =>
      'Er antwoordde geen mitlist-server op dit adres.';

  @override
  String get authServerSave => 'Deze server gebruiken';

  @override
  String get authServerReset => 'Terug naar de standaardserver';

  @override
  String get authServerNoDefault =>
      'Deze build heeft geen standaardserver. Voer het adres van je server in om door te gaan.';

  @override
  String get authLoginResetCodeSent =>
      'Als dat e-mailadres bestaat, is er een herstelcode verstuurd.';

  @override
  String get authEmailDown =>
      'We kunnen nu geen e-mail versturen. Probeer het later opnieuw.';

  @override
  String get authEmailDownOthers =>
      'We kunnen nu geen e-mail versturen. Kies een van de andere manieren of probeer het later opnieuw.';

  @override
  String get authEmailDelayed =>
      'Er gaat nu geen e-mail de deur uit. Je code komt zodra dat weer lukt.';

  @override
  String get authLoginResetUnavailable =>
      'Deze server kan geen e-mail versturen, dus je wachtwoord kan hier niet worden hersteld. Vraag de beheerder om hulp.';

  @override
  String get authSignupEmailTaken =>
      'Er bestaat al een account met dit e-mailadres. Log daarmee in.';

  @override
  String get authLoginResetFillAllFields =>
      'Vul de code en beide wachtwoordvelden in.';

  @override
  String get authLoginResetSuccess =>
      'Wachtwoord bijgewerkt. Je bent ingelogd.';

  @override
  String get authLinkOpenInApp => 'Openen in de mitlist-app';

  @override
  String get authLinkContinueInBrowser => 'Doorgaan in de browser';

  @override
  String get authLinkBackToLogin => 'Terug naar inloggen';

  @override
  String get authVerifyLinkBody =>
      'Nog één tik. Bevestig in de app die je hebt geïnstalleerd, of hier in de browser.';

  @override
  String get authVerifyLinkMissing =>
      'In deze link ontbreekt de code. Voer de code uit je e-mail in.';

  @override
  String get authVerifyLinkVerifying => 'E-mail wordt bevestigd…';

  @override
  String get authVerifyLinkSuccess => 'E-mail bevestigd. Je bent binnen.';

  @override
  String get authResetTitle => 'Kies een nieuw wachtwoord';

  @override
  String get authResetBody =>
      'Kies een nieuw wachtwoord voor je account. Zodra het is opgeslagen, ben je ingelogd.';

  @override
  String get authResetSubmit => 'Wachtwoord opslaan en inloggen';

  @override
  String get authResetInvalidCode =>
      'Die code is ongeldig of verlopen. Vraag een nieuwe aan op het inlogscherm.';

  @override
  String get authSignupEmail => 'E-mail';

  @override
  String get authSignupEmailHint => 'jij@voorbeeld.nl';

  @override
  String get authSignupPassword => 'Wachtwoord';

  @override
  String get authSignupCreateAccount => 'Account aanmaken';

  @override
  String get authSignupHaveAccount => 'Heb je al een account?';

  @override
  String get authSignupClosedTitle =>
      'Deze server neemt geen nieuwe accounts aan';

  @override
  String get authSignupClosedBody =>
      'Log in als je al een account hebt, of vraag het aan wie deze server beheert.';

  @override
  String get authSignupInviteTitle =>
      'Nieuwe accounts hebben hier een uitnodiging nodig';

  @override
  String get authSignupInviteBody =>
      'Open de uitnodigingslink die iemand uit je huishouden je stuurde en registreer je vanaf daar.';

  @override
  String get authSignupSignInLink => 'Inloggen';

  @override
  String get authSignupFillAllFields => 'Vul alle velden in.';

  @override
  String get authSignupPasswordMinLength =>
      'Wachtwoord moet minstens 10 tekens lang zijn.';

  @override
  String get authPasswordTooLong =>
      'Het wachtwoord is te lang. Gebruik maximaal 72 tekens, minder met accenten of emoji.';

  @override
  String get authEmailInvalid => 'Vul een geldig e-mailadres in.';

  @override
  String get authSignupNameRequired => 'Naam is verplicht.';

  @override
  String get authSignupEmailRequired => 'E-mail is verplicht.';

  @override
  String get authSignupPasswordRequired => 'Wachtwoord is verplicht.';

  @override
  String get passwordRequirementLength => 'Minstens 10 tekens';

  @override
  String get authSignupNameHint => 'Je naam';

  @override
  String get authSignupTermsPrefix =>
      'Door een account aan te maken ga je akkoord met onze ';

  @override
  String get authSignupAnd => ' en ';

  @override
  String get authSignupPeriod => '.';

  @override
  String get authSignupPrivacyPolicy => 'Privacybeleid';

  @override
  String get authSignupTermsP1 =>
      'Gebruik mitlist verantwoord. Wat je in een huishouden deelt, is zichtbaar voor de leden van dat huishouden.';

  @override
  String get authSignupTermsP2 =>
      'Upload geen onwettige inhoud, doe je niet voor als iemand anders en misbruik de dienst niet. Accounts en gedeelde gegevens kunnen bij misbruik worden verwijderd.';

  @override
  String get authSignupTermsP3 =>
      'Huishoudens met maximaal vier leden gebruiken de gehoste dienst gratis. Grotere huishoudens hebben een Premium-abonnement nodig, dat je op elk moment kunt opzeggen. Bewaar zelf een export van alles wat belangrijk is.';

  @override
  String get legalReadFullText => 'Volledige tekst lezen';

  @override
  String get authSignupPrivacyP1 =>
      'mitlist bewaart de accountgegevens en de inhoud van je huishouden die nodig zijn om de app te laten werken.';

  @override
  String get authSignupPrivacyP2 =>
      'Gedeelde gegevens zoals lijsten, klusjes, uitgaven en recepten zijn zichtbaar voor andere leden van hetzelfde huishouden.';

  @override
  String get authSignupPrivacyP3 =>
      'Zet er alleen informatie in die je met je huishouden wilt delen.';

  @override
  String get authJoinInvitedTo => 'Je bent uitgenodigd voor';

  @override
  String authJoinMemberCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count leden',
      one: '$count lid',
    );
    return '$_temp0';
  }

  @override
  String get authJoinAccept => 'Uitnodiging accepteren';

  @override
  String get authJoinDecline => 'Weigeren';

  @override
  String get authJoinCheckingInvite => 'Uitnodiging controleren…';

  @override
  String get authJoinExpired =>
      'Deze uitnodiging is verlopen. Vraag om een nieuwe.';

  @override
  String get authJoinTitle => 'Lid worden van huishouden';

  @override
  String get authJoinSignInToJoin => 'Log in om mee te doen';

  @override
  String get authJoinCreateToJoin => 'Account aanmaken om mee te doen';

  @override
  String get authJoinCouldNotLoad =>
      'Uitnodigingsdetails konden niet worden geladen.';

  @override
  String get authJoinJoining => 'Lid worden…';

  @override
  String get authJoinYoureIn => 'Je zit erbij.';

  @override
  String authJoinInviteCodeSemantic(String code) {
    return 'Uitnodigingscode: $code';
  }

  @override
  String authJoinErrorWithHint(String error) {
    return '$error\n\nJe kunt ook een code invoeren via de huishoudenwisselaar.';
  }

  @override
  String get authOnboardingHaveCode => 'Heb je een uitnodigingscode?';

  @override
  String get authOnboardingNameTitle => 'Geef je huishouden een naam';

  @override
  String get authOnboardingNameBody => 'Je kunt hem later aanpassen.';

  @override
  String get authOnboardingPinIt => 'Huishouden aanmaken';

  @override
  String get authOnboardingInviteTitle => 'Haal je huisgenoten erbij';

  @override
  String get authOnboardingInviteBody =>
      'Deel deze code. Wie hem invoert, wordt lid van je huishouden.';

  @override
  String get authOnboardingGoToBoard => 'Verder';

  @override
  String get authOnboardingResolving => 'Je huishouden wordt geopend…';

  @override
  String get hubStatsChores => 'Klusjes';

  @override
  String get hubStatsDue => 'te doen';

  @override
  String get hubStatsBalance => 'Saldo';

  @override
  String get hubStatsLists => 'Lijsten';

  @override
  String get hubStatsReminders => 'Herinneringen';

  @override
  String get hubStatsPinwallReminder => 'prikbordherinnering';

  @override
  String get hubStatsPinwallReminders => 'prikbordherinneringen';

  @override
  String get hubQuickAddTitle => 'Snel toevoegen';

  @override
  String get hubQuickAddChore => 'Klusje toevoegen';

  @override
  String get hubQuickAddExpense => 'Uitgave toevoegen';

  @override
  String get hubQuickAddNote => 'Notitie opprikken';

  @override
  String get hubQuickAddList => 'Nieuwe lijst';

  @override
  String get hubActivityTitle => 'Activiteit';

  @override
  String get hubActivityEmpty =>
      'Nog niets gebeurd.\nActiviteit van je huishouden verschijnt hier.';

  @override
  String get hubActivityError =>
      'Activiteit kon niet worden geladen. Trek naar beneden om het opnieuw te proberen.';

  @override
  String get storePickerTitle => 'Winkel kiezen';

  @override
  String get storePickerNoStore => 'Geen winkel';

  @override
  String get storePickerNoStoreDesc =>
      'Sorteer op categorie in plaats van op de indeling van een winkel';

  @override
  String get storePickerLoadError => 'Winkels konden niet worden geladen.';

  @override
  String get smartCaptureLaunchTitle => 'Foto controleren';

  @override
  String get hubQuickAddToList => 'Toevoegen aan lijst';

  @override
  String get hubQuickAddShoppingTrip => 'Boodschappen doen';

  @override
  String get appBottomSheetDiscardTitle => 'Wijzigingen weggooien?';

  @override
  String get appBottomSheetDiscardBody =>
      'Je hebt wijzigingen die nog niet zijn opgeslagen.';

  @override
  String get appBottomSheetKeepEditing => 'Verder bewerken';

  @override
  String get sheetExpenseDetailTitle => 'Uitgavedetails';

  @override
  String get sheetExpenseDetailSplits => 'Verdeling';

  @override
  String get sheetSettlementTitle => 'Verrekening vastleggen';

  @override
  String get sheetGroupSettingsTitle => 'Huishoudinstellingen';

  @override
  String get sheetGroupSettingsName => 'Naam van het huishouden';

  @override
  String get sheetGroupSettingsSaved => 'Instellingen opgeslagen';

  @override
  String get sheetGroupSettingsCurrencyLocked =>
      'De valuta kan niet meer veranderen zodra het huishouden een uitgave, een betaling of een terugkerende uitgave heeft vastgelegd.';

  @override
  String get sheetGroupSettingsTimeZone => 'Tijdzone';

  @override
  String get sheetGroupSettingsTimeZoneDesc =>
      'Klusjes en terugkerende uitgaven vallen op de dagen van deze tijdzone.';

  @override
  String sheetGroupSettingsUseDeviceTimeZone(String zone) {
    return 'Tijdzone van deze telefoon gebruiken ($zone)';
  }

  @override
  String get notificationRecurringExpensePausedTitle =>
      'Terugkerende uitgave gepauzeerd';

  @override
  String notificationRecurringExpensePausedMemberLeft(String expense) {
    return '$expense is gepauzeerd: de persoon die het betaalt heeft het huishouden verlaten. Kies wie het nu betaalt om het te hervatten.';
  }

  @override
  String notificationRecurringExpensePausedCurrency(String expense) {
    return '$expense is gepauzeerd: het staat niet in de valuta van het huishouden. Zet het om naar de valuta van het huishouden om het te hervatten.';
  }

  @override
  String get sheetGroupSettingsLeave => 'Huishouden verlaten';

  @override
  String get sheetGroupSettingsLeaveConfirm =>
      'Wat je hebt toegevoegd blijft hier voor de anderen. Openstaand geld blijft open: je vindt het onder ‘Profiel’.';

  @override
  String get sheetGroupSettingsLeaveAction => 'Verlaten';

  @override
  String sheetGroupSettingsLeftHousehold(String name) {
    return 'Je hebt $name verlaten';
  }

  @override
  String householdGoneNotice(String name) {
    return 'Je zit niet meer in $name';
  }

  @override
  String get sheetGroupSettingsDelete => 'Huishouden verwijderen';

  @override
  String get sheetGroupSettingsDeleteConfirm =>
      'Dit huishouden en alle bijbehorende gegevens worden definitief verwijderd. Dit kan niet ongedaan worden gemaakt.';

  @override
  String get sheetRecipeAddToListTitle => 'Toevoegen aan lijst';

  @override
  String sheetRecipeAddToListAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items toegevoegd',
      one: '$count item toegevoegd',
    );
    return '$_temp0';
  }

  @override
  String get sheetJoinTitle => 'Lid worden van huishouden';

  @override
  String get sheetJoinCodeLabel => 'Uitnodigingscode';

  @override
  String get sheetJoinJoin => 'Lid worden';

  @override
  String get joinPasteButton => 'Plakken';

  @override
  String get joinScanButton => 'Scannen';

  @override
  String get joinScanTitle => 'Uitnodigingscode scannen';

  @override
  String get joinScanHint => 'Richt je camera op de QR-code van de uitnodiging';

  @override
  String get joinScanCameraError =>
      'Kan de camera niet openen. Controleer de camerarechten en probeer het opnieuw.';

  @override
  String get joinPasteFilled => 'Uitnodigingscode geplakt';

  @override
  String get joinPasteNoCode =>
      'Geen uitnodigingscode of link op je klembord gevonden';

  @override
  String get sheetCreateHouseholdTitle => 'Huishouden aanmaken';

  @override
  String get sheetCreateHouseholdName => 'Naam van het huishouden';

  @override
  String get sheetCreateHouseholdNameHint => 'bijv. Appartement 4B';

  @override
  String get sheetInviteTitle => 'Uitnodigen voor huishouden';

  @override
  String get sheetInviteCopy => 'Link kopiëren';

  @override
  String get sheetInviteCopied => 'Uitnodigingslink gekopieerd';

  @override
  String get sheetInviteShare => 'Link delen';

  @override
  String get sheetCreateListTitle => 'Nieuwe lijst';

  @override
  String get sheetCreateListName => 'Lijstnaam';

  @override
  String get sheetCreateListNameHint => 'bijv. Weekboodschappen';

  @override
  String get sheetCreateListType => 'Type';

  @override
  String get sheetCreateListTypeShopping => 'Boodschappen';

  @override
  String get sheetCreateListTypeTodo => 'Taken';

  @override
  String get sheetCreateListTypeCustom => 'Aangepast';

  @override
  String get sheetCostSummaryTitle => 'Kostenoverzicht';

  @override
  String get sheetCostSummaryTotal => 'Totaal';

  @override
  String get sheetConflictTitle => 'Welke blijft?';

  @override
  String get sheetConflictKeep => 'Houden';

  @override
  String get sheetConflictNone => 'Niets om uit te zoeken.';

  @override
  String get sheetConflictItemChanged => 'Een item is gewijzigd';

  @override
  String get sheetConflictExpenseChanged => 'Een uitgave is gewijzigd';

  @override
  String sheetConflictField(String label, String value) {
    return '$label: $value';
  }

  @override
  String get sheetConflictNothingShown => 'Geen zichtbare wijzigingen';

  @override
  String get sheetConflictBought => 'Gekocht';

  @override
  String get sheetConflictNotBought => 'Niet gekocht';

  @override
  String get sheetConflictDescription =>
      'Dit is ergens anders gewijzigd terwijl je het bewerkte.';

  @override
  String get sheetConflictLocal => 'Die van jou';

  @override
  String get sheetConflictServer => 'De andere';

  @override
  String get sheetConflictKeepLocal => 'Die van jou houden';

  @override
  String get sheetConflictKeepServer => 'De andere houden';

  @override
  String get sheetFailedChangesTitle => 'Mislukte wijzigingen';

  @override
  String get sheetFailedChangesDescription =>
      'Deze wijzigingen konden niet worden opgeslagen. Je kunt het opnieuw proberen of ze weggooien.';

  @override
  String get sheetFailedChangesRetryAll => 'Alles opnieuw';

  @override
  String get sheetFailedChangesDiscard => 'Weggooien';

  @override
  String get sheetFailedChangesRetry => 'Opnieuw';

  @override
  String get sheetFailedChangesEmpty =>
      'Geen mislukte wijzigingen. Alles is gesynchroniseerd of wacht op een nieuwe poging.';

  @override
  String get sheetFailedChangesOpAddItem => 'Item toevoegen';

  @override
  String get sheetFailedChangesOpUpdateItem => 'Item bijwerken';

  @override
  String get sheetFailedChangesOpDeleteItem => 'Item verwijderen';

  @override
  String get sheetFailedChangesOpReorderItems => 'Lijst herschikken';

  @override
  String get sheetFailedChangesOpCreateExpense => 'Uitgave toevoegen';

  @override
  String get sheetFailedChangesOpUpdateExpense => 'Uitgave bijwerken';

  @override
  String get sheetFailedChangesOpDeleteExpense => 'Uitgave verwijderen';

  @override
  String get sheetFailedChangesOpCreateRecipe => 'Recept toevoegen';

  @override
  String get sheetFailedChangesOpUpdateRecipe => 'Recept bijwerken';

  @override
  String get sheetFailedChangesOpDeleteRecipe => 'Recept verwijderen';

  @override
  String get sheetFailedChangesOpCompleteChore => 'Klusje voltooien';

  @override
  String get sheetFailedChangesOpSkipChore => 'Klusje overslaan';

  @override
  String get sheetFailedChangesOpRescheduleChore => 'Klusje opnieuw plannen';

  @override
  String get sheetFailedChangesOpUndoChore => 'Klusje ongedaan maken';

  @override
  String get sheetFailedChangesOpCreatePinwallPost => 'Op prikbord plaatsen';

  @override
  String get sheetFailedChangesOpDeletePinwallPost =>
      'Prikbordnotitie verwijderen';

  @override
  String get sheetFailedChangesOpChange => 'Wijziging';

  @override
  String get sheetGroupSettingsChoreZonesUpdated => 'Kluszones bijgewerkt';

  @override
  String get sheetGroupSettingsRemoveMember => 'Lid verwijderen';

  @override
  String sheetGroupSettingsRemoveMemberConfirm(String name) {
    return '$name uit dit huishouden verwijderen?';
  }

  @override
  String sheetGroupSettingsMemberRemoved(String name) {
    return '$name verwijderd';
  }

  @override
  String get sheetGroupSettingsHouseholdDeleted => 'Huishouden verwijderd';

  @override
  String get sheetGroupSettingsDescriptionHint =>
      'Een paar woorden over dit huishouden';

  @override
  String get sheetGroupSettingsChoreZonesLabel => 'Kluszones';

  @override
  String get sheetGroupSettingsChoreZonesDesc =>
      'Ruimtes in je huis om klusjes te groeperen. Je ziet ze als je een klusje toevoegt.';

  @override
  String get sheetGroupSettingsAddZone => 'Zone toevoegen';

  @override
  String get sheetGroupSettingsZoneHint => 'Keuken, Badkamer…';

  @override
  String get sheetGroupSettingsSaveZones => 'Zones opslaan';

  @override
  String get sheetGroupSettingsMembersLabel => 'Leden';

  @override
  String get sheetGroupSettingsFormerMembersLabel => 'Voormalige leden';

  @override
  String get sheetGroupSettingsFormerMember => 'Niet meer in het huishouden';

  @override
  String sheetGroupSettingsVeryBigNote(int count) {
    return 'Hier wonen $count mensen. mitlist is gemaakt voor huishoudens tot ongeveer 300, dus sommige schermen hebben iets meer tijd nodig.';
  }

  @override
  String get listSectionMenu => 'Afdeling';

  @override
  String get listSectionPickTitle => 'Van wie is deze lijst?';

  @override
  String get listSectionWholeHousehold => 'Het hele huishouden';

  @override
  String get sectionsTitle => 'Afdelingen';

  @override
  String get sectionsHint =>
      'Verdiepingen of keukens van een groot huishouden. Lijsten en verdelingen kunnen voor één afdeling zijn.';

  @override
  String get sectionsAdd => 'Afdeling toevoegen';

  @override
  String get sectionsJoin => 'Meedoen';

  @override
  String get sectionsLeave => 'Verlaten';

  @override
  String get sectionsChange => 'Afdeling wijzigen';

  @override
  String get sectionsDelete => 'Afdeling verwijderen';

  @override
  String get sectionsNameHint => 'Keuken 2';

  @override
  String sectionsPeople(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count personen',
      one: '1 persoon',
      zero: 'Nog niemand',
    );
    return '$_temp0';
  }

  @override
  String get sheetGroupSettingsInvite => 'Uitnodigen';

  @override
  String sheetGroupSettingsRemoveMemberTooltip(String name) {
    return '$name verwijderen';
  }

  @override
  String get tonightRecipe => 'Recept';

  @override
  String get tonightHeader => 'Vanavond';

  @override
  String get tonightCook => 'Koken';

  @override
  String get tonightNothingPlanned => 'Niets gepland voor vanavond';

  @override
  String get tonightPlanDinner => 'Avondeten plannen';

  @override
  String activityAddedToList(String name, String when) {
    return '$name aan een lijst toegevoegd · $when';
  }

  @override
  String activityAddedToNamedList(String name, String list, String when) {
    return '$name toegevoegd aan $list · $when';
  }

  @override
  String activityAddedItemToList(String when) {
    return 'Een item aan een lijst toegevoegd · $when';
  }

  @override
  String activityLoggedExpense(String name, String when) {
    return '$name genoteerd · $when';
  }

  @override
  String activityChangedExpenseAmount(
      String name, String before, String after, String when) {
    return '$name gewijzigd van $before naar $after · $when';
  }

  @override
  String activityEditedExpense(String name, String when) {
    return '$name bewerkt · $when';
  }

  @override
  String activityEditedExpenseGeneric(String when) {
    return 'Een uitgave bewerkt · $when';
  }

  @override
  String activityLoggedExpenseGeneric(String when) {
    return 'Een uitgave genoteerd · $when';
  }

  @override
  String activityCompletedChore(String name, String when) {
    return '$name gedaan · $when';
  }

  @override
  String activityCompletedChoreGeneric(String when) {
    return 'Een klusje gedaan · $when';
  }

  @override
  String activitySavedRecipe(String name, String when) {
    return '$name opgeslagen · $when';
  }

  @override
  String activitySavedRecipeGeneric(String when) {
    return 'Een recept opgeslagen · $when';
  }

  @override
  String activityPlannedMeal(String name, String when) {
    return '$name gepland · $when';
  }

  @override
  String activityUpdatedMealPlan(String when) {
    return 'Maaltijdplanning bijgewerkt · $when';
  }

  @override
  String get activityYou => 'Jij';

  @override
  String get activityMember => 'Lid';

  @override
  String inviteLinkShareText(String link, String code) {
    return 'Doe mee met mijn huishouden op mitlist.\nTik: $link\nOf open mitlist en voer de code in: $code';
  }

  @override
  String get recurringTomorrow => 'Morgen';

  @override
  String get recurringCouldNotUpdate =>
      'Terugkerende uitgave kon niet worden bijgewerkt.';

  @override
  String get recurringCouldNotDelete =>
      'Terugkerende uitgave kon niet worden verwijderd.';

  @override
  String get recipeAddToListNoLists => 'Geen lijsten';

  @override
  String get recipeAddToListCreateListFirst =>
      'Maak eerst een lijst om ingrediënten toe te voegen';

  @override
  String get costSummaryNoPrices =>
      'Nog geen prijzen. Tik op een item en vul de prijs in om te zien wat de boodschappen kosten.';

  @override
  String get costSummaryNotAvailable => 'N.v.t.';

  @override
  String get costSummaryEqualShare => 'Gelijk aandeel per persoon';

  @override
  String get costSummaryItemsWithPrices => 'Items met prijzen';

  @override
  String get costSummaryNone => 'Geen';

  @override
  String get costSummaryGenerateExpense => 'Uitgave genereren';

  @override
  String get createListShoppingDesc =>
      'Het handigst voor boodschappen en andere inkopen met hoeveelheden.';

  @override
  String get createListNameRequired => 'Lijstnaam is verplicht';

  @override
  String get createListCreated => 'Lijst aangemaakt';

  @override
  String get joinCodeFormatHint =>
      'Codes zien eruit als WOORD-WOORD-X7WM2K9PQ6R8S. Vraag het aan degene die je heeft uitgenodigd.';

  @override
  String get joinCodeFormatHintSpoken =>
      'De vier letters of de code uit de uitnodiging.';

  @override
  String inviteCodeLabel(String code) {
    return 'Uitnodigingscode: $code';
  }

  @override
  String get inviteQrTitle => 'QR-code voor uitnodiging';

  @override
  String get inviteQrSemantic => 'QR-code voor uitnodiging';

  @override
  String get inviteQrHint =>
      'Scan met je telefooncamera om mee te doen, of deel de code hieronder.';

  @override
  String get inviteGenerating => 'Genereren…';

  @override
  String get inviteNewCode => 'Nieuwe code';

  @override
  String get createHouseholdCreated => 'Huishouden aangemaakt';

  @override
  String get createHouseholdDescriptionOptional => 'Beschrijving (optioneel)';

  @override
  String get oauthMissingParams => 'Ontbrekende OAuth-callbackparameters.';

  @override
  String get oauthSigningYouIn => 'Je wordt ingelogd';

  @override
  String get expenseCreationSharesNegative =>
      'Aandelen kunnen niet negatief zijn.';

  @override
  String get expenseCreationSharesWhole =>
      'Aandelen zijn hele getallen, zoals 1 of 2.';

  @override
  String get expenseCreationAssignShare => 'Wijs minstens één aandeel toe.';

  @override
  String get expenseCreationCouldNotLoadMembers =>
      'Huishoudleden konden niet worden geladen.';

  @override
  String get expenseCreationJoinHouseholdSplit =>
      'Sluit je aan bij een huishouden of maak er een aan om deze uitgave te verdelen.';

  @override
  String get expenseDetailFailedLoadReceipt => 'Bon laden mislukt';

  @override
  String get expenseDetailReceipt => 'Bon';

  @override
  String get expenseDetailView => 'Bekijken';

  @override
  String get expenseDetailNotSplitYet => 'Deze uitgave is nog niet verdeeld.';

  @override
  String get expenseDetailAddReceipt => 'Foto van de bon toevoegen';

  @override
  String pinwallLinkedTo(String entity) {
    return 'Gekoppeld aan $entity';
  }

  @override
  String get commonView => 'Bekijken';

  @override
  String get notificationsOpenList => 'Lijst openen';

  @override
  String get notificationsOpenChore => 'Klusje openen';

  @override
  String get notificationsOpenMoney => 'Geld openen';

  @override
  String get notificationsOpenRecipes => 'Recepten openen';

  @override
  String get notificationsOpenHousehold => 'Huishouden openen';

  @override
  String get notificationChoreDueSoonTitle => 'Klusje binnenkort';

  @override
  String notificationChoreDueSoonBody(String choreName) {
    return '$choreName moet binnenkort gebeuren';
  }

  @override
  String get notificationChoreDueTodayTitle => 'Je klusje voor vandaag';

  @override
  String notificationChoreDueTodayBody(String choreName) {
    return '$choreName';
  }

  @override
  String get notificationChoreOverdueTitle => 'Klusje te laat';

  @override
  String notificationChoreOverdueBody(String choreName) {
    return '$choreName is te laat';
  }

  @override
  String notificationListUpdatedTitle(String listName) {
    return '$listName bijgewerkt';
  }

  @override
  String notificationListUpdatedManyBody(
      String actorName, num count, String listName, String groupName) {
    return '$actorName voegde $count items toe aan $listName in $groupName.';
  }

  @override
  String get notificationExpenseCreatedTitle => 'Uitgave toegevoegd';

  @override
  String notificationExpenseCreatedBody(
      String actorName, String expenseName, String groupName) {
    return '$actorName voegde $expenseName toe in $groupName.';
  }

  @override
  String get notificationRecurringExpenseTitle =>
      'Terugkerende uitgave toegevoegd';

  @override
  String notificationRecurringExpenseBody(String expenseName) {
    return '$expenseName is toegevoegd.';
  }

  @override
  String get notificationSettlementRequestTitle =>
      'Een betaling om te bevestigen';

  @override
  String notificationSettlementMemberLeftBody(
      String actorName, String otherName, String amount, String groupName) {
    return '$actorName zegt $otherName $amount betaald te hebben in $groupName. $otherName is vertrokken, dus jij kunt het bevestigen.';
  }

  @override
  String notificationSettlementConfirmedTitle(String actorName, String amount) {
    return '$actorName bevestigde $amount';
  }

  @override
  String get notificationSettlementConfirmedBody =>
      'De betaling telt nu mee en jullie saldi kloppen.';

  @override
  String notificationSettlementDeclinedTitle(String actorName, String amount) {
    return '$actorName heeft $amount niet bevestigd';
  }

  @override
  String notificationSettlementDeclinedBody(String actorName) {
    return 'De betaling telt niet mee, je saldo is zoals het was. Vraag het $actorName of voer de betaling opnieuw in.';
  }

  @override
  String get notificationMealPlanTitle => 'Maaltijdplanning bijgewerkt';

  @override
  String notificationMealPlanBody(String actorName, String groupName) {
    return '$actorName heeft de maaltijdplanning in $groupName bijgewerkt.';
  }

  @override
  String notificationMealPlanDigestBody(
      String actorName, num count, String groupName) {
    return '$actorName heeft $count wijzigingen gemaakt in de maaltijdplanning van $groupName.';
  }

  @override
  String notificationMealPlanDigestNamesBody(
      String actorName, num count, String groupName, String itemNames) {
    return '$actorName heeft $count wijzigingen gemaakt in de maaltijdplanning van $groupName: $itemNames';
  }

  @override
  String get notificationExpensesDigestTitle => 'Uitgaven toegevoegd';

  @override
  String notificationExpensesDigestBody(
      String actorName, num count, String groupName) {
    return '$actorName voegde $count uitgaven toe in $groupName.';
  }

  @override
  String notificationListAddedTitle(String actorName, String listName) {
    return '$actorName vulde $listName aan';
  }

  @override
  String notificationListAddedSeveralTitle(
      String actorName, int others, String listName) {
    String _temp0 = intl.Intl.pluralLogic(
      others,
      locale: localeName,
      other: '$others anderen',
      one: 'nog iemand',
    );
    return '$actorName en $_temp0 vulden $listName aan';
  }

  @override
  String notificationExpenseNewTitle(String actorName, String expenseName) {
    return '$actorName voegde $expenseName toe';
  }

  @override
  String notificationExpensePaidTitle(
      String payerName, String amount, String expenseName) {
    return '$payerName betaalde $amount voor $expenseName';
  }

  @override
  String notificationExpenseShareBody(String share) {
    return 'Jouw deel: $share.';
  }

  @override
  String notificationExpenseYouPaidBody(String amount, String owed) {
    return 'Jij betaalde $amount en krijgt $owed terug.';
  }

  @override
  String notificationExpensesNewTitle(String actorName, int count) {
    return '$actorName voegde $count uitgaven toe';
  }

  @override
  String notificationExpensesShareBody(String share, String expenseNames) {
    return 'Jouw deel is $share: $expenseNames';
  }

  @override
  String notificationBillTitle(String expenseName) {
    return '$expenseName moet vandaag betaald worden';
  }

  @override
  String notificationBillShareBody(
      String payerName, String amount, String share) {
    return '$payerName betaalt $amount. Jouw deel van $share staat al in het saldo.';
  }

  @override
  String notificationBillYouPayBody(String amount, String owed) {
    return 'Jij betaalt $amount. De $owed van de anderen staat al in het saldo.';
  }

  @override
  String notificationSettlementPaidYouTitle(String actorName, String amount) {
    return 'Heeft $actorName jou $amount betaald?';
  }

  @override
  String notificationSettlementYouPaidTitle(String actorName, String amount) {
    return 'Heb jij $actorName $amount betaald?';
  }

  @override
  String get notificationSettlementAskBody =>
      'Bevestig het, dan kloppen jullie saldi.';

  @override
  String notificationMealsTitle(String actorName) {
    return '$actorName paste de maaltijdplanning aan';
  }

  @override
  String notificationMemberJoinedTitle(String actorName, String groupName) {
    return '$actorName doet nu mee in $groupName';
  }

  @override
  String get notificationMemberJoinedBody =>
      'Jullie zien vanaf nu wat iedereen toevoegt.';

  @override
  String get notificationWeeklyDigestTitle => 'Weekoverzicht';

  @override
  String notificationWeeklyDigestBody(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Je huishouden had deze week $count activiteiten',
      one: 'Je huishouden had deze week $count activiteit',
      zero: 'Deze week gebeurde er niets in je huishouden',
    );
    return '$_temp0';
  }

  @override
  String notificationWeeklyDigestGroupBody(String groupName, num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$groupName had deze week $count activiteiten',
      one: '$groupName had deze week 1 activiteit',
      zero: 'Deze week gebeurde er niets in $groupName',
    );
    return '$_temp0';
  }

  @override
  String get notificationPinwallReminderTitle => 'Herinnering';

  @override
  String get notificationListReminderTitle => 'Lijstherinnering';

  @override
  String notificationListReminderBody(String listName, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$listName · $count items open',
      one: '$listName · $count item open',
      zero: '$listName',
    );
    return '$_temp0';
  }

  @override
  String get listReminderMenuSet => 'Herinnering instellen';

  @override
  String get listReminderMenuChange => 'Herinnering wijzigen';

  @override
  String get listReminderMenuClear => 'Herinnering verwijderen';

  @override
  String listReminderSaved(String label) {
    return 'Herinnering ingesteld voor $label.';
  }

  @override
  String get listReminderCleared => 'Herinnering verwijderd.';

  @override
  String get listReminderCouldNotSave =>
      'Herinnering kon niet worden opgeslagen. Probeer het opnieuw.';

  @override
  String get commonPhoto => 'Foto';

  @override
  String cookModeTimerSeconds(String seconds) {
    return '$seconds sec';
  }

  @override
  String cookModeTimerMinutes(String minutes) {
    return '$minutes min';
  }

  @override
  String cookModeTimerHours(String hours) {
    return '$hours uur';
  }

  @override
  String cookModeTimerHoursMinutes(String hours, String minutes) {
    return '$hours uur $minutes min';
  }

  @override
  String cookModeTimerRange(String low, String high) {
    return '$low–$high';
  }

  @override
  String cookModeTimerGlance(int step, String time) {
    return 'S$step · $time';
  }

  @override
  String cookModeTimerStart(String label) {
    return 'Timer: $label. Tik om te starten';
  }

  @override
  String get errorServerHiccup =>
      'Serverprobleem — probeer het zo meteen opnieuw.';

  @override
  String get errorWifiSignIn =>
      'Dit netwerk wil misschien eerst dat je inlogt. Open een webpagina om dat te doen en probeer het dan opnieuw.';

  @override
  String get errorConflict =>
      'Iemand anders heeft dit gewijzigd. Vernieuw en probeer het opnieuw.';

  @override
  String get errorNotFound => 'Niet gevonden. Het is mogelijk verwijderd.';

  @override
  String get errorNoPermission => 'Je hebt hier geen toestemming voor.';

  @override
  String get errorInviteCodeInvalid =>
      'Deze uitnodigingscode werkt niet. Controleer hem en probeer het opnieuw.';

  @override
  String get errorSignInAgain => 'Log opnieuw in.';

  @override
  String get errorGenericRetry => 'Er ging iets mis. Probeer het opnieuw.';

  @override
  String get syncErrorRejected =>
      'De server heeft deze wijziging niet geaccepteerd.';

  @override
  String commonNamesAnd(String names, String last) {
    return '$names en $last';
  }

  @override
  String get errorCheckInput =>
      'Er klopt iets niet. Controleer wat je hebt ingevuld en probeer het opnieuw.';

  @override
  String get errorTooManyTries =>
      'Te veel pogingen. Wacht even en probeer het dan opnieuw.';

  @override
  String get errorManyFromHere =>
      'Heel veel mensen zijn vanaf dit netwerk begonnen. Probeer een ander netwerk (mobiele data of wifi), of probeer het later opnieuw.';

  @override
  String get errorWrongEmailOrPassword =>
      'Dit e-mailadres en wachtwoord horen niet bij elkaar.';

  @override
  String get errorEmailInvalid => 'Dit e-mailadres lijkt niet te kloppen.';

  @override
  String get errorCurrentPasswordWrong => 'Je huidige wachtwoord klopt niet.';

  @override
  String get errorInviteInvalid =>
      'Deze uitnodigingscode werkt niet. Controleer hem of vraag om een nieuwe.';

  @override
  String get errorAlreadyMember => 'Je hoort al bij dit huishouden.';

  @override
  String get errorHouseholdFull =>
      'Dit huishouden is vol. Zodra iemand erin Premium heeft, kunnen er meer mensen bij.';

  @override
  String get householdRoleAdmin => 'Beheerder';

  @override
  String get householdRoleMember => 'Lid';

  @override
  String get errorLeaveLastMember =>
      'Er is verder niemand in dit huishouden. Verwijder het in plaats van het te verlaten.';

  @override
  String get errorLastAdmin =>
      'Een huishouden heeft minstens één beheerder nodig.';

  @override
  String get errorCurrencyLocked =>
      'De valuta kan alleen veranderen zolang er nog niets is uitgegeven of verrekend.';

  @override
  String get errorAccountInactive => 'Dit account is niet meer actief.';

  @override
  String get errorGuestsDisabled => 'Deze server staat geen gastaccounts toe.';

  @override
  String get errorPasswordSignInDisabled =>
      'Deze server staat inloggen met e-mail en wachtwoord niet toe.';

  @override
  String get createListTodoDesc =>
      'Een eenvoudige checklist voor taken die gedaan moeten worden.';

  @override
  String get createListCustomDesc =>
      'Een flexibele lijst voor alles wat nergens anders past.';

  @override
  String get createListHouseholdLabel => 'Huishouden';

  @override
  String get createListNoHousehold => 'Geen huishouden beschikbaar.';

  @override
  String get authOnboardingCodeHint => 'bijv. SUNNY-TACO-…';

  @override
  String get sheetJoinCodeExample => 'SUNNY-TACO-X7WM2K9PQ6R8S';

  @override
  String get inviteQrUnavailable => 'QR niet beschikbaar';

  @override
  String expenseCreationSplitAssignedOf(String assigned, String total) {
    return '$assigned van $total';
  }

  @override
  String expenseCreationSplitAmountsNegative(String assigned) {
    return '$assigned · bedragen kunnen niet negatief zijn';
  }

  @override
  String expenseCreationSplitLeftToAssign(String assigned, String remaining) {
    return '$assigned · $remaining nog toe te wijzen';
  }

  @override
  String get expenseCreationSplitTooSmall =>
      'Te weinig om over deze mensen te verdelen';

  @override
  String expenseCreationSplitOver(String assigned, String over) {
    return '$assigned · $over te veel';
  }

  @override
  String expenseCreationSplitPercentRange(String sum) {
    return '$sum% toegewezen · elk aandeel moet 0–100% zijn';
  }

  @override
  String expenseCreationSplitPercentOf100(String sum) {
    return '$sum% van 100%';
  }

  @override
  String expenseCreationSplitSharesPerShare(num count, String perShare) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count aandelen · $perShare per aandeel',
      one: '$count aandeel · $perShare per aandeel',
    );
    return '$_temp0';
  }

  @override
  String expenseCreationSplitEach(String amount) {
    return '$amount per persoon';
  }

  @override
  String expenseCreationSplitApproxEach(String amount) {
    return '≈ $amount per persoon';
  }

  @override
  String expenseCreationRemoveFromSplit(String name) {
    return '$name verwijderen uit verdeling';
  }

  @override
  String expenseCreationAddToSplit(String name) {
    return '$name toevoegen aan verdeling';
  }

  @override
  String get expenseDetailCouldNotLoadSplits =>
      'Verdelingen konden niet worden geladen.';

  @override
  String get expenseDetailCouldNotLoadReceipts =>
      'Bonnen konden niet worden geladen.';

  @override
  String get expenseDetailCouldNotRemoveReceipt =>
      'Bon kon niet worden verwijderd.';

  @override
  String get expenseDetailRemoving => 'Verwijderen…';

  @override
  String get recipeAddToListTargetList => 'Lijst';

  @override
  String get recipeAddToListNoIngredients => 'Geen ingrediënten';

  @override
  String get recipeAddToListNoIngredientsDesc =>
      'In dit recept zijn geen ingrediënten herkend';

  @override
  String recipeAddToListNoteFrom(String title) {
    return 'Uit het recept: $title';
  }

  @override
  String recipeAddToListRemoveFromSelection(String name) {
    return '$name verwijderen uit selectie';
  }

  @override
  String recipeAddToListAddToSelection(String name) {
    return '$name toevoegen aan selectie';
  }

  @override
  String get pinwallCouldNotLoad => 'Prikbord kon niet worden geladen.';

  @override
  String get aisleOther => 'Overig';

  @override
  String hubHouseholdsCurrent(String name) {
    return 'Huishoudens, nu $name';
  }

  @override
  String recipeDetailStepCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count stappen',
      one: '$count stap',
    );
    return '$_temp0';
  }

  @override
  String get currencyUsd => 'USD - Amerikaanse dollar';

  @override
  String get currencyEur => 'EUR - Euro';

  @override
  String get currencyGbp => 'GBP - Britse pond';

  @override
  String get currencyJpy => 'JPY - Japanse yen';

  @override
  String get currencyCad => 'CAD - Canadese dollar';

  @override
  String get currencyAud => 'AUD - Australische dollar';

  @override
  String get currencyChf => 'CHF - Zwitserse frank';

  @override
  String get currencySek => 'SEK - Zweedse kroon';

  @override
  String get currencyNok => 'NOK - Noorse kroon';

  @override
  String get currencyDkk => 'DKK - Deense kroon';

  @override
  String get currencyPln => 'PLN - Poolse złoty';

  @override
  String get currencyCzk => 'CZK - Tsjechische kroon';

  @override
  String get currencyHuf => 'HUF - Hongaarse forint';

  @override
  String restockEveryDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ongeveer elke $count dagen',
      one: 'Ongeveer elke dag',
    );
    return '$_temp0';
  }

  @override
  String restockEveryWeeks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ongeveer elke $count weken',
      one: 'Ongeveer elke week',
    );
    return '$_temp0';
  }

  @override
  String restockEveryMonths(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ongeveer elke $count maanden',
      one: 'Ongeveer elke maand',
    );
    return '$_temp0';
  }

  @override
  String restockReasonRhythm(String rhythm, int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$rhythm, laatst $days dagen geleden',
      one: '$rhythm, laatst gisteren',
      zero: '$rhythm, vandaag gekocht',
    );
    return '$_temp0';
  }

  @override
  String get restockReasonLastYear => 'Vorig jaar rond deze tijd gekocht';

  @override
  String get restockReasonGoesWith => 'Past bij deze lijst';

  @override
  String get householdStorageTitle => 'Opslag van het huishouden';

  @override
  String householdStorageUsedOf(String used, String limit) {
    return '$used van $limit gebruikt';
  }

  @override
  String householdStorageUsedUnlimited(String used) {
    return '$used gebruikt · geen limiet';
  }

  @override
  String householdStoragePending(String pending) {
    return '$pending is gereserveerd voor lopende uploads.';
  }

  @override
  String get householdStorageProgressLabel =>
      'Gebruikte opslag van het huishouden';

  @override
  String get accountSendFeedback => 'Feedback sturen';

  @override
  String get feedbackSheetTitle => 'Feedback sturen';

  @override
  String get feedbackSheetIntro =>
      'Vraag een functie aan, meld een bug of vertel ons wat beter kan — we lezen elk bericht.';

  @override
  String get feedbackFieldLabel => 'Je bericht';

  @override
  String get feedbackFieldHint => 'Ik zou willen dat mitlist…';

  @override
  String get feedbackSend => 'Versturen';

  @override
  String get feedbackSending => 'Wordt verstuurd…';

  @override
  String get feedbackSent => 'Bedankt, je verzoek is verstuurd.';

  @override
  String get feedbackEmpty => 'Schrijf eerst een kort bericht.';

  @override
  String get feedbackFailed =>
      'Je verzoek kon nu niet worden verstuurd. Probeer het later opnieuw.';

  @override
  String get accountTipsEmailsTitle => 'Tips per e-mail';

  @override
  String get accountTipsEmailsDescription =>
      'Een paar e-mails in je eerste weken over hoe je meer uit mitlist haalt. E-mails over je account krijg je hoe dan ook.';

  @override
  String get accountOcrTrainingTitle => 'Offline handschrift-OCR verbeteren';

  @override
  String get accountOcrTrainingDescription =>
      'Handmatig gecontroleerde regeluitsneden blijven op dit apparaat totdat je ze exporteert of verwijdert. Er wordt niets geüpload.';

  @override
  String get accountOcrTrainingExport => 'OCR-trainingsgegevens exporteren';

  @override
  String accountOcrTrainingSamples(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count gecorrigeerde regels',
      one: '$count gecorrigeerde regel',
      zero: 'Geen gecorrigeerde regels',
    );
    return '$_temp0';
  }

  @override
  String get accountOcrTrainingClear => 'OCR-trainingsgegevens verwijderen';

  @override
  String get accountOcrTrainingExportEmpty =>
      'Er zijn nog geen gecorrigeerde OCR-regels om te exporteren.';

  @override
  String get accountOcrTrainingClearTitle =>
      'OCR-trainingsgegevens verwijderen?';

  @override
  String get accountOcrTrainingClearBody =>
      'Hiermee worden alle opgeslagen regeluitsneden definitief van dit apparaat verwijderd.';

  @override
  String get billingCoversOneHousehold =>
      'Premium geldt voor één huishouden tegelijk. Jij kiest welke en kunt altijd wisselen.';

  @override
  String billingCoveredBy(String name) {
    return 'Premium op dit huishouden, betaald door $name.';
  }

  @override
  String get billingPremiumActive => 'Premium is hier actief';

  @override
  String get billingMoveHereTitle => 'Verplaats je premium hierheen';

  @override
  String get billingMoveHereBody =>
      'Je hebt al premium op een ander huishouden. Verplaats het hierheen in plaats van dubbel te betalen — het andere huishouden houdt iedereen die er al is, maar kan er niemand meer bij nemen.';

  @override
  String get billingMoveHereAction => 'Premium hierheen verplaatsen';

  @override
  String get billingMoved => 'Premium geldt nu voor dit huishouden.';

  @override
  String get billingMoveFailed =>
      'Je premium kon niet worden verplaatst. Probeer het opnieuw.';

  @override
  String get billingMonthly => 'Maandelijks';

  @override
  String get billingYearly => 'Jaarlijks';

  @override
  String get billingYearlyBadge => 'Beste prijs';

  @override
  String get billingSubscribe => 'Premium nemen';

  @override
  String get billingOpeningCheckout => 'Betaalpagina wordt geopend…';

  @override
  String get premiumCannotBuyHere =>
      'Premium kun je in deze app op dit apparaat niet kopen. Neem het via mitlist op het web, of vraag wie premium betaalt om het naar dit huishouden te verplaatsen.';

  @override
  String get iapNothingToRestore =>
      'Er zijn geen aankopen om te herstellen voor dit winkelaccount.';

  @override
  String get billingCheckoutFailed =>
      'Betalen kon niet worden gestart. Probeer het opnieuw.';

  @override
  String get billingManage => 'Abonnement beheren';

  @override
  String get billingPortalFailed =>
      'Het facturatieportaal kon niet worden geopend.';

  @override
  String get billingReturnHint =>
      'Rond het af in je browser en kom terug — premium wordt automatisch geactiveerd.';

  @override
  String get billingProcessing => 'Je aankoop wordt verwerkt...';

  @override
  String get billingRestore => 'Aankopen herstellen';

  @override
  String get billingAutoRenewDisclosure =>
      'De betaling wordt via je store-account afgerekend. Het abonnement wordt automatisch verlengd, tenzij je het minstens 24 uur voor het einde van de lopende periode opzegt. Beheer of annuleer het in je App Store- of Google Play-account.';

  @override
  String get billingPurchased => 'Premium is actief. Bedankt.';

  @override
  String get billingAccountCardTitle => 'Premium';

  @override
  String billingAccountCardFree(num limit) {
    return 'Je gebruikt het gratis abonnement. Huishoudens tot $limit personen zijn gratis.';
  }

  @override
  String billingAccountCardActive(String household) {
    return 'Premium is actief op $household.';
  }

  @override
  String get billingAccountCardUnassigned =>
      'Premium is actief maar nog niet aan een huishouden toegewezen.';

  @override
  String billingRenewsOn(String date) {
    return 'Wordt verlengd op $date';
  }

  @override
  String billingEndsOn(String date) {
    return 'Eindigt op $date';
  }

  @override
  String billingMemberUsage(num count, num limit) {
    return '$count van $limit gratis plekken gebruikt';
  }

  @override
  String get billingUnlimitedMembers => 'Onbeperkt aantal leden';

  @override
  String get premiumSeatsEyebrow => 'Jouw huishouden';

  @override
  String get premiumSeatsHeadline => 'Plek voor iemand erbij';

  @override
  String premiumSeatsBody(int limit) {
    return 'Huishoudens tot $limit personen zijn gratis. Premium opent de volgende plek en elke plek daarna — en het geldt voor iedereen hier, niet alleen voor wie betaalt.';
  }

  @override
  String get premiumSeatsOpenPlace => 'Vrije plek';

  @override
  String get premiumListsEyebrow => 'Lijsten';

  @override
  String get premiumListsHeadline => 'Niemand koopt de melk twee keer';

  @override
  String get premiumListsBody =>
      'Eén lijst voor iedereen. Vink je iets af, dan is het meteen voor het hele huishouden afgevinkt, ook voor wie je erbij wilt halen.';

  @override
  String get premiumMoneyEyebrow => 'Geld';

  @override
  String get premiumMoneyHeadline => 'Iemand erbij, een kleiner deel';

  @override
  String get premiumMoneyBody =>
      'Haal een naam uit de verdeling en zie het deel van de anderen stijgen. Zoveel is één persoon extra waard, elke week.';

  @override
  String get premiumMoneyExpense => 'De grote boodschappen';

  @override
  String premiumMoneySplitLine(int ways, String each) {
    return '$ways delen · $each per persoon';
  }

  @override
  String get premiumChoresEyebrow => 'Klusjes';

  @override
  String get premiumChoresHeadline => 'Jouw beurt komt minder vaak';

  @override
  String premiumChoresBody(int count) {
    return 'Een rooster verdeelt zich over zoveel mensen als jullie zijn. Vink een klusje af om het door te geven: met $count mensen ben je pas over $count beurten weer aan de beurt.';
  }

  @override
  String premiumChoresTurnEvery(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Terug bij jou over $count beurten',
      one: 'Terug bij jou over $count beurt',
    );
    return '$_temp0';
  }

  @override
  String get premiumPlanEyebrow => 'Premium';

  @override
  String get premiumPlanHeadline => 'Maak plek voor meer mensen';

  @override
  String get premiumSeeThePlan => 'Bekijk het abonnement';

  @override
  String listDetailItemRestored(String name) {
    return '$name staat weer op de lijst';
  }

  @override
  String listDetailItemAlreadyOnList(String name) {
    return '$name staat al op de lijst';
  }

  @override
  String scanAllAlreadyOnList(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Alle $count items staan al op de lijst',
      one: 'Dat item staat al op de lijst',
    );
    return '$_temp0';
  }

  @override
  String get composerSuggestionCheckedOff => 'Afgevinkt';

  @override
  String get composerSuggestionOnList => 'Op de lijst';

  @override
  String get featureBoardTitle => 'Functiebord';

  @override
  String get featureBoardBannerTitle => 'Wat moeten we hierna bouwen?';

  @override
  String get featureBoardBannerBody =>
      'Bekijk waar we aan werken, stel een idee voor en stem op belangrijke functies.';

  @override
  String get featureBoardBannerAction => 'Functiebord openen';

  @override
  String get featureBoardAdd => 'Verzoek toevoegen';

  @override
  String get featureBoardIntroTitle => 'Gebouwd met jouw ideeën';

  @override
  String get featureBoardIntroBody =>
      'Stem op de ideeën die je het liefst wilt, meld wat kapot is en volg waar we aan werken.';

  @override
  String get featureBoardLoadFailed =>
      'Het functiebord kon niet worden geladen';

  @override
  String get featureBoardTryAgain =>
      'Controleer je verbinding en probeer het opnieuw.';

  @override
  String get featureBoardNoFeaturesTitle => 'Nog geen ideeën';

  @override
  String get featureBoardNoFeaturesBody =>
      'Stel als eerste iets voor dat mitlist beter maakt.';

  @override
  String get featureBoardNewTitle => 'Nieuw verzoek';

  @override
  String get featureBoardNewIntro =>
      'Beschrijf een verbetering waarop andere huishoudens ook kunnen stemmen.';

  @override
  String get featureBoardTitleLabel => 'Titel van de functie';

  @override
  String get featureBoardTitleHint =>
      'Sjablonen voor gedeelde boodschappenlijsten';

  @override
  String get featureBoardDescriptionLabel =>
      'Waarom zou dit helpen? (optioneel)';

  @override
  String get featureBoardDescriptionHint =>
      'Vertel ons hoe je het zou gebruiken…';

  @override
  String get featureBoardEmpty => 'Geef je idee een korte titel.';

  @override
  String get featureBoardSubmit => 'Aan bord toevoegen';

  @override
  String get featureBoardSubmitting => 'Toevoegen…';

  @override
  String get featureBoardCreated => 'Je idee staat op het bord.';

  @override
  String get featureBoardFailed =>
      'Het functiebord kon niet worden bijgewerkt. Probeer het opnieuw.';

  @override
  String get featureBoardInProgress => 'In uitvoering';

  @override
  String get featureBoardShipped => 'Uitgebracht';

  @override
  String get featureBoardUpvote => 'Stem op functie';

  @override
  String get featureBoardRemoveUpvote => 'Stem intrekken';

  @override
  String featureBoardVotes(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count stemmen',
      one: '$count stem',
    );
    return '$_temp0';
  }

  @override
  String get featureBoardUnderReview => 'In beoordeling';

  @override
  String get featureBoardFilterAll => 'Alles';

  @override
  String get featureBoardFilterFeatures => 'Functies';

  @override
  String get featureBoardFilterBugs => 'Bugs';

  @override
  String get featureBoardSortTop => 'Top';

  @override
  String get featureBoardSortNew => 'Nieuw';

  @override
  String get featureBoardAllShippedTitle => 'Alles hier is uitgebracht';

  @override
  String get featureBoardAllShippedBody =>
      'Er staat nu niets open. Bekijk wat al live is of stel iets nieuws voor.';

  @override
  String get featureBoardShowShipped => 'Uitgebrachte tonen';

  @override
  String get featureBoardKindLabel => 'Wat is het?';

  @override
  String get featureBoardKindFeature => 'Functieverzoek';

  @override
  String get featureBoardKindBug => 'Bugmelding';

  @override
  String get featureBoardBugChip => 'Bug';

  @override
  String get featureBoardNewBugIntro =>
      'Vertel ons wat er kapot is. Wie hetzelfde tegenkomt, kan erop stemmen.';

  @override
  String get featureBoardBugTitleLabel => 'Wat ging er mis?';

  @override
  String get featureBoardBugTitleHint =>
      'Totalen kloppen niet na het verdelen van een uitgave';

  @override
  String get featureBoardBugDescriptionLabel =>
      'Stappen om te reproduceren (optioneel)';

  @override
  String get featureBoardBugDescriptionHint =>
      'Wat deed je, en wat gebeurde er in plaats daarvan?';

  @override
  String get featureBoardBugEmpty =>
      'Voeg een korte samenvatting van de bug toe.';

  @override
  String get featureBoardBugCreated => 'Bedankt, je melding staat op het bord.';

  @override
  String featureBoardComments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count reacties',
      one: '$count reactie',
      zero: 'Geen reacties',
    );
    return '$_temp0';
  }

  @override
  String get featureBoardCommentsHeading => 'Gesprek';

  @override
  String get featureBoardTeamBadge => 'mitlist-team';

  @override
  String get featureBoardYou => 'Jij';

  @override
  String get featureBoardAnonymous => 'Een mitlist-gebruiker';

  @override
  String get featureBoardCommentHint => 'Reactie toevoegen…';

  @override
  String get featureBoardCommentSend => 'Reactie plaatsen';

  @override
  String get featureBoardCommentFailed =>
      'Je reactie kon niet worden geplaatst. Probeer het opnieuw.';

  @override
  String get featureBoardNoComments =>
      'Nog geen reacties. Heb je een vraag of een voorbeeld van hoe je het zou gebruiken? Begin het gesprek.';

  @override
  String get featureBoardDetailLoadFailed =>
      'Dit verzoek kon niet worden geladen';

  @override
  String get featureBoardTimeJustNow => 'Zojuist';

  @override
  String featureBoardTimeMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count min geleden',
      one: '$count min geleden',
    );
    return '$_temp0';
  }

  @override
  String featureBoardTimeHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count uur geleden',
      one: '$count uur geleden',
    );
    return '$_temp0';
  }

  @override
  String featureBoardTimeDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dagen geleden',
      one: 'Gisteren',
    );
    return '$_temp0';
  }

  @override
  String get featureBoardStatusInProgressHint => 'We werken hier nu aan.';

  @override
  String get featureBoardStatusUnderReviewHint =>
      'We hebben het gezien en bekijken het. Stemmen en reacties helpen.';

  @override
  String get featureBoardStatusShippedHint =>
      'Dit is live. Werk de app bij als je het nog niet ziet.';

  @override
  String get weeklySummaryTitle => 'Week in beeld';

  @override
  String get weeklySummaryOpenHousehold => 'Huishouden openen';

  @override
  String get weeklySummaryEmptyTitle => 'Een rustige week';

  @override
  String get weeklySummaryEmptyBody =>
      'In de afgelopen zeven dagen is niets vastgelegd. Voeg iets toe en het staat hier volgende week.';

  @override
  String get weeklySummaryLoadFailed => 'Je week kon niet worden geladen';

  @override
  String get weeklySummaryTryAgain =>
      'Controleer je verbinding en probeer het opnieuw.';

  @override
  String recipeCreationSharedWithHousehold(String name) {
    return 'Iedereen in $name kan dit recept vinden en gebruiken.';
  }

  @override
  String get recipeCreationNoHousehold =>
      'Word lid van een huishouden om recepten te delen met de mensen met wie je kookt.';

  @override
  String get recipeDetailShareTooltip => 'Recept delen';

  @override
  String recipeShareText(String title, String url) {
    return '$title, kook het met me op mitlist: $url';
  }

  @override
  String get sharedRecipeTitle => 'Gedeeld recept';

  @override
  String sharedRecipeBy(String author) {
    return 'van $author';
  }

  @override
  String get sharedRecipeSavePersonal => 'Toevoegen aan mijn keuken';

  @override
  String sharedRecipeSaveHousehold(String name) {
    return 'Toevoegen aan de keuken van $name';
  }

  @override
  String get sharedRecipeSaved => 'Recept opgeslagen';

  @override
  String get sharedRecipeSignInToSave => 'Log in om dit recept op te slaan';

  @override
  String get sharedRecipeNotFoundTitle => 'Deze link werkt niet meer';

  @override
  String get sharedRecipeNotFoundBody =>
      'Degene die hem deelde heeft hem misschien uitgezet. Vraag om een nieuwe.';

  @override
  String get sharedRecipeGetAppTitle => 'Kook dit met mitlist';

  @override
  String get sharedRecipeGetAppBody =>
      'Download de app om recepten te bewaren, maaltijden te plannen en samen met je huishouden een boodschappenlijst te maken.';

  @override
  String get recipeQuickCookbooks => 'Kookboeken';

  @override
  String recipeQuickCookbooksDesc(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kookboeken',
      one: '$count kookboek',
      zero: 'Groepeer je recepten',
    );
    return '$_temp0';
  }

  @override
  String get recipeQuickMealPlan => 'Maaltijdplanning';

  @override
  String recipeQuickMealPlanDesc(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count maaltijden deze week',
      one: '$count maaltijd deze week',
      zero: 'Plan de week',
    );
    return '$_temp0';
  }

  @override
  String recipeSortChip(String label) {
    return 'Sortering: $label';
  }

  @override
  String get recipeFiltersClear => 'Filters wissen';

  @override
  String get cookbooksShareWithHousehold => 'Delen met huishouden';

  @override
  String cookbooksShareWithHouseholdDesc(String name) {
    return 'Iedereen in $name kan dit kookboek zien en aanvullen.';
  }

  @override
  String get cookbooksPersonalDesc => 'Alleen jij kunt dit kookboek zien.';

  @override
  String get cookbooksEditSheetTitle => 'Kookboek bewerken';

  @override
  String get cookbooksEdit => 'Bewerken';

  @override
  String get cookbookAddRecipesSearchHint => 'Recepten zoeken';

  @override
  String cookbookAddRecipesSubmit(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recepten toevoegen',
      one: '$count recept toevoegen',
      zero: 'Kies recepten',
    );
    return '$_temp0';
  }

  @override
  String get cookbookAddRecipesNoMatch => 'Geen recepten gevonden';

  @override
  String get cookbookAddRecipesAlreadyIn => 'Al in dit kookboek';

  @override
  String get cookbookDetailPersonal => 'Persoonlijk kookboek';

  @override
  String get recipeDetailAddToCookbook => 'Toevoegen aan kookboek';

  @override
  String get recipeAddToCookbookEmptyTitle => 'Nog geen kookboeken';

  @override
  String get recipeAddToCookbookEmptyDesc =>
      'Maak een kookboek aan om recepten te groeperen.';

  @override
  String get recipeAddToCookbookNewName => 'Naam van het nieuwe kookboek';

  @override
  String recipeAddedToCookbook(String name) {
    return 'Toegevoegd aan $name';
  }

  @override
  String get recipeAddToCookbookFailed => 'Kon niet aan kookboek toevoegen';

  @override
  String get sharedRecipeOpenInApp => 'Openen in mitlist';

  @override
  String get openInAppButton => 'Openen in mitlist';

  @override
  String get recipeShareCopied => 'Link gekopieerd';

  @override
  String recipeShareSubject(String title) {
    return '$title op mitlist';
  }

  @override
  String get welcomeGetStarted => 'Aan de slag';

  @override
  String get welcomeHaveAccount => 'Ik heb al een account';

  @override
  String get tourSkip => 'Overslaan';

  @override
  String get tourNext => 'Volgende';

  @override
  String get tourBack => 'Terug';

  @override
  String tourStepOf(int step, int total) {
    return 'Stap $step van $total';
  }

  @override
  String get tourSampleTag => 'Voorbeeld';

  @override
  String tourListsAddedBy(String name) {
    return 'Toegevoegd door $name';
  }

  @override
  String get tourMoneyPaidByYou => 'betaald door jou';

  @override
  String get tourMoneySplitBetween => 'Verdeeld over';

  @override
  String get tourChoresYourTurn => 'Jouw beurt';

  @override
  String tourChoresTurnOf(String name) {
    return '$name is aan de beurt';
  }

  @override
  String get tourSampleYou => 'Jij';

  @override
  String get tourSampleListName => 'Weekendboodschappen';

  @override
  String get tourSampleItemOatMilk => 'Havermelk';

  @override
  String get tourSampleItemCoffeeBeans => 'Koffiebonen';

  @override
  String get tourSampleItemDishSoap => 'Afwasmiddel';

  @override
  String get tourSampleChoreBins => 'Vuilnis buitenzetten';

  @override
  String get tourSampleChoreBathroom => 'Badkamer schoonmaken';

  @override
  String get premiumSampleItemBinBags => 'Vuilniszakken';

  @override
  String get premiumSampleItemWashingPowder => 'Waspoeder';

  @override
  String get premiumSampleChoreShop => 'De grote boodschappen doen';

  @override
  String get supporterTitle => 'Supporterspakket';

  @override
  String get supporterCardTitle => 'Steun mitlist';

  @override
  String get supporterCardBody =>
      'mitlist is gratis en blijft dat. Een eenmalige bijdrage helpt de servers te betalen, en je krijgt een paar kleine bedankjes.';

  @override
  String get supporterCardActiveBody =>
      'Je bent supporter. Bedankt dat je mitlist draaiende houdt.';

  @override
  String get supporterBuy => 'Word supporter';

  @override
  String supporterBuyWithPrice(String price) {
    return 'Word supporter · $price';
  }

  @override
  String get supporterOnce =>
      'Eenmalige aankoop. Geen abonnement, niets op te zeggen.';

  @override
  String get supporterPerkBadge =>
      'Een supportersbadge naast je naam, zichtbaar voor je huishouden';

  @override
  String get supporterPerkAccent => 'Accentkleuren om de app je eigen te maken';

  @override
  String get supporterPerkHosting =>
      'Helpt de servers te betalen waarop de gehoste dienst draait';

  @override
  String get supporterBadgeLabel => 'Supporter';

  @override
  String get supporterPurchased => 'Je bent nu supporter. Bedankt.';

  @override
  String get supporterSheetHeadline => 'Houd mitlist draaiende';

  @override
  String get accountAccent => 'Accentkleur';

  @override
  String get accentClementine => 'Clementine';

  @override
  String get accentMoss => 'Mos';

  @override
  String get accentSky => 'Lucht';

  @override
  String get accentBerry => 'Bes';

  @override
  String get accentViolet => 'Violet';

  @override
  String get accentLockedHint =>
      'Andere kleuren dan Clementine horen bij het supporterspakket.';

  @override
  String get accentUnlock => 'Ontgrendel met het supporterspakket';

  @override
  String get pushPromptDeniedHint =>
      'Meldingen voor mitlist staan uit. Je kunt ze inschakelen in de instellingen van je telefoon.';

  @override
  String get pushPromptDeniedHintBrowser =>
      'Meldingen voor mitlist zijn geblokkeerd. Je kunt ze toestaan in de instellingen van je browser.';

  @override
  String get notifPrefBrowserCannot =>
      'Deze browser kan geen meldingen tonen. Zet mitlist op een iPhone of iPad op je beginscherm (Deel, dan ‘Zet op beginscherm’) en open het vanaf daar.';

  @override
  String get notifPrefDeviceOffTitle => 'Meldingen staan uit op dit apparaat';

  @override
  String get notifPrefDeviceOffBody =>
      'De instellingen per huishouden hieronder werken pas als dit apparaat meldingen mag tonen.';

  @override
  String get notifPrefDeviceOffAction => 'Inschakelen';

  @override
  String get choreZoneAll => 'Alle zones';

  @override
  String get outboxOpAddItemAmount => 'Hoeveelheid toevoegen';

  @override
  String get outboxOpClearItems => 'Lijst leegmaken';

  @override
  String get outboxOpClearCheckedItems => 'Afgevinkte items wissen';

  @override
  String get outboxOpLearn => 'Correctie onthouden';

  @override
  String get outboxOpRecordPurchase => 'Aankoop vastleggen';

  @override
  String get outboxOpCreateChore => 'Klusje toevoegen';

  @override
  String get outboxOpCreateSettlement => 'Verrekening vastleggen';

  @override
  String get outboxOpMovePinwallPost => 'Prikbordnotitie verplaatsen';

  @override
  String get outboxOpSetLanguage => 'E-mailtaal bijwerken';

  @override
  String get outboxOpCheckItem => 'Afvinken';

  @override
  String get outboxOpUncheckItem => 'Vinkje weghalen';

  @override
  String get outboxOpCreateList => 'Lijst maken';

  @override
  String get outboxOpUpdateList => 'Lijst bewerken';

  @override
  String get outboxOpArchiveList => 'Lijst archiveren';

  @override
  String get outboxOpDeleteList => 'Lijst verwijderen';

  @override
  String get outboxOpSetListReminder => 'Lijstherinnering instellen';

  @override
  String get outboxOpAddProduct => 'Product toevoegen';

  @override
  String get outboxOpAddShoppingLocation => 'Winkel toevoegen';

  @override
  String get outboxOpUpdateChore => 'Klusje bewerken';

  @override
  String get outboxOpDeleteChore => 'Klusje verwijderen';

  @override
  String get outboxOpAddSubtask => 'Subtaak toevoegen';

  @override
  String get outboxOpUpdateSubtask => 'Subtaak bijwerken';

  @override
  String get outboxOpDeleteSubtask => 'Subtaak verwijderen';

  @override
  String get outboxOpCreateRecurringExpense => 'Terugkerende uitgave toevoegen';

  @override
  String get outboxOpUpdateRecurringExpense => 'Terugkerende uitgave bijwerken';

  @override
  String get outboxOpDeleteRecurringExpense =>
      'Terugkerende uitgave verwijderen';

  @override
  String get outboxOpCancelSettlement => 'Verrekening annuleren';

  @override
  String get outboxOpConfirmSettlement => 'Betaling bevestigen';

  @override
  String get outboxOpDeclineSettlement => 'Betaling afwijzen';

  @override
  String get outboxOpAddMeal => 'Maaltijd plannen';

  @override
  String get outboxOpUpdateMeal => 'Maaltijd bijwerken';

  @override
  String get outboxOpRemoveMeal => 'Maaltijd verwijderen';

  @override
  String get outboxOpRecordCook => 'Markeren als gekookt';

  @override
  String get outboxOpUndoCook => 'Markeren als niet gekookt';

  @override
  String get outboxOpCreateCookbook => 'Kookboek maken';

  @override
  String get outboxOpUpdateCookbook => 'Kookboek bewerken';

  @override
  String get outboxOpDeleteCookbook => 'Kookboek verwijderen';

  @override
  String get outboxOpAddToCookbook => 'Aan kookboek toevoegen';

  @override
  String get outboxOpRemoveFromCookbook => 'Uit kookboek verwijderen';

  @override
  String get outboxOpUpdateHousehold => 'Huishouden bijwerken';

  @override
  String get outboxOpUpdateProfile => 'Profiel bijwerken';

  @override
  String get outboxOpMarkNotificationRead => 'Melding als gelezen markeren';

  @override
  String get outboxOpMarkAllNotificationsRead =>
      'Alle meldingen als gelezen markeren';

  @override
  String get outboxOpDeleteNotification => 'Melding verwijderen';

  @override
  String get outboxOpUpdateNotificationPreference =>
      'Meldingsinstelling bijwerken';

  @override
  String get offlineBannerQueueHeading => 'Wacht op synchronisatie';

  @override
  String get offlineBannerQueueEmpty => 'Niets in de wachtrij';

  @override
  String offlineBannerQueueMore(int count) {
    return 'en nog $count';
  }

  @override
  String offlineBannerQueueAttempt(int count) {
    return 'poging $count';
  }

  @override
  String get shortcutAddItem => 'Item toevoegen';

  @override
  String get shortcutScan => 'Scannen';

  @override
  String get shortcutLogExpense => 'Uitgave toevoegen';

  @override
  String get shortcutChoresToday => 'Klusjes vandaag';

  @override
  String get hubStatsNothingOnYou => 'Niets voor jou';

  @override
  String hubBalanceYouOwe(String amount) {
    return 'Je bent $amount schuldig';
  }

  @override
  String get hubBalanceSettledUp => 'Alles verrekend';

  @override
  String get hubBalanceNoExpenses => 'Nog geen uitgaven';

  @override
  String get hubBalanceYouOweLabel => 'Je moet nog betalen';

  @override
  String get hubBalanceOwedToYouLabel => 'Je krijgt nog';

  @override
  String hubStatsItemsLeft(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Nog $count items',
      one: 'Nog $count item',
    );
    return '$_temp0';
  }

  @override
  String hubStatsItemsLeftLabel(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'items open',
      one: 'item open',
    );
    return '$_temp0';
  }

  @override
  String get hubStatsListsEmpty => 'Lijsten zijn leeg';

  @override
  String settlementAlreadySettled(String name) {
    return '$name heeft al verrekend';
  }

  @override
  String get settlementConfirming => 'Bevestigen…';

  @override
  String get listItemClaimed => 'geclaimd';

  @override
  String get hubQuickAddScan => 'Bon of lijst scannen';

  @override
  String get shoppingTripCreateList => 'Boodschappenlijst maken';

  @override
  String get mealPlanAddRecipe => 'Recept toevoegen';

  @override
  String get mealPlanImportRecipe => 'Importeren via een link';

  @override
  String get calendarLongPressHint =>
      'Houd in de maandweergave een dag ingedrukt om er iets aan toe te voegen.';

  @override
  String get emptyStateSuggestionsTitle => 'Of begin met een van deze';

  @override
  String choreGuessedFromName(String what) {
    return 'Uit de naam: $what';
  }

  @override
  String get choreEffortLabel => 'Moeite';

  @override
  String get choreEffortQuick => 'Snel';

  @override
  String get choreEffortMedium => 'Gemiddeld';

  @override
  String get choreEffortBig => 'Groot';

  @override
  String choreMorePeople(int count) {
    return 'nog $count';
  }

  @override
  String get choreAwayMenu => 'Ik ben weg…';

  @override
  String get choreAwayPickerTitle => 'Wanneer ben je weg?';

  @override
  String get choreAwaySaved =>
      'Je beurten in die tijd gaan naar je huisgenoten';

  @override
  String get choreAwayOffline =>
      'Maak verbinding met internet om dit in te stellen';

  @override
  String choreAwayYouUntil(String date) {
    return 'Je bent weg tot $date';
  }

  @override
  String choreAwayYouFrom(String start, String end) {
    return 'Je bent weg van $start tot $end';
  }

  @override
  String get choreAwayBack => 'Ik ben terug';

  @override
  String choreAwayOne(String name, String date) {
    return '$name is weg tot $date';
  }

  @override
  String choreAwayMany(String names) {
    return 'Weg: $names';
  }

  @override
  String get listSuggestionGroceries => 'Boodschappen';

  @override
  String get listSuggestionSupplies => 'Huishoudspullen';

  @override
  String get listSuggestionTodo => 'To-do';

  @override
  String get needsYouTitle => 'Voor jou';

  @override
  String get needsYouKindChore => 'Klusje';

  @override
  String get needsYouKindMoney => 'Geld';

  @override
  String get needsYouKindList => 'Lijst';

  @override
  String get needsYouKindReminder => 'Herinnering';

  @override
  String get needsYouDueToday => 'Vandaag';

  @override
  String needsYouReminderAt(String time) {
    return 'Vandaag om $time';
  }

  @override
  String get needsYouSettle => 'Verrekenen';

  @override
  String get needsYouOpen => 'Openen';

  @override
  String get needsYouAllCaughtUp => 'Alles gedaan';

  @override
  String get needsYouAllCaughtUpDesc => 'Er ligt nu niets bij jou.';

  @override
  String get needsYouLoadError => 'Kon niet laden wat bij jou ligt.';

  @override
  String authOnboardingCurrency(String code) {
    return 'Valuta: $code';
  }

  @override
  String authOnboardingNameSuggestion(String name) {
    return 'Huis van $name';
  }

  @override
  String get authOnboardingCurrencyChange => 'Wijzigen';

  @override
  String get authOnboardingInviteLater => 'Later';

  @override
  String get authShowPassword => 'Wachtwoord tonen';

  @override
  String get authHidePassword => 'Wachtwoord verbergen';

  @override
  String get needsYouNothingYet => 'Nog niets voor jou';

  @override
  String get needsYouNothingYetDesc => 'Dit is waar het huis mee bezig is.';

  @override
  String joinLandingOpen(String name) {
    return '$name openen';
  }

  @override
  String welcomeInviteFrom(String name) {
    return '$name heeft je uitgenodigd';
  }

  @override
  String welcomeInviteTo(String household, num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'bij $household · $count mensen',
      one: 'bij $household · $count persoon',
    );
    return '$_temp0';
  }

  @override
  String welcomeInviteJoin(String household) {
    return 'Word lid van $household om lijsten, klusjes en kosten te delen.';
  }

  @override
  String get welcomeInviteExpiredTitle => 'Deze uitnodiging is verlopen';

  @override
  String get welcomeInviteExpiredBody =>
      'Vraag degene die hem stuurde om een nieuwe link.';

  @override
  String welcomeInviteExpiredAsk(String name) {
    return 'Vraag $name om een nieuwe link.';
  }

  @override
  String inviteLinkTitle(String name, String household) {
    return '$name nodigt je uit voor $household';
  }

  @override
  String inviteLinkTitlePlain(String household) {
    return 'Uitnodiging voor $household';
  }

  @override
  String get inviteJoinNameLabel => 'Je naam';

  @override
  String get inviteJoinNameHint => 'Hoe het huis je noemt';

  @override
  String inviteJoinHousehold(String household) {
    return 'Word lid van $household';
  }

  @override
  String get inviteJoinGuestNote =>
      'Geen e-mail of wachtwoord nodig. Je kunt ze later toevoegen.';

  @override
  String activityMemberJoined(String when) {
    return 'Bij het huishouden gekomen · $when';
  }

  @override
  String activityMemberRejoined(String when) {
    return 'Terug in het huishouden · $when';
  }

  @override
  String activityMemberLeft(String when) {
    return 'Uit het huishouden vertrokken · $when';
  }

  @override
  String get appAreasTitle => 'Wat je gebruikt';

  @override
  String get appAreasBody =>
      'Verbergen wist niets. Voegt iemand een uitgave met jou toe of ben jij aan de beurt voor een klusje, dan verschijnt dat deel toch.';

  @override
  String get appAreasAll => 'Alles';

  @override
  String get widgetsPageTitle => 'Widgets voor je beginscherm';

  @override
  String get widgetsPageAccountRowValue =>
      'De lijst en klusjes in één oogopslag';

  @override
  String get widgetsPageIntro =>
      'Bekijk de boodschappenlijst en de klusjes van vandaag zonder de app te openen, en vink ze meteen af op je beginscherm.';

  @override
  String get widgetsPageStepsTitle => 'Zo voeg je een widget toe';

  @override
  String get widgetsPageIosStep1 =>
      'Houd een lege plek op je beginscherm ingedrukt en tik op Wijzig en Voeg widget toe.';

  @override
  String get widgetsPageIosStep2 => 'Zoek naar ‘mitlist’.';

  @override
  String get widgetsPageIosStep3 =>
      'Kies een widget, veeg naar het formaat dat je wilt en tik op Voeg widget toe.';

  @override
  String get widgetsPageIosStep4 =>
      'Om het huishouden of de lijst te kiezen, houd je de widget ingedrukt en tik je op Wijzig widget.';

  @override
  String get widgetsPageAndroidStep1 =>
      'Houd een lege plek op je beginscherm ingedrukt.';

  @override
  String get widgetsPageAndroidStep2 => 'Tik op Widgets en zoek mitlist.';

  @override
  String get widgetsPageAndroidStep3 =>
      'Houd een widget ingedrukt en sleep hem naar de plek die je wilt.';

  @override
  String get widgetsPageAdd => 'Toevoegen aan beginscherm';

  @override
  String get widgetsPageAdded => 'Toegevoegd';

  @override
  String get widgetsPagePinFailed =>
      'Je beginscherm kon hem niet direct toevoegen. Volg de stappen hieronder.';

  @override
  String get widgetsPageShoppingListName => 'Boodschappenlijst';

  @override
  String get widgetsPageShoppingListDesc =>
      'Vink items af in de winkel en voeg nieuwe toe met +.';

  @override
  String get widgetsPageChoresName => 'Klusjes vandaag';

  @override
  String get widgetsPageChoresDesc =>
      'Wat er vandaag moet en wie er aan de beurt is. Vink een klusje af met één tik.';

  @override
  String get widgetsPageQuickAddName => 'Snel toevoegen';

  @override
  String get widgetsPageQuickAddDesc => 'Met één tik iets op de lijst zetten.';

  @override
  String get widgetsPageHouseholdName => 'Huishouden vandaag';

  @override
  String get widgetsPageHouseholdDesc =>
      'De klusjes van vandaag, de boodschappenlijst en het avondeten op één plek.';

  @override
  String widgetsPagePreviewLabel(String name) {
    return 'Voorbeeld van de widget $name';
  }

  @override
  String get widgetsPageSampleHousehold => 'Ons huis';

  @override
  String get widgetsPageSampleListName => 'Boodschappen';

  @override
  String get widgetsPageSampleItem1 => 'Havermelk';

  @override
  String get widgetsPageSampleItem2 => 'Bananen';

  @override
  String get widgetsPageSampleItem3 => 'Koffiebonen';

  @override
  String get widgetsPageSampleItem4 => 'Rijst';

  @override
  String get widgetsPageSampleChore1 => 'Vuilnis buitenzetten';

  @override
  String get widgetsPageSampleChore2 => 'Planten water geven';

  @override
  String get widgetsPageSampleMeal => 'Vanavond: ovenpasta';

  @override
  String get widgetsPageSampleAddHint => 'Toevoegen aan de lijst';

  @override
  String get widgetsPageSampleAddTo => 'Toevoegen aan';

  @override
  String widgetsPageSampleLeft(int count) {
    return 'Nog $count';
  }

  @override
  String widgetsPageSampleDue(int count) {
    return '$count te doen';
  }

  @override
  String get widgetPromoHeadline => 'Je boodschappenlijst op je beginscherm';

  @override
  String get widgetPromoBody =>
      'Vink dingen af in de winkel zonder de app te openen. Iedereen thuis ziet het meteen.';

  @override
  String get widgetPromoAdd => 'Toevoegen aan beginscherm';

  @override
  String get widgetPromoShowMe => 'Laat me zien hoe';

  @override
  String get widgetPromoNotNow => 'Niet nu';

  @override
  String get listUndoUndoTooltip => 'Ongedaan maken';

  @override
  String get listUndoChangedElsewhere =>
      'Iemand anders heeft dit gewijzigd, dus het is niet ongedaan gemaakt';

  @override
  String get listUndoRedoChangedElsewhere =>
      'Iemand anders heeft dit gewijzigd, dus het is niet opnieuw uitgevoerd';

  @override
  String listUndoRestoredItems(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items hersteld',
      one: '$count item hersteld',
    );
    return '$_temp0';
  }

  @override
  String get listUndoCouldNotUndo =>
      'Dat kon niet ongedaan worden gemaakt. Probeer het opnieuw.';

  @override
  String get listUndoCouldNotRedo =>
      'Dat kon niet opnieuw worden uitgevoerd. Probeer het opnieuw.';

  @override
  String get listUndoOutboxRestoreItem => 'Item herstellen';

  @override
  String get calendarExternalBusy => 'Bezet';

  @override
  String get calendarExternalAllDay => 'Hele dag';

  @override
  String calendarExternalTimeRange(String start, String end) {
    return '$start – $end';
  }

  @override
  String calendarExternalFrom(String time) {
    return 'vanaf $time';
  }

  @override
  String calendarExternalUntil(String time) {
    return 'tot $time';
  }

  @override
  String get calendarExternalFree => 'vrij';

  @override
  String get calendarExternalYou => 'Jij';

  @override
  String get calendarExternalSomeone => 'Een huisgenoot';

  @override
  String calendarExternalSemantics(String person, String what, String when) {
    return '$person: $what, $when';
  }

  @override
  String calendarExternalSemanticsFree(
      String person, String what, String when) {
    return '$person: $what, $when, gemarkeerd als vrij';
  }

  @override
  String calendarWhosAroundTitle(String day) {
    return 'Wie is er · $day';
  }

  @override
  String get calendarWhosAroundAway => 'Hele dag weg';

  @override
  String calendarWhosAroundBusy(String times) {
    return 'Bezet $times';
  }

  @override
  String get calendarWhosAroundSelectDay => 'Laat zien wie er deze dag is';

  @override
  String get calendarShareHintAction => 'Mijn agenda delen';

  @override
  String get sharedCalendarsTitle => 'Gedeelde agenda\'s';

  @override
  String get sharedCalendarsAccountRowValue =>
      'Laat het huishouden zien wanneer je bezet bent';

  @override
  String get sharedCalendarsIntro =>
      'Koppel je agenda\'s zodat je huishouden ziet wanneer je bezet of weg bent. Er wordt niets gedeeld tot je dat hieronder per huishouden kiest.';

  @override
  String get sharedCalendarsNoHouseholds =>
      'Sluit je aan bij een huishouden of maak er een aan om een agenda te delen.';

  @override
  String get sharedCalendarsEmpty => 'Nog geen agenda\'s gekoppeld.';

  @override
  String get sharedCalendarsKindThisPhone => 'Op deze telefoon';

  @override
  String get sharedCalendarsKindOtherPhone => 'Op een andere telefoon';

  @override
  String get sharedCalendarsKindLink => 'Agendalink';

  @override
  String get sharedCalendarsSyncing => 'Synchroniseren…';

  @override
  String get sharedCalendarsNeverSynced => 'Nog niet gesynchroniseerd';

  @override
  String sharedCalendarsSyncedAt(String time) {
    return 'Gesynchroniseerd $time';
  }

  @override
  String get sharedCalendarsSyncNow => 'Nu synchroniseren';

  @override
  String get sharedCalendarsSyncTooSoon =>
      'Al bijgewerkt. Probeer het over een minuut opnieuw.';

  @override
  String get sharedCalendarsSyncFailed =>
      'De agenda\'s van deze telefoon konden niet worden bijgewerkt. We proberen het later opnieuw.';

  @override
  String get sharedCalendarsOtherPhoneNote =>
      'Wordt op een andere telefoon gelezen. Je keuzes gelden meteen; de afspraken worden bijgewerkt als die telefoon mitlist opent.';

  @override
  String get sharedCalendarsNoCalendars => 'Nog geen agenda\'s gevonden.';

  @override
  String get sharedCalendarsUnnamed => 'Agenda';

  @override
  String get sharedCalendarsShareBusy => 'Alleen bezet';

  @override
  String get sharedCalendarsShareDetails => 'Met titels';

  @override
  String get sharedCalendarsShareNone => 'Niet gedeeld';

  @override
  String sharedCalendarsExplainBusy(String household) {
    return '$household ziet wanneer je bezet bent, nooit wat het is.';
  }

  @override
  String sharedCalendarsExplainDetails(String household) {
    return '$household ziet de titels en tijden van je afspraken. Afspraken die privé zijn gemarkeerd, blijven als bezet zichtbaar.';
  }

  @override
  String sharedCalendarsExplainNone(String household) {
    return '$household ziet niets van deze agenda.';
  }

  @override
  String get sharedCalendarsAdd => 'Agenda toevoegen';

  @override
  String get sharedCalendarsAddPhone => 'Agenda\'s op deze telefoon';

  @override
  String get sharedCalendarsAddPhoneDesc =>
      'Alle accounts op deze telefoon: Google, iCloud, Outlook en meer. Ze worden op de telefoon gelezen; alleen wat je deelt, verlaat de telefoon.';

  @override
  String get sharedCalendarsAddLinkDesc =>
      'Plak een privé-iCal-link uit Google, iCloud of Outlook. Werkt op elk apparaat.';

  @override
  String get sharedCalendarsAddedNotShared =>
      'Agenda toegevoegd. Kies hieronder wat elk huishouden ziet.';

  @override
  String get sharedCalendarsPhoneDefaultName => 'Deze telefoon';

  @override
  String get sharedCalendarsPermissionDeniedTitle => 'Agendatoegang staat uit';

  @override
  String get sharedCalendarsPermissionDeniedBody =>
      'Wil je agenda\'s van deze telefoon delen? Sta mitlist dan in Instellingen toe je agenda\'s te lezen. Of voeg een agendalink toe.';

  @override
  String get sharedCalendarsPermissionRestricted =>
      'Agendatoegang is op deze telefoon geblokkeerd (bijvoorbeeld door Schermtijd of apparaatbeheer). Je kunt in plaats daarvan een agendalink toevoegen.';

  @override
  String get sharedCalendarsOpenSettings => 'Instellingen openen';

  @override
  String get sharedCalendarsRenameTitle => 'Agenda hernoemen';

  @override
  String sharedCalendarsRemoveTitle(String name) {
    return '$name verwijderen?';
  }

  @override
  String get sharedCalendarsRemoveBody =>
      'De afspraken verdwijnen uit elke huishoudagenda. Je agenda zelf verandert niet.';

  @override
  String get sharedCalendarsUpcomingTitle => 'Komende afspraken';

  @override
  String get sharedCalendarsUpcomingIntro =>
      'Wat huisgenoten van je komende twee weken zien. Tik op een afspraak om hem te verbergen of meer of minder te tonen. Een terugkerende afspraak telt als één.';

  @override
  String get sharedCalendarsUpcomingFailed =>
      'Komende afspraken konden niet worden geladen.';

  @override
  String get sharedCalendarsUpcomingEmpty =>
      'Geen komende afspraken in je gedeelde agenda\'s.';

  @override
  String sharedCalendarsSeesDetails(String households) {
    return '$households: titel en tijd';
  }

  @override
  String sharedCalendarsSeesBusy(String households) {
    return '$households: alleen bezet';
  }

  @override
  String get sharedCalendarsSeesNothing => 'Huisgenoten zien dit niet';

  @override
  String get sharedCalendarsOverrideCalendar => 'Instelling van de agenda';

  @override
  String get sharedCalendarsOverrideHidden => 'Verborgen';

  @override
  String get sharedCalendarsOverrideBusy => 'Bezet';

  @override
  String get sharedCalendarsOverrideDetails => 'Met titel';

  @override
  String get sharedCalendarsOverrideCalendarDesc =>
      'Zoals de agenda met elk huishouden wordt gedeeld.';

  @override
  String get sharedCalendarsOverrideHiddenDesc =>
      'Geen enkel huishouden ziet het.';

  @override
  String get sharedCalendarsOverrideBusyDesc =>
      'Huishoudens die deze agenda zien, zien een bezet blok zonder titel.';

  @override
  String get sharedCalendarsOverrideDetailsDesc =>
      'Huishoudens die deze agenda zien, zien de titel, ook als die in je agenda privé is.';

  @override
  String get sharedCalendarsEventNoTitle => '(Geen titel)';

  @override
  String sharedCalendarsEventChoice(String choice) {
    return 'Instelling: $choice';
  }

  @override
  String get calendarConnectionErrorFetchFailed =>
      'Deze agenda kon de laatste keer niet worden geladen. We blijven het proberen.';

  @override
  String get calendarConnectionErrorNotCalendar =>
      'Deze link geeft geen agenda meer. Verwijder hem en voeg de huidige link toe.';

  @override
  String get calendarConnectionErrorTooLarge =>
      'Deze agenda is te groot om te synchroniseren. Probeer een kleinere agenda.';

  @override
  String get calendarConnectionErrorUnauthorized =>
      'Deze link werkt niet meer. Hij is misschien vernieuwd of verwijderd; voeg de nieuwe link toe.';

  @override
  String get calendarConnectionErrorOther =>
      'Deze agenda kon niet worden gesynchroniseerd.';

  @override
  String get calendarLinkSheetTitle => 'Agendalink toevoegen';

  @override
  String get calendarLinkAddAction => 'Agendalink';

  @override
  String get calendarLinkNameHint => 'Optioneel, bijv. Werk';

  @override
  String get calendarLinkUrlLabel => 'Privé-iCal-link';

  @override
  String get calendarLinkUrlHint => 'https:// of webcal://';

  @override
  String get calendarLinkPrivacyNote =>
      'Behandel deze link als een wachtwoord: iedereen die hem heeft, kan de agenda lezen. mitlist bewaart hem versleuteld en toont hem nooit meer.';

  @override
  String get calendarLinkErrorUrl =>
      'Voer een link in die begint met https:// of webcal://.';

  @override
  String get calendarLinkErrorNotCalendar =>
      'Die link is geen agenda. Kopieer het iCal-adres (.ics), niet de link naar de webpagina van de agenda.';

  @override
  String get calendarLinkErrorFetch =>
      'We konden die agenda niet laden. Controleer de link en of de agenda nog gedeeld of gepubliceerd is.';

  @override
  String get calendarLinkStepsTitle => 'Waar je de link vindt';

  @override
  String get calendarLinkStepsGoogleTitle => 'Google Agenda';

  @override
  String get calendarLinkStepsGoogle =>
      'Open op een computer Instellingen, kies je agenda onder \'Instellingen voor mijn agenda\'s\' en kopieer bij Agenda integreren het \'Geheim adres in iCal-indeling\'.';

  @override
  String get calendarLinkStepsAppleTitle => 'Apple iCloud-agenda';

  @override
  String get calendarLinkStepsApple =>
      'Tik in de Agenda-app op Agenda\'s en daarna op de infoknop naast de agenda. Zet Openbare agenda aan en kopieer de link. Iedereen met de link kan hem zien; op deze telefoon is \'Agenda\'s op deze telefoon\' meer privé.';

  @override
  String get calendarLinkStepsOutlookTitle => 'Outlook';

  @override
  String get calendarLinkStepsOutlook =>
      'Open in Outlook op het web Instellingen > Agenda > Gedeelde agenda\'s, publiceer de agenda (\'Kan alle details bekijken\' of \'Kan zien wanneer ik bezet ben\') en kopieer de ICS-link.';

  @override
  String get sharedCalendarsLimitReached =>
      'Je hebt 10 agenda\'s gekoppeld, het maximum. Verwijder er een om een andere toe te voegen.';

  @override
  String get calendarWhosAroundFreeAllDay => 'Hele dag vrij';

  @override
  String calendarWhosAroundFreeFrom(String time) {
    return 'Vrij vanaf $time';
  }

  @override
  String calendarWhosAroundBusyUntil(String time) {
    return 'Bezet tot $time';
  }

  @override
  String calendarWhosAroundBusyFrom(String time) {
    return 'Bezet vanaf $time';
  }

  @override
  String get calendarWhosAroundNotSharing => 'Deelt geen agenda';

  @override
  String get calendarWhosAroundEveningAll => 'Iedereen is de hele avond vrij';

  @override
  String get calendarWhosAroundSharersEveningAll =>
      'Iedereen die deelt is de hele avond vrij';

  @override
  String calendarWhosAroundEveningFrom(String time) {
    return 'Iedereen is vrij vanaf $time';
  }

  @override
  String calendarWhosAroundSharersEveningFrom(String time) {
    return 'Iedereen die deelt is vrij vanaf $time';
  }

  @override
  String calendarWhosAroundEveningBetween(String start, String end) {
    return 'Iedereen is vrij van $start tot $end';
  }

  @override
  String calendarWhosAroundSharersEveningBetween(String start, String end) {
    return 'Iedereen die deelt is vrij van $start tot $end';
  }

  @override
  String get calendarWhosAroundEveningNone =>
      '\'s Avonds is niet iedereen vrij';

  @override
  String get calendarWhosAroundSharersEveningNone =>
      '\'s Avonds is niet iedereen die deelt vrij';

  @override
  String get calendarWhosAroundTapHint => 'Tik op een dag om die te bekijken.';

  @override
  String get calendarTourHome =>
      'Nieuw: zie wanneer iedereen er is. Open de agenda.';

  @override
  String get calendarTourShare =>
      'Deel hier je agenda, zodat het huishouden weet wanneer je bezet bent.';

  @override
  String get calendarTourAdd =>
      'Voeg de agenda\'s van je telefoon of een link toe. Er wordt niets gedeeld tot je kiest.';

  @override
  String get calendarTourChoices =>
      'Kies wat elk huishouden ziet: alleen bezet of met titels.';

  @override
  String get calendarTourUpcoming =>
      'Verberg wat privé is, afspraak voor afspraak.';

  @override
  String get coachMarkNext => 'Volgende';

  @override
  String get coachMarkSkip => 'Overslaan';

  @override
  String get coachMarkDone => 'Begrepen';

  @override
  String get sharedCalendarsShowMeHow => 'Laat me zien hoe';

  @override
  String get sharedCalendarsIosPrivateNote =>
      'Een iPhone weet niet welke afspraken privé zijn, dus ze kunnen met titel verschijnen. Verberg hieronder wat je wilt.';

  @override
  String get sharedCalendarsHideEvent => 'Verbergen voor huisgenoten';

  @override
  String get sharedCalendarsShowAgain => 'Weer tonen';

  @override
  String get sharedCalendarsEventPrivateNote => 'Privé in je agenda';

  @override
  String get sharedCalendarsEventFreeNote => 'Als vrij gemarkeerd in je agenda';

  @override
  String get sharedCalendarsNotSharedAnywhere =>
      'Geen huishouden ziet deze agenda.';

  @override
  String get sharedCalendarsSyncedJustNow => 'Zojuist gesynchroniseerd';

  @override
  String get sharedCalendarsSyncedYesterday => 'Gisteren gesynchroniseerd';

  @override
  String coachMarkStepLabel(int step, int total) {
    return 'Tip $step van $total';
  }

  @override
  String sharedCalendarsSyncedMinutes(int minutes) {
    return '$minutes min geleden gesynchroniseerd';
  }

  @override
  String sharedCalendarsSyncedHours(int hours) {
    return '$hours uur geleden gesynchroniseerd';
  }

  @override
  String sharedCalendarsExplainDetailsNoPrivate(String household) {
    return '$household ziet de titels en tijden van je afspraken.';
  }

  @override
  String get calendarWhosAroundExpand => 'Ieders tijden tonen';

  @override
  String get calendarWhosAroundCollapse => 'Minder tonen';

  @override
  String sharedCalendarsSummaryBusy(String household) {
    return '$household: alleen bezet';
  }

  @override
  String sharedCalendarsSummaryDetails(String household) {
    return '$household: met titels';
  }

  @override
  String sharedCalendarsSummaryNone(String household) {
    return '$household: niet gedeeld';
  }

  @override
  String get sharedCalendarsSummaryNotShared => 'Niet gedeeld';

  @override
  String get sharedCalendarsShowChoices => 'Deelkeuzes tonen';

  @override
  String get sharedCalendarsHideChoices => 'Deelkeuzes verbergen';

  @override
  String get pinwallPhotoUploading => 'Foto uploaden…';

  @override
  String get pinwallPhotoUploadFailed =>
      'Foto niet geüpload. Tik om opnieuw te proberen.';

  @override
  String get expenseReceiptUploading => 'Bon uploaden…';

  @override
  String get expenseReceiptUploadFailed => 'Bon niet geüpload';

  @override
  String needsYouPaidYou(String name, String amount) {
    return '$name heeft je $amount betaald';
  }

  @override
  String get needsYouPaidYouDetail => 'Bevestig zodra het binnen is';

  @override
  String needsYouPaidYouConfirmed(String name, String amount) {
    return 'Bevestigd: $name heeft je $amount betaald';
  }

  @override
  String shoppingTripItemsDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Boodschappen klaar, $count items',
      one: 'Boodschappen klaar, $count item',
    );
    return '$_temp0';
  }

  @override
  String scanReviewAddItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items toevoegen',
      one: '$count item toevoegen',
    );
    return '$_temp0';
  }

  @override
  String scanReviewAddItemsToList(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items aan een lijst toevoegen',
      one: '$count item aan een lijst toevoegen',
    );
    return '$_temp0';
  }

  @override
  String get accountDeleteNeedsSync =>
      'Sommige wijzigingen zijn nog niet gesynchroniseerd. Ga online, laat ze synchroniseren en verwijder dan je account.';

  @override
  String get accountLogoutNeedsSync =>
      'Sommige wijzigingen zijn nog niet gesynchroniseerd. Ga online, laat ze synchroniseren en log dan uit.';

  @override
  String accountFailedChangesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count wijzigingen konden niet worden opgeslagen',
      one: '1 wijziging kon niet worden opgeslagen',
    );
    return '$_temp0';
  }

  @override
  String get accountLogoutFailedChangesBody =>
      'Als je nu uitlogt, gaat verloren wat niet kon worden opgeslagen. Bekijk het om het opnieuw te proberen of te verwijderen.';

  @override
  String get accountDeleteFailedChangesBody =>
      'Als je je account nu verwijdert, gaat verloren wat niet kon worden opgeslagen. Bekijk het om het opnieuw te proberen of te verwijderen.';

  @override
  String get accountReviewFailedChanges => 'Wijzigingen bekijken';

  @override
  String get accountLogOutAnyway => 'Toch uitloggen';

  @override
  String get accountGuestLogoutTitle => 'Uitloggen bij je gastaccount?';

  @override
  String get accountGuestLogoutBody =>
      'Bij een gastaccount kun je niet opnieuw inloggen. Maak eerst een account aan om je huishoudens en alles daarin te houden.';

  @override
  String get accountDeleteAnyway => 'Toch verwijderen';

  @override
  String get pinwallCouldNotMoveNote => 'Kon de notitie niet verplaatsen.';

  @override
  String get pinwallDeleteNote => 'Notitie verwijderen';

  @override
  String pinwallPhotosAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count foto\'s toegevoegd',
      one: '$count foto toegevoegd',
    );
    return '$_temp0';
  }

  @override
  String get relativeToday => 'vandaag';

  @override
  String get relativeYesterday => 'gisteren';

  @override
  String relativeDaysAgo(int count) {
    return '$count dagen geleden';
  }

  @override
  String get notifPrefSectionHow => 'Hoe we je bereiken';

  @override
  String get notifPrefSectionWhat => 'Waarover we je iets laten weten';

  @override
  String get authLoginHeading => 'Welkom terug';

  @override
  String get authSignupHeading => 'Maak je account aan';

  @override
  String get mealPlanChangeRecipe => 'Recept wijzigen';

  @override
  String scanReviewAddItemsTo(int count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items toevoegen aan $list',
      one: '$count item toevoegen aan $list',
    );
    return '$_temp0';
  }

  @override
  String get expenseRowYouPaid => 'Jij hebt betaald';

  @override
  String expenseRowYouOwe(String amount) {
    return 'Je bent $amount schuldig';
  }

  @override
  String expenseRowYouLent(String amount) {
    return 'Je hebt $amount voorgeschoten';
  }

  @override
  String expenseSettlementPaidYou(String name) {
    return '$name heeft je betaald';
  }

  @override
  String expenseSettlementYouPaid(String name) {
    return 'Jij hebt $name betaald';
  }

  @override
  String expenseSuggestYouPay(String name) {
    return 'Jij betaalt $name';
  }

  @override
  String expenseSuggestPaysYou(String name) {
    return '$name betaalt jou';
  }

  @override
  String expenseSuggestPays(String payer, String payee) {
    return '$payer betaalt $payee';
  }

  @override
  String recipeDetailIngredientCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ingrediënten',
      one: '$count ingrediënt',
    );
    return '$_temp0';
  }

  @override
  String get expenseRecordShort => 'Vastleggen';

  @override
  String get recurringPaused => 'Gepauzeerd';

  @override
  String get loadErrorExpenses => 'Uitgaven konden niet worden geladen';

  @override
  String get loadErrorRecurring =>
      'Terugkerende uitgaven konden niet worden geladen';

  @override
  String get loadErrorChores => 'Klusjes konden niet worden geladen';

  @override
  String get loadErrorCalendar => 'De agenda kon niet worden geladen';

  @override
  String get authLoginWrongCredentials => 'Onjuist e-mailadres of wachtwoord.';

  @override
  String get authTooManyAttempts =>
      'Te veel pogingen. Wacht een paar minuten en probeer het dan opnieuw.';

  @override
  String get oauthCancelled => 'Het inloggen is geannuleerd.';

  @override
  String oauthFailed(String provider) {
    return 'Inloggen met $provider is niet gelukt. Probeer het opnieuw of log op een andere manier in.';
  }

  @override
  String get oauthEmailUnconfirmed =>
      'Er bestaat al een account met dit e-mailadres, maar het adres is nooit bevestigd. Log in plaats daarvan in met het e-mailadres en wachtwoord.';

  @override
  String oauthAccountTaken(String provider) {
    return 'Dat $provider-account hoort al bij een ander mitlist-account. Probeer een ander $provider-account.';
  }

  @override
  String get sharedCalendarsUnsupported =>
      'Deze server biedt nog geen gedeelde agenda\'s.';

  @override
  String listItemCheckedToast(String name) {
    return '$name afgevinkt';
  }

  @override
  String listItemRemovedToast(String name) {
    return '$name verwijderd';
  }

  @override
  String runningLowCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dingen raken op',
      one: '$count ding raakt op',
    );
    return '$_temp0';
  }

  @override
  String listDetailProgressShort(int done, int total) {
    return '$done van $total';
  }

  @override
  String get pinwallLinkExpenses => 'Uitgaven';

  @override
  String get pinwallDeleteNoteBody =>
      'Daarna ziet niemand in het huishouden hem nog.';

  @override
  String get notificationsRemoved => 'Melding verwijderd';

  @override
  String get choreStarterOpen => 'Kies uit veelvoorkomende klusjes';

  @override
  String get choreStarterTitle => 'Klusjes in huis';

  @override
  String get choreStarterIntro =>
      'Vink aan wat jullie huis nodig heeft. Iedereen is om de beurt, verspreid over de week, en je kunt alles later aanpassen.';

  @override
  String choreStarterAdd(num count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString klusjes toevoegen',
      one: '1 klusje toevoegen',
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
      other: '$countString klusjes toegevoegd',
      one: '1 klusje toegevoegd',
    );
    return '$_temp0';
  }

  @override
  String get choreAnyoneTitle => 'Wie eraan toekomt';

  @override
  String get choreDoneLatelyTitle => 'Laatst gedaan';

  @override
  String get choreComingTitle => 'Binnenkort';

  @override
  String get choreWhenNeeded => 'Als het nodig is';

  @override
  String get chorePutAwayTitle => 'Weggelegd';

  @override
  String get choreNothingToday => 'Vandaag niets voor jou';

  @override
  String choreNothingTodayNext(String chore, String day) {
    return 'Hierna voor jou: $chore, $day';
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
      other: '$daysString dagen geleden door $name',
      one: 'Gisteren door $name',
      zero: 'Vandaag door $name',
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
      other: '$weeksString weken geleden door $name',
      one: 'Een week geleden door $name',
    );
    return '$_temp0';
  }

  @override
  String choreLastDoneByLong(String name) {
    return 'Een tijd geleden door $name';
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
      other: '$daysString dagen geleden door jou',
      one: 'Gisteren door jou',
      zero: 'Vandaag door jou',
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
      other: '$weeksString weken geleden door jou',
      one: 'Een week geleden door jou',
    );
    return '$_temp0';
  }

  @override
  String get choreLastDoneYouLong => 'Een tijd geleden door jou';

  @override
  String get choreNotDoneYet => 'Nog niet gedaan';

  @override
  String get choreWhyAlwaysYou => 'Deze is altijd voor jou.';

  @override
  String choreWhyAlways(String name) {
    return '$name doet deze altijd.';
  }

  @override
  String choreWhyRound(String name) {
    return 'Om de beurt, en nu is het $name.';
  }

  @override
  String get choreWhyLeastYou =>
      'Hij gaat naar wie het laatst het minst te doen had. Dit keer ben jij dat.';

  @override
  String choreWhyLeast(String name) {
    return 'Hij gaat naar wie het laatst het minst te doen had. Dit keer is dat $name.';
  }

  @override
  String get choreWhyLotYou => 'Het lot beslist, en het viel op jou.';

  @override
  String choreWhyLot(String name) {
    return 'Het lot beslist, en het viel op $name.';
  }

  @override
  String choreWhyGivenYou(String name) {
    return '$name was aan de beurt, nu jij.';
  }

  @override
  String choreWhyGiven(String name, String from) {
    return '$from was aan de beurt, nu $name.';
  }

  @override
  String choreWhyTakenYou(String name) {
    return 'Jij nam deze beurt over van $name.';
  }

  @override
  String get choreWhyNobody =>
      'Van niemand in het bijzonder. Wie even tijd heeft.';

  @override
  String get choreWhyWaiting =>
      'Het wacht al even, dus wie eraan toekomt doet het.';

  @override
  String get choreTurnNotToday => 'Vandaag niet?';

  @override
  String get choreTurnTomorrow => 'Morgen';

  @override
  String get choreTurnNextTime => 'Dit keer niet';

  @override
  String choreTurnDidItBy(String name) {
    return '$name deed het';
  }

  @override
  String choreTurnTakesBy(String name) {
    return '$name neemt het over';
  }

  @override
  String get choreTurnTake => 'Ik neem het over';

  @override
  String get choreTurnPlanLabel => 'Plan';

  @override
  String get chorePutAwayAction => 'Wegleggen';

  @override
  String get choreTakeUpAction => 'Weer oppakken';

  @override
  String get chorePutAwayWhy =>
      'Voorlopig weggelegd. Niemand is aan de beurt tot jullie hem weer oppakken.';

  @override
  String choreToastGiven(String chore, String name) {
    return '$chore: $name neemt het over';
  }

  @override
  String choreToastTaken(String chore) {
    return '$chore: jij neemt het over';
  }

  @override
  String choreToastMoved(String chore, String day) {
    return '$chore: $day';
  }

  @override
  String choreToastPutAway(String chore) {
    return '$chore is weggelegd';
  }

  @override
  String choreToastTakenUp(String chore) {
    return '$chore staat weer in het plan';
  }

  @override
  String choreToastDoneBy(String chore, String name) {
    return '$chore: gedaan door $name';
  }

  @override
  String get choreSuppliesRunOut =>
      'Iets op? Tik erop en het staat op de lijst.';

  @override
  String choreSupplyAdded(String supply, String list) {
    return '$supply staat op $list';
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
      other: '$countString klusjes wachten al even.',
      one: '1 klusje wacht al even.',
    );
    return '$_temp0';
  }

  @override
  String get choreStartAgain => 'Opnieuw beginnen vanaf vandaag';

  @override
  String get choreStartedAgain => 'Verdeeld over de komende dagen';

  @override
  String choreOfferRhythm(String chore, num days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$chore: de laatste tijd ongeveer om de $daysString dagen gedaan.',
      one: '$chore: de laatste tijd ongeveer elke dag gedaan.',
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
      other: '$chore: de laatste $timesString keer op een $day gedaan.',
      one: '$chore: de vorige keer op een $day gedaan.',
    );
    return '$_temp0';
  }

  @override
  String choreOfferWeekdayYes(String day) {
    return 'Naar $day';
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
      other: '$chore: jij deed het de laatste $timesString keer.',
      one: '$chore: jij deed het de vorige keer.',
    );
    return '$_temp0';
  }

  @override
  String get choreOfferMineYes => 'Altijd ik';

  @override
  String choreOfferPutAway(String chore, num weeks) {
    final intl.NumberFormat weeksNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String weeksString = weeksNumberFormat.format(weeks);

    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: '$chore: al $weeksString weken heeft niemand het nodig gehad.',
      one: '$chore: al een week heeft niemand het nodig gehad.',
    );
    return '$_temp0';
  }

  @override
  String get choreOfferNo => 'Zo laten';

  @override
  String choreOfferTaken(String chore) {
    return '$chore: plan gewijzigd';
  }

  @override
  String get choreWeeksTitle => 'De laatste vier weken';

  @override
  String get choreWeeksThis => 'Deze week';

  @override
  String get choreWeeksEmpty =>
      'Nog niets. Wat gedaan is komt hier te staan, met wie het deed.';

  @override
  String get choreHowOften => 'Hoe vaak';

  @override
  String get choreOtherRhythm => 'Ander ritme';

  @override
  String get choreWhichDay => 'Dag';

  @override
  String get choreCollectionDay => 'Buiten zetten op';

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
    return 'Jij was aan de beurt, nu is het $name.';
  }

  @override
  String choreAxisWeeks(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: '$weeks weken geleden',
      one: '1 week geleden',
    );
    return '$_temp0';
  }

  @override
  String get choreAxisToday => 'vandaag';

  @override
  String choreShowAll(int count) {
    return 'Toon alle $count';
  }

  @override
  String get choreTurnOtherDay => 'Andere dag?';

  @override
  String get choreAroundTitle => 'In huis';

  @override
  String get choreGiveTo => 'Geef door aan';

  @override
  String get choreDoneByOther => 'Al gedaan door';

  @override
  String get choreEveryHowMany => 'Om de hoeveel';

  @override
  String get expenseEditTitle => 'Uitgave bewerken';

  @override
  String get expenseEditAction => 'Bewerken';

  @override
  String get expenseEditSaved => 'Uitgave bijgewerkt';

  @override
  String get expenseEditSplitNeedsServerUpdate =>
      'De verdeling kun je wijzigen zodra deze server is bijgewerkt.';

  @override
  String get balanceExplainTitle => 'Zo is je saldo opgebouwd';

  @override
  String get balanceExplainLink => 'Bekijk de opbouw';

  @override
  String get balanceExplainEarlier => 'Eerdere uitgaven en betalingen';

  @override
  String get balanceExplainWaiting => 'Telt mee zodra het gesynchroniseerd is';

  @override
  String balanceExplainYouPaidOn(String date) {
    return 'Jij betaalde · $date';
  }

  @override
  String balanceExplainPaidOn(String name, String date) {
    return '$name betaalde · $date';
  }

  @override
  String get balanceExplainEmpty => 'Nog niets heeft je saldo veranderd.';

  @override
  String get balanceExplainPooled =>
      'Saldo\'s worden in het huishouden samengeteld, dus de minste betalingen kunnen je geld naar iemand sturen met wie je nooit iets deelde. Iedereen staat daarna toch quitte.';

  @override
  String get expenseCreationSplitLikeLastTime =>
      'Verdeeld zoals de vorige keer';

  @override
  String get splitByItemTitle => 'Per artikel verdelen';

  @override
  String splitByItemLine(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count artikelen',
      one: '1 artikel',
    );
    return 'Per artikel verdelen · $_temp0';
  }

  @override
  String splitByItemLineParts(String parts) {
    return 'Per artikel · $parts';
  }

  @override
  String get splitByItemHint =>
      'Tik op namen om te kiezen voor wie elk artikel is. Een artikel is van iedereen tot je het verandert.';

  @override
  String get monthSpendingTitle => 'Uitgaven';

  @override
  String monthSpendingLink(String amount) {
    return 'Deze maand uitgegeven · $amount';
  }

  @override
  String get monthSpendingLinkPlain => 'Uitgaven deze maand';

  @override
  String monthSpendingLastMonth(String amount) {
    return '$amount de maand ervoor';
  }

  @override
  String monthSpendingNothing(String month) {
    return 'Niets uitgegeven in $month';
  }

  @override
  String get monthSpendingPrevious => 'Vorige maand';

  @override
  String get monthSpendingNext => 'Volgende maand';

  @override
  String repeatingRow(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Terugkerend · $count rekeningen',
      one: 'Terugkerend · 1 rekening',
    );
    return '$_temp0';
  }

  @override
  String get splitByItemEveryone => 'Iedereen';

  @override
  String splitByItemSomeMore(String names, int more) {
    return '$names +$more';
  }

  @override
  String get repeatOfferMonthly => 'De laatste tijd elke maand toegevoegd';

  @override
  String get repeatOfferWeekly => 'De laatste tijd elke week toegevoegd';

  @override
  String get repeatOfferAction => 'Laten herhalen';

  @override
  String get repeatOfferDismiss => 'Hiervoor niet voorstellen';

  @override
  String repeatOfferDoneMonthly(String date) {
    return 'Herhaalt elke maand vanaf $date';
  }

  @override
  String repeatOfferDoneWeekly(String date) {
    return 'Herhaalt elke week vanaf $date';
  }

  @override
  String get splitByItemHintMany =>
      'Tik op een artikel om te kiezen voor wie het is. Een artikel is van iedereen tot je het verandert.';

  @override
  String get listDetailStartShopping => 'Boodschappen doen';

  @override
  String listShoppingNow(String name) {
    return '$name doet nu boodschappen';
  }

  @override
  String listShoppingNowMore(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count anderen',
      one: '1 ander',
    );
    return '$name en $_temp0 doen nu boodschappen';
  }

  @override
  String get groceryCategoryPantry => 'Voorraadkast';

  @override
  String get groceryCategoryMeat => 'Vlees';

  @override
  String get groceryCategoryDairy => 'Zuivel';

  @override
  String get groceryCategoryBeverages => 'Dranken';

  @override
  String get groceryCategoryInternational => 'Wereldkeuken';

  @override
  String get groceryCategoryBakery => 'Bakkerij';

  @override
  String get groceryCategoryProduce => 'Groente en fruit';

  @override
  String get groceryCategorySpreads => 'Broodbeleg';

  @override
  String get groceryCategoryHealth => 'Gezondheid';

  @override
  String get groceryCategoryFlowers => 'Bloemen';

  @override
  String get groceryCategoryPersonalCare => 'Persoonlijke verzorging';

  @override
  String get groceryCategoryFrozen => 'Diepvries';

  @override
  String get groceryCategoryBaby => 'Baby';

  @override
  String get groceryCategoryHousehold => 'Huishouden';

  @override
  String get groceryCategoryFish => 'Vis';

  @override
  String get groceryCategorySnacks => 'Snacks';

  @override
  String get groceryCategoryPet => 'Huisdier';

  @override
  String get mealPlanShopForWeek => 'Boodschappen voor deze week';

  @override
  String get mealPlanNewListName => 'Boodschappen';

  @override
  String listPlanItemsInto(int count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count artikelen op $list',
      one: '1 artikel op $list',
    );
    return '$_temp0';
  }

  @override
  String listPlanAlreadyOn(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count staan er al op',
      one: '1 staat er al op',
    );
    return '$_temp0';
  }

  @override
  String get listPlanProbablyHave => 'Waarschijnlijk in huis';

  @override
  String get listPlanBoughtToday => 'Vandaag gekocht';

  @override
  String get listPlanBoughtYesterday => 'Gisteren gekocht';

  @override
  String listPlanBoughtOn(String weekday) {
    return '$weekday gekocht';
  }

  @override
  String get listPlanStaple => 'Meestal in de kast';

  @override
  String listPlanSkipped(String recipes) {
    return 'Niet gelezen op dit apparaat, dus weggelaten: $recipes';
  }

  @override
  String listPlanAddButton(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count artikelen toevoegen',
      one: '1 artikel toevoegen',
      zero: 'Niets toe te voegen',
    );
    return '$_temp0';
  }

  @override
  String listPlanAdded(int count, String list) {
    return '$count toegevoegd aan $list';
  }

  @override
  String listPlanAddedAlready(int count, String list, int already) {
    return '$count toegevoegd aan $list, $already stonden er al op';
  }

  @override
  String listPlanAllThere(String list) {
    return 'Alles staat al op $list';
  }

  @override
  String get commonOpen => 'Openen';

  @override
  String get recipePlanForDinner => 'Inplannen als avondeten';

  @override
  String recipePlanOn(String day) {
    return 'Inplannen voor $day';
  }

  @override
  String get recipePlanDinnerPlanned => 'Avondeten gepland';

  @override
  String recipePlannedFor(String day) {
    return 'Gepland voor $day';
  }

  @override
  String get cookModeTimerAlarmChannel => 'Kookmodus-timers';

  @override
  String cookModeTimerDoneStep(int step, String time) {
    return 'Stap $step: timer van $time is klaar';
  }

  @override
  String recipeSuggestedTagsFrom(String words) {
    return 'Voorgesteld op basis van $words';
  }

  @override
  String recipeSuggestedTagSemantics(String tag, String words) {
    return 'Voorgestelde tag $tag, op basis van $words';
  }

  @override
  String get recipeSuggestedTagRemove => 'Verwijderen';

  @override
  String recipeDuplicateFound(String title) {
    return '‘$title’ staat al bij je recepten.';
  }

  @override
  String get recipeDuplicateOpen => 'Openen';

  @override
  String get needsYouDueTomorrow => 'Voor morgen';

  @override
  String get needsYouTomorrow => 'Morgen';

  @override
  String get needsYouKindBill => 'Rekening';

  @override
  String needsYouBillDueToday(String amount) {
    return '$amount · vandaag';
  }

  @override
  String needsYouBillDueTomorrow(String amount) {
    return '$amount · morgen';
  }

  @override
  String needsYouBillDueOn(String amount, String weekday) {
    return '$amount · op $weekday';
  }

  @override
  String get notificationChoresTodayTitle => 'Je klusjes voor vandaag';

  @override
  String notificationChoresTodayBody(String chores) {
    return '$chores';
  }

  @override
  String get aisleVegetables => 'Groente';

  @override
  String get aisleFruit => 'Fruit';

  @override
  String get aisleHerbs => 'Kruiden';

  @override
  String get aisleMeatAndFish => 'Vlees en vis';

  @override
  String get memberSearchHint => 'Zoek een persoon';

  @override
  String get memberSearchNoMatch => 'Niemand met die naam';

  @override
  String memberListShowAll(int count) {
    return 'Alle $count tonen';
  }

  @override
  String get memberListShowFewer => 'Minder tonen';

  @override
  String sheetGroupSettingsFormerMembersCount(int count) {
    return 'Voormalige leden ($count)';
  }

  @override
  String get expenseCreationSplitEveryone => 'Iedereen';

  @override
  String get expenseCreationSplitNoOne => 'Niemand';

  @override
  String calendarWhosAroundOthersNotSharing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count anderen delen geen agenda',
      one: '1 ander deelt geen agenda',
    );
    return '$_temp0';
  }

  @override
  String get weekStoryTitle => 'Je week thuis';

  @override
  String weekStoryLastWeek(String parts) {
    return 'Vorige week: $parts.';
  }

  @override
  String weekStoryThisWeek(String parts) {
    return 'Deze week: $parts.';
  }

  @override
  String weekStoryChoresDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count klusjes gedaan',
      one: '1 klusje gedaan',
    );
    return '$_temp0';
  }

  @override
  String weekStoryItemsBought(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dingen gekocht',
      one: '1 ding gekocht',
    );
    return '$_temp0';
  }

  @override
  String weekStoryMealsHad(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count maaltijden op het plan',
      one: '1 maaltijd op het plan',
    );
    return '$_temp0';
  }

  @override
  String weekStoryBillToday(String name) {
    return '$name vandaag te betalen';
  }

  @override
  String weekStoryBillTomorrow(String name) {
    return '$name morgen te betalen';
  }

  @override
  String weekStoryBillOn(String name, String day) {
    return '$name te betalen op $day';
  }

  @override
  String weekStoryChoresAhead(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count klusjes te doen',
      one: '1 klusje te doen',
    );
    return '$_temp0';
  }

  @override
  String weekStoryMealsAhead(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count maaltijden gepland',
      one: '1 maaltijd gepland',
    );
    return '$_temp0';
  }

  @override
  String get weekStoryLastWeekHeader => 'Vorige week';

  @override
  String get weekStoryThisWeekHeader => 'Deze week';

  @override
  String get weekStoryQuietWeek => 'Een rustige week.';

  @override
  String get weekStoryNothingAhead => 'Nog niets gepland.';

  @override
  String get listNotifyMe => 'Laat het me weten';

  @override
  String listNotifyMeOn(String listName) {
    return 'Je hoort het als iemand iets toevoegt aan $listName';
  }

  @override
  String listNotifyMeOff(String listName) {
    return 'Geen meldingen meer van $listName';
  }

  @override
  String get listNotifyMeFailed => 'Dat lukte niet. Probeer het opnieuw.';

  @override
  String notificationListUpdatedSeveralBody(String actorName, int others,
      int count, String listName, String groupName) {
    String _temp0 = intl.Intl.pluralLogic(
      others,
      locale: localeName,
      other: '$others anderen',
      one: 'nog iemand',
    );
    return '$actorName en $_temp0 voegden $count items toe aan $listName in $groupName.';
  }

  @override
  String weekStoryGroupTitle(String groupName) {
    return 'Je week in $groupName';
  }

  @override
  String memberStayTooltip(String name) {
    return 'Wanneer $name vertrekt';
  }

  @override
  String get memberStayTitle => 'Blijft tot';

  @override
  String get memberStayExplain =>
      'Voor een gast of onderhuurder. Na de laatste dag verlaat die het huishouden zoals iedereen die vertrekt: wat er openstaat blijft en kan worden verrekend, en de klusjes gaan naar de anderen.';

  @override
  String get memberStayPick => 'Dag kiezen';

  @override
  String get memberStayChange => 'Dag wijzigen';

  @override
  String get memberStayKeep => 'Blijft toch';

  @override
  String memberLeavesOn(String date) {
    return 'Vertrekt op $date';
  }

  @override
  String memberStaySet(String name, String date) {
    return '$name vertrekt op $date';
  }

  @override
  String memberStaySetYou(String date) {
    return 'Je vertrekt op $date';
  }

  @override
  String memberStayCleared(String name) {
    return '$name blijft';
  }

  @override
  String get memberStayClearedYou => 'Je blijft';

  @override
  String memberStayMany(String names) {
    return 'Vertrekken binnenkort: $names';
  }

  @override
  String moneyStaySettleYou(String date) {
    return 'Je vertrekt op $date. Verreken alles voor je gaat.';
  }

  @override
  String moneyStaySettleOne(String name, String date) {
    return '$name vertrekt op $date. Verreken alles voor die gaat.';
  }

  @override
  String get notificationStayEndingYouTitle => 'Verreken voor je gaat';

  @override
  String notificationStayEndingYouBody(String groupName) {
    return 'Je verblijf in $groupName eindigt binnenkort. Bekijk je saldo en verreken.';
  }

  @override
  String notificationStayEndingHousemateTitle(String actorName) {
    return 'Verrekenen met $actorName';
  }

  @override
  String notificationStayEndingHousemateBody(
      String actorName, String groupName) {
    return '$actorName verlaat $groupName binnenkort. Verreken alles voor die gaat.';
  }

  @override
  String notificationMovedOutTitle(String groupName) {
    return 'Verhuisd uit $groupName?';
  }

  @override
  String notificationMovedOutBody(
      String actorName, String groupName, String date) {
    return '$actorName zegt dat je uit $groupName bent verhuisd. Je vertrekt op $date, tenzij je er nog woont.';
  }

  @override
  String notificationMemberClaimTitle(String actorName) {
    return 'Is $actorName hier twee keer?';
  }

  @override
  String notificationMemberClaimBody(
      String actorName, String guestName, String groupName) {
    return '$actorName zegt dat het gastaccount $guestName in $groupName van hen was, op een andere telefoon. Zeg in de huishoudinstellingen of dat klopt.';
  }

  @override
  String get notificationMemberClaimYouTitle => 'Ben jij dit nog?';

  @override
  String notificationMemberClaimYouBody(String actorName, String groupName) {
    return '$actorName zegt dat dit gastaccount in $groupName van hen was. Is het van jou, open dan mitlist en het blijft van jou.';
  }

  @override
  String get recurringSplitEveryone => 'Gedeeld door iedereen die hier woont';

  @override
  String activityAddedManyToList(int count, String list, String when) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dingen',
      one: '1 ding',
    );
    return '$_temp0 toegevoegd aan $list · $when';
  }

  @override
  String activityTickedOff(String name, String list, String when) {
    return '$name afgevinkt op $list · $when';
  }

  @override
  String activityTickedOffMany(int count, String list, String when) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dingen',
      one: '1 ding',
    );
    return '$_temp0 afgevinkt op $list · $when';
  }

  @override
  String activityDeletedExpense(String name, String amount, String when) {
    return '$name ($amount) verwijderd · $when';
  }

  @override
  String activityDeletedExpenseGeneric(String when) {
    return 'Een uitgave verwijderd · $when';
  }

  @override
  String activityPaid(String name, String amount, String when) {
    return '$amount aan $name betaald · $when';
  }

  @override
  String activityConfirmedPaymentFrom(String amount, String name, String when) {
    return '$amount van $name bevestigd · $when';
  }

  @override
  String activityConfirmedPaymentTo(String name, String amount, String when) {
    return 'Betaling van $amount aan $name bevestigd · $when';
  }

  @override
  String activityDeclinedPaymentFrom(String amount, String name, String when) {
    return '$amount van $name afgewezen · $when';
  }

  @override
  String activityDeclinedPaymentTo(String name, String amount, String when) {
    return 'Betaling van $amount aan $name afgewezen · $when';
  }

  @override
  String get activityYouObject => 'jou';

  @override
  String activitySkippedChore(String name, String when) {
    return '$name overgeslagen · $when';
  }

  @override
  String activityMovedChore(String name, String day, String when) {
    return '$name verzet naar $day · $when';
  }

  @override
  String activityHandedOnChore(String name, String person, String when) {
    return '$name doorgegeven aan $person · $when';
  }

  @override
  String activityHandedOnChoreToYou(String name, String when) {
    return '$name aan jou doorgegeven · $when';
  }

  @override
  String activityPinnedNote(String text, String when) {
    return 'Briefje geprikt: $text · $when';
  }

  @override
  String activityPinnedNoteGeneric(String when) {
    return 'Een briefje geprikt · $when';
  }

  @override
  String get hubActivitySeeAll => 'Alles bekijken';

  @override
  String get activityFeedLoadMoreError => 'Meer laden lukte niet.';

  @override
  String get tabIntroChoresTurns =>
      'Klusjes gaan om de beurt. Wie zet als eerste de vuilnis buiten?';

  @override
  String get tabIntroChoresSolo =>
      'Klusjes komen vanzelf terug. Begin je met de vuilnis?';

  @override
  String get tabIntroChoresSoloAction => 'Vuilnis, elke week';

  @override
  String tabIntroChoresAdded(String chore, String name) {
    return 'Klusje toegevoegd: $chore. $name begint.';
  }

  @override
  String tabIntroChoresAddedYou(String chore) {
    return 'Klusje toegevoegd: $chore. Jij begint.';
  }

  @override
  String get tabIntroMoney =>
      'Iets voor het huis betaald? Voeg het toe en het wordt vanzelf verdeeld.';

  @override
  String get tabIntroKitchen =>
      'Begin met een gerecht dat je vaak kookt: het weekmenu en de boodschappenlijst volgen daaruit.';

  @override
  String get tabIntroCalendar =>
      'Deel je agenda en zie wanneer iedereen er is. Jij kiest wat de anderen zien.';

  @override
  String get coldStartHouseholdName => 'Thuis';

  @override
  String get coldStartListName => 'Boodschappen';

  @override
  String get coldStartComposerHint => 'Wat heb je nodig?';

  @override
  String get coldStartHaveInvite => 'Uitnodiging';

  @override
  String get coldStartSignIn => 'Inloggen';

  @override
  String get coldStartOffline =>
      'Opgeslagen op deze telefoon. Het komt in je huishouden zodra je online bent.';

  @override
  String get coldStartRefused =>
      'Deze lijst staat alleen op deze telefoon. Met een account bewaar je hem en kun je hem delen.';

  @override
  String get stapleMilk => 'Melk';

  @override
  String get stapleBread => 'Brood';

  @override
  String get stapleEggs => 'Eieren';

  @override
  String get stapleButter => 'Boter';

  @override
  String get stapleBananas => 'Bananen';

  @override
  String get stapleCoffee => 'Koffie';

  @override
  String listStapleAdd(String item) {
    return '$item toevoegen';
  }

  @override
  String get haveInviteTitle => 'Ik heb een uitnodiging';

  @override
  String get haveInviteContinue => 'Doorgaan';

  @override
  String joinPreviewHousehold(String household, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count mensen',
      one: '1 persoon',
    );
    return 'Je gaat lid worden van $household · $_temp0';
  }

  @override
  String joinPreviewInviter(String inviter, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count mensen',
      one: '1 persoon',
    );
    return 'Je gaat lid worden van het huishouden van $inviter · $_temp0';
  }

  @override
  String get shareCopied => 'Gekopieerd. Plak het in een bericht.';

  @override
  String get shareCopyByHand => 'Kopieer dit en verstuur het';

  @override
  String listShareHeader(String list) {
    return 'Op onze lijst ‘$list’:';
  }

  @override
  String listShareMore(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '…en nog $count',
      one: '…en nog 1',
    );
    return '$_temp0';
  }

  @override
  String listShareJoin(String link) {
    return 'Vul hem samen met mij aan in mitlist: $link';
  }

  @override
  String listShareSpokenCode(String code) {
    return 'Of open mitlist en typ de code $code.';
  }

  @override
  String get yourNameTitle => 'Hoe wil je genoemd worden?';

  @override
  String get yourNameBody =>
      'Je huisgenoten zien deze naam bij wat je toevoegt.';

  @override
  String get yourNameSave => 'Doorgaan';

  @override
  String inviteCodeScreenTitle(String household) {
    return 'Lid worden van $household';
  }

  @override
  String get inviteCodeScreenSay => 'Scan dit of typ deze letters in mitlist:';

  @override
  String get inviteCodeScreenType => 'Scan dit of typ deze code in mitlist:';

  @override
  String get inviteCodeScreenValid => '48 uur geldig.';

  @override
  String saveAccountTitle(String household) {
    return 'Houd $household veilig';
  }

  @override
  String get saveAccountBody =>
      'Bewaar je account zodat je er op een nieuwe telefoon weer in kunt. Je lijsten blijven zoals ze zijn.';

  @override
  String get handoverTitle => 'mitlist op een ander apparaat';

  @override
  String get handoverPageTitle => 'Ander apparaat';

  @override
  String handoverRowValue(String name) {
    return 'Je telefoon of computer, en je blijft $name';
  }

  @override
  String handoverIntroPhoneBrowser(String name) {
    return 'Haal de app, kom hier terug en open hem. Je gaat verder als $name, met alles wat je hier hebt.';
  }

  @override
  String handoverIntroScan(String name) {
    return 'Scan dit met de camera van je telefoon. Daar ga je verder als $name, met alles wat je hier hebt.';
  }

  @override
  String handoverIntroApp(String address, String signIn, String device) {
    return 'Open op een computer $address, kies ‘$signIn’ en dan ‘$device’, en typ deze code.';
  }

  @override
  String get handoverOtherPhone =>
      'Met een andere telefoon scan je hem met de camera.';

  @override
  String get handoverGetApp => 'App halen';

  @override
  String handoverOpenApp(String name) {
    return 'Open de app als $name';
  }

  @override
  String handoverTypeCode(String signIn, String device) {
    return 'Of open de app, kies ‘$signIn’ en dan ‘$device’, en typ deze code:';
  }

  @override
  String handoverOnce(String time) {
    return 'Hij werkt één keer, tot $time. Laat hem aan niemand zien: wie hem gebruikt, is jou.';
  }

  @override
  String get handoverRanOut => 'Deze code is verlopen.';

  @override
  String get handoverNewCode => 'Nieuwe code';

  @override
  String handoverTaken(String name) {
    return 'Je bent nu ook op je andere apparaat $name.';
  }

  @override
  String handoverNotYou(String button) {
    return 'Was jij dat niet? Kies dan ‘$button’.';
  }

  @override
  String get signOutOthers => 'Overal elders uitloggen';

  @override
  String get signOutOthersBody =>
      'Alle andere telefoons en browsers waarin je mitlist gebruikt, worden meteen uitgelogd. Hier blijf je ingelogd.';

  @override
  String get signOutOthersGuest =>
      'Om daar terug te komen heb je een nieuwe code van hier nodig.';

  @override
  String get signOutOthersDone => 'Overal elders uitgelogd';

  @override
  String handoverAskTitle(String name) {
    return 'Verdergaan als $name?';
  }

  @override
  String get handoverAskTitlePlain => 'Hier verdergaan?';

  @override
  String handoverAskWith(String households) {
    return 'Met $households, precies zoals op je andere apparaat.';
  }

  @override
  String handoverAskButton(String name) {
    return 'Verder als $name';
  }

  @override
  String get handoverAskButtonPlain => 'Hier verder';

  @override
  String handoverNotYours(String name) {
    return 'Ben je niet $name? Ga dan niet verder, maar vraag $name om een uitnodiging.';
  }

  @override
  String get handoverLeavesList =>
      'De lijst die je op dit apparaat begon, verdwijnt. Hij hoort bij geen account.';

  @override
  String handoverLeavesAccount(String other) {
    return '$other is hier nu ingelogd en wordt uitgelogd.';
  }

  @override
  String handoverAlready(String name) {
    return 'Hier ben je al $name.';
  }

  @override
  String get handoverOpen => 'mitlist openen';

  @override
  String get handoverGoneTitle => 'Deze code werkt niet meer';

  @override
  String handoverGoneBody(String page) {
    return 'Een code werkt één keer, tien minuten lang. Haal een nieuwe op het andere apparaat: open daar je profiel en dan ‘$page’.';
  }

  @override
  String get handoverUseCode => 'Code van je andere apparaat';

  @override
  String handoverUseCodeHint(String page) {
    return 'Open op het apparaat waarop je mitlist gebruikt je profiel en dan ‘$page’.';
  }

  @override
  String get saveAccountInApp => 'Verder in de app';

  @override
  String saveAccountLine(String household) {
    return 'Houd $household veilig: bewaar je account';
  }

  @override
  String get saveAccountAction => 'Account bewaren';

  @override
  String get inviteExpiredNewCode => 'Ik heb een nieuwere code';

  @override
  String get inviteExpiredOwnList => 'Een eigen lijst beginnen';

  @override
  String guestBackTitle(String name) {
    return 'Welkom terug, $name';
  }

  @override
  String get guestBackBody =>
      'Je was hier zonder account, dus dit apparaat kan je niet opnieuw inloggen. Open een uitnodiging van je huishouden, of typ een code van een ander apparaat waarop je mitlist gebruikt.';

  @override
  String get guestBackEnterCode => 'Code invoeren';

  @override
  String sameNameAsk(String name) {
    return 'Er is hier al een $name. Was jij dat, op een ander apparaat?';
  }

  @override
  String get sameNameNo => 'Nee, iemand anders';

  @override
  String saveAccountLineBrowser(String name) {
    return 'Alleen deze browser weet dat jij $name bent. Bewaar je account, dan kun je er altijd weer in.';
  }

  @override
  String get saveAccountBodyBrowser =>
      'Een browser kan je vergeten, bijvoorbeeld als de gegevens worden gewist. Met een bewaard account kun je er altijd weer in. Je lijsten blijven zoals ze zijn.';

  @override
  String listShareWaiting(String day) {
    return 'Er is nog niemand bij. De link die je stuurde werkt tot $day.';
  }

  @override
  String get listShareRanOut =>
      'Niemand deed mee, en de link die je stuurde is verlopen. Een nieuwe sturen?';

  @override
  String get listShareAgain => 'Opnieuw delen';

  @override
  String listPeopleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count mensen delen deze lijst',
      one: 'Alleen jij',
    );
    return '$_temp0';
  }

  @override
  String get listStartedJustNow => 'zojuist';

  @override
  String listStartedMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count min geleden',
      one: '1 min geleden',
    );
    return '$_temp0';
  }

  @override
  String listStartedHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count uur',
      one: '1 uur',
    );
    return '$_temp0 geleden';
  }

  @override
  String listStartedDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dagen geleden',
      one: 'gisteren',
    );
    return '$_temp0';
  }

  @override
  String listStartedWhen(String when) {
    return 'Gemaakt $when';
  }

  @override
  String listStartedBy(String name, String when) {
    return '$name heeft de lijst gemaakt · $when';
  }

  @override
  String listStartedByYou(String when) {
    return 'Jij hebt de lijst gemaakt · $when';
  }

  @override
  String get listSomeone => 'Iemand';

  @override
  String listMemberJoined(String name) {
    return '$name doet mee';
  }

  @override
  String listMemberJoinedAdded(String name, String item) {
    return '$name doet mee · heeft $item toegevoegd';
  }

  @override
  String listNotifyAsk(String name, String item) {
    return '$name heeft $item toegevoegd. Wil je zulke wijzigingen horen?';
  }

  @override
  String listNotifyAskSomeone(String item) {
    return 'Iemand heeft $item toegevoegd. Wil je zulke wijzigingen horen?';
  }

  @override
  String get listNotifyAskYes => 'Meldingen aanzetten';

  @override
  String get listShareLine => 'Met wie woon je samen? Deel deze lijst met ze.';

  @override
  String get listShareAction => 'Lijst delen';

  @override
  String get listShowCodeAction => 'Code tonen';

  @override
  String get listShareJustMe => 'Alleen ik';

  @override
  String get listShareJustMeDone =>
      'Begrepen. Later delen kan via het menu van de lijst.';

  @override
  String get listSignInInsteadTitle => 'Inloggen met een ander account?';

  @override
  String get listSignInInsteadBody =>
      'Deze lijst hoort bij het gastaccount dat je nu gebruikt. Als je inlogt, blijft hij achter.';

  @override
  String get listSplitShopLine => 'Deze boodschappen met het huishouden delen?';

  @override
  String get listSplitShopAction => 'Verdelen';

  @override
  String listNameAsk(String name) {
    return 'Je huisgenoten zien je als $name.';
  }

  @override
  String get listNameAskAction => 'Je naam invullen';

  @override
  String movedOutAskLine(String name, String date) {
    return '$name zegt dat je bent verhuisd. Je vertrekt op $date';
  }

  @override
  String get movedOutAskStillHere => 'Ik woon hier nog';

  @override
  String get movedOutAskConfirm => 'Klopt';

  @override
  String get movedOutStillHereDone => 'Duidelijk: je woont hier nog';

  @override
  String movedOutSheetTitle(String name) {
    return 'Is $name verhuisd?';
  }

  @override
  String movedOutSheetBody(String name, String date) {
    return '$name krijgt bericht en heeft 7 dagen om te antwoorden met ‘Ik woon hier nog’. Zonder antwoord is $date de laatste dag.';
  }

  @override
  String get movedOutSheetMoney =>
      'Openstaande bedragen blijven zichtbaar en kunnen nog worden verrekend.';

  @override
  String get movedOutSheetConfirm => 'Ja, verhuisd';

  @override
  String movedOutAskedToast(String name, String date) {
    return '$name kan tot $date antwoorden';
  }

  @override
  String get movedOutWithdraw => 'Intrekken';

  @override
  String movedOutWithdrawnToast(String name) {
    return '$name blijft';
  }

  @override
  String get memberRestoreAction => 'Terugzetten';

  @override
  String memberRestoredToast(String name) {
    return '$name is terug';
  }

  @override
  String memberLastHere(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dagen geleden voor het laatst hier',
      one: 'Gisteren voor het laatst hier',
    );
    return '$_temp0';
  }

  @override
  String memberMovedIn(String month) {
    return 'Ingetrokken in $month';
  }

  @override
  String memberAskedMovedOut(String date) {
    return 'Verhuisd? Vertrekt op $date';
  }

  @override
  String get memberMovedOutAction => 'Verhuisd';

  @override
  String formerMoneyTitle(String name) {
    return 'Je geld bij $name';
  }

  @override
  String get formerMoneyIntro =>
      'Je woont hier niet meer. Je ziet nog wat je schuldig bent en wat je tegoed hebt, en je kunt verrekenen.';

  @override
  String get formerMoneyPayments => 'Betalingen';

  @override
  String get formerMoneyExpenses => 'Uitgaven waar je in zit';

  @override
  String get formerHouseholdsSection => 'Huishoudens die je hebt verlaten';

  @override
  String activityRemovedMember(String person, String when) {
    return '$person verwijderd · $when';
  }

  @override
  String activityRestoredMember(String person, String when) {
    return '$person teruggezet · $when';
  }

  @override
  String activityAskedMovedOut(String person, String when) {
    return 'Gemeld: $person is verhuisd · $when';
  }

  @override
  String activityAskedMovedOutYou(String when) {
    return 'Zegt dat je bent verhuisd · $when';
  }

  @override
  String activityStillLivesHere(String when) {
    return 'Nog steeds hier thuis · $when';
  }

  @override
  String activityMovedOutWithdrawn(String person, String when) {
    return '$person blijft toch · $when';
  }

  @override
  String activityHouseholdRenamed(String name, String when) {
    return 'Huishouden hernoemd naar $name · $when';
  }

  @override
  String activityHouseholdEdited(String when) {
    return 'Huishoudinstellingen gewijzigd · $when';
  }

  @override
  String activitySectionEdited(String name, String when) {
    return 'Afdeling $name gewijzigd · $when';
  }

  @override
  String get memberClaimAction => 'Dat was ik';

  @override
  String get memberClaimTakeBack => 'Intrekken';

  @override
  String get memberClaimReview => 'Bekijken';

  @override
  String get memberClaimMineWaiting =>
      'Je zei dat jij dit was, een huisgenoot bevestigt het';

  @override
  String memberClaimMineOn(String date) {
    return 'Je zei dat jij dit was, van jou op $date';
  }

  @override
  String memberClaimTheirs(String person) {
    return '$person zegt dat dit van hen was';
  }

  @override
  String memberClaimLine(String person, String guest) {
    return '$person zegt dat het gastaccount $guest van hen was, op een andere telefoon.';
  }

  @override
  String thatWasMeTitle(String guest) {
    return 'Was jij $guest?';
  }

  @override
  String thatWasMeConfirmTitle(String person) {
    return 'Is $person hier twee keer?';
  }

  @override
  String thatWasMeIntro(String guest) {
    return 'Als jij mitlist als $guest op een andere telefoon gebruikte, wordt alles wat $guest hier deed van jou.';
  }

  @override
  String thatWasMeConfirmIntro(String person, String guest) {
    return '$person zegt dat het gastaccount $guest van hen was, op een andere telefoon. Klopt dat, dan wordt alles wat er hier mee is gedaan van $person.';
  }

  @override
  String get thatWasMeMovesLabel => 'Wat meegaat';

  @override
  String thatWasMeItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dingen op lijsten',
      one: '1 ding op een lijst',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeExpenses(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count uitgaven',
      one: '1 uitgave',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeChores(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count open klusjes',
      one: '1 open klusje',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeRecipes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recepten',
      one: '1 recept',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeNotes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count notities',
      one: '1 notitie',
    );
    return '$_temp0';
  }

  @override
  String get thatWasMeNothing => 'Niets behalve hun plek hier';

  @override
  String thatWasMeBalanceOwed(String guest, String amount) {
    return '$guest krijgt $amount';
  }

  @override
  String thatWasMeBalanceOwes(String guest, String amount) {
    return '$guest moet $amount betalen';
  }

  @override
  String thatWasMeBalanceEven(String guest) {
    return '$guest staat quitte';
  }

  @override
  String get thatWasMeBalanceNoteYou =>
      'Dat komt bij jouw saldo. Betalingen tussen jullie twee vervallen.';

  @override
  String thatWasMeBalanceNoteThem(String person) {
    return 'Dat komt bij het saldo van $person. Betalingen tussen die twee vervallen.';
  }

  @override
  String thatWasMeMovedInYou(String date) {
    return 'Je telt als ingetrokken sinds $date.';
  }

  @override
  String thatWasMeMovedInThem(String person, String date) {
    return '$person telt als ingetrokken sinds $date.';
  }

  @override
  String thatWasMeWaits(String guest) {
    return 'Een huisgenoot bevestigt het. Gebruikt $guest mitlist weer, dan vervalt het.';
  }

  @override
  String thatWasMeCompletesOn(String date, String guest) {
    return 'Het gebeurt op $date, tenzij $guest mitlist weer gebruikt.';
  }

  @override
  String thatWasMeEarlier(String name) {
    return '$name (eerder)';
  }

  @override
  String get thatWasMeNoUndo => 'Dit kan niet ongedaan worden.';

  @override
  String get thatWasMeYes => 'Ja, dat was ik';

  @override
  String thatWasMeConfirmYes(String person) {
    return 'Ja, dat was $person';
  }

  @override
  String get thatWasMeConfirmNo => 'Nee';

  @override
  String get thatWasMeAskedToast => 'Je huisgenoten worden gevraagd';

  @override
  String thatWasMePairToast(String date) {
    return 'Het gebeurt op $date';
  }

  @override
  String thatWasMeMergedToast(String person) {
    return 'Nu één account: $person';
  }

  @override
  String get thatWasMeRefusedToast => 'Er verandert niets';

  @override
  String get thatWasMeTakenBackToast => 'Ingetrokken';

  @override
  String thatWasMeSeenRecently(String guest) {
    return '$guest gebruikte mitlist in het afgelopen uur, dus het is nog in gebruik.';
  }

  @override
  String thatWasMeReturned(String guest) {
    return '$guest heeft mitlist sindsdien gebruikt, dus het is iemand anders.';
  }

  @override
  String thatWasMeRefusedRecently(String guest) {
    return 'Een huisgenoot zei onlangs nee over $guest. Over een maand kun je het opnieuw vragen.';
  }

  @override
  String activityClaimedMember(String person, String when) {
    return '‘Dat was ik’: $person · $when';
  }

  @override
  String activityMergedMember(String person, String when) {
    return 'Dezelfde persoon als $person · $when';
  }

  @override
  String get accountGuestSaveRow => 'Je account bewaren';

  @override
  String get accountSwitchHousehold => 'Ander huishouden kiezen';

  @override
  String get accountNotificationsRow => 'Meldingen';

  @override
  String get accountConnectionsRow => 'Koppelingen';

  @override
  String get accountAccountSection => 'Account';

  @override
  String get accountYourDataRow => 'Je gegevens';

  @override
  String get accountYourDataRowValue =>
      'Exporteren, privacy, account verwijderen';

  @override
  String get accountYourDataTitle => 'Je gegevens';

  @override
  String get accountAboutSupportRow => 'Over mitlist en hulp';

  @override
  String householdChoreZonesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count zones',
      one: '1 zone',
      zero: 'Nog geen',
    );
    return '$_temp0';
  }

  @override
  String householdSectionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count afdelingen',
      one: '1 afdeling',
      zero: 'Nog geen',
    );
    return '$_temp0';
  }

  @override
  String momentListFinished(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Alle $count klaar.',
      two: 'Allebei klaar.',
      one: 'Dat was de laatste.',
    );
    return '$_temp0';
  }

  @override
  String momentListFinishedWith(num count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Alle $count klaar, samen met $name.',
      two: 'Allebei klaar, samen met $name.',
      one: 'Klaar, samen met $name.',
    );
    return '$_temp0';
  }

  @override
  String momentListFinishedTogether(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Alle $count klaar, met z\'n allen.',
      two: 'Allebei klaar, met z\'n allen.',
      one: 'Klaar, met z\'n allen.',
    );
    return '$_temp0';
  }

  @override
  String momentTripFinished(num count, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dingen',
      one: 'Eén ding',
    );
    return 'De boodschappen zijn gedaan. $_temp0, $total.';
  }

  @override
  String momentTripFinishedNoTotal(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dingen.',
      one: 'Eén ding.',
    );
    return 'De boodschappen zijn gedaan. $_temp0';
  }

  @override
  String momentScanAdded(num count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dingen staan nu op $list.',
      one: 'Eén ding staat nu op $list.',
    );
    return '$_temp0';
  }

  @override
  String momentTickedBy(String item, String name) {
    return '$item, afgevinkt door $name';
  }

  @override
  String get momentDayToday => 'vandaag';

  @override
  String get momentDayTomorrow => 'morgen';

  @override
  String get momentChoresWeekDone => 'Deze week is alles gedaan.';

  @override
  String momentChoreDoneBy(String chore, String name) {
    return '$chore, gedaan door $name';
  }

  @override
  String momentBalanceEven(String name) {
    return 'Jij en $name staan quitte.';
  }

  @override
  String get momentBalanceEvenAll => 'Je staat quitte met iedereen.';

  @override
  String momentPaidYou(String name, String amount) {
    return '$name heeft je $amount betaald';
  }

  @override
  String get momentCookFirst => 'Voor het eerst hier gekookt.';

  @override
  String momentCookTimes(String nth) {
    return 'Hier voor de $nth keer gekookt.';
  }

  @override
  String momentCookedOn(String date) {
    return 'Gekookt op $date';
  }

  @override
  String momentDinnersPlanned(String day) {
    return 'Avondeten gepland tot en met $day.';
  }

  @override
  String get momentKeepsakeMonth => 'Al een maand hier.';

  @override
  String momentKeepsakeYears(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Al $count jaar hier.',
      one: 'Al een jaar hier.',
    );
    return '$_temp0';
  }

  @override
  String momentKeepsakeCooks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Hier $count keer gekookt.',
      one: 'Hier één keer gekookt.',
    );
    return '$_temp0';
  }

  @override
  String get momentKeepsakeTakeDown => 'Weghalen';

  @override
  String get momentPinned => 'Opgeprikt.';

  @override
  String momentPinnedBy(String name) {
    return '$name heeft dit opgeprikt.';
  }

  @override
  String momentMovedBy(String name) {
    return '$name heeft dit verplaatst.';
  }

  @override
  String momentLineForMeal(String day, String recipe) {
    return 'voor $day: $recipe';
  }

  @override
  String momentLineForMealToday(String recipe) {
    return 'voor vandaag: $recipe';
  }

  @override
  String momentMealAllIn(String day, String recipe) {
    return 'Alles voor $day is in huis: $recipe.';
  }

  @override
  String momentMealAllInToday(String recipe) {
    return 'Alles voor vandaag is in huis: $recipe.';
  }

  @override
  String get momentMealAllInLabel => 'Alles is in huis';

  @override
  String momentLeftoversOffer(String recipe) {
    return 'Restjes van $recipe als lunch?';
  }

  @override
  String get momentLeftoversPlan => 'Inplannen als lunch';

  @override
  String momentShopInBalance(String list, String day) {
    return '+ $list, $day';
  }

  @override
  String momentReceiptTicked(num count, String list, String amount) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'De bon heeft $count dingen op $list afgevinkt en $amount verdeeld.',
      one: 'De bon heeft één ding op $list afgevinkt en $amount verdeeld.',
    );
    return '$_temp0';
  }

  @override
  String momentReceiptTickedLists(num count, String amount) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'De bon heeft $count dingen op de lijsten afgevinkt en $amount verdeeld.',
      one: 'De bon heeft één ding op de lijsten afgevinkt en $amount verdeeld.',
    );
    return '$_temp0';
  }

  @override
  String get momentSuppliesIn => 'Benodigdheden in huis';

  @override
  String momentRippleRotaFrom(String name, String day) {
    return '$name staat vanaf $day op het rooster.';
  }

  @override
  String momentRippleRotaNow(String name) {
    return '$name staat nu ook op het rooster.';
  }

  @override
  String momentRippleTurnsPassed(String name) {
    return 'De beurten van $name gaan nu naar de rest.';
  }

  @override
  String momentRippleAwayLater(String name, String start, String end) {
    return '$name is weg van $start tot $end; de anderen nemen de beurten over.';
  }

  @override
  String momentRippleAway(String name, String date) {
    return '$name is weg tot $date; de anderen nemen de beurten over.';
  }

  @override
  String momentRippleBillsJoin(String name) {
    return 'Terugkerende rekeningen zijn vanaf de volgende ook voor $name.';
  }

  @override
  String momentRippleBillsLeave(String name) {
    return 'Terugkerende rekeningen gaan vanaf de volgende zonder $name verder.';
  }

  @override
  String get listItemTickedByReceipt => 'Afgevinkt door de bon';

  @override
  String get listItemReceiptOpen => 'Uitgave openen';

  @override
  String momentAwayHandedDay(String name, String day) {
    return '$name is weg, deze beurt is van jou tot $day.';
  }

  @override
  String momentAwayHandedDate(String name, String date) {
    return '$name is weg, deze beurt is van jou tot $date.';
  }

  @override
  String get momentAwayBack => 'Je beurten zijn weer van jou.';

  @override
  String get errorServerOlder =>
      'Deze server draait een oudere mitlist dan de app. Vraag wie hem beheert om hem bij te werken.';

  @override
  String get errorAppOlder =>
      'Deze server draait een nieuwere mitlist dan de app. Werk de app bij.';

  @override
  String get serverOlderNote =>
      'Ouder dan deze app: sommige dingen ontbreken tot hij is bijgewerkt';

  @override
  String get serverAppOlderNote => 'Nieuwer dan deze app: werk de app bij';

  @override
  String connectTitle(String host) {
    return '$host gebruiken?';
  }

  @override
  String get connectInvite => 'Je bent daar uitgenodigd voor een huishouden.';

  @override
  String connectBody(String current) {
    return 'Dit is een mitlist-server. De app gebruikt hem dan in plaats van $current.';
  }

  @override
  String get connectBodyFirst =>
      'Dit is een mitlist-server. De app gaat hem gebruiken.';

  @override
  String connectSignedIn(String current) {
    return 'Je wordt op deze telefoon uitgelogd bij $current. Wat je daar hebt, blijft daar.';
  }

  @override
  String connectGuest(String current) {
    return 'Je gebruikt $current zonder account, dus daarna kun je niet meer bij je lijsten daar.';
  }

  @override
  String connectNeedsHttps(String url) {
    return 'De telefoonapp gebruikt alleen adressen die met https:// beginnen. Open $url in de browser van je telefoon.';
  }

  @override
  String get connectButton => 'Verbinden';

  @override
  String get connectPhoneTitle => 'mitlist op je telefoon';

  @override
  String get connectPhoneScan =>
      'Haal de mitlist-app uit de App Store of Google Play. Scan dit daarna met de camera van je telefoon.';

  @override
  String get connectPhoneScanHttp =>
      'Scan dit met de camera van je telefoon om mitlist in de browser te openen. De telefoonapp heeft een adres nodig dat met https:// begint.';

  @override
  String get connectPhoneHere =>
      'Haal de mitlist-app uit de App Store of Google Play, kom dan hier terug en open hem. Hij gebruikt dan deze server.';

  @override
  String get connectStayInBrowser => 'Verder in de browser';

  @override
  String get serverScanButton => 'Code scannen';

  @override
  String get serverStatusTitle => 'Je server';

  @override
  String get serverStatusAllWell => 'Alles is in orde.';

  @override
  String serverStatusToLookAt(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dingen hebben je nodig.',
      one: 'Eén ding heeft je nodig.',
    );
    return '$_temp0';
  }

  @override
  String get serverStatusOnlyYou => 'Alleen jij ziet deze pagina.';

  @override
  String get serverStatusFailed => 'De server gaf geen antwoord.';

  @override
  String get serverBackupNow => 'Nu een back-up maken';

  @override
  String get serverBackupStarted => 'Back-up gestart.';

  @override
  String get serverBackupRefused =>
      'De back-up kon niet starten. ./mitlist backup op de server zegt waarom.';

  @override
  String get serverCheckAddress => 'Adres';

  @override
  String serverAddressOk(String url) {
    return 'mitlist staat op $url.';
  }

  @override
  String serverAddressUnreachable(String url) {
    return 'De server kan $url zelf niet openen. Lukt het op een telefoon zonder wifi, dan is alles goed. Controleer anders MITLIST_URL.';
  }

  @override
  String serverAddressOther(String url) {
    return 'Iets anders antwoordt op $url. Controleer MITLIST_URL en waar het adres heen wijst.';
  }

  @override
  String get serverCheckHttps => 'HTTPS';

  @override
  String get serverHttpsNone =>
      'Uit. De telefoonapp, de camera en meldingen hebben het nodig. Tailscale is het snelst.';

  @override
  String get serverHttpsBad =>
      'Het certificaat is niet geldig. Kijk bij de proxy of tunnel die het maakt.';

  @override
  String serverHttpsSoon(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other:
          'Het certificaat verloopt over $days dagen en is niet vernieuwd. Kijk naar wat het maakt.',
      one:
          'Het certificaat verloopt morgen en is niet vernieuwd. Kijk naar wat het maakt.',
    );
    return '$_temp0';
  }

  @override
  String get serverCheckLive => 'Live bijwerken';

  @override
  String get serverLiveOk => 'Wijzigingen staan meteen op andere telefoons.';

  @override
  String get serverLiveBuffered =>
      'De proxy ervoor houdt wijzigingen tegen. Zet het bufferen van antwoorden daar uit.';

  @override
  String get serverCheckDatabase => 'Database';

  @override
  String serverDatabaseOk(String size) {
    return 'Werkt, $size.';
  }

  @override
  String get serverDatabaseDown =>
      'Werkt niet. Draai ./mitlist doctor op de server.';

  @override
  String get serverCheckStorage => 'Foto’s en schijf';

  @override
  String serverStorageOk(String size) {
    return '$size vrij.';
  }

  @override
  String serverStorageLow(String size) {
    return 'Nog maar $size vrij. Maak ruimte op de server.';
  }

  @override
  String get serverStorageS3 => 'In je S3-opslag.';

  @override
  String get serverStorageOff =>
      'Foto’s kunnen niet worden bewaard. Draai ./mitlist doctor op de server.';

  @override
  String get serverCheckBackup => 'Back-ups';

  @override
  String serverBackupOk(String when, String size) {
    return 'Laatste $when, $size. Kopieer de map backups af en toe naar een ander apparaat.';
  }

  @override
  String get serverBackupRunning => 'Wordt nu gemaakt.';

  @override
  String get serverBackupNone => 'Nog geen. De eerste wordt vannacht gemaakt.';

  @override
  String serverBackupOld(String when) {
    return 'De laatste is van $when. Maak er nu een om te zien wat er mis is.';
  }

  @override
  String get serverBackupFailed =>
      'De laatste is mislukt. ./mitlist backup op de server zegt waarom.';

  @override
  String get serverBackupOff => 'Uit. Als de schijf stukgaat, is alles weg.';

  @override
  String get serverCheckVersion => 'Versie';

  @override
  String serverVersionCurrent(String version) {
    return '$version, de nieuwste.';
  }

  @override
  String serverVersionNewer(String version, String latest) {
    return '$version. $latest is er: draai ./mitlist update op de server.';
  }

  @override
  String get serverCheckClock => 'Klok';

  @override
  String serverClockWrong(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other:
          '$minutes minuten verschil, dus inloggen en herinneringen gaan mis. Zet automatische tijd aan op de server.',
      one:
          'Een minuut verschil, dus inloggen en herinneringen gaan mis. Zet automatische tijd aan op de server.',
    );
    return '$_temp0';
  }

  @override
  String get serverCheckMail => 'E-mail';

  @override
  String get serverMailOff =>
      'Uit. Een vergeten wachtwoord kan alleen op de server worden hersteld.';

  @override
  String get serverMailFailed =>
      'De mailserver weigert. Controleer de SMTP-regels in .env.';

  @override
  String get serverCheckPhonePush => 'Meldingen op de telefoon';

  @override
  String get serverPhonePushOff =>
      'Uit. PUSH_RELAY_URL in .env zet ze aan, de handleiding zegt hoe.';

  @override
  String get serverPhonePushDown =>
      'De doorgever antwoordt nu niet. Je hoeft niets te doen, tenzij het zo blijft.';

  @override
  String get serverCheckWebPush => 'Meldingen in de browser';

  @override
  String get serverNeedsHttps => 'Uit tot er HTTPS is.';

  @override
  String serverMailDown(String when, String why) {
    return 'Sinds $when is er geen e-mail verstuurd. $why';
  }

  @override
  String serverPushDown(String when, String why) {
    return 'Sinds $when gaan er geen meldingen uit. $why';
  }

  @override
  String serverStorageDown(String when, String why) {
    return 'Sinds $when worden foto\'s niet bewaard. $why';
  }

  @override
  String get serverCheckSignin => 'Google en Apple';

  @override
  String serverSigninDown(String provider, String when, String why) {
    return 'Sinds $when kan niemand inloggen met $provider. $why';
  }

  @override
  String get serverCheckPeople => 'Binnenkomen';

  @override
  String serverPeopleGuests(String when) {
    return 'Sinds $when komt bijna niemand als gast binnen. Probeer het op een telefoon.';
  }

  @override
  String serverPeopleSignin(String when) {
    return 'Sinds $when lukt inloggen bijna niemand. Probeer het zelf.';
  }

  @override
  String serverPeopleCodes(String when) {
    return 'Sinds $when komt bijna niemand verder met een code per e-mail. Kijk of e-mail aankomt, ook in de spam.';
  }

  @override
  String serverPeoplePhotos(String when) {
    return 'Sinds $when komt bijna geen foto aan. Probeer er een toe te voegen.';
  }

  @override
  String serverPeoplePushes(String when) {
    return 'Sinds $when bereikt bijna geen melding een telefoon. Draai ./mitlist doctor op de server.';
  }

  @override
  String get serverCheckJobs => 'Wat hij zelf doet';

  @override
  String serverJobFailing(String job, String when) {
    return '$job werkt niet sinds $when. In het log van de server staat waarom.';
  }

  @override
  String get serverCheckHelpers => 'Andere diensten';

  @override
  String serverHelperGuestCheck(String when, String why) {
    return 'Nieuwe gasten kunnen sinds $when niet worden gecontroleerd, dus er komt niemand binnen. $why';
  }

  @override
  String serverHelperRecipes(String when, String why) {
    return 'Sommige receptlinks zijn sinds $when niet te lezen. $why';
  }

  @override
  String serverHelperRates(String when, String why) {
    return 'Sinds $when geen wisselkoersen. $why';
  }

  @override
  String serverHelperReports(String when, String why) {
    return 'Foutrapporten komen sinds $when niet aan. $why';
  }

  @override
  String serverHelperWidgets(String when, String why) {
    return 'iPhone-widgets worden sinds $when niet ververst. $why';
  }

  @override
  String get serverWhyKey =>
      'De sleutel of het wachtwoord wordt niet geaccepteerd: zet een nieuwe in .env.';

  @override
  String get serverWhyAccount =>
      'Het account daar is gepauzeerd of mag dit niet: kijk het na.';

  @override
  String get serverWhyLimit => 'De limiet is op, of de schijf is vol.';

  @override
  String get serverWhySilent =>
      'Hij antwoordt niet. Je hoeft niets te doen, tenzij het zo blijft.';

  @override
  String get serverWhyDoctor => 'Draai ./mitlist doctor op de server.';

  @override
  String get serverCheckSignup => 'Nieuwe accounts';

  @override
  String get serverSignupOpen =>
      'Iedereen die het adres kan openen, kan er een maken.';

  @override
  String get serverSignupInvite => 'Alleen voor wie is uitgenodigd.';

  @override
  String get serverSignupClosed => 'Niemand nieuw kan er een maken.';

  @override
  String get serverCheckOn => 'Aan.';

  @override
  String get serverCheckOff => 'Uit.';

  @override
  String get serverCheckUnknown => 'Kon nu niet worden gecontroleerd.';

  @override
  String get outboxOpThankForChore => 'Bedanken';

  @override
  String get choreNoteEmpty => 'Wat moet er thuis gebeuren?';

  @override
  String choreNoteMine(String chores) {
    return 'Vandaag voor jou: $chores.';
  }

  @override
  String choreNoteStill(String chores) {
    return 'Je hebt nog: $chores.';
  }

  @override
  String choreNoteJust(String chores) {
    return 'Alleen nog: $chores.';
  }

  @override
  String get choreNoteFinished => 'Jij bent klaar voor vandaag.';

  @override
  String get choreNoteNothing => 'Vandaag niks voor jou.';

  @override
  String get choreNoteCalm => 'Vandaag is er niks te doen.';

  @override
  String choreNoteHas(String name, String chores) {
    return 'Voor $name: $chores.';
  }

  @override
  String choreNoteOn(String name, String chores) {
    return '$name is nu bezig met: $chores.';
  }

  @override
  String choreNoteDid(String name, String chores) {
    return 'Gedaan door $name: $chores.';
  }

  @override
  String choreNoteFree(String name) {
    return '$name heeft vandaag niks.';
  }

  @override
  String choreNoteAnyone(String chores) {
    return 'Voor wie wil: $chores.';
  }

  @override
  String choreNoteAwayDay(int count, String name, String day, String chores) {
    return '$name is weg tot $day. Jij neemt over: $chores.';
  }

  @override
  String choreNoteAwayDate(int count, String name, String date, String chores) {
    return '$name is weg tot $date. Jij neemt over: $chores.';
  }

  @override
  String choreNoteOthers(int open, int done) {
    return 'De anderen: $open te doen, $done gedaan.';
  }

  @override
  String choreNoteOthersOpen(int open) {
    return 'De anderen: $open te doen.';
  }

  @override
  String get choreNoteOthersDone => 'De anderen zijn klaar.';

  @override
  String get choreNoteOthersFree => 'De anderen hebben vandaag niks.';

  @override
  String choreNoteThanks(String name, String chores) {
    return '$name bedankt je: $chores';
  }

  @override
  String choreNoteAnd(String first, String last, String sound) {
    return '$first en $last';
  }

  @override
  String choreNoteMore(int count) {
    return 'nog $count';
  }

  @override
  String get choreNoteHint =>
      'Tik om af te strepen. Sleep om door te geven. Houd vast voor meer.';

  @override
  String get choreNoteHintAlone => 'Tik om af te strepen. Houd vast voor meer.';

  @override
  String get choreThanks => 'Bedankt';

  @override
  String choreThanksFor(String name, String chore) {
    return '$name bedanken voor: $chore';
  }

  @override
  String choreNoteParts(int done, int total) {
    return '$done van $total subtaken gedaan';
  }

  @override
  String choreNoteGive(String name) {
    return 'Aan $name geven';
  }

  @override
  String get choreNoteOpen => 'Meer';

  @override
  String get chorePiled => 'Het heeft zich wat opgestapeld.';

  @override
  String choreDidFor(String name, String other) {
    return '$name, voor $other';
  }

  @override
  String choreDidForYou(String name) {
    return '$name, voor jou';
  }

  @override
  String choreYouDidFor(String other) {
    return 'Jij, voor $other';
  }

  @override
  String choreThanksFrom(String names) {
    return 'Bedankt door $names';
  }

  @override
  String get choreLatelyEmpty => 'Nog niets.';

  @override
  String get choreWhyRoundYou => 'Om de beurt, en nu ben jij.';

  @override
  String get choreComingEmpty => 'Verder staat er niks gepland.';

  @override
  String get choreWhoAlwaysYou => 'Altijd jij';

  @override
  String chorePutOutOn(String day) {
    return 'Buiten zetten op $day';
  }

  @override
  String get choreSuppliesLead => 'Benodigdheden:';

  @override
  String get choreAddSupply => 'Iets toevoegen dat nodig is';
}
