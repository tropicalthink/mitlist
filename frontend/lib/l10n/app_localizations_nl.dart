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
  String get commonEdit => 'Bewerken';

  @override
  String get commonSearch => 'Zoeken';

  @override
  String get commonRemove => 'Verwijderen';

  @override
  String get commonDismiss => 'Negeren';

  @override
  String get commonClear => 'Wissen';

  @override
  String get commonNext => 'Volgende';

  @override
  String get commonSkip => 'Overslaan';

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
  String get commonSettings => 'Instellingen';

  @override
  String get commonName => 'Naam';

  @override
  String get commonDescription => 'Beschrijving';

  @override
  String get commonNotes => 'Notities';

  @override
  String get commonAmount => 'Bedrag';

  @override
  String get commonPreview => 'Voorbeeld';

  @override
  String get commonShare => 'Delen';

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
      'Maak of word lid van een huishouden voordat je items toevoegt.';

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
      one: '1 item',
    );
    return '$_temp0';
  }

  @override
  String get commonLoadingMembers => 'Leden laden...';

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
  String get homeAssistantCreated => 'Home Assistant-verbinding gemaakt';

  @override
  String get homeAssistantRevokedSuccess =>
      'Home Assistant-verbinding ingetrokken';

  @override
  String get homeAssistantLoadFailed =>
      'Kan de Home Assistant-verbindingen niet laden.';

  @override
  String get homeAssistantSaveFailed =>
      'Kan de verbinding niet maken. Probeer het opnieuw.';

  @override
  String get homeAssistantReadOnly => 'Alleen lezen';

  @override
  String get homeAssistantReadWrite => 'Lezen en schrijven';

  @override
  String get welcomeTagline => 'Jullie huishouden, overzichtelijk.';

  @override
  String get welcomeCardTitle => 'Lijsten, klusjes, geld.\nAlles op één plek.';

  @override
  String get welcomeCardBody =>
      'Gemaakt voor huisgenoten die minder gedoe en meer duidelijkheid willen.';

  @override
  String get welcomeCreateHousehold => 'Gratis huishouden aanmaken';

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
      'Word lid van het huishouden om lijsten, taken en kosten te delen.';

  @override
  String get welcomeGuestFootnote =>
      'Geen registratie nodig. Maak later een account aan om je gegevens te bewaren.';

  @override
  String get hubAppBarTitle => 'Home';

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
  String get hubWelcomeHeadline => 'Welkom bij mitlist';

  @override
  String get hubWelcomeDescription =>
      'Maak of word lid van een huishouden om lijsten, klusjes en uitgaven te delen.';

  @override
  String get hubCreateAHousehold => 'Maak een huishouden';

  @override
  String get hubJoinWithInviteCode => 'Lid worden met uitnodigingscode';

  @override
  String get hubQuickAdd => 'Snel toevoegen';

  @override
  String get hubLoadError =>
      'Kon je huishoudens niet laden. Controleer je verbinding en probeer het opnieuw.';

  @override
  String get hubCalendarTooltip => 'Kalender';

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
  String get choreAddChore => 'Klus toevoegen';

  @override
  String get choreAddHouseholds => 'Huishoudens';

  @override
  String get choreRetry => 'Opnieuw';

  @override
  String get choreNoHouseholdTitle => 'Nog geen huishouden';

  @override
  String get choreNoHouseholdDesc =>
      'Maak of word lid van een huishouden voordat je klusjes toevoegt.';

  @override
  String get choreGoToHouseholds => 'Ga naar huishoudens';

  @override
  String get choreNoChoresTitle => 'Nog geen klusjes';

  @override
  String get choreNoChoresDesc =>
      'Houd terugkerende huishoudelijke taken bij. Wijs ze toe aan iedereen in je groep.';

  @override
  String get choreAddAChore => 'Voeg een klus toe';

  @override
  String get choreSectionOverdue => 'Achterstallig';

  @override
  String get choreSectionToday => 'Vandaag';

  @override
  String get choreSectionThisWeek => 'Deze week';

  @override
  String get choreSectionLater => 'Later';

  @override
  String get choreNothingOnYou => 'Niets voor jou nu';

  @override
  String choreDoneSnackbar(String choreTitle) {
    return '$choreTitle gedaan';
  }

  @override
  String get choreDoneRecently => 'Onlangs gedaan';

  @override
  String get choreLedgerYou => 'Jij';

  @override
  String get choreLedgerSomeone => 'Iemand';

  @override
  String choreLedgerDoneBy(String who, String when) {
    return '$who · $when';
  }

  @override
  String get choreLedgerJustNow => 'zojuist';

  @override
  String choreLedgerHoursAgo(int count) {
    return '$count u geleden';
  }

  @override
  String get choreLedgerYesterday => 'gisteren';

  @override
  String choreBackOnDate(String date) {
    return 'terug op $date';
  }

  @override
  String get choreUpForGrabs => 'Voor het oprapen';

  @override
  String choreDoneBackSnackbar(String choreTitle, String date) {
    return '$choreTitle gedaan — terug op $date';
  }

  @override
  String choreDoneNextSnackbar(String choreTitle, String name, String date) {
    return '$choreTitle gedaan. Volgende: $name, $date';
  }

  @override
  String choreSkippedSnackbar(String choreTitle) {
    return '$choreTitle overgeslagen';
  }

  @override
  String choreSkippedNextSnackbar(String choreTitle, String name) {
    return '$choreTitle overgeslagen. Volgende: $name';
  }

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
  String get choreWhoNoOne => 'Niemand';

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
  String get choreDetailRhythm => 'Herhaalt';

  @override
  String choreLoadSummary(num count, int days) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count klusjes gedaan',
      one: '1 klusje gedaan',
    );
    return '$_temp0 in de afgelopen $days dagen';
  }

  @override
  String get choreFailedComplete =>
      'Klus kon niet worden afgerond. Probeer het opnieuw.';

  @override
  String get choreFailedUndo =>
      'Klus kon niet ongedaan worden gemaakt. Probeer het opnieuw.';

  @override
  String get choreFailedSkip =>
      'Klus kon niet worden overgeslagen. Probeer het opnieuw.';

  @override
  String get choreFailedUpdateSubtask =>
      'Subtaak kon niet worden bijgewerkt. Probeer het opnieuw.';

  @override
  String get choreFailedAddSubtask =>
      'Subtaak kon niet worden toegevoegd. Probeer het opnieuw.';

  @override
  String get choreCreateListFirst => 'Maak eerst een boodschappenlijst.';

  @override
  String get choreAddSuppliesToList => 'Benodigdheden aan lijst toevoegen';

  @override
  String get choreSuppliesAdded => 'Benodigdheden aan lijst toegevoegd';

  @override
  String get choreFailedAddSupplies =>
      'Benodigdheden toevoegen mislukt. Probeer het opnieuw.';

  @override
  String get choreFailedReschedule =>
      'Klus opnieuw inplannen mislukt. Probeer het opnieuw.';

  @override
  String get choreDeleteTitle => 'Klus verwijderen';

  @override
  String get choreDeleteBody =>
      'Dit verwijdert deze klus en zijn geschiedenis permanent. Dit kan niet ongedaan worden gemaakt.';

  @override
  String get choreStatusDone => 'Klaar';

  @override
  String get choreStatusOverdue => 'Achterstallig';

  @override
  String get choreStatusDueToday => 'Vandaag te doen';

  @override
  String get choreStatusDueSoon => 'Binnenkort te doen';

  @override
  String get choreStatusScheduled => 'Ingepland';

  @override
  String get choreStatusPending => 'In afwachting';

  @override
  String get choreYourTurn => 'Jouw beurt';

  @override
  String choreSomeonesTurn(String name) {
    return '$name is aan de beurt';
  }

  @override
  String get choreRefreshFailed =>
      'Vernieuwen mislukt. Opgeslagen taken worden getoond.';

  @override
  String choreDoneLast30Days(num count) {
    return '$count gedaan, afgelopen 30 dagen';
  }

  @override
  String get choreYoureClear => 'Nu niets te doen';

  @override
  String choreHeroDescSingular(num count) {
    return '$count klus heeft je nu nodig.';
  }

  @override
  String choreHeroDescPlural(num count) {
    return '$count klusjes hebben je nu nodig.';
  }

  @override
  String choreMeLabel(num count) {
    return 'Ik ($count)';
  }

  @override
  String choreEveryoneLabel(num count) {
    return 'Iedereen ($count)';
  }

  @override
  String get choreHowItSplits => 'Hoe het verdeelt';

  @override
  String get choreHouseAllClear => 'Niets achterstallig in huis';

  @override
  String choreHouseOverdue(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count taken achterstallig in huis',
      one: '1 taak achterstallig in huis',
    );
    return '$_temp0';
  }

  @override
  String choreNextInRotation(String name) {
    return 'daarna $name';
  }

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
  String choreEveryInterval(num interval, String unit) {
    return 'Elke $interval $unit';
  }

  @override
  String get choreDoneToday => 'Vandaag gedaan';

  @override
  String get choreDoneYesterday => 'Gisteren gedaan';

  @override
  String choreDoneDaysAgo(num days) {
    return '${days}d geleden gedaan';
  }

  @override
  String get choreSkipped => 'Overgeslagen';

  @override
  String choreMarkNotDone(String title) {
    return 'Markeer $title als niet gedaan';
  }

  @override
  String choreMarkDone(String title) {
    return 'Markeer $title als gedaan';
  }

  @override
  String get choreAllCaughtUp => 'Je bent helemaal bij';

  @override
  String choreCarryingShare(num my, num total) {
    return '$my van de $total open taken zijn van jou';
  }

  @override
  String get choreNothingShare => 'Niets voor jou nu';

  @override
  String get choreCreationTitle => 'Klus toevoegen';

  @override
  String get choreEditTitle => 'Klus bewerken';

  @override
  String get choreEditSaved => 'Klus bijgewerkt';

  @override
  String get choreCreationNameHint => 'Klusnaam';

  @override
  String get choreCreationYourRoutines => 'Jouw routines';

  @override
  String get choreCreationStartFromRoutine => 'Begin vanuit een routine';

  @override
  String get choreCreationSuggestions => 'Suggesties';

  @override
  String get choreCreationZoneLabel => 'Zone';

  @override
  String get choreCreationZoneNone => 'Geen zone';

  @override
  String get choreCreationZoneManageHint =>
      'Houd een zone ingedrukt om hem te verwijderen';

  @override
  String get choreCreationRemoveZoneTitle => 'Zone verwijderen?';

  @override
  String choreCreationRemoveZoneBody(String zone) {
    return '$zone wordt niet meer aangeboden bij het toevoegen van een taak. Taken die hem al gebruiken behouden hem.';
  }

  @override
  String get choreCreationZoneKitchen => 'Keuken';

  @override
  String get choreCreationZoneBathroom => 'Badkamer';

  @override
  String get choreCreationZoneLivingRoom => 'Woonkamer';

  @override
  String get choreCreationZoneBedroom => 'Slaapkamer';

  @override
  String get choreCreationZoneOutdoor => 'Buiten';

  @override
  String get choreCreationZoneShared => 'Gedeeld';

  @override
  String get choreCreationRepeatsLabel => 'Herhaalt';

  @override
  String get choreCreationRecurrenceNone => 'Geen';

  @override
  String get choreCreationRecurrenceHourly => 'Elk uur';

  @override
  String get choreCreationRecurrenceDaily => 'Dagelijks';

  @override
  String get choreCreationRecurrenceWeekly => 'Wekelijks';

  @override
  String get choreCreationRecurrenceMonthly => 'Maandelijks';

  @override
  String get choreCreationRecurrenceYearly => 'Jaarlijks';

  @override
  String get choreCreationRecurrenceAdaptive => 'Adaptief';

  @override
  String get choreCreationHintNone =>
      'Een eenmalige klus. Komt niet vanzelf terug.';

  @override
  String get choreCreationHintHourly =>
      'Komt terug elke ingestelde aantal uren.';

  @override
  String get choreCreationHintDaily =>
      'Komt terug elke ingestelde aantal dagen.';

  @override
  String get choreCreationHintWeekly =>
      'Komt elke week terug op de dagen die je kiest.';

  @override
  String get choreCreationHintMonthly =>
      'Komt maandelijks terug op dezelfde datum.';

  @override
  String get choreCreationHintYearly =>
      'Komt jaarlijks terug op dezelfde datum.';

  @override
  String get choreCreationHintAdaptive =>
      'Komt terug op basis van wanneer het laatst is gedaan, niet de kalender.';

  @override
  String get choreCreationIntervalHint => '1';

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
  String get choreCreationAssignNoAssignee => 'Geen toegewezene';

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
  String get choreCreationAssignHintNone =>
      'Blijft niet-toegewezen. Iedereen in het huishouden kan het oppakken.';

  @override
  String get choreCreationLogWhenDone => 'Loggen wanneer gedaan, niet afvinken';

  @override
  String get choreCreationLogWhenDoneHelper =>
      'Registreert de datum zonder het als voltooid te markeren. Handig voor taken waarvan je een geschiedenis wilt.';

  @override
  String get choreCreationRollOver => 'Doorschuiven bij gemist';

  @override
  String get choreCreationRollOverHelper =>
      'Schuift door naar de volgende vervaldatum in plaats van op te stapelen als achterstallig.';

  @override
  String get choreCreationNotesHint =>
      'Notities (optioneel): stappen, herinneringen, alles wat nuttig is';

  @override
  String get choreCreationSaveAsRoutine => 'Opslaan als routine';

  @override
  String get choreCreationSaveAsRoutineSemantic =>
      'Sla deze klus op als herbruikbare routine';

  @override
  String get choreCreationScanChoreSemantic => 'Scan klus via camera';

  @override
  String get choreCreationChoreAdded => 'Klus toegevoegd';

  @override
  String choreCreationChoreAddedNextUp(String assignee) {
    return 'Klus toegevoegd · volgende: $assignee';
  }

  @override
  String get choreCreationJoinFirst =>
      'Maak of word eerst lid van een huishouden.';

  @override
  String get choreCreationEditRoutine => 'Routine bewerken';

  @override
  String choreCreationEverySingular(String unit) {
    return 'Elke $unit';
  }

  @override
  String choreCreationEveryPlural(num n, String unit) {
    return 'Elke $n $unit';
  }

  @override
  String get choreCreationUnitHourSingular => 'uur';

  @override
  String get choreCreationUnitHourPlural => 'uur';

  @override
  String get choreCreationUnitDaySingular => 'dag';

  @override
  String get choreCreationUnitDayPlural => 'dagen';

  @override
  String get choreCreationUnitWeekSingular => 'week';

  @override
  String get choreCreationUnitWeekPlural => 'weken';

  @override
  String get choreCreationUnitMonthSingular => 'maand';

  @override
  String get choreCreationUnitMonthPlural => 'maanden';

  @override
  String get choreCreationUnitYearSingular => 'jaar';

  @override
  String get choreCreationUnitYearPlural => 'jaar';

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
  String get choreDetailTitle => 'Klusdetails';

  @override
  String get choreDetailAssignee => 'Wie is aan de beurt';

  @override
  String get choreDetailNextUp => 'Daarna';

  @override
  String get choreDetailDue => 'Vervalt';

  @override
  String get choreDetailTracked => 'Bijgehouden';

  @override
  String get choreDetailLastDone => 'Laatst gedaan';

  @override
  String get choreDetailLastBy => 'Laatst door';

  @override
  String get choreDetailAverage => 'Gemiddeld';

  @override
  String get choreDetailSubtasks => 'Subtaken';

  @override
  String get choreDetailNewSubtask => 'Nieuwe subtaak';

  @override
  String get choreDetailSupplies => 'Benodigdheden';

  @override
  String get choreDetailAddSuppliesToList =>
      'Benodigdheden aan lijst toevoegen';

  @override
  String get choreDetailMarkDone => 'Markeren als gedaan';

  @override
  String get choreDetailMoveToTomorrow => 'Verplaatsen naar morgen';

  @override
  String get choreDetailUndoLast => 'Laatste beurt ongedaan maken';

  @override
  String get choreDetailSkipTitle => 'Klus overslaan';

  @override
  String get choreDetailSkipReason => 'Reden (optioneel)';

  @override
  String get choreDetailSkipReasonHint => 'bv. Deze week weg';

  @override
  String get choreDetailDeleteTitleDialog => 'Klus verwijderen';

  @override
  String get choreDetailDeleteBody =>
      'Dit verwijdert deze klus en zijn geschiedenis permanent.';

  @override
  String get choreDetailDeleteSubtask => 'Subtaak verwijderen';

  @override
  String get choreDetailSubtaskMarkNotDone =>
      'Subtaak markeren als niet gedaan';

  @override
  String get choreDetailSubtaskMarkDone => 'Subtaak markeren als gedaan';

  @override
  String get choreLoadTitle => 'Wie doet de klusjes';

  @override
  String choreLoadEmpty(num days) {
    return 'Er zijn nog geen klusjes voltooid in de afgelopen $days dagen. Zodra mensen dingen beginnen af te vinken, verschijnt de verdeling hier.';
  }

  @override
  String choreLoadCountSingular(num count) {
    return '$count klus';
  }

  @override
  String choreLoadCountPlural(num count) {
    return '$count klusjes';
  }

  @override
  String get recipeAppBarTitle => 'Keuken';

  @override
  String get recipeSearchLabel => 'Keuken doorzoeken';

  @override
  String get recipeSearchHint => 'Recept, tag, ingrediënt';

  @override
  String get recipeMealPlanTooltip => 'Maaltijdplanning';

  @override
  String get recipeSearchTooltip => 'Zoeken';

  @override
  String get recipeSortLabel => 'Recepten sorteren';

  @override
  String get recipeSortNewest => 'Nieuwste';

  @override
  String get recipeSortOldest => 'Oudste';

  @override
  String get recipeSortAZ => 'A-Z';

  @override
  String get recipeAddRecipe => 'Recept toevoegen';

  @override
  String get recipeFailedLoad => 'Je keuken is niet geladen';

  @override
  String get recipeFailedMore => 'De rest van je recepten is niet geladen';

  @override
  String get recipeBuildKitchen => 'Bouw je keuken';

  @override
  String get recipeBuildKitchenDesc =>
      'Importeer recepten, groepeer kookboeken, plan maaltijden en zet de week om in een boodschappenlijst.';

  @override
  String get recipeNoMatchTitle => 'Geen recepten komen overeen';

  @override
  String get recipeNoMatchDesc => 'Probeer een andere zoekopdracht of filter.';

  @override
  String get recipeShowAllRecipes => 'Alle recepten tonen';

  @override
  String recipeMealsPlanned(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count maaltijden gepland deze week',
      one: '1 maaltijd gepland deze week',
    );
    return '$_temp0';
  }

  @override
  String get recipePlanButton => 'Plannen';

  @override
  String recipeCountLabel(num visible, num total) {
    return '$visible van $total recepten';
  }

  @override
  String recipeCountLabelAll(num total) {
    return '$total recepten';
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
    return 'Voor $servings personen';
  }

  @override
  String recipeOpenRecipe(String title) {
    return 'Open recept $title';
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
      one: '1 ontbrekend item toegevoegd',
      zero: 'Niets ontbreekt — helemaal compleet',
    );
    return '$_temp0';
  }

  @override
  String get productsTitle => 'Producten';

  @override
  String get productsSearchHint => 'Producten zoeken';

  @override
  String get productsEmptyTitle => 'Nog geen producten';

  @override
  String get productsEmptyDesc =>
      'Bewaar producten die je vaak koopt om ze in al je lijsten te hergebruiken.';

  @override
  String get productsNoResults =>
      'Geen producten komen overeen met je zoekopdracht';

  @override
  String get productsAdd => 'Product toevoegen';

  @override
  String get productsSheetTitle => 'Nieuw product';

  @override
  String get productsFieldName => 'Naam';

  @override
  String get productsFieldUnit => 'Eenheid (optioneel)';

  @override
  String get productsFieldBarcode => 'Barcode (optioneel)';

  @override
  String get productsValidationName => 'Voer een productnaam in';

  @override
  String get productsCouldNotCreate => 'Kon product niet aanmaken';

  @override
  String get productsNoHouseholdDesc =>
      'Word lid van een huishouden of maak er een om een productcatalogus bij te houden.';

  @override
  String get shoppingLocationsTitle => 'Winkellocaties';

  @override
  String get shoppingLocationsEmptyTitle => 'Nog geen locaties';

  @override
  String get shoppingLocationsEmptyDesc =>
      'Benoem de winkels waar je boodschappen doet om je uitjes te organiseren.';

  @override
  String get shoppingLocationsAdd => 'Locatie toevoegen';

  @override
  String get shoppingLocationsSheetTitle => 'Nieuwe locatie';

  @override
  String get shoppingLocationsFieldName => 'Naam';

  @override
  String get shoppingLocationsValidationName => 'Voer een locatienaam in';

  @override
  String get shoppingLocationsCouldNotCreate => 'Kon locatie niet aanmaken';

  @override
  String get shoppingLocationsNoHouseholdDesc =>
      'Word lid van een huishouden of maak er een om winkellocaties op te slaan.';

  @override
  String get cookbooksTitle => 'Kookboeken';

  @override
  String get cookbooksButton => 'Kookboeken';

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
  String get cookbooksRenameSheetTitle => 'Kookboek hernoemen';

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
      one: '1 recept',
      zero: 'Geen recepten',
    );
    return '$_temp0';
  }

  @override
  String get cookbooksRename => 'Hernoemen';

  @override
  String get cookbooksNoHouseholdDesc =>
      'Word lid van een huishouden of maak er een om kookboeken samen te stellen.';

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
  String get cookbookAddRecipesEmpty =>
      'Al je recepten staan al in dit kookboek.';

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
      one: '1 recept toegevoegd',
    );
    return '$_temp0';
  }

  @override
  String recipeSharedPrivate(num shared, num private) {
    return '$shared gedeeld · $private privé';
  }

  @override
  String recipeCookbooksLabel(num count) {
    return ' · $count kookboeken';
  }

  @override
  String recipeRatingLabel(String rating, num count) {
    return '$rating ($count)';
  }

  @override
  String get recipeCreationTitle => 'Nieuw recept';

  @override
  String get recipeCreationStepSource => 'Bron';

  @override
  String get recipeCreationStepDetails => 'Details';

  @override
  String get recipeCreationStepContent => 'Inhoud';

  @override
  String get recipeCreationStartHeadline => 'Begin je recept';

  @override
  String get recipeCreationStartSubtitle =>
      'Importeer van een link, typ het zelf of scan een foto.';

  @override
  String get recipeCreationImportURL => 'Importeren van URL';

  @override
  String get recipeCreationImportURLDesc =>
      'Plak een receptlink en wij halen de details op';

  @override
  String get recipeCreationTypeItIn => 'Zelf typen';

  @override
  String get recipeCreationTypeItInDesc =>
      'Begin met een titel en voeg later ingrediënten toe';

  @override
  String get recipeCreationFromPhoto => 'Foto lezen';

  @override
  String get recipeCreationFromPhotoDesc =>
      'Maak een foto van een receptkaart of kookboekpagina. De tekst wordt op deze telefoon gelezen en nergens heen gestuurd';

  @override
  String get recipePhotoTitle => 'Fotografeer het recept';

  @override
  String get recipePhotoReading => 'Recept wordt gelezen…';

  @override
  String get recipePhotoNothingFound =>
      'Geen recept gevonden op de foto. Probeer het dichterbij en rechter.';

  @override
  String recipePhotoRead(int ingredients, int steps) {
    String _temp0 = intl.Intl.pluralLogic(
      ingredients,
      locale: localeName,
      other: '$ingredients ingrediënten',
      one: '1 ingrediënt',
    );
    String _temp1 = intl.Intl.pluralLogic(
      steps,
      locale: localeName,
      other: '$steps stappen',
      one: '1 stap',
    );
    return '$_temp0 en $_temp1 gelezen. Controleer ze voor het opslaan.';
  }

  @override
  String get receiptScanTitle => 'Fotografeer de kassabon';

  @override
  String get receiptScanReading => 'Kassabon wordt gelezen…';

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
      other: '$count vaste artikelen',
      one: '1 vast artikel',
    );
    return '$_temp0 als gekocht tellen, voor aanvullen en suggesties';
  }

  @override
  String receiptTickListItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
    );
    return '$_temp0 op je lijsten afvinken';
  }

  @override
  String get recipeCreationScanning => 'Scannen…';

  @override
  String get recipeCreationScanPhoto => 'Scan een foto';

  @override
  String get recipeCreationScanPhotoDesc =>
      'Maak een foto van een receptenkaart of kookboekpagina';

  @override
  String get recipeCreationURLInput => 'Recept-URL';

  @override
  String get recipeCreationURLHint => 'https://example.com/recept';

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
      'Je hebt niet-opgeslagen inhoud in dit recept.';

  @override
  String get recipeCreationKeepEditing => 'Doorgaan met bewerken';

  @override
  String get recipeCreationDiscard => 'Weggooien';

  @override
  String get recipeCreationCouldNotScan => 'Kon recept niet scannen.';

  @override
  String recipeCreationImported(String parts) {
    return '$parts';
  }

  @override
  String get recipeCreationCouldNotFetch =>
      'Kon geen details ophalen van die link.';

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
  String recipeCreationNutrition(String info) {
    return 'Voedingswaarde: $info';
  }

  @override
  String get recipeCreationNextDetails => 'Volgende: details';

  @override
  String get recipeCreationNextContent => 'Volgende: inhoud';

  @override
  String get recipeCreationTitleOverride => 'Titel overschrijven';

  @override
  String get recipeCreationNotesInput => 'Notities';

  @override
  String get recipeCreationNotesHint =>
      'Wat dit recept de moeite waard maakt om te bewaren';

  @override
  String get recipeCreationPrepLabel => 'Voorbereiding (min)';

  @override
  String get recipeCreationPrepHint => '10';

  @override
  String get recipeCreationCookLabel => 'Koken (min)';

  @override
  String get recipeCreationCookHint => '20';

  @override
  String get recipeCreationServingsLabel => 'Porties';

  @override
  String get recipeCreationServingsHint => '4';

  @override
  String get recipeCreationTagsInput => 'Tags';

  @override
  String get recipeCreationTagsHint => 'snel, vegetarisch';

  @override
  String get recipeCreationSaveForHousehold => 'Opslaan voor huishouden';

  @override
  String get recipeCreationSaveForHouseholdDesc =>
      'Iedereen in dit huishouden kan dit recept vinden en gebruiken.';

  @override
  String get recipeCreationSaveForHouseholdPrivate =>
      'Houd het voor nu privé. Je kunt het later delen.';

  @override
  String recipeCreationSharedWithGroups(String names) {
    return 'Gedeeld met $names';
  }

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
      'Houd elke stap kort genoeg om te volgen tijdens het koken.';

  @override
  String get recipeCreationAddStep => 'Stap toevoegen';

  @override
  String get recipeCreationStepHint => 'Beslag mengen';

  @override
  String get recipeCreationNutritionInput => 'Voedingswaarde';

  @override
  String get recipeCreationNutritionHint => '520 kcal, 24g eiwit, veel vezels';

  @override
  String get recipeCreationCreating => 'Aanmaken…';

  @override
  String get recipeCreationCreateRecipe => 'Recept aanmaken';

  @override
  String recipeCreationStepLabel(String type) {
    return '$type';
  }

  @override
  String recipeCreationRemoveItem(String type, num index) {
    return 'Verwijder $type $index';
  }

  @override
  String recipeCreationStepSemantics(
      num index, num total, String label, String status) {
    return 'Stap $index van $total, $label, $status';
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
  String get recipeDetailCouldNotLoad => 'Dit recept is niet geladen';

  @override
  String get recipeDetailDeleteTitle => 'Recept verwijderen';

  @override
  String get recipeDetailDeleteBody =>
      'Dit verwijdert dit recept permanent. Dit kan niet ongedaan worden gemaakt.';

  @override
  String get recipeDetailSharedLabel => 'Gedeeld';

  @override
  String get recipeDetailPrivateLabel => 'Alleen jij';

  @override
  String recipeDetailBy(String author) {
    return 'Door $author';
  }

  @override
  String get recipeDetailPrep => 'Voorbereiding';

  @override
  String get recipeDetailServings => 'Porties';

  @override
  String get recipeDetailUpdated => 'Bijgewerkt';

  @override
  String get recipeDetailNotSet => 'Niet ingesteld';

  @override
  String get recipeDetailNutrition => 'Voedingswaarde';

  @override
  String get recipeDetailEquipment => 'Uitrusting';

  @override
  String get recipeDetailIngredients => 'Ingrediënten';

  @override
  String get recipeDetailSteps => 'Stappen';

  @override
  String get recipeDetailWatchVideo => 'Bekijk video';

  @override
  String get recipeDetailWatchVideoSemantics => 'Bekijk receptvideo';

  @override
  String get recipeDetailViewOriginal => 'Bekijk origineel recept';

  @override
  String get recipeDetailViewOriginalSemantics =>
      'Bekijk origineel recept in browser';

  @override
  String get cookModeCouldNotLoad => 'Dit recept is niet geladen';

  @override
  String get cookModeClose => 'Sluiten';

  @override
  String get cookModeServings => 'Porties';

  @override
  String get cookModeDecreaseServings => 'Porties verminderen';

  @override
  String get cookModeIncreaseServings => 'Porties vermeerderen';

  @override
  String get cookModeStartCooking => 'Beginnen met koken';

  @override
  String get cookModeGathered => 'verzameld';

  @override
  String get cookModeNotGathered => 'niet verzameld';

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
  String get cookModeTimerDone => 'Timer klaar!';

  @override
  String get cookModeDoneArrow => 'Volgende stap';

  @override
  String get cookModeFinish => 'Voltooien';

  @override
  String cookModeStepLabel(num number) {
    return 'Stap $number';
  }

  @override
  String cookModeStepDone(num number) {
    return 'Stap $number gedaan. Tik om te bekijken';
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
  String get cookModeShowIngredients => 'Toon ingrediënten';

  @override
  String get cookModeIngredients => 'Ingrediënten';

  @override
  String get cookModeFinished => 'Voltooid — goed gedaan';

  @override
  String get cookModeFinishCooking => 'Koken voltooien';

  @override
  String get cookModeAdvanceStep => 'Klaar, ga naar volgende stap';

  @override
  String get expenseAppBarTitle => 'Geld';

  @override
  String get expenseScanReceiptTooltip => 'Bon scannen';

  @override
  String get expenseRecurringTooltip => 'Terugkerend';

  @override
  String get expenseAddExpense => 'Uitgave toevoegen';

  @override
  String get expenseSettleUp => 'Afrekenen';

  @override
  String get expenseYouAreOwed => 'Je krijgt';

  @override
  String get expenseYouOwe => 'Je moet';

  @override
  String get expenseAllSquare => 'Helemaal vereffend';

  @override
  String expenseSuggestedPayments(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count voorgestelde betalingen',
      one: '$count voorgestelde betaling',
    );
    return '$_temp0 om te vereffenen';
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
  String get expenseNoOneOwes => 'Niemand hoeft nu iemand te betalen';

  @override
  String get expenseTabTimeline => 'Tijdlijn';

  @override
  String get expenseTabSettlements => 'Vereffeningen';

  @override
  String get expenseToday => 'Vandaag';

  @override
  String get expenseYesterday => 'Gisteren';

  @override
  String get expenseNoExpensesTitle => 'Nog geen uitgaven';

  @override
  String get expenseNoExpensesDesc =>
      'Houd gedeelde kosten bij met je huishouden.';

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
      'Dit verwijdert deze uitgave en alle bijbehorende bonnen permanent. Dit kan niet ongedaan worden gemaakt.';

  @override
  String get expenseSettlementRecorded =>
      'Vereffening vastgelegd – wacht op bevestiging';

  @override
  String get expenseSettlementFailed => 'Kon vereffening niet vastleggen.';

  @override
  String get expenseSettlementNeedsYou => 'Wacht op jouw bevestiging';

  @override
  String get expenseSettlementWaiting => 'Wacht op bevestiging';

  @override
  String get expenseSettlementHistory => 'Recente vereffeningen';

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
      'Vereffening kon niet worden bijgewerkt.';

  @override
  String get expenseSettlementCancelFailed =>
      'Vereffening kon niet worden ingetrokken.';

  @override
  String get expenseSuggestedPaymentsTitle => 'Voorgestelde betalingen';

  @override
  String get expenseSuggestedPaymentsDesc =>
      'Zo min mogelijk betalingen om alles te vereffenen. Leg er een vast zodra hij betaald is.';

  @override
  String get expenseAllSettled => 'Alles vereffend!';

  @override
  String get expenseNoOneOwesRight =>
      'Niemand is iemand iets verschuldigd op dit moment.';

  @override
  String get expenseSameAccount => 'Zelfde account';

  @override
  String get expenseFrom => 'Van';

  @override
  String get expenseTo => 'Aan';

  @override
  String get expenseRecordHelper =>
      'Leg deze vereffening vast nadat de betaling is gedaan.';

  @override
  String get expenseRecording => 'Vastleggen...';

  @override
  String get expenseRecordSettlement => 'Vereffening vastleggen';

  @override
  String get expenseBalances => 'Saldi';

  @override
  String expenseBalancesOpen(num count) {
    return '$count openstaand';
  }

  @override
  String get expenseExpandBalances => 'Saldi uitklappen';

  @override
  String get expenseCollapseBalances => 'Saldi inklappen';

  @override
  String get expenseNoBalances =>
      'Nog geen saldi. Voeg een uitgave met splitsingen toe om het grootboek te starten.';

  @override
  String get expenseIsOwed => 'krijgt';

  @override
  String get expenseOwes => 'is verschuldigd';

  @override
  String get expenseSettled => 'vereffend';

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
      'Huur, abonnementen, internet: voeg ze één keer toe en ze verschijnen op de tijdlijn als ze verschuldigd zijn.';

  @override
  String get recurringAddExpense => 'Uitgave toevoegen';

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
      'Dit stopt het aanmaken van toekomstige uitgaven.';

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
  String get recurringSheetTitle => 'Terugkerende uitgave toevoegen';

  @override
  String get recurringSheetDescription => 'Beschrijving';

  @override
  String get recurringSheetAmount => 'Bedrag';

  @override
  String get recurringSheetFrequency => 'Frequentie';

  @override
  String get recurringSheetPayer => 'Betaler';

  @override
  String get recurringValidationDesc => 'Voer een beschrijving in.';

  @override
  String get recurringValidationAmount => 'Voer een bedrag in.';

  @override
  String get recurringValidationPayer => 'Selecteer een betaler.';

  @override
  String get recurringValidationAmountPositive =>
      'Voer een geldig bedrag groter dan nul in.';

  @override
  String get recurringNoHouseholdDesc =>
      'Word lid of maak een huishouden om terugkerende uitgaven te beheren';

  @override
  String get listAppBarTitle => 'Lijsten';

  @override
  String get listShoppingTripTooltip => 'Boodschappen doen';

  @override
  String get listSearchLabel => 'Lijsten doorzoeken';

  @override
  String get listSearchHint => 'Naam, bv. boodschappen';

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
  String get listEmptyTodo => 'Geen te-doenlijsten';

  @override
  String get listEmptyCustom => 'Geen aangepaste lijsten';

  @override
  String get listEmptyAll => 'Nog geen lijsten';

  @override
  String get listEmptyShoppingDesc =>
      'Geweldig voor boodschappen, maaltijdvoorbereiding, weekendboodschappen.';

  @override
  String get listEmptyTodoDesc =>
      'Taken, klusjes, alles met een selectievakje.';

  @override
  String get listEmptyCustomDesc => 'Vrije vorm — jouw lijst, jouw regels.';

  @override
  String get listEmptyAllDesc =>
      'Eén plek voor boodschappen en to-do\'s, waar iedereen in huis aan kan toevoegen en afvinken.';

  @override
  String get listCreateShopping => 'Maak een boodschappenlijst';

  @override
  String get listCreateTodo => 'Maak een te-doenlijst';

  @override
  String get listCreateCustom => 'Maak een aangepaste lijst';

  @override
  String get listCreateFirst => 'Maak je eerste lijst';

  @override
  String listNoMatch(String query) {
    return 'Geen lijsten komen overeen met \"$query\"';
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
      'Dit verwijdert deze lijst en al zijn items permanent.';

  @override
  String get listCouldNotDelete => 'Kon lijst niet verwijderen.';

  @override
  String listAddItemTo(String name) {
    return 'Item toevoegen aan $name';
  }

  @override
  String get listItemName => 'Itemnaam';

  @override
  String get listCouldNotAddItem => 'Kon item niet toevoegen.';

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
  String get listDetailCloseSearch => 'Zoeken sluiten';

  @override
  String get listDetailSearchTooltip => 'Zoeken';

  @override
  String get listDetailFilterLabel => 'Items filteren';

  @override
  String get listDetailFilterHint => 'Naam, bv. melk';

  @override
  String get listDetailAllCheckedOff => 'Alles afgevinkt';

  @override
  String get listDetailClearChecked => 'Afgevinkte wissen';

  @override
  String get listDetailCheckedOff => 'Afgevinkt';

  @override
  String get listDetailNoMatch => 'Geen items komen overeen met je filter';

  @override
  String get listDetailCouldNotLoad => 'Deze lijst is niet geladen';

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
      one: '1 item toegevoegd aan lijst',
    );
    return '$_temp0';
  }

  @override
  String get listDetailCouldNotStartScan =>
      'Kon scan niet starten. Probeer opnieuw.';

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
      other: 'items',
      one: 'item',
    );
    return 'Dit verwijdert alle $count $_temp0. Met de pijl Ongedaan maken zet je het terug zolang je de lijst niet verlaat.';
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
      'Dit verwijdert deze lijst en al zijn items permanent. Dit kan niet ongedaan worden gemaakt.';

  @override
  String get listDetailCouldNotDelete => 'Kon lijst niet verwijderen.';

  @override
  String get listDetailExpenseGenerated => 'Uitgave aangemaakt';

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
  String get listDetailUncheckAll => 'Alles uitvinken';

  @override
  String get listDetailCostSummary => 'Kostenoverzicht';

  @override
  String get listDetailScanList => 'Lijst scannen';

  @override
  String get calendarAppBarTitle => 'Kalender';

  @override
  String get calendarViewWeek => 'Week';

  @override
  String get calendarViewMonth => 'Maand';

  @override
  String get calendarViewAgenda => 'Agenda';

  @override
  String get calendarWeekView => 'Weekweergave';

  @override
  String get calendarMonthView => 'Maandweergave';

  @override
  String get calendarAgendaView => 'Agendaweergave';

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
  String get calendarWeekdayMonday => 'maandag';

  @override
  String get calendarWeekdayTuesday => 'dinsdag';

  @override
  String get calendarWeekdayWednesday => 'woensdag';

  @override
  String get calendarWeekdayThursday => 'donderdag';

  @override
  String get calendarWeekdayFriday => 'vrijdag';

  @override
  String get calendarWeekdaySaturday => 'zaterdag';

  @override
  String get calendarWeekdaySunday => 'zondag';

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
      one: '1 afspraak',
    );
    return '$_temp0';
  }

  @override
  String get calendarDayMenuHint => 'Opent dagopties';

  @override
  String get calendarNothingPlanned => 'Niets gepland';

  @override
  String get calendarNothingAhead => 'Niets vooruit';

  @override
  String get calendarNothingAheadDesc =>
      'Aankomende klusjes, maaltijdplanningen en terugkerende uitgaven verschijnen hier.';

  @override
  String get calendarAddChore => 'Klus toevoegen';

  @override
  String get calendarAddExpense => 'Uitgave toevoegen';

  @override
  String get calendarViewInWeek => 'Bekijk in week';

  @override
  String get calendarEventMeal => 'Maaltijd';

  @override
  String get calendarEventChore => 'Klus';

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
      one: '1 portie',
    );
    return '$_temp0';
  }

  @override
  String get calendarNoHouseholdDesc =>
      'Word lid of maak een huishouden om de kalender te bekijken';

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
  String get mealPlanGenerateShoppingList => 'Boodschappenlijst genereren';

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
      one: '1 portie',
    );
    return '$_temp0';
  }

  @override
  String mealPlanShoppingListCreated(num count) {
    return 'Boodschappenlijst aangemaakt met $count items';
  }

  @override
  String get mealPlanTrackCosts => 'Kosten bijhouden';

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
    return 'Geen recepten komen overeen met \"$query\"';
  }

  @override
  String get mealPlanServingsSheet => 'Porties';

  @override
  String get mealPlanFewerServings => 'Minder porties';

  @override
  String get mealPlanMoreServings => 'Meer porties';

  @override
  String mealPlanOpenRecipe(String slot) {
    return 'Open recept voor $slot';
  }

  @override
  String mealPlanAddMealFor(String slot) {
    return 'Maaltijd toevoegen voor $slot';
  }

  @override
  String get accountAppBarTitle => 'Jij';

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
  String get accountConfirmPassword => 'Bevestig nieuw wachtwoord';

  @override
  String get accountChangePasswordButton => 'Wachtwoord wijzigen';

  @override
  String get accountTermsTitle => 'Servicevoorwaarden';

  @override
  String get accountTermsBody =>
      'mitlist wordt door tropicalthink aangeboden onder de Gebruiksvoorwaarden op mitlist.me/terms. Huishoudens met maximaal vier leden gebruiken de gehoste dienst gratis; grotere huishoudens hebben een Premium-abonnement nodig. Gebruik de dienst verantwoord en respecteer de privacy van de mensen met wie je een huishouden deelt.';

  @override
  String get accountDeleteAccount => 'Account verwijderen';

  @override
  String get accountDeleteAccountBody =>
      'Dit verwijdert je account en alle bijbehorende gegevens permanent. Dit kan niet ongedaan worden gemaakt.';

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
  String get accountDataSection => 'Gegevens';

  @override
  String get accountProductEventsTitle => 'Delen hoe je mitlist gebruikt';

  @override
  String get accountProductEventsBody =>
      'Stuurt naar de eigen server van mitlist, met je account, welke instelstappen en acties op Home je gebruikt. Nooit namen, lijsten of iets wat je schrijft.';

  @override
  String get accountAboutSection => 'Over';

  @override
  String get accountExportRow => 'Exporteren';

  @override
  String get accountExportRowValue => 'Uitgaven of agenda';

  @override
  String get accountAdvancedRow => 'Geavanceerd';

  @override
  String get accountAdvancedRowValue => 'Training van handschriftherkenning';

  @override
  String get accountHouseholdSection => 'Huishouden';

  @override
  String accountSwitchToHousehold(String name) {
    return 'Wissel naar $name';
  }

  @override
  String get accountNotificationInbox => 'Notificatie-inbox';

  @override
  String get accountNotificationPreferences => 'Notificatievoorkeuren';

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
      'Zwaarder lettertype in de hele app voor beter lezen';

  @override
  String get accountChangePasswordRow => 'Wachtwoord wijzigen';

  @override
  String get accountVersion => 'Versie';

  @override
  String get accountTermsRow => 'Servicevoorwaarden';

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
      'Sommige merknamen van levensmiddelen komen van Open Food Facts (openfoodfacts.org), gebruikt onder de Open Database License (ODbL) v1.0. De afgeleide merkenlijst wordt los van mitlists eigen gegevens gehouden.';

  @override
  String get accountGuestTitle => 'Je gebruikt een gastaccount';

  @override
  String get accountGuestDesc =>
      'Maak een volledig account om je gegevens permanent te bewaren en toegang te krijgen tot alle functies.';

  @override
  String get accountCreateFullAccount => 'Volledig account aanmaken';

  @override
  String get accountExportCSV => 'Uitgaven exporteren (CSV)';

  @override
  String get accountShareJSON => 'Uitgaven delen (JSON)';

  @override
  String get accountCopyJSON => 'Uitgaven kopiëren (JSON)';

  @override
  String get accountExportCalendar => 'Agenda exporteren (.ics)';

  @override
  String get accountJSONCopied => 'Uitgaven JSON gekopieerd naar klembord';

  @override
  String get accountCreateAccountTitle => 'Maak je account';

  @override
  String get accountFillAllFields => 'Vul alle velden in.';

  @override
  String get accountYourName => 'Je naam';

  @override
  String get accountYourNameHint => 'bv. Jan Jansen';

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
  String get accountCreatedWelcome => 'Account aangemaakt. Welkom!';

  @override
  String get notificationsAppBarTitle => 'Notificaties';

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
      'Maak of word lid van een huishouden om notificaties te ontvangen.';

  @override
  String get notificationsNoNotifications => 'Nog geen notificaties';

  @override
  String get notificationsNoNotificationsDesc =>
      'Wanneer iemand een klus toevoegt, een rekening splitst of je vermeldt, verschijnt het hier.';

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
  String notificationsUnreadCount(int count) {
    return '$count nieuw';
  }

  @override
  String get notifPrefAppBarTitle => 'Notificatievoorkeuren';

  @override
  String get notifPrefFailedLoad => 'Notificatievoorkeuren laden mislukt.';

  @override
  String get notifPrefFailedSave =>
      'Kan deze voorkeur niet opslaan. Controleer je verbinding en probeer het opnieuw.';

  @override
  String get notifPrefNoHouseholdDesc =>
      'Word lid of maak een huishouden om notificatievoorkeuren te configureren.';

  @override
  String get notifPrefNoPreferences => 'Nog geen voorkeuren';

  @override
  String get notifPrefNoPreferencesDesc =>
      'Voorkeuren worden aangemaakt wanneer je lid wordt van een huishouden. Als je net lid bent geworden, zouden ze snel moeten verschijnen.';

  @override
  String get notifPrefGroupName => 'Notificaties';

  @override
  String get notifPrefChoreDueReminders => 'Klus-herinneringen';

  @override
  String get notifPrefChoreDueRemindersDesc => 'Wanneer een klus eraan komt';

  @override
  String get notifPrefChoreDueDayOf => 'Klus op de dag zelf';

  @override
  String get notifPrefChoreDueDayOfDesc =>
      'Op de dag dat een klus moet gebeuren';

  @override
  String get notifPrefListItemAdded => 'Lijstitem toegevoegd';

  @override
  String get notifPrefListItemAddedDesc =>
      'Wanneer iemand iets aan een gedeelde lijst toevoegt';

  @override
  String get notifPrefExpenseCreated => 'Geldactiviteit';

  @override
  String get notifPrefExpenseCreatedDesc =>
      'Uitgaven, terugkerende kosten en verrekeningen';

  @override
  String get notifPrefMealPlanChanged => 'Maaltijdplanning gewijzigd';

  @override
  String get notifPrefMealPlanChangedDesc =>
      'Wanneer de maaltijdplanning wordt bijgewerkt';

  @override
  String get notifPrefWeeklyDigest => 'Wekelijkse samenvatting';

  @override
  String get notifPrefWeeklyDigestDesc =>
      'Een overzicht van huishoudactiviteit';

  @override
  String get notifPrefPinwallReminders => 'Herinneringen';

  @override
  String get notifPrefPinwallRemindersDesc =>
      'Wanneer een prikbordnotitie of lijstherinnering afgaat';

  @override
  String get notifPrefPushNotifications => 'Push-notificaties';

  @override
  String get notifPrefPushNotificationsDesc =>
      'Ontvang notificaties op dit apparaat';

  @override
  String get notifPrefEmailNotifications => 'E-mailmeldingen';

  @override
  String get notifPrefEmailNotificationsDesc =>
      'Belangrijke herinneringen per e-mail ontvangen';

  @override
  String get shoppingTripAppBarTitle => 'Boodschappentocht';

  @override
  String get shoppingTripChooseStore => 'Kies winkel';

  @override
  String get shoppingTripNoLists => 'Nog geen lijsten';

  @override
  String get shoppingTripNoListsDesc =>
      'Maak een boodschappenlijst om een tocht te starten';

  @override
  String get shoppingTripAllCaughtUp => 'Helemaal bij';

  @override
  String get shoppingTripAllCaughtUpDesc =>
      'Geen open items in je lijsten. Voeg items toe aan een lijst om ze hier te zien.';

  @override
  String get shoppingTripSortedByAisles => 'Gesorteerd op winkelpaden';

  @override
  String shoppingTripSortedByStoreAisles(String store) {
    return 'Gesorteerd op $store paden';
  }

  @override
  String get shoppingTripFinish => 'Boodschappen afronden';

  @override
  String shoppingTripBasketBar(num collected, String price) {
    return '/ $collected verzameld$price';
  }

  @override
  String shoppingTripItemsWorthDone(String amount) {
    return 'Boodschappen klaar, $amount in de mand';
  }

  @override
  String get shoppingTripAddExpense => 'Uitgave toevoegen';

  @override
  String get shoppingTripStampDone => 'Klaar';

  @override
  String shoppingTripStampItems(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
    );
    return '$_temp0';
  }

  @override
  String get shoppingTripFallbackList => 'Lijst';

  @override
  String shoppingTripMarkNotPurchased(String item) {
    return 'Markeer $item als niet gekocht';
  }

  @override
  String shoppingTripMarkPurchased(String item) {
    return 'Markeer $item als gekocht';
  }

  @override
  String get scannerAppBarTitle => 'Scanner';

  @override
  String get scannerShoppingAt => 'Winkelen bij';

  @override
  String get scannerChooseStore => 'Kies je winkel';

  @override
  String get scannerHintText =>
      'Scan een bon, lijst, recept,\nof klus-herinnering';

  @override
  String get scannerAnalyzing => 'Analyseren…';

  @override
  String get scannerScanGrocery => 'Boodschappenlijst scannen';

  @override
  String get scannerScanReceipt => 'Bon, recept of klus scannen';

  @override
  String get scannerAnalyzeThis => 'Deze afbeelding analyseren';

  @override
  String get scannerTakeOrChoose => 'Maak een foto of kies er een';

  @override
  String get scannerPickDifferent => 'Kies andere afbeelding';

  @override
  String get scannerScanSheetTitle => 'Boodschappenlijst scannen';

  @override
  String get scannerAddScanTitle => 'Scan toevoegen';

  @override
  String get scannerTakePhoto => 'Foto maken';

  @override
  String get scannerChooseFromGallery => 'Kies uit galerij';

  @override
  String get scannerTypeReceipt => 'Bon';

  @override
  String get scannerTypeShoppingList => 'Boodschappenlijst';

  @override
  String get scannerTypeRecipe => 'Recept';

  @override
  String get scannerTypeChore => 'Klus';

  @override
  String scannerDetectedType(String type) {
    return 'Gedetecteerd: $type';
  }

  @override
  String scannerItemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '$count item',
    );
    return '$_temp0';
  }

  @override
  String scannerAndMore(num count) {
    return '…en nog $count';
  }

  @override
  String scannerStepCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count stappen',
      one: '$count stap',
    );
    return '$_temp0';
  }

  @override
  String scannerTotal(String amount) {
    return 'Totaal: $amount';
  }

  @override
  String get scannerAddToLists => 'Aan lijsten toevoegen';

  @override
  String get scannerCreateExpense => 'Uitgave aanmaken';

  @override
  String get scannerCreateRecipe => 'Recept aanmaken';

  @override
  String get scannerCreateChore => 'Klus aanmaken';

  @override
  String get scannerUseThis => 'Gebruik dit';

  @override
  String get scannerScanAgain => 'Opnieuw scannen';

  @override
  String get smartCaptureBack => 'Terug';

  @override
  String get smartCaptureShowEnhanced => 'Toon verbeterd';

  @override
  String get smartCaptureOriginal => 'Origineel';

  @override
  String get smartCaptureUseAnyway => 'Toch gebruiken';

  @override
  String get smartCaptureUseScan => 'Scan gebruiken';

  @override
  String get smartCaptureRetake => 'Opnieuw';

  @override
  String get smartCaptureReady => 'Klaar';

  @override
  String get smartCaptureUsable => 'Bruikbaar';

  @override
  String get smartCaptureRetakeSuggested => 'Opnieuw aanbevolen';

  @override
  String get liveSmartCaptureNoCamera => 'Geen camera beschikbaar.';

  @override
  String get liveSmartCaptureCouldNotOpen => 'Kon de camera niet openen.';

  @override
  String get liveSmartCaptureFrameList => 'Kader de lijst';

  @override
  String get liveSmartCaptureCameraUnavailable => 'Camera niet beschikbaar';

  @override
  String get liveSmartCaptureGallery => 'Galerij';

  @override
  String get liveSmartCaptureScan => 'Scannen';

  @override
  String get liveSmartCaptureCouldNotCapture => 'Kon die foto niet vastleggen.';

  @override
  String scanReviewAddToList(String list) {
    return 'Toevoegen aan $list';
  }

  @override
  String get scanReviewReviewItems => 'Items beoordelen';

  @override
  String scanReviewAcceptAll(num count) {
    return 'Alles accepteren ($count)';
  }

  @override
  String get scanReviewStoreLabel => 'Winkel';

  @override
  String get scanReviewYouMightNeed => 'Misschien ook nodig';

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
  String get scanReviewAdding => 'Toevoegen…';

  @override
  String scanReviewRemoveItem(String item) {
    return 'Verwijder $item';
  }

  @override
  String get scanReviewRestore => 'Herstellen';

  @override
  String get scanReviewEditItem => 'Item bewerken';

  @override
  String scanReviewOCRSaw(String text) {
    return 'Op het papiertje: \"$text\"';
  }

  @override
  String get scanReviewItemName => 'Itemnaam';

  @override
  String get scanReviewQty => 'Aant.';

  @override
  String get scanReviewUnit => 'Eenheid';

  @override
  String get scanReviewDidYouMean => 'Bedoelde je?';

  @override
  String scanReviewBestGuess(String name) {
    return 'Beste gok: $name';
  }

  @override
  String get shareTargetAppBarTitle => 'Opslaan in mitlist';

  @override
  String get shareTargetSharedText => 'Gedeelde tekst';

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
      one: '1 foto toegevoegd',
    );
    return '$_temp0';
  }

  @override
  String get shareTargetPreviewPlaceholder =>
      'Plak hier nu tekst, of stuur inhoud vanuit de deel-extensie wanneer die integratie beschikbaar is.';

  @override
  String get shareTargetDestLists => 'Lijsten';

  @override
  String get shareTargetDestListsDesc =>
      'Opslaan in een boodschappen- of te-doenlijst';

  @override
  String get shareTargetDestPinwall => 'Prikbord';

  @override
  String get shareTargetDestPinwallDesc =>
      'Plaats een notitie (en optionele foto\'s) voor je huishouden';

  @override
  String get shareTargetDestRecipes => 'Recepten';

  @override
  String get shareTargetDestRecipesDesc => 'Toevoegen aan opgeslagen recepten';

  @override
  String get shareTargetSelectHousehold => 'Selecteer huishouden';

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
      'Maak of word eerst lid van een huishouden.';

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
  String get expenseCategoryUtilities => 'Nutsvoorzieningen';

  @override
  String get expenseCategoryHousehold => 'Huishouden';

  @override
  String get expenseCategoryEntertainment => 'Entertainment';

  @override
  String get expenseCategoryHealth => 'Gezondheid';

  @override
  String get expenseCategoryOther => 'Overig';

  @override
  String get expenseCreationNotesHint => 'Notities (optioneel)';

  @override
  String get expenseCreationDateLabel => 'Uitgavedatum. Tik om te wijzigen.';

  @override
  String expenseCreationStartsOn(String date) {
    return 'Vanaf $date';
  }

  @override
  String get expenseCreationNextDueLabel => 'Eerste keer. Tik om te wijzigen.';

  @override
  String get expenseCreationEditRepeatSemantic =>
      'Herhaling. Tik om te wijzigen.';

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
  String get expenseCreationReceiptButton => 'Bon';

  @override
  String get expenseCreationScanning => 'Scannen…';

  @override
  String get expenseCreationScanButton => 'Scannen';

  @override
  String get expenseCreationReceiptAttached =>
      'Bon bijgevoegd. Tik om opnieuw te scannen.';

  @override
  String get expenseCreationScanReceiptSemantics => 'Scan bon via camera';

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
      'Voer het exacte bedrag in dat elke persoon verschuldigd is.';

  @override
  String get expenseCreationSplitHintPercent =>
      'Voer ieders aandeel in; moet optellen tot 100%.';

  @override
  String get expenseCreationSplitHintShares =>
      'Verdeel op basis van aandelen, bv. 2 aandelen betaalt dubbel.';

  @override
  String get expenseCreationSplitHintEqual =>
      'Verdeel het totaal gelijkmatig over geselecteerde leden.';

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
      'Koers automatisch ingevuld — je kunt het bewerken.';

  @override
  String get expenseCreationReceiptUploadFailed =>
      'Uitgave opgeslagen, maar bon-upload mislukt.';

  @override
  String get expenseCreationExpenseAdded => 'Uitgave toegevoegd';

  @override
  String expenseCreationSummaryPaidBySplit(String payer, String how) {
    return 'Betaald door $payer · $how gedeeld';
  }

  @override
  String get expenseCreationSummaryYou => 'jou';

  @override
  String get expenseCreationSplitHowEqual => 'gelijk';

  @override
  String get expenseCreationSplitHowExact => 'op exacte bedragen';

  @override
  String get expenseCreationSplitHowShares => 'op aandelen';

  @override
  String get expenseCreationSplitHowPercent => 'op percentages';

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
  String get pinwallCloseBoard => 'Bord sluiten';

  @override
  String get pinwallEmptyBoard =>
      'Nog niets geprikt.\nLaat een notitie achter voor het huis: de wifi-code, een herinnering, een bedankje.';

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
  String get pinwallChooseReminderDate => 'Kies herinneringsdatum';

  @override
  String get pinwallChooseReminderTime => 'Kies herinneringstijd';

  @override
  String get pinwallLinkTo => 'Koppelen aan…';

  @override
  String get pinwallLinkExpense => 'Een uitgave';

  @override
  String get pinwallRemoveLink => 'Koppeling verwijderen';

  @override
  String pinwallSelectEntity(String type) {
    return 'Selecteer $type';
  }

  @override
  String get pinwallOpenBoard => 'Pinwall-bord openen';

  @override
  String get pinwallLinkToChore => 'Koppelen aan klusje, lijst…';

  @override
  String get pinwallPickFutureTime => 'Kies een tijd in de toekomst.';

  @override
  String get pinwallCouldNotLoadEntities => 'Kon entiteiten niet laden.';

  @override
  String get pinwallPinned => 'Aan de muur geprikt';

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
  String get pinwallUploading => 'Uploaden…';

  @override
  String get pinwallPosting => 'Plaatsen…';

  @override
  String get pinwallPinIt => 'Vastpinnen';

  @override
  String get pinwallCouldNotLoadImage => 'Kon afbeelding niet laden.';

  @override
  String get pinwallRemoveFromPost => 'Uit bericht verwijderen';

  @override
  String get pinwallCouldNotRemovePhoto => 'Kon foto niet verwijderen.';

  @override
  String get pinwallCouldNotAddPhoto => 'Kon foto niet toevoegen.';

  @override
  String get pinwallLinkedList => 'Gekoppelde lijst';

  @override
  String get pinwallLinkedChore => 'Gekoppeld klusje';

  @override
  String get pinwallLinkedExpense => 'Gekoppelde uitgave';

  @override
  String pinwallOpenLinkedEntity(String entity) {
    return 'Gekoppelde $entity openen';
  }

  @override
  String get pinwallPostOptions => 'Berichtopties';

  @override
  String get pinwallDeletePin => 'Pin verwijderen';

  @override
  String get pinwallDeletePinBody =>
      'Deze pin wordt permanent verwijderd. Dit kan niet ongedaan worden gemaakt.';

  @override
  String get pinwallEditNote => 'Notitie bewerken';

  @override
  String get pinwallNoteColor => 'Kleur';

  @override
  String get pinwallNoteSize => 'Formaat';

  @override
  String get pinwallNoteSizeSmall => 'Klein';

  @override
  String get pinwallNoteSizeMedium => 'Middel';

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
  String get pinwallAddPhotoMenu => 'Foto toevoegen';

  @override
  String get tonightBreakfast => 'Vandaag · Ontbijt';

  @override
  String get tonightLunch => 'Vandaag · Lunch';

  @override
  String tonightOpenRecipe(String title) {
    return 'Vanavond: $title. Recept openen';
  }

  @override
  String get captureHintClearer => 'Probeer een duidelijkere foto';

  @override
  String get captureHintHoldSteady => 'Houd stil';

  @override
  String get captureHintMoreLight => 'Zoek meer licht';

  @override
  String get captureHintReduceGlare => 'Verminder schittering';

  @override
  String get captureHintMoveCloser => 'Kom dichterbij';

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
  String get offlineBannerTitle => 'Sync-status';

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
      'Je kunt offline wijzigingen blijven maken. Alles wordt gesynchroniseerd zodra je opnieuw verbinding maakt.';

  @override
  String get offlineBannerBarOffline =>
      'Offline — wijzigingen worden gesynchroniseerd bij verbinding';

  @override
  String offlineBannerSyncingCount(num count) {
    return '$count wijzigingen synchroniseren…';
  }

  @override
  String get initialSyncRefreshing => 'Vernieuwen…';

  @override
  String get initialSyncFailed =>
      'Vernieuwen mislukt — tik om opnieuw te proberen';

  @override
  String get offlineBannerSyncing => 'Wijzigingen synchroniseren…';

  @override
  String offlineBannerFailedCount(num count) {
    return 'Kon $count wijzigingen niet synchroniseren';
  }

  @override
  String get offlineBannerFailedOne => 'Kon een wijziging niet synchroniseren';

  @override
  String offlineBannerConflictCount(int count) {
    return '$count wijzigingen vereisen uw beoordeling';
  }

  @override
  String get offlineBannerConflictOne => 'Een wijziging vereist uw beoordeling';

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
      one: '1 te gaan',
      zero: 'Alles klaar',
    );
    return '$_temp0';
  }

  @override
  String get listSortListView => 'Lijstweergave';

  @override
  String get listItemDeleteAction => 'Verwijderen';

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
  String get listItemFailedSave =>
      'Opslaan mislukt — tik op de sync-balk om opnieuw te proberen';

  @override
  String get listItemUnit => 'Eenheid';

  @override
  String get listItemMoveUp => 'Omhoog';

  @override
  String get listItemMoveDown => 'Omlaag';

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
  String get listItemOneLess => 'Eén minder';

  @override
  String get listItemOneMore => 'Eén meer';

  @override
  String get scanCheckListPhoto => 'Controleer lijstfoto';

  @override
  String get scanReadingList => 'Je lijst lezen…';

  @override
  String get scanCouldNotProcess =>
      'Kon de afbeelding niet verwerken. Probeer het opnieuw.';

  @override
  String get scanSnapYourList => 'Maak een foto van je lijst';

  @override
  String get scanTakePhoto => 'Maak een foto';

  @override
  String get scanChooseFromGallery => 'Kies uit galerij';

  @override
  String get appDialogClose => 'Sluiten';

  @override
  String get shellNotifications => 'Meldingen';

  @override
  String get shellAccount => 'Account';

  @override
  String get errorSomethingWentWrong => 'Er is iets misgegaan';

  @override
  String filterRemoveLabel(String label) {
    return 'Verwijder filter $label';
  }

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
  String get notificationsDeleteNotification => 'Notificatie verwijderen';

  @override
  String get calendarTomorrow => 'Morgen';

  @override
  String get scannerCheckScan => 'Scan controleren';

  @override
  String get scannerCheckGrocery => 'Boodschappenlijst controleren';

  @override
  String recipeCreationNoItemsYet(String type) {
    return 'Nog geen $type.';
  }

  @override
  String get captureHintReady => 'Klaar om te scannen';

  @override
  String get captureHintUsable => 'Ziet er bruikbaar uit';

  @override
  String get authLoginTitle => 'Inloggen';

  @override
  String get authLoginEmail => 'E-mail';

  @override
  String get authLoginYouExample => 'jij@voorbeeld.nl';

  @override
  String get authLoginPassword => 'Wachtwoord';

  @override
  String get authLoginYourPassword => 'Je wachtwoord';

  @override
  String get authLoginForgotPassword => 'Wachtwoord vergeten?';

  @override
  String get authLoginSignInButton => 'Inloggen';

  @override
  String get authLoginSigningIn => 'Inloggen…';

  @override
  String get authLoginNoAccount => 'Geen account?';

  @override
  String get authLoginCreateOne => 'Maak er een';

  @override
  String get authLoginFillAllFields => 'Vul alle velden in.';

  @override
  String get authLoginEmailRequired => 'E-mail is verplicht.';

  @override
  String get authLoginPasswordRequired => 'Wachtwoord is verplicht.';

  @override
  String get authLoginGenericError =>
      'Inloggen mislukt. Controleer je verbinding en probeer het opnieuw.';

  @override
  String get authLoginRememberMe => 'Onthoud mij';

  @override
  String get authLoginRememberMeOn => 'Onthoud mij: aan';

  @override
  String get authLoginRememberMeOff => 'Onthoud mij: uit';

  @override
  String get authLoginGoogle => 'Doorgaan met Google';

  @override
  String get authLoginApple => 'Doorgaan met Apple';

  @override
  String get authLoginNoMethods =>
      'Deze server heeft geen aanmeldmethode ingeschakeld. Wie hem beheert moet aanmelden via e-mail inschakelen of Google of Apple koppelen.';

  @override
  String get authLoginWithEmailButton => 'Aanmelden met e-mail';

  @override
  String get authSignupWithEmailButton => 'Registreren met e-mail';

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
      'Je e-mail is nog niet bevestigd. Bevestig hem om aan te melden.';

  @override
  String get accountVerifyPendingTitle => 'Maak je account af';

  @override
  String accountVerifyPendingBody(String email) {
    return 'We hebben een code naar $email gestuurd. Voer hem in om je account af te maken.';
  }

  @override
  String get accountVerifyEnterCode => 'Code invoeren';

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
      'mitlist is open source en zelf te hosten. Verbind de app met je eigen server, of laat dit leeg om de standaardserver te gebruiken.';

  @override
  String get authServerUrlLabel => 'Server-URL';

  @override
  String get authServerUrlHint => 'https://mitlist.example.com';

  @override
  String get authServerUrlInvalid =>
      'Voer een volledige URL in die begint met http:// of https://.';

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
  String get authLoginResetUnavailable =>
      'Deze server kan geen e-mail versturen, dus je wachtwoord kan hier niet worden hersteld. Vraag de beheerder om hulp.';

  @override
  String get authSignupEmailTaken =>
      'Er bestaat al een account met dit e-mailadres. Log in plaats daarvan in.';

  @override
  String get authLoginResetFillAllFields =>
      'Vul de code en beide wachtwoordvelden in.';

  @override
  String get authLoginResetSuccess =>
      'Wachtwoord bijgewerkt. Je bent aangemeld.';

  @override
  String get authLinkOpenInApp => 'Openen in de mitlist-app';

  @override
  String get authLinkContinueInBrowser => 'Doorgaan in de browser';

  @override
  String get authLinkBackToLogin => 'Terug naar aanmelden';

  @override
  String get authVerifyLinkBody =>
      'Nog één tik. Bevestig in de app die je hebt geïnstalleerd, of hier in de browser.';

  @override
  String get authVerifyLinkMissing =>
      'Deze link mist zijn code. Voer in plaats daarvan de code uit je e-mail in.';

  @override
  String get authVerifyLinkVerifying => 'E-mail wordt bevestigd…';

  @override
  String get authVerifyLinkSuccess => 'E-mail bevestigd. Je bent binnen!';

  @override
  String get authResetTitle => 'Kies een nieuw wachtwoord';

  @override
  String get authResetBody =>
      'Kies een nieuw wachtwoord voor je account. Zodra het is opgeslagen ben je aangemeld.';

  @override
  String get authResetSubmit => 'Wachtwoord opslaan en aanmelden';

  @override
  String get authResetInvalidCode =>
      'Die code is ongeldig of verlopen. Vraag een nieuwe aan op het aanmeldscherm.';

  @override
  String get authSignupTitle => 'Account aanmaken';

  @override
  String get authSignupFirstName => 'Voornaam';

  @override
  String get authSignupFirstNameHint => 'Alex';

  @override
  String get authSignupLastName => 'Achternaam';

  @override
  String get authSignupLastNameHint => 'Jansen';

  @override
  String get authSignupEmail => 'E-mail';

  @override
  String get authSignupEmailHint => 'jij@voorbeeld.nl';

  @override
  String get authSignupPassword => 'Wachtwoord';

  @override
  String get authSignupPasswordHint => 'Minstens 10 tekens';

  @override
  String get authSignupCreateAccount => 'Account aanmaken';

  @override
  String get authSignupCreatingAccount => 'Account wordt aangemaakt…';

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
      'Open de uitnodigingslink die iemand uit je huishouden je stuurde en meld je daar aan.';

  @override
  String get authSignupSignInLink => 'Inloggen';

  @override
  String get authSignupFillAllFields => 'Vul alle velden in.';

  @override
  String get authSignupPasswordMinLength =>
      'Wachtwoord moet minstens 10 tekens lang zijn.';

  @override
  String get authSignupJoinTitle => 'Deelnemen aan huishouden';

  @override
  String get authSignupAccountCreated => 'Account aangemaakt. Welkom!';

  @override
  String get authSignupNameRequired => 'Naam is verplicht.';

  @override
  String get authSignupEmailRequired => 'E-mail is verplicht.';

  @override
  String get authSignupPasswordRequired => 'Wachtwoord is verplicht.';

  @override
  String get passwordRequirementLength => 'Minstens 10 tekens';

  @override
  String get authSignupGenericError =>
      'Account aanmaken mislukt. Controleer je verbinding en probeer het opnieuw.';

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
      'Gebruik mitlist verantwoord. Gedeelde huishoudeninhoud is zichtbaar voor de leden van dat huishouden.';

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
      'mitlist slaat de accountgegevens en huishoudeninhoud op die nodig zijn om de app te laten werken.';

  @override
  String get authSignupPrivacyP2 =>
      'Gedeelde gegevens zoals lijsten, klussen, uitgaven en recepten zijn zichtbaar voor andere leden van hetzelfde huishouden.';

  @override
  String get authSignupPrivacyP3 =>
      'Geef alleen informatie door die je prettig vindt in een gedeelde huishoudenwerkruimte.';

  @override
  String get authJoinInvitedTo => 'Je bent uitgenodigd voor';

  @override
  String authJoinMemberCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count leden',
      one: '1 lid',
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
  String authJoinAlreadyMember(String name) {
    return 'Je bent al lid van $name.';
  }

  @override
  String get authJoinTitle => 'Deelnemen aan huishouden';

  @override
  String authJoinInvitedBy(String name) {
    return '$name heeft je uitgenodigd';
  }

  @override
  String get authJoinJoinNow => 'Nu deelnemen';

  @override
  String get authJoinSignInToJoin => 'Log in om mee te doen';

  @override
  String get authJoinCreateToJoin => 'Account aanmaken om mee te doen';

  @override
  String get authJoinGuestWarning =>
      'Gastaccounts kunnen niet deelnemen aan huishoudens.';

  @override
  String get authJoinCouldNotLoad =>
      'Uitnodigingsdetails konden niet worden geladen.';

  @override
  String get authJoinJoining => 'Deelnemen…';

  @override
  String get authJoinNotNow => 'Niet nu';

  @override
  String get authJoinYoureIn => 'Je zit erbij.';

  @override
  String get authJoinGoToHousehold => 'Naar huishouden';

  @override
  String authJoinInviteCodeSemantic(String code) {
    return 'Uitnodigingscode: $code';
  }

  @override
  String authJoinErrorWithHint(String error) {
    return '$error\n\nJe kunt ook een code invoeren via de huishoudenwisselaar.';
  }

  @override
  String get authOnboardingTitle => 'Welkom';

  @override
  String get authOnboardingSetupHome => 'Richt je thuis in';

  @override
  String get authOnboardingCreateOrJoin =>
      'Maak of sluit je aan bij een huishouden om te delen met huisgenoten.';

  @override
  String get authOnboardingCreateHousehold => 'Huishouden aanmaken';

  @override
  String get authOnboardingHaveCode => 'Heb je een uitnodigingscode?';

  @override
  String get authOnboardingCreateDesc =>
      'Begin opnieuw: geef het een naam, nodig huisgenoten uit en deel alles op één plek.';

  @override
  String get authOnboardingJoinDesc =>
      'Al een uitnodiging? Voer de code in en ga meteen aan de slag.';

  @override
  String get authOnboardingHomeIconSemantic => 'Huishouden-startpictogram';

  @override
  String get welcomePillarsSemantic =>
      'Gedeelde lijsten, geld, klusjes en keuken. Alles op één plek.';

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
      'Deel deze code. Wie hem invoert, komt bij je huishouden.';

  @override
  String get authOnboardingGoToBoard => 'Verder';

  @override
  String get authOnboardingResolving => 'Je huishouden wordt geopend…';

  @override
  String get hubChecklistTitle => 'Breng het huis op gang';

  @override
  String get hubChecklistDone => 'Klaar';

  @override
  String hubChecklistProgress(int done, int total) {
    return '$done van $total klaar';
  }

  @override
  String get hubStatsChores => 'Klussen';

  @override
  String get hubStatsDue => 'te doen';

  @override
  String get hubStatsMeals => 'Maaltijden';

  @override
  String get hubStatsPlanned => 'gepland';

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
  String get hubQuickAddChore => 'Klus toevoegen';

  @override
  String get hubQuickAddExpense => 'Uitgave toevoegen';

  @override
  String get hubQuickAddNote => 'Notitie vastpinnen';

  @override
  String get hubQuickAddList => 'Nieuwe lijst';

  @override
  String get hubActivityTitle => 'Activiteit';

  @override
  String get hubActivityEmpty =>
      'Nog niets aan de hand.\nActiviteit van je huishouden verschijnt hier.';

  @override
  String get hubActivityError =>
      'Activiteit kon niet worden geladen. Trek naar beneden op de hub om te vernieuwen.';

  @override
  String get hubOnboardingSwap => 'Ruilen';

  @override
  String get hubOnboardingSettle => 'Verrekenen';

  @override
  String get hubOnboardingDone => 'Alles klaar';

  @override
  String get hubOnboardingSwapDesc =>
      'Kies een huisgenoot die het minst verschuldigd is om deze klus over te nemen.';

  @override
  String get hubOnboardingSettleDesc =>
      'Betaal iedereen in één keer terug met voorgestelde verrekeningen.';

  @override
  String get hubOnboardingDoneDesc =>
      'Klussen, saldi, lijsten — alles op één plek, netjes bijgehouden.';

  @override
  String get appBottomSheetHandle => 'Handvat';

  @override
  String get appBottomSheetClose => 'Sluiten';

  @override
  String get storePickerTitle => 'Winkel kiezen';

  @override
  String get storePickerSearchLabel => 'Winkels zoeken';

  @override
  String get storePickerSearchHint => 'Naam...';

  @override
  String get storePickerNoMatch =>
      'Geen winkels komen overeen met je zoekopdracht.';

  @override
  String get storePickerNoStore => 'Geen winkel';

  @override
  String get storePickerNoStoreDesc =>
      'Sorteer op categorie in plaats van winkelindeling';

  @override
  String get storePickerLoadError => 'Winkels konden niet worden geladen.';

  @override
  String get smartCaptureLaunchTitle => 'Foto controleren';

  @override
  String get hubQuickAddToList => 'Toevoegen aan lijst';

  @override
  String get hubQuickAddShoppingTrip => 'Boodschappen starten';

  @override
  String get hubOnboardingGetStarted => 'Aan de slag';

  @override
  String get hubOnboardingDescription =>
      'Alles begint hier. Kies wat het belangrijkst is.';

  @override
  String get hubOnboardingCreateList => 'Lijst aanmaken';

  @override
  String get hubOnboardingAddChore => 'Klus toevoegen';

  @override
  String get hubOnboardingTrackExpense => 'Uitgave bijhouden';

  @override
  String hubQuickStartNextSemantic(String label) {
    return 'Volgende stap: $label';
  }

  @override
  String get appBottomSheetDiscardTitle => 'Wijzigingen negeren?';

  @override
  String get appBottomSheetDiscardBody =>
      'Je hebt niet-opgeslagen wijzigingen.';

  @override
  String get appBottomSheetKeepEditing => 'Verder bewerken';

  @override
  String get sheetExpenseDetailTitle => 'Uitgavedetails';

  @override
  String get sheetExpenseDetailSplits => 'Verdelingen';

  @override
  String sheetExpenseDetailSplitsCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count verdelingen',
      one: '$count verdeling',
    );
    return '$_temp0';
  }

  @override
  String get sheetSettlementTitle => 'Verrekening registreren';

  @override
  String get sheetSettlementFrom => 'Van';

  @override
  String get sheetSettlementTo => 'Naar';

  @override
  String get sheetSettlementRecordPayment =>
      'Registreer deze verrekening nadat de betaling is gedaan.';

  @override
  String get sheetSettlementConfirm => 'Verrekening bevestigen';

  @override
  String get sheetGroupSettingsTitle => 'Huishoudinstellingen';

  @override
  String get sheetGroupSettingsName => 'Huishoudennaam';

  @override
  String get sheetGroupSettingsSaved => 'Instellingen opgeslagen';

  @override
  String get sheetGroupSettingsCurrencyLocked =>
      'De valuta kan niet meer veranderen zodra het huishouden een uitgave, een betaling of een terugkerende uitgave heeft vastgelegd.';

  @override
  String get sheetGroupSettingsTimeZone => 'Tijdzone';

  @override
  String get sheetGroupSettingsTimeZoneDesc =>
      'Taken vervallen en terugkerende uitgaven vallen op de dagen van deze tijdzone.';

  @override
  String sheetGroupSettingsUseDeviceTimeZone(String zone) {
    return 'Tijdzone van deze telefoon gebruiken ($zone)';
  }

  @override
  String get notificationRecurringExpensePausedTitle =>
      'Terugkerende uitgave gepauzeerd';

  @override
  String notificationRecurringExpensePausedMemberLeft(String expense) {
    return '$expense is gepauzeerd: iemand die erin staat heeft het huishouden verlaten. Een beheerder kan het aanpassen en hervatten.';
  }

  @override
  String notificationRecurringExpensePausedCurrency(String expense) {
    return '$expense is gepauzeerd: het staat niet in de valuta van het huishouden. Een beheerder kan het aanpassen en hervatten.';
  }

  @override
  String get sheetGroupSettingsCouldNotSave =>
      'Instellingen konden niet worden opgeslagen.';

  @override
  String get sheetGroupSettingsLeave => 'Huishouden verlaten';

  @override
  String get sheetGroupSettingsLeaveConfirm =>
      'Weet je zeker dat je dit huishouden wilt verlaten? Al je gegevens blijven in het huishouden bewaard.';

  @override
  String get sheetGroupSettingsLeaveAction => 'Verlaten';

  @override
  String sheetGroupSettingsLeftHousehold(String name) {
    return 'Je hebt $name verlaten';
  }

  @override
  String get sheetGroupSettingsDelete => 'Huishouden verwijderen';

  @override
  String get sheetGroupSettingsDeleteConfirm =>
      'Dit verwijdert dit huishouden en alle bijbehorende gegevens permanent. Dit kan niet ongedaan worden gemaakt.';

  @override
  String get sheetRecipeAddToListTitle => 'Toevoegen aan lijst';

  @override
  String sheetRecipeAddToListAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items toegevoegd',
      one: '1 item toegevoegd',
    );
    return '$_temp0';
  }

  @override
  String get sheetRecipeAddToListCouldNotAdd =>
      'Ingrediënten konden niet worden toegevoegd.';

  @override
  String get sheetJoinTitle => 'Deelnemen aan huishouden';

  @override
  String get sheetJoinCodeLabel => 'Uitnodigingscode';

  @override
  String get sheetJoinCodeHint => 'Plak uitnodigingscode';

  @override
  String get sheetJoinJoin => 'Deelnemen';

  @override
  String get joinPasteButton => 'Plakken';

  @override
  String get joinScanButton => 'Scannen';

  @override
  String get joinScanTitle => 'Uitnodigingscode scannen';

  @override
  String get joinScanHint =>
      'Richt je camera op de uitnodigings-QR-code van het huishouden';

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
  String get sheetCreateHouseholdName => 'Huishoudennaam';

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
  String get sheetCreateListCreate => 'Lijst aanmaken';

  @override
  String get sheetCostSummaryTitle => 'Kostenoverzicht';

  @override
  String get sheetCostSummaryTotal => 'Totaal';

  @override
  String get sheetConflictTitle => 'Synchronisatieconflict';

  @override
  String get sheetConflictDescription =>
      'Dit item is op een ander apparaat gewijzigd terwijl je het bewerkte. Kies welke versie je wilt behouden.';

  @override
  String get sheetConflictLocal => 'Jouw versie';

  @override
  String get sheetConflictServer => 'Serverversie';

  @override
  String get sheetConflictKeepLocal => 'Jouwe behouden';

  @override
  String get sheetConflictKeepServer => 'Server behouden';

  @override
  String get sheetFailedChangesTitle => 'Mislukte wijzigingen';

  @override
  String get sheetFailedChangesDescription =>
      'Deze wijzigingen konden niet worden opgeslagen. Je kunt opnieuw proberen of ze negeren.';

  @override
  String get sheetFailedChangesRetryAll => 'Alles opnieuw';

  @override
  String get sheetFailedChangesDiscardAll => 'Alles negeren';

  @override
  String get sheetFailedChangesDiscard => 'Negeren';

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
  String get sheetFailedChangesOpCompleteChore => 'Klus voltooien';

  @override
  String get sheetFailedChangesOpSkipChore => 'Klus overslaan';

  @override
  String get sheetFailedChangesOpRescheduleChore => 'Klus opnieuw plannen';

  @override
  String get sheetFailedChangesOpUndoChore => 'Klus ongedaan maken';

  @override
  String get sheetFailedChangesOpCreatePinwallPost => 'Op prikbord plaatsen';

  @override
  String get sheetFailedChangesOpDeletePinwallPost =>
      'Prikbordbericht verwijderen';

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
      'Ruimtes in je huis om klussen te groeperen. Ze verschijnen bij het toevoegen van een klus.';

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
    return 'Heeft $name aan een lijst toegevoegd · $when';
  }

  @override
  String activityAddedToNamedList(String name, String list, String when) {
    return '$name toegevoegd aan $list · $when';
  }

  @override
  String activityAddedItemToList(String when) {
    return 'Heeft een item aan een lijst toegevoegd · $when';
  }

  @override
  String activityLoggedExpense(String name, String when) {
    return 'Heeft $name geregistreerd · $when';
  }

  @override
  String activityChangedExpenseAmount(
      String name, String before, String after, String when) {
    return 'Heeft $name van $before naar $after gewijzigd · $when';
  }

  @override
  String activityEditedExpense(String name, String when) {
    return 'Heeft $name bewerkt · $when';
  }

  @override
  String activityEditedExpenseGeneric(String when) {
    return 'Heeft een uitgave bewerkt · $when';
  }

  @override
  String activityLoggedExpenseGeneric(String when) {
    return 'Heeft een uitgave geregistreerd · $when';
  }

  @override
  String activityCompletedChore(String name, String when) {
    return 'Heeft $name voltooid · $when';
  }

  @override
  String activityCompletedChoreGeneric(String when) {
    return 'Heeft een klus voltooid · $when';
  }

  @override
  String activitySavedRecipe(String name, String when) {
    return 'Heeft $name opgeslagen · $when';
  }

  @override
  String activitySavedRecipeGeneric(String when) {
    return 'Heeft een recept opgeslagen · $when';
  }

  @override
  String activityPlannedMeal(String name, String when) {
    return 'Heeft $name gepland · $when';
  }

  @override
  String activityUpdatedMealPlan(String when) {
    return 'Maaltijdplan bijgewerkt · $when';
  }

  @override
  String get activityYou => 'Jij';

  @override
  String get activityMember => 'Lid';

  @override
  String inviteLinkShareText(String link, String code) {
    return 'Doe mee met mijn huishouden op mitlist!\nTik: $link\nOf open mitlist en voer de code in: $code';
  }

  @override
  String get errorBoundaryTitle => 'Er ging iets mis';

  @override
  String get errorBoundaryDesc =>
      'Er is een onverwachte fout opgetreden. Probeer het opnieuw.';

  @override
  String get recurringTomorrow => 'Morgen';

  @override
  String get recurringCouldNotUpdate =>
      'Terugkerende uitgave kon niet worden bijgewerkt.';

  @override
  String get recurringCouldNotDelete =>
      'Terugkerende uitgave kon niet worden verwijderd.';

  @override
  String get recurringCouldNotCreate =>
      'Terugkerende uitgave kon niet worden aangemaakt.';

  @override
  String get recipeAddToListNoLists => 'Geen lijsten';

  @override
  String get recipeAddToListCreateListFirst =>
      'Maak eerst een lijst om ingrediënten toe te voegen';

  @override
  String get costSummaryNoPrices =>
      'Nog geen items met prijzen. Open de itemopties (⋯) en kies Prijs instellen om het kostenoverzicht te zien.';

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
  String get createListScanFinished => 'Scan voltooid';

  @override
  String createListScanned(String name) {
    return '\"$name\" gescand';
  }

  @override
  String get createListShoppingDesc =>
      'Het beste voor boodschappen en klusjes met hoeveelheden.';

  @override
  String get createListNameRequired => 'Lijstnaam is verplicht';

  @override
  String get createListCreated => 'Lijst aangemaakt';

  @override
  String get recipeCreationScanRecipe => 'Recept scannen';

  @override
  String get recipeCreationScanRecipeViaCamera => 'Recept scannen via camera';

  @override
  String get joinCodeFormatHint =>
      'Codes zien eruit als WOORD-WOORD-X7WM2K9PQ6R8S. Vraag het aan degene die je heeft uitgenodigd.';

  @override
  String joinEnterGroup(String name) {
    return '$name openen';
  }

  @override
  String inviteCodeLabel(String code) {
    return 'Uitnodigingscode: $code';
  }

  @override
  String get inviteQrTitle => 'Huishoudenuitnodigings-QR-code';

  @override
  String get inviteQrSemantic => 'Huishoudenuitnodigings-QR';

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
  String get conflictNoneToResolve => 'Geen conflicten om op te lossen.';

  @override
  String get conflictItemChanged => 'Item gewijzigd';

  @override
  String conflictItemLabel(String name) {
    return 'Item: $name';
  }

  @override
  String get scannerCouldNotAnalyze =>
      'Afbeelding kon niet worden geanalyseerd. Probeer het opnieuw met een duidelijkere foto.';

  @override
  String get oauthMissingParams => 'Ontbrekende OAuth-callbackparameters.';

  @override
  String get oauthSigningYouIn => 'Je wordt ingelogd';

  @override
  String get expenseCreationSharesNegative =>
      'Aandelen kunnen niet negatief zijn.';

  @override
  String get expenseCreationAssignShare => 'Wijs minstens één aandeel toe.';

  @override
  String get expenseCreationCouldNotLoadMembers =>
      'Huishoudleden konden niet worden geladen.';

  @override
  String get expenseCreationJoinHouseholdSplit =>
      'Sluit je aan bij of maak een huishouden om deze uitgave te verdelen.';

  @override
  String expenseCreationRemoveAddSplitter(String name) {
    return '$name verwijderen/toevoegen bij verdeling';
  }

  @override
  String get expenseDetailFailedLoadReceipt => 'Bon laden mislukt';

  @override
  String get expenseDetailReceipt => 'Bon';

  @override
  String get expenseDetailView => 'Bekijken';

  @override
  String get expenseDetailNotSplitYet => 'Deze uitgave is nog niet verdeeld.';

  @override
  String get expenseDetailNoReceipts =>
      'Geen bonnen bijgevoegd. Voeg er een toe bij het bewerken van de uitgave.';

  @override
  String pinwallLinkedTo(String entity) {
    return 'Gekoppeld aan $entity';
  }

  @override
  String get commonView => 'Bekijken';

  @override
  String get notificationsOpenList => 'Lijst openen';

  @override
  String get notificationsOpenChore => 'Taak openen';

  @override
  String get notificationsOpenMoney => 'Geldzaken openen';

  @override
  String get notificationsOpenRecipes => 'Recepten openen';

  @override
  String get notificationsOpenHousehold => 'Huishouden openen';

  @override
  String get notificationChoreDueSoonTitle => 'Taak binnenkort verwacht';

  @override
  String notificationChoreDueSoonBody(String choreName) {
    return '$choreName moet binnenkort gebeuren';
  }

  @override
  String get notificationChoreDueTodayTitle => 'Taak voor vandaag';

  @override
  String notificationChoreDueTodayBody(String choreName) {
    return '$choreName moet vandaag gebeuren';
  }

  @override
  String notificationListUpdatedTitle(String listName) {
    return '$listName bijgewerkt';
  }

  @override
  String notificationListUpdatedOneBody(
      String actorName, String itemName, String listName, String groupName) {
    return '$actorName voegde $itemName toe aan $listName in $groupName.';
  }

  @override
  String notificationListUpdatedManyBody(
      String actorName, num count, String listName, String groupName) {
    return '$actorName voegde $count items toe aan $listName in $groupName.';
  }

  @override
  String notificationListUpdatedManyNamesBody(String actorName, num count,
      String listName, String groupName, String itemNames) {
    return '$actorName voegde $count items toe aan $listName in $groupName: $itemNames';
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
  String get notificationSettlementRequestTitle => 'Betaling bevestigen';

  @override
  String notificationSettlementPaidYouBody(
      String actorName, String amount, String groupName) {
    return '$actorName zegt je $amount te hebben betaald in $groupName. Bevestig om de saldi bij te werken.';
  }

  @override
  String notificationSettlementYouPaidBody(
      String actorName, String amount, String groupName) {
    return '$actorName zegt dat jij $amount betaalde in $groupName. Bevestig om de saldi bij te werken.';
  }

  @override
  String get notificationSettlementConfirmedTitle => 'Betaling bevestigd';

  @override
  String notificationSettlementConfirmedBody(
      String actorName, String amount, String groupName) {
    return '$actorName bevestigde je betaling van $amount in $groupName.';
  }

  @override
  String get notificationSettlementDeclinedTitle => 'Betaling afgewezen';

  @override
  String notificationSettlementDeclinedBody(
      String actorName, String amount, String groupName) {
    return '$actorName wees je betaling van $amount in $groupName af.';
  }

  @override
  String get notificationMealPlanTitle => 'Maaltijdplan bijgewerkt';

  @override
  String notificationMealPlanBody(String actorName, String groupName) {
    return '$actorName werkte het maaltijdplan bij in $groupName.';
  }

  @override
  String notificationMealPlanDigestBody(
      String actorName, num count, String groupName) {
    return '$actorName maakte $count wijzigingen in het maaltijdplan in $groupName.';
  }

  @override
  String notificationMealPlanDigestNamesBody(
      String actorName, num count, String groupName, String itemNames) {
    return '$actorName maakte $count wijzigingen in het maaltijdplan in $groupName: $itemNames';
  }

  @override
  String get notificationExpensesDigestTitle => 'Uitgaven toegevoegd';

  @override
  String notificationExpensesDigestBody(
      String actorName, num count, String groupName) {
    return '$actorName voegde $count uitgaven toe in $groupName.';
  }

  @override
  String notificationExpensesDigestNamesBody(
      String actorName, num count, String groupName, String expenseNames) {
    return '$actorName voegde $count uitgaven toe in $groupName: $expenseNames';
  }

  @override
  String get notificationWeeklyDigestTitle => 'Weekoverzicht';

  @override
  String notificationWeeklyDigestBody(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Je huishouden had deze week $count activiteiten',
      one: 'Je huishouden had deze week 1 activiteit',
      zero: 'Deze week was er geen huishoudactiviteit',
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
      one: '$listName · 1 item open',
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
  String get listReminderChipTooltip =>
      'Huishoudherinnering. Tik om te wijzigen.';

  @override
  String get commonPhoto => 'Foto';

  @override
  String cookModeTimerStart(String label) {
    return 'Timer: $label. Tik om te starten';
  }

  @override
  String get errorServerHiccup =>
      'Serverprobleem — probeer het zo meteen opnieuw.';

  @override
  String get errorConflict =>
      'Iemand anders heeft dit gewijzigd. Vernieuw en probeer het opnieuw.';

  @override
  String get errorNotFound => 'Niet gevonden. Het is mogelijk verwijderd.';

  @override
  String get errorNoPermission => 'Je hebt geen toestemming hiervoor.';

  @override
  String get errorSignInAgain => 'Log opnieuw in.';

  @override
  String get errorGenericRetry => 'Er ging iets mis. Probeer het opnieuw.';

  @override
  String get createListTodoDesc =>
      'Een eenvoudige checklist voor taken die gedaan moeten worden.';

  @override
  String get createListCustomDesc =>
      'Een flexibele lijst voor alles wat niet past.';

  @override
  String get createListScanSemantics => 'Lijst scannen via camera';

  @override
  String get createListHouseholdLabel => 'Huishouden';

  @override
  String get createListNoHousehold => 'Geen huishouden beschikbaar.';

  @override
  String get authOnboardingCodeHint => 'bijv. SUNNY-TACO-…';

  @override
  String get sheetJoinCodeExample => 'SUNNY-TACO-X7WM2K9PQ6R8S';

  @override
  String joinMembersAlreadyInside(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count leden al binnen',
      one: '1 lid al binnen',
    );
    return '$_temp0';
  }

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
    return '$count aandelen · $perShare per aandeel';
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
  String get recipeAddToListTargetList => 'Doellijst';

  @override
  String get recipeAddToListNoIngredients => 'Geen ingrediënten';

  @override
  String get recipeAddToListNoIngredientsDesc =>
      'Dit recept heeft geen verwerkte ingrediënten';

  @override
  String recipeAddToListRemoveFromSelection(String name) {
    return '$name verwijderen uit selectie';
  }

  @override
  String recipeAddToListAddToSelection(String name) {
    return '$name toevoegen aan selectie';
  }

  @override
  String get pinwallLinkChore => 'Een klus';

  @override
  String get pinwallLinkList => 'Een lijst';

  @override
  String get pinwallCouldNotLoad => 'Prikbord kon niet worden geladen.';

  @override
  String get aisleOther => 'Overig';

  @override
  String hubHouseholdsCurrent(String name) {
    return 'Huishoudens, huidig $name';
  }

  @override
  String recipeDetailStepCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count stappen',
      one: '1 stap',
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
  String get runningLowHeading => 'Bijna op';

  @override
  String runningLowDaysAgo(num days) {
    return '${days}d geleden';
  }

  @override
  String get restockReasonDue => 'Weer nodig';

  @override
  String get restockReasonUsual => 'Vaste aankoop';

  @override
  String get restockReasonGoesWith => 'Past bij deze lijst';

  @override
  String get householdStorageTitle => 'Huishoudopslag';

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
  String get householdStorageProgressLabel => 'Gebruikte huishoudopslag';

  @override
  String get accountSendFeedback => 'Feedback sturen';

  @override
  String get feedbackCardTitle => 'Help mitlist vormgeven';

  @override
  String get feedbackCardBody =>
      'Vraag een functie aan, meld een bug of deel een idee — het gaat direct naar het team.';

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
  String get feedbackSent => 'Bedankt — je verzoek is verstuurd!';

  @override
  String get feedbackEmpty => 'Schrijf eerst een kort bericht.';

  @override
  String get feedbackFailed =>
      'Je verzoek kon nu niet worden verstuurd. Probeer het later opnieuw.';

  @override
  String get accountTipsEmailsTitle => 'Tips per e-mail';

  @override
  String get accountTipsEmailsDescription =>
      'Een paar e-mails in je eerste weken over hoe je meer uit mitlist haalt. Account-e-mails komen sowieso aan.';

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
      one: '1 gecorrigeerde regel',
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
      'Hiermee worden alle opgeslagen regeluitsneden permanent van dit apparaat verwijderd.';

  @override
  String get billingPremiumTitle => 'mitlist premium';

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
  String get billingChooseHousehold => 'Kies je premium-huishouden';

  @override
  String get billingMonthly => 'Maandelijks';

  @override
  String get billingYearly => 'Jaarlijks';

  @override
  String get billingYearlyBadge => 'Beste prijs';

  @override
  String get billingSubscribe => 'Premium nemen';

  @override
  String get billingOpeningCheckout => 'Afrekenen wordt geopend...';

  @override
  String get premiumCannotBuyHere =>
      'Premium kun je in deze app op dit apparaat niet kopen. Neem het via mitlist op het web, of vraag wie premium betaalt om het naar dit huishouden te verplaatsen.';

  @override
  String get iapNothingToRestore =>
      'Er zijn geen aankopen om te herstellen voor dit winkelaccount.';

  @override
  String get billingCheckoutFailed =>
      'Afrekenen kon niet worden gestart. Probeer het opnieuw.';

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
  String get billingPurchased => 'Premium is actief. Bedankt!';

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
    return 'Verlengt op $date';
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
      'Eén lijst, alle handen. Vink je iets af, dan is het in één keer klaar voor het hele huishouden — ook voor de persoon die je wilt toevoegen.';

  @override
  String get premiumMoneyEyebrow => 'Geld';

  @override
  String get premiumMoneyHeadline => 'Iemand erbij, een kleiner deel';

  @override
  String get premiumMoneyBody =>
      'Haal een naam uit de verdeling en zie het deel van alle anderen omhoog gaan. Zoveel is één persoon erbij waard, elke week.';

  @override
  String get premiumMoneyExpense => 'De grote boodschappen';

  @override
  String premiumMoneySplitLine(int ways, String each) {
    return '$ways delen · $each per persoon';
  }

  @override
  String get premiumChoresEyebrow => 'Taken';

  @override
  String get premiumChoresHeadline => 'Jouw beurt komt minder vaak';

  @override
  String premiumChoresBody(int count) {
    return 'Een rooster verdeelt zich over zoveel mensen als jullie zijn. Vink een taak af om hem door te geven: met $count mensen is jouw naam $count beurten weg.';
  }

  @override
  String premiumChoresTurnEvery(int count) {
    return 'Terug bij jou over $count beurten';
  }

  @override
  String get premiumPlanEyebrow => 'Premium';

  @override
  String get premiumPlanHeadline => 'Open het huishouden';

  @override
  String get premiumSeeThePlan => 'Bekijk het plan';

  @override
  String listDetailItemRestored(String name) {
    return '$name staat weer op de lijst';
  }

  @override
  String listDetailItemAlreadyOnList(String name) {
    return '$name staat al op de lijst';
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
  String get featureBoardBannerAction => 'Open functiebord';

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
      one: '1 stem',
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
      'Vertel ons wat kapot is. Wie hetzelfde tegenkomt, kan het upvoten.';

  @override
  String get featureBoardBugTitleLabel => 'Wat ging er mis?';

  @override
  String get featureBoardBugTitleHint =>
      'Totalen kloppen niet na het splitsen van een uitgave';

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
      one: '1 reactie',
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
      'Nog geen reacties. Heb je een vraag of een use case? Begin het gesprek.';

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
      one: '1 min geleden',
    );
    return '$_temp0';
  }

  @override
  String featureBoardTimeHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count uur geleden',
      one: '1 uur geleden',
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
  String weeklySummaryActivities(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'activiteiten',
      one: 'activiteit',
    );
    return '$_temp0';
  }

  @override
  String weeklySummaryPercentVsLastWeek(int percent) {
    return '$percent% ten opzichte van vorige week';
  }

  @override
  String get weeklySummarySameAsLastWeek => 'Net zoveel als vorige week';

  @override
  String get weeklySummaryFirstWeek => 'Je eerste actieve week';

  @override
  String get weeklySummaryYourShareTitle => 'Jouw aandeel';

  @override
  String weeklySummaryYourShareBody(int mine, int total) {
    return 'Jij hebt $mine van de $total bijgedragen.';
  }

  @override
  String weeklySummaryPersonalUp(int count) {
    return '$count meer dan vorige week. Goed bezig.';
  }

  @override
  String weeklySummaryPersonalDown(int count) {
    return '$count minder dan vorige week.';
  }

  @override
  String get weeklySummaryPersonalSame => 'Precies evenveel als vorige week.';

  @override
  String weeklySummaryActiveMembers(int active, int total) {
    return '$active van de $total huisgenoten deden mee.';
  }

  @override
  String get weeklySummaryBreakdownTitle => 'Waar het gebeurde';

  @override
  String get weeklySummaryCategoryLists => 'Lijstitems toegevoegd';

  @override
  String get weeklySummaryCategoryExpenses => 'Uitgaven vastgelegd';

  @override
  String get weeklySummaryCategoryChores => 'Klusjes afgerond';

  @override
  String get weeklySummaryCategoryMeals => 'Maaltijden gepland';

  @override
  String get weeklySummaryCategoryRecipes => 'Recepten toegevoegd';

  @override
  String get weeklySummaryNudgeRollTitle => 'Jullie zijn lekker bezig';

  @override
  String weeklySummaryNudgeRollBody(int total) {
    return 'Er zijn deze week $total dingen geregeld, meer dan vorige week. Houd het vol.';
  }

  @override
  String get weeklySummaryNudgeSlipTitle => 'Een rustigere week';

  @override
  String get weeklySummaryNudgeSlipBody =>
      'Het ging wat langzamer. Eén lijstitem of één klusje is genoeg om het om te draaien.';

  @override
  String get weeklySummaryNudgeJoinTitle => 'Doe deze week mee';

  @override
  String get weeklySummaryNudgeJoinBody =>
      'Je huisgenoten hielden alles draaiende. Voeg een lijstitem toe, leg een uitgave vast of vink een klusje af.';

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
      'Word lid van een huishouden om recepten te delen met wie je mee kookt.';

  @override
  String get recipeDetailShareTooltip => 'Recept delen';

  @override
  String recipeShareText(String title, String url) {
    return '$title — kook het met mij op Mitlist: $url';
  }

  @override
  String get recipeTagsClear => 'Tags wissen';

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
  String get sharedRecipeGetAppTitle => 'Kook dit in Mitlist';

  @override
  String get sharedRecipeGetAppBody =>
      'Download de app om recepten te bewaren, maaltijden te plannen en samen boodschappen te doen.';

  @override
  String get recipeQuickCookbooks => 'Kookboeken';

  @override
  String recipeQuickCookbooksDesc(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kookboeken',
      one: '1 kookboek',
      zero: 'Groepeer je recepten',
    );
    return '$_temp0';
  }

  @override
  String get recipeQuickMealPlan => 'Maaltijdplan';

  @override
  String recipeQuickMealPlanDesc(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count maaltijden deze week',
      one: '1 maaltijd deze week',
      zero: 'Plan de week',
    );
    return '$_temp0';
  }

  @override
  String recipeSortChip(String label) {
    return 'Sorteer: $label';
  }

  @override
  String get recipeFiltersClear => 'Filters wissen';

  @override
  String recipeTagsMore(num count) {
    return '+$count meer';
  }

  @override
  String get recipeTagsLess => 'Minder tonen';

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
  String cookbooksOpen(String name) {
    return 'Kookboek $name openen';
  }

  @override
  String get cookbookAddRecipesSearchHint => 'Recepten zoeken';

  @override
  String cookbookAddRecipesSubmit(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recepten toevoegen',
      one: '1 recept toevoegen',
      zero: 'Selecteer recepten',
    );
    return '$_temp0';
  }

  @override
  String get cookbookAddRecipesNoMatch => 'Geen recepten gevonden';

  @override
  String get cookbookAddRecipesAlreadyIn => 'Al in dit kookboek';

  @override
  String cookbookDetailSharedWith(String name) {
    return 'Gedeeld met $name';
  }

  @override
  String get cookbookDetailPersonal => 'Persoonlijk kookboek';

  @override
  String get recipeDetailAddToCookbook => 'Toevoegen aan kookboek';

  @override
  String get recipeAddToCookbookEmptyTitle => 'Nog geen kookboeken';

  @override
  String get recipeAddToCookbookEmptyDesc =>
      'Maak een kookboek om recepten te groeperen.';

  @override
  String get recipeAddToCookbookNewName => 'Naam nieuw kookboek';

  @override
  String recipeAddedToCookbook(String name) {
    return 'Toegevoegd aan $name';
  }

  @override
  String get recipeAddToCookbookFailed => 'Kon niet aan kookboek toevoegen';

  @override
  String get sharedRecipeOpenInApp => 'Openen in Mitlist';

  @override
  String get openInAppButton => 'Openen in Mitlist';

  @override
  String recipeShareSubject(String title) {
    return '$title op Mitlist';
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
  String get tourListsEyebrow => 'Lijsten';

  @override
  String get tourListsHeadline =>
      'Eén lijst. Iedereen vult aan. Wie in de winkel staat, koopt.';

  @override
  String get tourListsBody =>
      'Vink af wat gedaan is en voeg toe wat ontbreekt. Het hele huis ziet het meteen.';

  @override
  String get tourListsAddHint => 'Iets toevoegen…';

  @override
  String tourListsAddedBy(String name) {
    return 'Toegevoegd door $name';
  }

  @override
  String get tourMoneyEyebrow => 'Geld';

  @override
  String get tourMoneyHeadline => 'Deel de pizza. Klaar met hoofdrekenen.';

  @override
  String get tourMoneyBody =>
      'Tik op een naam om die uit de verdeling te halen. Het saldo past zich vanzelf aan.';

  @override
  String get tourMoneyPizza => 'Pizza-avond';

  @override
  String get tourMoneyRepair => 'Reparatie wasmachine';

  @override
  String get tourMoneyPaidByYou => 'betaald door jou';

  @override
  String tourMoneyPaidBy(String name) {
    return 'betaald door $name';
  }

  @override
  String get tourMoneySplitBetween => 'Verdeeld over';

  @override
  String tourMoneyOwesYou(String name, String amount) {
    return '$name is jou $amount schuldig';
  }

  @override
  String get tourMoneyJustYou => 'Alleen jij. Niets te verdelen.';

  @override
  String tourMoneyOverallOwed(String amount) {
    return 'In totaal krijg je $amount';
  }

  @override
  String tourMoneyOverallOwe(String amount) {
    return 'In totaal ben je $amount schuldig';
  }

  @override
  String get tourMoneyOverallSquare => 'In totaal staan jullie quitte';

  @override
  String get tourChoresEyebrow => 'Taken';

  @override
  String get tourChoresHeadline =>
      'Donderdag gaat het vuilnis buiten. Ines is aan de beurt, en ze weet het.';

  @override
  String get tourChoresBody =>
      'Taken rouleren. Vink de jouwe af en hij gaat naar de volgende.';

  @override
  String get tourChoresOverdue => 'Te laat';

  @override
  String get tourChoresDueToday => 'Vandaag';

  @override
  String tourChoresDueIn(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Over $days dagen',
      one: 'Morgen',
    );
    return '$_temp0';
  }

  @override
  String get tourChoresWeekly => 'Wekelijks';

  @override
  String get tourChoresYourTurn => 'Jouw beurt';

  @override
  String tourChoresTurnOf(String name) {
    return '$name is aan de beurt';
  }

  @override
  String tourChoresNext(String name, int days) {
    return 'Daarna: $name, over $days dagen';
  }

  @override
  String get tourFinishHeadline =>
      'Doe het nu met de mensen met wie je echt woont.';

  @override
  String get tourFinishBody =>
      'Maak een account om je huishouden op te zetten en ze uit te nodigen. Gratis voor huishoudens tot 4 personen.';

  @override
  String get tourFinishEmail => 'Doorgaan met e-mail';

  @override
  String get tourSampleYou => 'Jij';

  @override
  String get tourSampleListName => 'Weekendboodschappen';

  @override
  String get tourSampleItemOatMilk => 'Havermelk';

  @override
  String get tourSampleItemBananas => 'Bananen';

  @override
  String get tourSampleItemCoffeeBeans => 'Koffiebonen';

  @override
  String get tourSampleItemDishSoap => 'Afwasmiddel';

  @override
  String get tourSampleItemRice => 'Rijst';

  @override
  String get tourSampleItemToiletPaper => 'Wc-papier';

  @override
  String get tourSampleChoreBins => 'Vuilnis buitenzetten';

  @override
  String get tourSampleChoreBathroom => 'Badkamer schoonmaken';

  @override
  String get tourSampleChorePlants => 'Planten water geven';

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
  String get supporterPerkAccent => 'Accentkleuren om de app jouw app te maken';

  @override
  String get supporterPerkHosting =>
      'Betaalt de servers waarop de gehoste dienst draait';

  @override
  String get supporterBadgeLabel => 'Supporter';

  @override
  String get supporterPurchased => 'Je bent nu supporter. Bedankt!';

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
  String get pushPromptTitle => 'Mis niets van je huis';

  @override
  String get pushPromptBody =>
      'Krijg een seintje als iemand iets op een lijst zet, een taak eraan komt of een uitgave verrekend moet worden. Jij kiest waarover je hoort en je kunt het altijd aanpassen.';

  @override
  String get pushPromptEnable => 'Meldingen inschakelen';

  @override
  String get pushPromptLater => 'Nu niet';

  @override
  String get pushPromptDeniedHint =>
      'Meldingen voor mitlist staan uit. Je kunt ze inschakelen in de instellingen van je telefoon.';

  @override
  String get notifPrefDeviceOffTitle => 'Meldingen staan uit op dit apparaat';

  @override
  String get notifPrefDeviceOffBody =>
      'De huishoudinstellingen hieronder werken pas als dit apparaat meldingen mag tonen.';

  @override
  String get notifPrefDeviceOffAction => 'Inschakelen';

  @override
  String get choreDetailZone => 'Zone';

  @override
  String get choreZoneAll => 'Alle zones';

  @override
  String choreZoneEmpty(String zone) {
    return 'Niets in $zone';
  }

  @override
  String get choreZoneEmptyDesc => 'Geen open taken in deze zone.';

  @override
  String get choreZoneShowAll => 'Alle zones tonen';

  @override
  String get outboxOpAddItemAmount => 'Hoeveelheid toevoegen';

  @override
  String get outboxOpClearItems => 'Lijst leegmaken';

  @override
  String get outboxOpClearCheckedItems => 'Afgevinkte items wissen';

  @override
  String get outboxOpRecordPurchase => 'Aankoop vastleggen';

  @override
  String get outboxOpCreateChore => 'Taak toevoegen';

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
  String get outboxOpUpdateChore => 'Taak bewerken';

  @override
  String get outboxOpDeleteChore => 'Taak verwijderen';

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
  String get outboxOpAddMeal => 'Maaltijd plannen';

  @override
  String get outboxOpUpdateMeal => 'Maaltijd bijwerken';

  @override
  String get outboxOpRemoveMeal => 'Maaltijd verwijderen';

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
  String get shortcutAddItem => 'Artikel toevoegen';

  @override
  String get shortcutScan => 'Scannen';

  @override
  String get shortcutLogExpense => 'Uitgave toevoegen';

  @override
  String get shortcutChoresToday => 'Taken vandaag';

  @override
  String hubStatsOverdueCount(int count) {
    return '$count te laat';
  }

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
  String get hubBalanceYouOweLabel => 'Je bent schuldig';

  @override
  String get hubBalanceOwedToYouLabel => 'Je krijgt';

  @override
  String hubStatsItemsLeft(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Nog $count items',
      one: 'Nog 1 item',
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
  String settlementYouWillPay(String name, String amount) {
    return 'Je betaalt $name $amount';
  }

  @override
  String settlementWillPayYou(String name, String amount) {
    return '$name betaalt jou $amount';
  }

  @override
  String settlementPays(String payer, String payee, String amount) {
    return '$payer betaalt $payee $amount';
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
  String get choreSuggestionBins => 'Vuilnis buiten zetten';

  @override
  String get choreSuggestionBathroom => 'Badkamer schoonmaken';

  @override
  String get choreSuggestionVacuum => 'Stofzuigen';

  @override
  String get choreSuggestionKitchen => 'Aanrecht schoonmaken';

  @override
  String get choreSuggestionPlants => 'Planten water geven';

  @override
  String get choreSuggestionDishwasher => 'Vaatwasser uitruimen';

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
  String needsYouOverdueDays(num days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days dagen te laat',
      one: '1 dag te laat',
    );
    return '$_temp0';
  }

  @override
  String needsYouReminderAt(String time) {
    return 'Vandaag om $time';
  }

  @override
  String get needsYouSettle => 'Verrekenen';

  @override
  String get needsYouOpen => 'Openen';

  @override
  String get needsYouAllCaughtUp => 'Alles bijgewerkt';

  @override
  String get needsYouAllCaughtUpDesc => 'Er ligt nu niets bij jou.';

  @override
  String get needsYouNotSetUp => 'Nog niet ingericht';

  @override
  String get needsYouNotSetUpDesc =>
      'Voeg een lijst, een klusje of een uitgave toe, en alles wat bij jou ligt verschijnt hier.';

  @override
  String get needsYouLoadError => 'Kon niet laden wat bij jou ligt.';

  @override
  String get hubChecklistHouseholdCreated => 'Huishouden aangemaakt';

  @override
  String hubChecklistHouseholdCreatedSub(String name) {
    return '$name is klaar';
  }

  @override
  String get hubChecklistInvite => 'Iemand uitnodigen';

  @override
  String get hubChecklistInviteSub =>
      'Deel een link of code met de mensen met wie je woont';

  @override
  String get hubChecklistListSub =>
      'Boodschappen, to-do\'s, alles om af te vinken';

  @override
  String get hubChecklistChoreSub => 'Iedereen is om de beurt aan de beurt';

  @override
  String get hubChecklistExpenseSub => 'Verdeel het en zie wie wat schuldig is';

  @override
  String hubChecklistCollapsedBar(int done, int total) {
    return 'Snelstart · $done van $total';
  }

  @override
  String get hubChecklistCollapse => 'Snelstart inklappen';

  @override
  String get hubChecklistExpand => 'Snelstart openen';

  @override
  String get hubSoloTitle => 'Je bent hier de enige';

  @override
  String get hubSoloBody =>
      'Lijsten, klusjes en kosten werken het best met het hele huis erbij. Nodig je huisgenoten uit.';

  @override
  String get hubSoloShare => 'Uitnodigingslink delen';

  @override
  String get hubSoloShowCode => 'Code tonen';

  @override
  String authOnboardingCurrency(String code) {
    return 'Valuta: $code';
  }

  @override
  String get authOnboardingCurrencyChange => 'Wijzigen';

  @override
  String get authOnboardingInviteLater => 'Later';

  @override
  String get authOnboardingIntentTitle => 'Wat wil je als eerste regelen?';

  @override
  String get authOnboardingIntentBody =>
      'Het komt als eerste op je checklist op Home.';

  @override
  String get authOnboardingIntentLists => 'Boodschappenlijsten';

  @override
  String get authOnboardingIntentMoney => 'Kosten verdelen';

  @override
  String get authOnboardingIntentChores => 'Klusjes';

  @override
  String get authOnboardingIntentJustLooking => 'Ik kijk alleen even';

  @override
  String get authShowPassword => 'Wachtwoord tonen';

  @override
  String get authHidePassword => 'Wachtwoord verbergen';

  @override
  String hubChecklistJoined(String name) {
    return 'Lid van $name';
  }

  @override
  String get hubChecklistJoinedSub => 'Je hoort nu bij het huishouden';

  @override
  String get hubChecklistTick => 'Vink iets af op een lijst';

  @override
  String get hubChecklistTickSub =>
      'Gekocht of gedaan? Vink het af zodat iedereen het weet';

  @override
  String get hubChecklistDoChore => 'Neem of doe een klusje';

  @override
  String get hubChecklistDoChoreSub =>
      'Vink de jouwe af als je aan de beurt bent';

  @override
  String get hubChecklistBalance => 'Bekijk je saldo';

  @override
  String get hubChecklistBalanceSub => 'Zie bij Geld wie wat schuldig is';

  @override
  String get needsYouNothingYet => 'Nog niets voor jou';

  @override
  String get needsYouNothingYetDesc => 'Hier werkt het huis aan.';

  @override
  String get needsYouNotYourTurn => 'Niet jouw beurt';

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
      one: 'bij $household · 1 persoon',
    );
    return '$_temp0';
  }

  @override
  String welcomeInviteJoin(String household) {
    return 'Word lid van $household om lijsten, klusjes en geld te delen.';
  }

  @override
  String get welcomeInviteExpiredTitle => 'Deze uitnodiging is verlopen';

  @override
  String get welcomeInviteExpiredBody =>
      'Vraag degene die hem stuurde om een nieuwe link.';

  @override
  String activityMemberJoined(String name, String when) {
    return '$name is lid geworden · $when';
  }

  @override
  String get authOnboardingAreasTitle => 'Waarvoor ga je mitlist gebruiken?';

  @override
  String get authOnboardingAreasBody =>
      'Kies er zoveel als je wilt. Je ziet alleen die; zet de rest wanneer je wilt aan onder Jij.';

  @override
  String get authOnboardingAreasKitchen => 'Recepten en maaltijden';

  @override
  String get authOnboardingAreasAll => 'Laat alles zien';

  @override
  String get appAreasTitle => 'Wat je gebruikt';

  @override
  String get appAreasBody =>
      'Verbergen wist niets. Voegt iemand een uitgave met jou toe of ben jij aan de beurt voor een klus, dan verschijnt dat deel toch.';

  @override
  String get appAreasAll => 'Alles';

  @override
  String get hubChecklistLater => 'Later';

  @override
  String get pinwallHubEmptyIntro =>
      'Hier komen notities voor het hele huis. Tik op ‘Alle notities’ om er een op te prikken.';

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
      'Vink artikelen af in de winkel en voeg nieuwe toe met +.';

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
  String get widgetsPageSampleChore1 => 'Vuilnis buiten zetten';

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
  String get widgetPromoShowMe => 'Laat zien hoe';

  @override
  String get widgetPromoNotNow => 'Niet nu';

  @override
  String get listUndoUndoTooltip => 'Ongedaan maken';

  @override
  String get listUndoRedoTooltip => 'Opnieuw';

  @override
  String get listUndoChangedElsewhere =>
      'Iemand anders heeft dit gewijzigd, dus het is niet ongedaan gemaakt';

  @override
  String get listUndoRedoChangedElsewhere =>
      'Iemand anders heeft dit gewijzigd, dus het is niet opnieuw gedaan';

  @override
  String listUndoRestoredItems(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items hersteld',
      one: '1 item hersteld',
    );
    return '$_temp0';
  }

  @override
  String get listUndoCouldNotUndo =>
      'Kon niet ongedaan maken. Probeer het opnieuw.';

  @override
  String get listUndoCouldNotRedo =>
      'Kon niet opnieuw doen. Probeer het opnieuw.';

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
  String get calendarWhosAroundFree => 'Vrij';

  @override
  String get calendarWhosAroundAway => 'Hele dag weg';

  @override
  String calendarWhosAroundBusy(String times) {
    return 'Bezet $times';
  }

  @override
  String get calendarWhosAroundSelectDay => 'Laat zien wie er deze dag is';

  @override
  String get calendarShareHintTitle => 'Zie wanneer iedereen er is';

  @override
  String get calendarShareHintBody =>
      'Deel je Google-, Apple- of Outlook-agenda met het huishouden, alleen als bezette tijden of met titels. Jij kiest wat ze zien.';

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
      'Word lid van een huishouden of maak er een om een agenda te delen.';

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
      'Alle accounts op deze telefoon: Google, iCloud, Outlook en meer. Gelezen op de telefoon; alleen wat je deelt, gaat eruit.';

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
      'Sta mitlist in Instellingen toe je agenda\'s te lezen om agenda\'s van deze telefoon te delen. Of voeg een agendalink toe.';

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
  String get sharedCalendarsOverrideCalendar => 'Agenda-instelling';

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
  String get sharedCalendarsEventPrivate => 'privé';

  @override
  String get sharedCalendarsEventFree => 'gemarkeerd als vrij';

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
      'Tik in de Agenda-app op Agenda\'s en daarna op de infoknop naast de agenda. Zet Openbare agenda aan en kopieer de link. Iedereen met de link kan hem zien; op deze telefoon is \'Agenda\'s op deze telefoon\' privéer.';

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
  String get sharedCalendarsShowMeHow => 'Laat zien hoe';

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
      other: 'Boodschappen klaar, $count artikelen',
      one: 'Boodschappen klaar, 1 artikel',
    );
    return '$_temp0';
  }

  @override
  String scanReviewAddItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count artikelen toevoegen',
      one: '1 artikel toevoegen',
    );
    return '$_temp0';
  }

  @override
  String scanReviewAddItemsToList(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count artikelen aan een lijst toevoegen',
      one: '1 artikel aan een lijst toevoegen',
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
  String get choreNothingOnYouDesc =>
      'Je huishouden heeft klusjes, maar geen zijn aan jou toegewezen.';

  @override
  String get choreSeeEveryonesChores => 'Bekijk ieders klusjes';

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
      one: '1 foto toegevoegd',
    );
    return '$_temp0';
  }

  @override
  String pinwallNothingToLink(String type) {
    String _temp0 = intl.Intl.selectLogic(
      type,
      {
        'chore': 'Nog geen taken om te koppelen.',
        'list': 'Nog geen lijsten om te koppelen.',
        'other': 'Nog geen uitgaven om te koppelen.',
      },
    );
    return '$_temp0';
  }

  @override
  String get welcomePillarLists =>
      'Iedereen voegt toe, wie in de winkel is koopt.';

  @override
  String get welcomePillarMoney => 'Deel kosten en zie wie wat schuldig is.';

  @override
  String get welcomePillarChores =>
      'Taken rouleren, iedereen weet wie aan de beurt is.';

  @override
  String get welcomePillarKitchen =>
      'Plan maaltijden en kook met gedeelde recepten.';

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
  String get notifPrefSectionWhat => 'Waarover we je laten weten';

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
      one: '1 item toevoegen aan $list',
    );
    return '$_temp0';
  }

  @override
  String get expenseRowYouPaid => 'Jij betaalde';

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
  String scanReviewReadAs(String text) {
    return 'Gelezen als \"$text\"';
  }

  @override
  String recipeDetailIngredientCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ingrediënten',
      one: '1 ingrediënt',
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
  String get loadErrorChores => 'Taken konden niet worden geladen';

  @override
  String get loadErrorCalendar => 'De agenda kon niet worden geladen';
}
