// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get commonCancel => 'Abbrechen';

  @override
  String get commonDelete => 'Löschen';

  @override
  String get commonRetry => 'Erneut versuchen';

  @override
  String get commonSave => 'Speichern';

  @override
  String get commonBack => 'Zurück';

  @override
  String get commonClose => 'Schließen';

  @override
  String get commonNotNow => 'Nicht jetzt';

  @override
  String get commonDone => 'Fertig';

  @override
  String get commonUndo => 'Rückgängig';

  @override
  String get commonAdd => 'Hinzufügen';

  @override
  String get commonConfirm => 'Bestätigen';

  @override
  String get commonSearch => 'Suchen';

  @override
  String get commonRemove => 'Entfernen';

  @override
  String get commonDismiss => 'Ausblenden';

  @override
  String get commonClear => 'Leeren';

  @override
  String get commonChange => 'Ändern';

  @override
  String get commonCreate => 'Erstellen';

  @override
  String get commonRename => 'Umbenennen';

  @override
  String get commonArchive => 'Archivieren';

  @override
  String get commonOptions => 'Optionen';

  @override
  String get commonName => 'Name';

  @override
  String get commonDescription => 'Beschreibung';

  @override
  String get commonCopy => 'Kopieren';

  @override
  String get commonListName => 'Listenname';

  @override
  String get commonSaving => 'Wird gespeichert…';

  @override
  String get commonAdding => 'Wird hinzugefügt…';

  @override
  String get commonDeleting => 'Wird gelöscht…';

  @override
  String get commonNoHousehold => 'Noch kein Haushalt';

  @override
  String get commonCreateJoinHousehold =>
      'Erstelle einen Haushalt oder tritt einem bei, bevor du Einträge hinzufügst.';

  @override
  String get commonGoToHouseholds => 'Zu den Haushalten';

  @override
  String get commonSomethingWentWrong => 'Etwas ist schiefgegangen';

  @override
  String get commonFailedToLoad =>
      'Laden fehlgeschlagen. Bitte versuche es erneut.';

  @override
  String get commonCheckConnection =>
      'Überprüfe deine Verbindung und versuche es erneut.';

  @override
  String get commonClearSearch => 'Suche löschen';

  @override
  String commonMember(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Mitglieder',
      one: '$count Mitglied',
    );
    return '$_temp0';
  }

  @override
  String commonItemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge',
      one: '$count Eintrag',
    );
    return '$_temp0';
  }

  @override
  String get integrationsTitle => 'Integrationen';

  @override
  String get homeAssistantTitle => 'Home Assistant';

  @override
  String get homeAssistantDescription =>
      'Verbinde deinen Haushalt mit Dashboards, Sprachsteuerung und Automationen.';

  @override
  String get homeAssistantConnections => 'Verbindungen';

  @override
  String get homeAssistantNoConnections =>
      'Noch keine Home-Assistant-Verbindungen.';

  @override
  String get homeAssistantCreateConnection => 'Verbindung erstellen';

  @override
  String get homeAssistantConnectionName => 'Name der Verbindung';

  @override
  String get homeAssistantConnectionNameHint => 'Home Assistant';

  @override
  String get homeAssistantHouseholds => 'Haushalte';

  @override
  String get homeAssistantPermissions => 'Berechtigungen';

  @override
  String get homeAssistantWriteAccess =>
      'Home Assistant darf Änderungen vornehmen';

  @override
  String get homeAssistantFinanceAccess => 'Finanzdaten einbeziehen';

  @override
  String get homeAssistantTokenTitle => 'Verbindungstoken';

  @override
  String get homeAssistantTokenBody =>
      'Kopiere dieses Token jetzt in Home Assistant. Aus Sicherheitsgründen kann mitlist es nicht erneut anzeigen.';

  @override
  String get homeAssistantTokenCopied => 'Verbindungstoken kopiert';

  @override
  String get homeAssistantRevoke => 'Verbindung widerrufen';

  @override
  String get homeAssistantRevokeConfirm =>
      'Home Assistant wird sofort getrennt. Du kannst später eine neue Verbindung erstellen.';

  @override
  String get homeAssistantRevoked => 'Widerrufen';

  @override
  String get homeAssistantNeverUsed => 'Nie verwendet';

  @override
  String homeAssistantLastUsed(String date) {
    return 'Zuletzt verwendet: $date';
  }

  @override
  String get homeAssistantSelectHousehold =>
      'Wähle mindestens einen Haushalt aus.';

  @override
  String get homeAssistantRevokedSuccess =>
      'Home-Assistant-Verbindung widerrufen';

  @override
  String get homeAssistantLoadFailed =>
      'Home-Assistant-Verbindungen konnten nicht geladen werden.';

  @override
  String get homeAssistantReadOnly => 'Nur lesen';

  @override
  String get homeAssistantReadWrite => 'Lesen und Schreiben';

  @override
  String get welcomeTagline => 'List zum Mitleben.';

  @override
  String get welcomeSignIn => 'Anmelden';

  @override
  String get welcomeGuestLoading => 'Wird eingerichtet…';

  @override
  String get welcomeContinueAsGuest => 'Als Gast fortfahren';

  @override
  String get welcomeInviteHeadline => 'Du bist eingeladen';

  @override
  String get welcomeInviteSubtitle =>
      'Tritt dem Haushalt bei, um Listen, Aufgaben und Ausgaben zu teilen.';

  @override
  String get welcomeGuestFootnote =>
      'Kein Konto nötig. Leg später eins an, um deine Daten zu behalten.';

  @override
  String get hubAppBarTitle => 'Start';

  @override
  String get hubHouseholdsSheetTitle => 'Haushalte';

  @override
  String hubSwitchToHousehold(String name) {
    return 'Zu $name wechseln';
  }

  @override
  String get hubCreateHousehold => 'Haushalt erstellen';

  @override
  String get hubJoinHousehold => 'Haushalt beitreten';

  @override
  String get hubInviteToHousehold => 'In den Haushalt einladen';

  @override
  String get hubHouseholdSettings => 'Haushaltseinstellungen';

  @override
  String get hubQuickAdd => 'Schnell hinzufügen';

  @override
  String get hubLoadErrorTitle => 'Dein Haushalt konnte nicht geladen werden';

  @override
  String get hubCalendarTooltip => 'Kalender';

  @override
  String get myHouseholdsTitle => 'Meine Haushalte';

  @override
  String get groupsJoinWithCode => 'Mit Code beitreten';

  @override
  String get groupsFailedLoad => 'Haushalte konnten nicht geladen werden';

  @override
  String get groupsFailedMore =>
      'Weitere Haushalte konnten nicht geladen werden';

  @override
  String get groupsEmptyTitle => 'Noch keine Haushalte';

  @override
  String get groupsEmptyDesc =>
      'Erstelle einen, um dein Zuhause zu organisieren.';

  @override
  String get groupsCreateHousehold => 'Haushalt erstellen';

  @override
  String get choreAppBarTitle => 'Aufgaben';

  @override
  String get choreManageZones => 'Bereiche verwalten';

  @override
  String get choreAddChore => 'Aufgabe hinzufügen';

  @override
  String get choreAddHouseholds => 'Haushalte';

  @override
  String get choreNoHouseholdTitle => 'Noch kein Haushalt';

  @override
  String get choreNoHouseholdDesc =>
      'Erstelle einen Haushalt oder tritt einem bei, bevor du Aufgaben hinzufügst.';

  @override
  String get choreGoToHouseholds => 'Zu den Haushalten';

  @override
  String get choreNoChoresTitle => 'Noch keine Aufgaben';

  @override
  String get choreNoChoresDesc =>
      'Behalte wiederkehrende Aufgaben im Blick und verteile sie im Haushalt.';

  @override
  String get choreAddAChore => 'Aufgabe hinzufügen';

  @override
  String get choreSectionThisWeek => 'Diese Woche';

  @override
  String get choreSectionLater => 'Später';

  @override
  String choreDoneSnackbar(String choreTitle) {
    return '$choreTitle erledigt';
  }

  @override
  String get choreLedgerSomeone => 'Jemand';

  @override
  String choreMovedToTomorrowSnackbar(String choreTitle) {
    return '$choreTitle auf morgen verschoben';
  }

  @override
  String choreUndoneSnackbar(String choreTitle) {
    return '$choreTitle ist wieder offen';
  }

  @override
  String get choreWhoEveryone => 'Alle';

  @override
  String choreWhoAlways(String name) {
    return 'Immer $name';
  }

  @override
  String choreWhoAmongSelected(int count) {
    return 'Geht reihum unter den $count Personen, die du gewählt hast.';
  }

  @override
  String get choreWhoOrderLabel => 'Reihenfolge';

  @override
  String get choreFailedComplete =>
      'Aufgabe konnte nicht abgeschlossen werden. Bitte versuche es erneut.';

  @override
  String get choreFailedUndo =>
      'Erledigung konnte nicht rückgängig gemacht werden. Bitte versuche es erneut.';

  @override
  String get choreFailedUpdateSubtask =>
      'Teilaufgabe konnte nicht aktualisiert werden. Bitte versuche es erneut.';

  @override
  String get choreFailedAddSubtask =>
      'Teilaufgabe konnte nicht hinzugefügt werden. Bitte versuche es erneut.';

  @override
  String get choreCreateListFirst => 'Erstelle zuerst eine Einkaufsliste.';

  @override
  String get choreFailedAddSupplies =>
      'Material konnte nicht hinzugefügt werden. Bitte versuche es erneut.';

  @override
  String get choreFailedReschedule =>
      'Aufgabe konnte nicht neu geplant werden. Bitte versuche es erneut.';

  @override
  String get choreStatusDone => 'Erledigt';

  @override
  String get choreYourTurn => 'Du bist dran';

  @override
  String choreSomeonesTurn(String name) {
    return '$name ist dran';
  }

  @override
  String get choreRefreshFailed =>
      'Aktualisierung fehlgeschlagen. Gespeicherte Aufgaben werden angezeigt.';

  @override
  String choreSupplySingular(num count) {
    return '$count Material';
  }

  @override
  String choreSupplyPlural(num count) {
    return '$count Materialien';
  }

  @override
  String get choreFrequencyHourly => 'Stündlich';

  @override
  String get choreFrequencyDaily => 'Täglich';

  @override
  String get choreFrequencyWeekly => 'Wöchentlich';

  @override
  String get choreFrequencyMonthly => 'Monatlich';

  @override
  String get choreFrequencyYearly => 'Jährlich';

  @override
  String get choreFrequencyAsNeeded => 'Nach Bedarf';

  @override
  String get choreFrequencyOneOff => 'Einmalig';

  @override
  String choreEveryHours(num count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Alle $countString Stunden',
      one: 'Jede Stunde',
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
      other: 'Alle $countString Tage',
      one: 'Jeden Tag',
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
      other: 'Alle $countString Wochen',
      one: 'Jede Woche',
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
      other: 'Alle $countString Monate',
      one: 'Jeden Monat',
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
      other: 'Alle $countString Jahre',
      one: 'Jedes Jahr',
    );
    return '$_temp0';
  }

  @override
  String choreMarkDone(String title) {
    return '$title als erledigt markieren';
  }

  @override
  String get choreCreationTitle => 'Aufgabe hinzufügen';

  @override
  String get choreEditTitle => 'Aufgabe bearbeiten';

  @override
  String get choreEditSaved => 'Aufgabe aktualisiert';

  @override
  String get choreCreationNameHint => 'Name der Aufgabe';

  @override
  String get choreCreationZoneLabel => 'Bereich';

  @override
  String get choreCreationZoneManageHint =>
      'Zum Entfernen lange auf einen Bereich drücken';

  @override
  String get choreCreationRemoveZoneTitle => 'Bereich entfernen?';

  @override
  String choreCreationRemoveZoneBody(String zone) {
    return '$zone wird beim Anlegen von Aufgaben nicht mehr angeboten. Aufgaben, die ihn bereits nutzen, behalten ihn.';
  }

  @override
  String get choreCreationMoreOptions => 'Weitere Optionen';

  @override
  String get choreCreationAssignLabel => 'Wer';

  @override
  String get choreCreationAssignTakeTurns => 'Abwechselnd';

  @override
  String get choreCreationAssignLeastDone => 'Am seltensten';

  @override
  String get choreCreationAssignAlphabetical => 'Alphabetisch';

  @override
  String get choreCreationAssignRandom => 'Zufällig';

  @override
  String get choreCreationAssignHintTurns =>
      'Wechselt jedes Mal zur nächsten Person.';

  @override
  String get choreCreationAssignHintAlpha =>
      'Reihum in alphabetischer Reihenfolge der Namen.';

  @override
  String get choreCreationAssignHintLeast =>
      'Geht an die Person, die sie am seltensten gemacht hat.';

  @override
  String get choreCreationAssignHintRandom =>
      'Wählt jedes Mal zufällig jemanden aus.';

  @override
  String get choreCreationLogWhenDone => 'Nur aufzeichnen, nicht abhaken';

  @override
  String get choreCreationLogWhenDoneHelper =>
      'Hält das Datum fest, ohne sie abzuhaken. Gut für Aufgaben, deren Verlauf du sehen willst.';

  @override
  String get choreCreationRollOver => 'Verschieben, wenn verpasst';

  @override
  String get choreCreationRollOverHelper =>
      'Kommt niemand dazu, geht es am nächsten Termin weiter, statt liegen zu bleiben.';

  @override
  String get choreCreationNotesHint =>
      'Notizen (optional): Schritte, Erinnerungen, alles Nützliche';

  @override
  String get choreCreationChoreAdded => 'Aufgabe hinzugefügt';

  @override
  String get choreCreationJoinFirst =>
      'Erstelle zuerst einen Haushalt oder tritt einem bei.';

  @override
  String get choreDayMon => 'Mo';

  @override
  String get choreDayTue => 'Di';

  @override
  String get choreDayWed => 'Mi';

  @override
  String get choreDayThu => 'Do';

  @override
  String get choreDayFri => 'Fr';

  @override
  String get choreDaySat => 'Sa';

  @override
  String get choreDaySun => 'So';

  @override
  String get choreDetailSubtasks => 'Teilaufgaben';

  @override
  String get choreDetailNewSubtask => 'Neue Teilaufgabe';

  @override
  String get choreDetailSupplies => 'Material';

  @override
  String get choreDetailMarkDone => 'Abhaken';

  @override
  String get choreDetailUndoLast => 'Letzte Runde zurücknehmen';

  @override
  String get choreDetailDeleteTitleDialog => 'Aufgabe löschen';

  @override
  String get choreDetailDeleteBody =>
      'Die Aufgabe und ihr Verlauf werden endgültig gelöscht.';

  @override
  String get choreDetailDeleteSubtask => 'Teilaufgabe löschen';

  @override
  String get choreDetailSubtaskMarkNotDone =>
      'Teilaufgabe als unerledigt markieren';

  @override
  String get choreDetailSubtaskMarkDone => 'Teilaufgabe als erledigt markieren';

  @override
  String get recipeAppBarTitle => 'Küche';

  @override
  String get recipeSearchHint => 'Rezept, Tag, Zutat';

  @override
  String get recipeSortLabel => 'Rezepte sortieren';

  @override
  String get recipeSortNewest => 'Neueste';

  @override
  String get recipeSortOldest => 'Älteste';

  @override
  String get recipeSortAZ => 'A-Z';

  @override
  String get recipeSortMostCooked => 'Am häufigsten gekocht';

  @override
  String get recipeFavourite => 'Favorit';

  @override
  String recipeCookedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count-mal gekocht',
      one: 'Einmal gekocht',
    );
    return '$_temp0';
  }

  @override
  String recipeCookedLast(String when) {
    return 'zuletzt $when';
  }

  @override
  String recipeCookedDaysAgo(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'vor $days Tagen',
      one: 'gestern',
      zero: 'heute',
    );
    return '$_temp0';
  }

  @override
  String recipeCookedWeeksAgo(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'vor $weeks Wochen',
      one: 'vor einer Woche',
    );
    return '$_temp0';
  }

  @override
  String recipeCookedMonthsAgo(int months) {
    String _temp0 = intl.Intl.pluralLogic(
      months,
      locale: localeName,
      other: 'vor $months Monaten',
      one: 'vor einem Monat',
    );
    return '$_temp0';
  }

  @override
  String get recipeAddRecipe => 'Rezept hinzufügen';

  @override
  String get recipeFailedLoad => 'Deine Küche konnte nicht geladen werden';

  @override
  String get recipeFailedMore =>
      'Die übrigen Rezepte konnten nicht geladen werden';

  @override
  String get recipeBuildKitchen => 'Richte deine Küche ein';

  @override
  String get recipeBuildKitchenDesc =>
      'Importiere Rezepte, sortiere sie in Kochbücher, plane Mahlzeiten und mach aus der Woche eine Einkaufsliste.';

  @override
  String get recipeNoMatchTitle => 'Keine passenden Rezepte';

  @override
  String get recipeNoMatchDesc =>
      'Versuch eine andere Suche oder einen anderen Filter.';

  @override
  String get recipeShowAllRecipes => 'Alle Rezepte anzeigen';

  @override
  String recipeCountLabel(num visible, num total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total Rezepten',
      one: '$total Rezept',
    );
    return '$visible von $_temp0';
  }

  @override
  String get recipeFilterAll => 'Alle';

  @override
  String get recipeFilterShared => 'Geteilt';

  @override
  String get recipeFilterPrivate => 'Privat';

  @override
  String recipeImageSemantics(String title) {
    return 'Bild von $title';
  }

  @override
  String recipeMinLabel(num minutes) {
    return '$minutes Min.';
  }

  @override
  String recipeServesLabel(num servings) {
    String _temp0 = intl.Intl.pluralLogic(
      servings,
      locale: localeName,
      other: 'Für $servings Portionen',
      one: 'Für $servings Portion',
    );
    return '$_temp0';
  }

  @override
  String get recipeAddToList => 'Zur Liste hinzufügen';

  @override
  String get recipeAddOnlyMissing => 'Nur Fehlendes hinzufügen';

  @override
  String recipeAddMissingAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fehlende Zutaten hinzugefügt',
      one: '$count fehlende Zutat hinzugefügt',
      zero: 'Nichts fehlt, alles da',
    );
    return '$_temp0';
  }

  @override
  String get cookbooksTitle => 'Kochbücher';

  @override
  String get cookbooksEmptyTitle => 'Noch keine Kochbücher';

  @override
  String get cookbooksEmptyDesc =>
      'Sortiere deine Rezepte in Kochbücher, dann findest du sie schneller.';

  @override
  String get cookbooksAdd => 'Neues Kochbuch';

  @override
  String get cookbooksSheetTitle => 'Neues Kochbuch';

  @override
  String get cookbooksFieldName => 'Name';

  @override
  String get cookbooksValidationName => 'Gib einen Kochbuchnamen ein';

  @override
  String get cookbooksCouldNotCreate => 'Kochbuch konnte nicht erstellt werden';

  @override
  String get cookbooksCouldNotRename =>
      'Kochbuch konnte nicht umbenannt werden';

  @override
  String get cookbooksCouldNotDelete => 'Kochbuch konnte nicht gelöscht werden';

  @override
  String get cookbooksDeleteTitle => 'Kochbuch löschen?';

  @override
  String get cookbooksDeleteBody =>
      'Das Kochbuch wird gelöscht. Deine Rezepte bleiben in deiner Küche.';

  @override
  String cookbooksRecipeCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Rezepte',
      one: '$count Rezept',
      zero: 'Keine Rezepte',
    );
    return '$_temp0';
  }

  @override
  String get cookbooksNoHouseholdDesc =>
      'Tritt einem Haushalt bei oder erstelle einen, um Kochbücher anzulegen.';

  @override
  String get cookbookDetailEmptyTitle => 'Hier gibt es noch keine Rezepte';

  @override
  String get cookbookDetailEmptyDesc =>
      'Füge Rezepte zu diesem Kochbuch hinzu, um sie hier zu sehen.';

  @override
  String get cookbookDetailAddRecipes => 'Rezepte hinzufügen';

  @override
  String get cookbookAddRecipesSheetTitle => 'Rezepte hinzufügen';

  @override
  String get cookbookRemoveRecipe => 'Aus Kochbuch entfernen';

  @override
  String get cookbookRecipeRemoved => 'Aus Kochbuch entfernt';

  @override
  String cookbookRecipesAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Rezepte hinzugefügt',
      one: '$count Rezept hinzugefügt',
    );
    return '$_temp0';
  }

  @override
  String recipeRatingLabel(String rating, num count) {
    return '$rating ($count)';
  }

  @override
  String get recipeCreationTitle => 'Neues Rezept';

  @override
  String get recipeCreationStartHeadline => 'Womit fängst du an?';

  @override
  String get recipeCreationMoreDetails => 'Weitere Angaben';

  @override
  String get recipeCreationImportURL => 'Link oder Rezept einfügen';

  @override
  String get recipeCreationImportURLDesc =>
      'Füge einen Link, eine Videobeschreibung oder ein Rezept ein, das dir jemand geschickt hat';

  @override
  String get recipeCreationTypeItIn => 'Selbst eintippen';

  @override
  String get recipeCreationTypeItInDesc =>
      'Beginne mit einem Titel und füge später Zutaten hinzu';

  @override
  String get recipeCreationFromPhoto => 'Foto einlesen';

  @override
  String get recipeCreationFromPhotoDesc =>
      'Fotografiere eine Rezeptkarte oder Kochbuchseite. Der Text wird auf diesem Gerät gelesen und nirgendwohin gesendet';

  @override
  String get recipePhotoTitle => 'Rezept fotografieren';

  @override
  String get recipePhotoReading => 'Rezept wird gelesen…';

  @override
  String get recipePhotoNothingFound =>
      'Auf dem Foto ist kein Rezept zu erkennen. Versuch es näher dran und gerade von oben.';

  @override
  String recipePhotoRead(int ingredients, int steps) {
    String _temp0 = intl.Intl.pluralLogic(
      ingredients,
      locale: localeName,
      other: '$ingredients Zutaten',
      one: '$ingredients Zutat',
    );
    String _temp1 = intl.Intl.pluralLogic(
      steps,
      locale: localeName,
      other: '$steps Schritte',
      one: '$steps Schritt',
    );
    return '$_temp0 und $_temp1 gelesen. Prüfe sie vor dem Speichern.';
  }

  @override
  String get receiptScanTitle => 'Beleg fotografieren';

  @override
  String get receiptScanReading => 'Beleg wird gelesen…';

  @override
  String get receiptScanNoTotal =>
      'Auf dem Beleg ist keine Summe zu finden. Gib den Betrag selbst ein.';

  @override
  String get receiptScanCheckTotal =>
      'Die Posten auf dem Beleg ergeben nicht die Summe. Prüfe Betrag und Notizen.';

  @override
  String get receiptRememberPurchases => 'Einkauf merken';

  @override
  String receiptRememberPurchasesDesc(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Artikel, die ihr sonst kauft, als gekauft zählen',
      one: '$count Artikel, den ihr sonst kauft, als gekauft zählen',
    );
    return '$_temp0, für Nachkauf und Vorschläge';
  }

  @override
  String receiptTickListItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge',
      one: '$count Eintrag',
    );
    return '$_temp0 auf euren Listen abhaken';
  }

  @override
  String get recipeCreationURLInput => 'Link oder Rezepttext';

  @override
  String get recipeCreationURLHint =>
      'Link, Videobeschreibung oder ganzes Rezept einfügen';

  @override
  String get recipeCreationFetching => 'Wird abgerufen…';

  @override
  String get recipeCreationFetchDetails => 'Details abrufen';

  @override
  String get recipeCreationChooseImage => 'Bild auswählen';

  @override
  String recipeCreationSelectImage(num index) {
    return 'Bild $index auswählen';
  }

  @override
  String get recipeCreationTitleInput => 'Rezepttitel';

  @override
  String get recipeCreationTitleHint => 'Sonntagspfannkuchen';

  @override
  String get recipeCreationDiscardTitle => 'Rezept verwerfen?';

  @override
  String get recipeCreationDiscardBody =>
      'Du hast ungespeicherte Inhalte in diesem Rezept.';

  @override
  String get recipeCreationKeepEditing => 'Weiter bearbeiten';

  @override
  String get recipeCreationDiscard => 'Verwerfen';

  @override
  String recipeListItemNote(String title) {
    return 'Aus dem Rezept: $title';
  }

  @override
  String recipeCreationImportedCounts(int ingredients, int steps) {
    String _temp0 = intl.Intl.pluralLogic(
      ingredients,
      locale: localeName,
      other: '$ingredients Zutaten',
      one: '$ingredients Zutat',
      zero: 'Keine Zutaten',
    );
    String _temp1 = intl.Intl.pluralLogic(
      steps,
      locale: localeName,
      other: '$steps Schritte',
      one: '$steps Schritt',
      zero: 'keine Schritte',
    );
    return '$_temp0 und $_temp1 importiert';
  }

  @override
  String get recipeImportWhenOnline => 'Später importieren';

  @override
  String recipeImportQueued(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count Links gespeichert. Die Rezepte werden importiert, sobald du online bist.',
      one:
          'Link gespeichert. Das Rezept wird importiert, sobald du online bist.',
    );
    return '$_temp0';
  }

  @override
  String recipeImportQueueImported(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Rezepte aus gespeicherten Links importiert.',
      one: '$count Rezept aus einem gespeicherten Link importiert.',
    );
    return '$_temp0';
  }

  @override
  String recipeImportQueueSavedAsLinks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count Seiten konnten nicht gelesen werden und sind als Links gespeichert.',
      one:
          '$count Seite konnte nicht gelesen werden und ist als Link gespeichert.',
    );
    return '$_temp0';
  }

  @override
  String get recipeCreationCouldNotFetch =>
      'Details konnten von diesem Link nicht abgerufen werden.';

  @override
  String get recipeImportVideoNoRecipe =>
      'Dieses Video hat kein geschriebenes Rezept. Kopiere die Beschreibung und füge sie hier ein.';

  @override
  String get recipeImportPasteCaption => 'Beschreibung einfügen';

  @override
  String get recipeImportCopyCaptionFirst =>
      'Noch nichts zum Einfügen. Kopiere zuerst die Beschreibung des Videos.';

  @override
  String get recipeImportTextNoRecipe =>
      'In diesem Text wurde kein Rezept gefunden.';

  @override
  String get recipeImportTextUnsupported =>
      'Dieser Server kann eingefügte Rezepte noch nicht lesen. Füge einen Link ein oder tippe das Rezept ab.';

  @override
  String get recipeImportTextReadOnDevice =>
      'Dieser Server kann eingefügte Rezepte noch nicht lesen, deshalb hat die App den Text gelesen. Prüfe das Ergebnis.';

  @override
  String get recipeImportTextReadOffline =>
      'Du bist offline, deshalb hat die App den Text gelesen. Prüfe das Ergebnis.';

  @override
  String recipeImportQueueVideos(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count Videos haben kein geschriebenes Rezept und sind mit ihren Links gespeichert.',
      one:
          '$count Video hat kein geschriebenes Rezept und ist mit seinem Link gespeichert.',
    );
    return '$_temp0';
  }

  @override
  String get recipeCreationCreated => 'Rezept erstellt';

  @override
  String get recipeCreationCouldNotCreate =>
      'Rezept konnte nicht erstellt werden.';

  @override
  String get recipeCreationImportedTitle => 'Importiertes Rezept';

  @override
  String recipeCreationFromHost(String host) {
    return 'Rezept von $host';
  }

  @override
  String get recipeCreationNotesInput => 'Notizen';

  @override
  String get recipeCreationNotesHint => 'Was macht dieses Rezept besonders?';

  @override
  String get recipeCreationPrepLabel => 'Vorbereitung (Min.)';

  @override
  String get recipeCreationCookLabel => 'Kochen (Min.)';

  @override
  String get recipeCreationServingsLabel => 'Portionen';

  @override
  String get recipeCreationTagsInput => 'Tags';

  @override
  String get recipeCreationTagsHint => 'schnell, vegetarisch';

  @override
  String get recipeCreationSaveForHousehold => 'Für den Haushalt speichern';

  @override
  String get recipeCreationSaveForHouseholdPrivate =>
      'Vorerst privat. Du kannst es später teilen.';

  @override
  String get recipeCreationIngredients => 'Zutaten';

  @override
  String get recipeCreationIngredientsHelper => 'Eine Zutat pro Zeile.';

  @override
  String get recipeCreationAddIngredient => 'Zutat hinzufügen';

  @override
  String get recipeCreationIngredientHint => '200 g Mehl';

  @override
  String get recipeCreationSteps => 'Schritte';

  @override
  String get recipeCreationStepsHelper =>
      'Halte jeden Schritt so kurz, dass man ihm beim Kochen folgen kann.';

  @override
  String get recipeCreationAddStep => 'Schritt hinzufügen';

  @override
  String get recipeCreationStepHint => 'Teig verrühren';

  @override
  String get recipeCreationNutritionInput => 'Nährwerte';

  @override
  String get recipeCreationNutritionHint =>
      '520 kcal, 24 g Eiweiß, ballaststoffreich';

  @override
  String get recipeCreationCreating => 'Wird erstellt…';

  @override
  String get recipeCreationCreateRecipe => 'Rezept erstellen';

  @override
  String get recipeDetailEdit => 'Bearbeiten';

  @override
  String get recipeEditTitle => 'Rezept bearbeiten';

  @override
  String get recipeEditSaved => 'Rezept gespeichert';

  @override
  String get recipeEditCouldNotSave =>
      'Rezept konnte nicht gespeichert werden.';

  @override
  String get recipeEditContentNeedsServerUpdate =>
      'Zutaten und Schritte lassen sich ändern, sobald dieser Server aktualisiert ist.';

  @override
  String recipeCreationRemoveIngredient(int index) {
    return 'Zutat $index entfernen';
  }

  @override
  String recipeCreationRemoveStep(int index) {
    return 'Schritt $index entfernen';
  }

  @override
  String get recipeDetailTitle => 'Rezept';

  @override
  String get recipeDetailDeleteTooltip => 'Rezept löschen';

  @override
  String get recipeDetailAddToList => 'Zur Liste hinzufügen';

  @override
  String get recipeDetailCook => 'Kochen';

  @override
  String get recipeDetailGone => 'Dieses Rezept gibt es nicht mehr';

  @override
  String get recipeDetailGoneDesc =>
      'Es wurde gelöscht oder nicht mit dir geteilt.';

  @override
  String get pageNotFoundTitle => 'Diese Seite gibt es nicht';

  @override
  String get pageNotFoundDesc =>
      'Der Link ist vielleicht alt oder falsch geschrieben.';

  @override
  String get recipeDetailCouldNotLoad =>
      'Dieses Rezept konnte nicht geladen werden';

  @override
  String get recipeDetailDeleteTitle => 'Rezept löschen';

  @override
  String get recipeDetailDeleteBody =>
      'Das Rezept wird endgültig gelöscht. Das lässt sich nicht rückgängig machen.';

  @override
  String get recipeDetailSharedLabel => 'Geteilt';

  @override
  String get recipeDetailPrivateLabel => 'Nur du';

  @override
  String recipeDetailBy(String author) {
    return 'Von $author';
  }

  @override
  String get recipeDetailTotal => 'Gesamt';

  @override
  String get recipeDetailPrep => 'Vorbereitung';

  @override
  String get recipeDetailServings => 'Portionen';

  @override
  String get recipeDetailUpdated => 'Aktualisiert';

  @override
  String get recipeDetailNutrition => 'Nährwerte';

  @override
  String get recipeNutritionPerServing => 'Nährwerte pro Portion';

  @override
  String recipeNutritionPerServingSize(String size) {
    return 'Nährwerte pro Portion ($size)';
  }

  @override
  String recipeNutritionPer(String size) {
    return 'Nährwerte pro $size';
  }

  @override
  String recipeNutritionProtein(String amount) {
    return '$amount Eiweiß';
  }

  @override
  String recipeNutritionCarbs(String amount) {
    return '$amount Kohlenhydrate';
  }

  @override
  String recipeNutritionFat(String amount) {
    return '$amount Fett';
  }

  @override
  String recipeNutritionSaturated(String amount) {
    return '$amount gesättigte Fettsäuren';
  }

  @override
  String recipeNutritionSugar(String amount) {
    return '$amount Zucker';
  }

  @override
  String recipeNutritionFiber(String amount) {
    return '$amount Ballaststoffe';
  }

  @override
  String recipeNutritionSodium(String amount) {
    return '$amount Natrium';
  }

  @override
  String recipeNutritionCholesterol(String amount) {
    return '$amount Cholesterin';
  }

  @override
  String get recipeDetailEquipment => 'Utensilien';

  @override
  String get recipeDetailIngredients => 'Zutaten';

  @override
  String get recipeDetailSteps => 'Schritte';

  @override
  String get recipeDetailWatchVideo => 'Video ansehen';

  @override
  String get recipeDetailWatchVideoSemantics => 'Rezeptvideo ansehen';

  @override
  String get recipeDetailViewOriginal => 'Originalrezept anzeigen';

  @override
  String get recipeDetailViewOriginalSemantics =>
      'Originalrezept im Browser anzeigen';

  @override
  String get cookModeCouldNotLoad =>
      'Dieses Rezept konnte nicht geladen werden';

  @override
  String get cookModeClose => 'Schließen';

  @override
  String get cookModeDecreaseServings => 'Portionen verringern';

  @override
  String get cookModeIncreaseServings => 'Portionen erhöhen';

  @override
  String get cookModeStartCooking => 'Kochen starten';

  @override
  String get cookModeGathered => 'bereitgelegt';

  @override
  String get cookModeNotGathered => 'nicht bereitgelegt';

  @override
  String cookModeStepOf(num step, num total) {
    return 'Schritt $step von $total';
  }

  @override
  String get cookModeExitTooltip => 'Kochmodus verlassen';

  @override
  String get cookModeLeaveTitle => 'Kochen beenden?';

  @override
  String get cookModeLeaveBody => 'Deine laufenden Timer werden gestoppt.';

  @override
  String get cookModeLeaveConfirm => 'Beenden';

  @override
  String get cookModeKeepCooking => 'Weiterkochen';

  @override
  String get cookModeTimerDone => 'Timer abgelaufen';

  @override
  String get cookModeDoneArrow => 'Nächster Schritt';

  @override
  String get cookModeFinish => 'Abschließen';

  @override
  String cookModeStepLabel(num number) {
    return 'Schritt $number';
  }

  @override
  String cookModeStepDone(num number) {
    return 'Schritt $number erledigt. Zum erneuten Ansehen tippen';
  }

  @override
  String cookModeCurrentStep(num number) {
    return 'Aktueller Schritt $number';
  }

  @override
  String cookModeStepJump(num number, String description) {
    return 'Schritt $number: $description. Tippen, um zu diesem Schritt zu springen';
  }

  @override
  String cookModeBackToStep(num step) {
    return 'Zurück zu Schritt $step';
  }

  @override
  String get cookModeShowIngredients => 'Zutaten anzeigen';

  @override
  String get cookModeIngredients => 'Zutaten';

  @override
  String get cookModeFinished => 'Fertig. Guten Appetit';

  @override
  String get cookModeRecordedCooked => 'Als gekocht vermerkt';

  @override
  String get cookModeCouldNotRecord =>
      'Das Kochen konnte nicht vermerkt werden.';

  @override
  String get cookModeFinishCooking => 'Kochen beenden';

  @override
  String get cookModeAdvanceStep => 'Fertig, zum nächsten Schritt';

  @override
  String get expenseAppBarTitle => 'Geld';

  @override
  String get expenseScanReceiptTooltip => 'Beleg scannen';

  @override
  String get expenseAddExpense => 'Ausgabe hinzufügen';

  @override
  String get expenseSettleUp => 'Ausgleichen';

  @override
  String get expenseYouAreOwed => 'Du bekommst';

  @override
  String get expenseYouOwe => 'Du schuldest';

  @override
  String get expenseAllSquare => 'Ausgeglichen';

  @override
  String expenseSuggestedPayments(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count vorgeschlagene Zahlungen',
      one: '$count vorgeschlagene Zahlung',
    );
    return '$_temp0 zum Ausgleichen';
  }

  @override
  String expenseOpenBalances(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count offene Salden',
      one: '$count offener Saldo',
    );
    return '$_temp0 im Haushalt';
  }

  @override
  String get expenseBalanceUncountedTitle => 'Dein Saldo';

  @override
  String get expenseBalanceUncounted =>
      'Deine letzten Änderungen zählen mit, sobald sie synchronisiert sind';

  @override
  String get expenseNoOneOwes => 'Niemand muss gerade jemandem etwas zahlen';

  @override
  String get expenseTabTimeline => 'Verlauf';

  @override
  String get expenseTabSettlements => 'Ausgleich';

  @override
  String get expenseToday => 'Heute';

  @override
  String get expenseYesterday => 'Gestern';

  @override
  String get expenseNoExpensesTitle => 'Noch keine Ausgaben';

  @override
  String get expenseNoExpensesDesc =>
      'Behalte gemeinsame Ausgaben im Haushalt im Blick.';

  @override
  String get expenseAddFirstExpense => 'Erste Ausgabe hinzufügen';

  @override
  String get expenseLoadError =>
      'Ausgaben konnten nicht geladen werden. Überprüfe deine Verbindung.';

  @override
  String get expenseLoadMoreError =>
      'Weitere Ausgaben konnten nicht geladen werden.';

  @override
  String expensePaidBy(String payer) {
    return 'Bezahlt von $payer';
  }

  @override
  String expenseConvertedAmount(String amount) {
    return '≈ $amount';
  }

  @override
  String get expenseDeleteTitle => 'Ausgabe löschen';

  @override
  String get expenseDeleteBody =>
      'Die Ausgabe und alle zugehörigen Belege werden endgültig gelöscht. Das lässt sich nicht rückgängig machen.';

  @override
  String get expenseSettlementRecorded =>
      'Ausgleich erfasst – wartet auf Bestätigung';

  @override
  String get expenseSettlementFailed =>
      'Ausgleich konnte nicht eingetragen werden.';

  @override
  String get expenseSettlementNeedsYou => 'Braucht deine Bestätigung';

  @override
  String get expenseSettlementWaiting => 'Wartet auf Bestätigung';

  @override
  String get expenseSettlementHistory => 'Letzte Ausgleiche';

  @override
  String expenseSettlementRow(String from, String to) {
    return '$from hat $to bezahlt';
  }

  @override
  String get expenseSettlementConfirmAction => 'Bestätigen';

  @override
  String get expenseSettlementDeclineAction => 'Ablehnen';

  @override
  String get expenseSettlementCancelAction => 'Anfrage zurückziehen';

  @override
  String get expenseSettlementStatusConfirmed => 'Bestätigt';

  @override
  String get expenseSettlementStatusDeclined => 'Abgelehnt';

  @override
  String get expenseSettlementResponseFailed =>
      'Ausgleich konnte nicht aktualisiert werden.';

  @override
  String get expenseSettlementCancelFailed =>
      'Ausgleich konnte nicht zurückgezogen werden.';

  @override
  String get expenseSuggestedPaymentsTitle => 'Vorgeschlagene Zahlungen';

  @override
  String get expenseSuggestedPaymentsDesc =>
      'Die wenigsten Zahlungen, die alles ausgleichen. Trag eine ein, sobald sie bezahlt ist.';

  @override
  String get expenseAllSettled => 'Alles ausgeglichen';

  @override
  String get expenseNoOneOwesRight => 'Niemand schuldet gerade jemandem etwas.';

  @override
  String get expenseRecordHelper =>
      'Trag diesen Ausgleich ein, sobald die Zahlung erfolgt ist.';

  @override
  String get expenseRecordSettlement => 'Ausgleich eintragen';

  @override
  String get expenseBalances => 'Salden';

  @override
  String expenseBalancesOpen(num count) {
    return '$count offen';
  }

  @override
  String get expenseNoBalances =>
      'Noch keine Salden. Sie erscheinen, sobald du eine Ausgabe aufteilst.';

  @override
  String get expenseIsOwed => 'bekommt';

  @override
  String get expenseOwes => 'schuldet';

  @override
  String get expenseSettled => 'ausgeglichen';

  @override
  String get recurringAppBarTitle => 'Wiederkehrend';

  @override
  String get recurringAddRecurring => 'Hinzufügen';

  @override
  String get recurringAddRecurringTooltip =>
      'Wiederkehrende Ausgabe hinzufügen';

  @override
  String get recurringNoRecurringTitle => 'Keine wiederkehrenden Ausgaben';

  @override
  String get recurringNoRecurringDesc =>
      'Miete, Abos, Internet: einmal anlegen, dann erscheint es pünktlich im Verlauf.';

  @override
  String get recurringPauseTooltip => 'Pausieren';

  @override
  String get recurringResumeTooltip => 'Fortsetzen';

  @override
  String get recurringDeleteTooltip => 'Löschen';

  @override
  String recurringNextDate(String date) {
    return 'Als Nächstes: $date';
  }

  @override
  String get recurringDeleteTitle => 'Wiederkehrende Ausgabe löschen';

  @override
  String get recurringDeleteBody =>
      'Danach werden daraus keine neuen Ausgaben mehr erstellt.';

  @override
  String get recurringFrequencyDaily => 'Täglich';

  @override
  String get recurringFrequencyWeekly => 'Wöchentlich';

  @override
  String get recurringFrequencyBiweekly => 'Alle 2 Wochen';

  @override
  String get recurringFrequencyMonthly => 'Monatlich';

  @override
  String get recurringFrequencyQuarterly => 'Vierteljährlich';

  @override
  String get recurringFrequencyYearly => 'Jährlich';

  @override
  String get recurringNoHouseholdDesc =>
      'Tritt einem Haushalt bei oder erstelle einen, um wiederkehrende Ausgaben zu verwalten';

  @override
  String get listAppBarTitle => 'Listen';

  @override
  String get listShoppingTripTooltip => 'Einkaufen';

  @override
  String get listSearchLabel => 'Listen durchsuchen';

  @override
  String get listSearchHint => 'Name, z. B. Lebensmittel';

  @override
  String get listScanTooltip => 'Beleg oder Liste scannen';

  @override
  String get listSortLabel => 'Sortieren';

  @override
  String get listSortNewest => 'Neueste';

  @override
  String get listSortOldest => 'Älteste';

  @override
  String get listSortAZ => 'A–Z';

  @override
  String get listSortMostItems => 'Meiste Einträge';

  @override
  String get listSortGridView => 'Rasteransicht';

  @override
  String get listNewList => 'Neue Liste';

  @override
  String get listFilterAll => 'Alle';

  @override
  String get listFilterShopping => 'Einkauf';

  @override
  String get listFilterTodo => 'To-do';

  @override
  String get listFilterCustom => 'Eigene';

  @override
  String get listEmptyShopping => 'Keine Einkaufslisten';

  @override
  String get listEmptyTodo => 'Keine To-do-Listen';

  @override
  String get listEmptyCustom => 'Keine eigenen Listen';

  @override
  String get listEmptyAll => 'Noch keine Listen';

  @override
  String get listEmptyShoppingDesc =>
      'Ideal für Lebensmittel, Vorkochen und Besorgungen am Wochenende.';

  @override
  String get listEmptyTodoDesc => 'To-dos, Hausarbeit, alles zum Abhaken.';

  @override
  String get listEmptyCustomDesc =>
      'Frei gestaltet: deine Liste, deine Regeln.';

  @override
  String get listEmptyAllDesc =>
      'Ein Ort für Einkäufe und To-dos, an dem alle im Haushalt etwas hinzufügen und abhaken können.';

  @override
  String get listCreateShopping => 'Einkaufsliste erstellen';

  @override
  String get listCreateTodo => 'To-do-Liste erstellen';

  @override
  String get listCreateCustom => 'Eigene Liste erstellen';

  @override
  String get listCreateFirst => 'Deine erste Liste erstellen';

  @override
  String get listStartShopping => 'Einkaufsliste anlegen';

  @override
  String get listNewShoppingName => 'Einkaufsliste';

  @override
  String listNoMatch(String query) {
    return 'Keine Liste passt zu „$query“';
  }

  @override
  String get listSearchDesc => 'Namen und Listeneinträge werden durchsucht.';

  @override
  String get listRenameTitle => 'Liste umbenennen';

  @override
  String get listCouldNotRename => 'Liste konnte nicht umbenannt werden.';

  @override
  String get listDeleteTitle => 'Liste löschen';

  @override
  String get listDeleteBody =>
      'Die Liste und alle ihre Einträge werden endgültig gelöscht.';

  @override
  String get listCouldNotDelete => 'Liste konnte nicht gelöscht werden.';

  @override
  String get listQuickAddItemTooltip => 'Schnell hinzufügen';

  @override
  String listQuickAddItemSemantics(String name) {
    return 'Eintrag schnell zu $name hinzufügen';
  }

  @override
  String get listOptionsTooltip => 'Listenoptionen';

  @override
  String listSharedWith(String name) {
    return 'Geteilt mit $name';
  }

  @override
  String listDetailEditName(String name) {
    return 'Listenname bearbeiten, $name';
  }

  @override
  String get listDetailAllCheckedOff => 'Alles erledigt';

  @override
  String get listDetailClearChecked => 'Erledigte entfernen';

  @override
  String get listDetailCheckedOff => 'Erledigt';

  @override
  String get listDetailGone => 'Diese Liste gibt es nicht mehr';

  @override
  String get listDetailGoneDesc =>
      'Sie wurde gelöscht oder nicht mit dir geteilt.';

  @override
  String get listDetailCouldNotLoad =>
      'Diese Liste konnte nicht geladen werden';

  @override
  String get listDetailCouldNotUpdate =>
      'Aktualisieren fehlgeschlagen. Bitte versuche es erneut.';

  @override
  String get listDetailCouldNotAddItem =>
      'Eintrag konnte nicht hinzugefügt werden. Bitte versuche es erneut.';

  @override
  String get listDetailCouldNotClear =>
      'Einträge konnten nicht entfernt werden. Bitte versuche es erneut.';

  @override
  String get listDetailCouldNotReorder =>
      'Einträge konnten nicht neu sortiert werden. Bitte versuche es erneut.';

  @override
  String listDetailItemsAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge zur Liste hinzugefügt',
      one: '$count Eintrag zur Liste hinzugefügt',
    );
    return '$_temp0';
  }

  @override
  String get listDetailCouldNotStartScan =>
      'Scan konnte nicht gestartet werden. Versuche es erneut.';

  @override
  String get listDetailPriceInput => 'Preis';

  @override
  String get listDetailPriceHint => '0,00';

  @override
  String get listDetailCouldNotSetPrice =>
      'Preis konnte nicht festgelegt werden.';

  @override
  String get listDetailClearTitle => 'Liste leeren';

  @override
  String listDetailClearBody(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Alle $count Einträge werden',
      one: 'Der Eintrag wird',
    );
    return '$_temp0 entfernt. Bis du die Liste verlässt, kannst du das mit dem Rückgängig-Pfeil zurücknehmen.';
  }

  @override
  String get listDetailClearConfirm => 'Liste leeren';

  @override
  String get listDetailArchiveTitle => 'Liste archivieren';

  @override
  String get listDetailArchiveBody =>
      'Diese Liste wird für deinen Haushalt ausgeblendet.';

  @override
  String get listDetailFailedArchive => 'Liste konnte nicht archiviert werden.';

  @override
  String get listDetailDeleteTitle => 'Liste löschen';

  @override
  String get listDetailDeleteBody =>
      'Die Liste und alle ihre Einträge werden endgültig gelöscht. Das lässt sich nicht rückgängig machen.';

  @override
  String get listDetailCouldNotDelete => 'Liste konnte nicht gelöscht werden.';

  @override
  String get listDetailExpenseGenerated => 'Ausgabe erstellt';

  @override
  String listDetailExpenseAlreadyRecorded(String description) {
    return 'Schon erfasst: $description';
  }

  @override
  String listDetailExpenseGeneratedNewOnly(String amount) {
    return '$amount erfasst: der Rest steht schon in einer Ausgabe';
  }

  @override
  String get listDetailCouldNotLoadCostSummary =>
      'Kostenübersicht konnte nicht geladen werden.';

  @override
  String get listDetailCouldNotAddPhoto =>
      'Foto konnte nicht hinzugefügt werden.';

  @override
  String get listDetailCouldNotRemovePhoto =>
      'Foto konnte nicht entfernt werden.';

  @override
  String get listDetailListImage => 'Listenbild';

  @override
  String get listDetailCheckAll => 'Alle abhaken';

  @override
  String get listDetailCostSummary => 'Kostenübersicht';

  @override
  String get calendarAppBarTitle => 'Kalender';

  @override
  String get calendarViewWeek => 'Woche';

  @override
  String get calendarViewMonth => 'Monat';

  @override
  String get calendarViewAgenda => 'Agenda';

  @override
  String get calendarWeekView => 'Wochenansicht';

  @override
  String get calendarMonthView => 'Monatsansicht';

  @override
  String get calendarAgendaView => 'Agendaansicht';

  @override
  String get calendarPreviousWeek => 'Vorherige Woche';

  @override
  String get calendarNextWeek => 'Nächste Woche';

  @override
  String get calendarPreviousMonth => 'Vorheriger Monat';

  @override
  String get calendarNextMonth => 'Nächster Monat';

  @override
  String get calendarMonthJanuary => 'Januar';

  @override
  String get calendarMonthFebruary => 'Februar';

  @override
  String get calendarMonthMarch => 'März';

  @override
  String get calendarMonthApril => 'April';

  @override
  String get calendarMonthMay => 'Mai';

  @override
  String get calendarMonthJune => 'Juni';

  @override
  String get calendarMonthJuly => 'Juli';

  @override
  String get calendarMonthAugust => 'August';

  @override
  String get calendarMonthSeptember => 'September';

  @override
  String get calendarMonthOctober => 'Oktober';

  @override
  String get calendarMonthNovember => 'November';

  @override
  String get calendarMonthDecember => 'Dezember';

  @override
  String get calendarShortMon => 'Mo';

  @override
  String get calendarShortTue => 'Di';

  @override
  String get calendarShortWed => 'Mi';

  @override
  String get calendarShortThu => 'Do';

  @override
  String get calendarShortFri => 'Fr';

  @override
  String get calendarShortSat => 'Sa';

  @override
  String get calendarShortSun => 'So';

  @override
  String get calendarToday => 'Heute';

  @override
  String calendarDayLabel(num day) {
    return 'Tag $day';
  }

  @override
  String calendarDayEvents(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Termine',
      one: '$count Termin',
    );
    return '$_temp0';
  }

  @override
  String get calendarDayMenuHint => 'Öffnet Tagesoptionen';

  @override
  String get calendarNothingPlanned => 'Nichts geplant';

  @override
  String get calendarNothingAhead => 'Nichts steht an';

  @override
  String get calendarNothingAheadDesc =>
      'Anstehende Aufgaben, Essenspläne und wiederkehrende Ausgaben erscheinen hier.';

  @override
  String get calendarAddChore => 'Aufgabe hinzufügen';

  @override
  String get calendarAddExpense => 'Ausgabe hinzufügen';

  @override
  String get calendarViewInWeek => 'In Woche anzeigen';

  @override
  String get calendarEventMeal => 'Mahlzeit';

  @override
  String get mealPlanSuggested => 'Vorschläge';

  @override
  String get mealPlanAllRecipes => 'Alle Rezepte';

  @override
  String mealSuggestionUsuallyEvery(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'Meist alle $weeks Wochen',
      one: 'Meist jede Woche',
    );
    return '$_temp0';
  }

  @override
  String mealSuggestionNotHadInWeeks(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'Seit $weeks Wochen nicht gegessen',
      one: 'Seit einer Woche nicht gegessen',
    );
    return '$_temp0';
  }

  @override
  String get mealSuggestionNew => 'Neu, noch nie geplant';

  @override
  String mealSuggestionFavourite(int count) {
    return 'Beliebt, $count-mal geplant';
  }

  @override
  String mealSuggestionFavouriteCooked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Beliebt, $count-mal gekocht',
      one: 'Beliebt, einmal gekocht',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanFillDinners => 'Freie Abendessen füllen';

  @override
  String mealPlanHomeCount(int home, int total) {
    return '$home von $total zu Hause';
  }

  @override
  String mealPlanHomeAway(num count, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$names nicht da',
    );
    return '$_temp0';
  }

  @override
  String mealPlanHomeNamesPair(String first, String second) {
    return '$first und $second';
  }

  @override
  String mealPlanOnlyHome(String name) {
    return 'Nur $name zu Hause';
  }

  @override
  String get mealPlanNobodyHome => 'Niemand zu Hause';

  @override
  String mealPlanMakeServings(int count) {
    return 'Auf $count ändern';
  }

  @override
  String mealPlanMakeServingsHint(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Für die $count Personen zu Hause planen',
      one: 'Für die eine Person zu Hause planen',
    );
    return '$_temp0';
  }

  @override
  String mealPlanFilledDinners(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Abendessen geplant',
      one: '1 Abendessen geplant',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanNothingToFill => 'Diese Woche ist kein Rezept mehr übrig';

  @override
  String get mealEntryLeftovers => 'Reste';

  @override
  String mealEntryLeftoversOf(String title) {
    return 'Reste: $title';
  }

  @override
  String get mealEntryEatingOut => 'Auswärts essen';

  @override
  String mealEntryCookedOn(String day) {
    return 'Gekocht am $day';
  }

  @override
  String get mealPlanChangeMeal => 'Mahlzeit ändern';

  @override
  String get mealPlanAddNote => 'Notiz hinzufügen';

  @override
  String get mealPlanEditNote => 'Notiz bearbeiten';

  @override
  String get mealPlanNoteHint => 'Etwa „bei Mira“ oder „Pizzaabend“';

  @override
  String get mealPlanEntriesUnsupported =>
      'Dieser Server kann Reste und Auswärtsessen noch nicht speichern. Es bleibt auf diesem Gerät, bis der Server aktualisiert ist.';

  @override
  String get calendarPlanMeal => 'Mahlzeit planen';

  @override
  String get calendarEventChore => 'Aufgabe';

  @override
  String get calendarEventRecurring => 'Wiederkehrend';

  @override
  String get calendarEventExpense => 'Ausgabe';

  @override
  String get calendarEventListReminder => 'Listenerinnerung';

  @override
  String get calendarEventReminder => 'Erinnerung';

  @override
  String calendarServingsPpl(num servings) {
    String _temp0 = intl.Intl.pluralLogic(
      servings,
      locale: localeName,
      other: '$servings Portionen',
      one: '$servings Portion',
    );
    return '$_temp0';
  }

  @override
  String get calendarNoHouseholdDesc =>
      'Tritt einem Haushalt bei oder erstelle einen, um den Kalender zu sehen';

  @override
  String get calendarCreateHousehold => 'Haushalt erstellen';

  @override
  String calendarWeekHeader(String weekStart, String weekEnd) {
    return '$weekStart – $weekEnd';
  }

  @override
  String calendarMonthHeader(String month, num year) {
    return '$month $year';
  }

  @override
  String get mealPlanAppBarTitle => 'Essensplan';

  @override
  String get mealPlanPreviousWeek => 'Vorherige Woche';

  @override
  String get mealPlanNextWeek => 'Nächste Woche';

  @override
  String get mealPlanBreakfast => 'Frühstück';

  @override
  String get mealPlanLunch => 'Mittagessen';

  @override
  String get mealPlanDinner => 'Abendessen';

  @override
  String get mealPlanAddMeal => 'Mahlzeit hinzufügen';

  @override
  String get mealPlanRecipeFallback => 'Rezept';

  @override
  String mealPlanServings(num servings) {
    String _temp0 = intl.Intl.pluralLogic(
      servings,
      locale: localeName,
      other: '$servings Portionen',
      one: '$servings Portion',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanCooked => 'Gekocht';

  @override
  String get mealPlanMarkCooked => 'Als gekocht markieren';

  @override
  String get mealPlanUnmarkCooked => 'Als nicht gekocht markieren';

  @override
  String mealPlanShoppingListCreated(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Einkaufsliste mit $count Einträgen erstellt',
      one: 'Einkaufsliste mit $count Eintrag erstellt',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanCouldNotAdd => 'Mahlzeit konnte nicht hinzugefügt werden.';

  @override
  String get mealPlanCouldNotRemove => 'Mahlzeit konnte nicht entfernt werden.';

  @override
  String mealPlanRemovedSnackbar(String title) {
    return '$title entfernt';
  }

  @override
  String get mealPlanCouldNotUpdate =>
      'Mahlzeit konnte nicht aktualisiert werden.';

  @override
  String get mealPlanPickRecipe => 'Rezept auswählen';

  @override
  String get mealPlanCouldNotLoadRecipes =>
      'Rezepte konnten nicht geladen werden';

  @override
  String get mealPlanNoRecipes => 'Noch keine Rezepte';

  @override
  String get mealPlanAddRecipesDesc =>
      'Füge Rezepte hinzu, um Mahlzeiten zu planen';

  @override
  String get mealPlanSearchRecipes => 'Rezepte suchen…';

  @override
  String mealPlanNoMatch(String query) {
    return 'Kein Rezept passt zu „$query“';
  }

  @override
  String get mealPlanServingsSheet => 'Portionen';

  @override
  String get mealPlanFewerServings => 'Weniger Portionen';

  @override
  String get mealPlanMoreServings => 'Mehr Portionen';

  @override
  String get accountAppBarTitle => 'Profil';

  @override
  String get accountFailedLoadProfile =>
      'Profil konnte nicht geladen werden. Bitte versuche es erneut.';

  @override
  String get accountFailedSaveName => 'Name konnte nicht gespeichert werden';

  @override
  String get accountEditYourName => 'Deinen Namen bearbeiten';

  @override
  String get accountChangePassword => 'Passwort ändern';

  @override
  String get accountFillPasswordFields => 'Fülle alle Passwortfelder aus.';

  @override
  String get accountPasswordMinLength =>
      'Das neue Passwort muss mindestens 10 Zeichen haben.';

  @override
  String get accountPasswordsMismatch =>
      'Die neuen Passwörter stimmen nicht überein.';

  @override
  String get accountPasswordChanged => 'Passwort geändert';

  @override
  String get accountCurrentPassword => 'Aktuelles Passwort';

  @override
  String get accountNewPassword => 'Neues Passwort';

  @override
  String get accountConfirmPassword => 'Neues Passwort bestätigen';

  @override
  String get accountChangePasswordButton => 'Passwort ändern';

  @override
  String get accountTermsTitle => 'Nutzungsbedingungen';

  @override
  String get accountTermsBody =>
      'mitlist wird von tropicalthink zu den unter mitlist.me/agb veröffentlichten Nutzungsbedingungen bereitgestellt. Haushalte mit bis zu vier Mitgliedern nutzen den gehosteten Dienst kostenlos; größere Haushalte brauchen ein Premium-Abo. Nutze den Dienst verantwortungsvoll und respektiere die Privatsphäre der Menschen, mit denen du einen Haushalt teilst.';

  @override
  String get accountDeleteAccount => 'Konto löschen';

  @override
  String get accountDeleteAccountBody =>
      'Dein Konto wird endgültig gelöscht, alle Sitzungen werden beendet, deine Zugangsdaten gelöscht und dein Verlauf in gemeinsamen Haushalten anonymisiert. Das lässt sich nicht rückgängig machen.';

  @override
  String get accountLogOut => 'Abmelden';

  @override
  String get accountDeleteAppStoreWarning =>
      'Dein Abo läuft über den App Store. Wenn du dein Konto löschst, wird es nicht gekündigt: Kündige es zuerst im App Store, sonst verlängert es sich weiter.';

  @override
  String get accountDeletePlayWarning =>
      'Dein Abo läuft über Google Play. Wenn du dein Konto löschst, wird es nicht gekündigt: Kündige es zuerst bei Google Play, sonst verlängert es sich weiter.';

  @override
  String get accountDeleteAccountButton => 'Konto löschen';

  @override
  String get accountPreferencesSection => 'Einstellungen';

  @override
  String get accountProductEventsTitle => 'Teilen, wie du mitlist nutzt';

  @override
  String get accountProductEventsBody =>
      'Sendet mit deinem Konto an den Server von mitlist, welche Einrichtungsschritte und Aktionen auf der Startseite du nutzt. Nie Namen, Listen oder etwas, das du schreibst.';

  @override
  String get accountAboutSection => 'Über';

  @override
  String get accountExportRow => 'Exportieren';

  @override
  String get accountAdvancedRow => 'Erweitert';

  @override
  String get accountHouseholdSection => 'Haushalt';

  @override
  String accountSwitchToHousehold(String name) {
    return 'Zu $name wechseln';
  }

  @override
  String get accountAppearance => 'Erscheinungsbild';

  @override
  String get accountAppearanceSystem => 'System';

  @override
  String get accountAppearanceLight => 'Hell';

  @override
  String get accountAppearanceDark => 'Dunkel';

  @override
  String get accountTextSize => 'Textgröße';

  @override
  String get accountTextSizeSmall => 'Klein';

  @override
  String get accountTextSizeDefault => 'Standard';

  @override
  String get accountTextSizeLarge => 'Groß';

  @override
  String get accountTextSizeExtraLarge => 'Sehr groß';

  @override
  String get accountBoldText => 'Fette Schrift';

  @override
  String get accountBoldTextHint =>
      'Kräftigere Schrift in der ganzen App, leichter zu lesen';

  @override
  String get accountChangePasswordRow => 'Passwort ändern';

  @override
  String get accountVersion => 'Version';

  @override
  String get accountDisplayRow => 'Anzeige und Sprache';

  @override
  String get accountTermsRow => 'Nutzungsbedingungen';

  @override
  String get accountOpenDataRow => 'Offene Daten';

  @override
  String get accountSupportRow => 'mitlist unterstützen';

  @override
  String get accountServerRow => 'Server';

  @override
  String get accountOpenDataTitle => 'Open-Data-Quellen';

  @override
  String get accountOpenDataBody =>
      'mitlist erkennt Lebensmittelwörter auf deinem Gerät. Gelernt hat es sie aus Wikidata (wikidata.org), das alle frei nutzen dürfen (CC0), und aus der gemeinfreien Lebensmittelliste des US-Landwirtschaftsministeriums (USDA FoodData Central).';

  @override
  String get accountGuestTitle => 'Du nutzt ein Gastkonto';

  @override
  String get accountCreateFullAccount => 'Vollständiges Konto erstellen';

  @override
  String get accountExportEverything => 'Alle meine Daten (JSON)';

  @override
  String get accountExportUnsupported =>
      'Dieser Server bietet den Export all deiner Daten noch nicht an.';

  @override
  String get accountExportCSV => 'Ausgaben exportieren (CSV)';

  @override
  String get accountShareJSON => 'Ausgaben teilen (JSON)';

  @override
  String get accountCopyJSON => 'Ausgaben kopieren (JSON)';

  @override
  String get accountExportCalendar => 'Kalender exportieren (.ics)';

  @override
  String get accountJSONCopied => 'Ausgaben-JSON in die Zwischenablage kopiert';

  @override
  String get accountCreateAccountTitle => 'Dein Konto erstellen';

  @override
  String get accountFillAllFields => 'Bitte fülle alle Felder aus.';

  @override
  String get accountYourName => 'Dein Name';

  @override
  String get accountYourNameHint => 'z. B. Max Mustermann';

  @override
  String get accountEmail => 'E-Mail';

  @override
  String get accountEmailHint => 'du@example.com';

  @override
  String get accountPassword => 'Passwort';

  @override
  String get accountCreatingAccount => 'Konto wird erstellt…';

  @override
  String get accountCreateAccount => 'Konto erstellen';

  @override
  String get accountCreatedWelcome => 'Konto erstellt. Willkommen.';

  @override
  String get notificationsAppBarTitle => 'Benachrichtigungen';

  @override
  String get notificationsMarkAllRead => 'Alle gelesen';

  @override
  String get notificationsFailedLoad =>
      'Benachrichtigungen konnten nicht geladen werden. Prüfe die Verbindung und versuche es noch einmal.';

  @override
  String get notificationsFailedLoadMore =>
      'Ältere Benachrichtigungen konnten nicht geladen werden. Versuche es gleich noch einmal.';

  @override
  String get notificationsFailedMarkAllRead =>
      'Sie konnten nicht als gelesen markiert werden. Versuche es gleich noch einmal.';

  @override
  String get notificationsFailedMarkRead =>
      'Konnte nicht als gelesen markiert werden.';

  @override
  String get notificationsNoHouseholdDesc =>
      'Erstelle einen Haushalt oder tritt einem bei, um Benachrichtigungen zu erhalten.';

  @override
  String get notificationsNoNotifications => 'Noch keine Benachrichtigungen';

  @override
  String get notificationsNoNotificationsDesc =>
      'Wenn jemand eine Aufgabe hinzufügt, eine Rechnung aufteilt oder dich erwähnt, erscheint es hier.';

  @override
  String notificationsUnreadLabel(String title) {
    return 'Ungelesen, $title';
  }

  @override
  String get notificationsSectionToday => 'Heute';

  @override
  String get notificationsSectionYesterday => 'Gestern';

  @override
  String get notificationsSectionEarlier => 'Früher';

  @override
  String get notificationsTimeNow => 'jetzt';

  @override
  String notificationsTimeMinutes(int minutes) {
    return '$minutes Min.';
  }

  @override
  String notificationsTimeHours(int hours) {
    return '$hours Std.';
  }

  @override
  String notificationsTimeDays(int days) {
    return '$days Tg.';
  }

  @override
  String get notifPrefAppBarTitle => 'Mitteilungen';

  @override
  String get notifPrefFailedLoad =>
      'Benachrichtigungseinstellungen konnten nicht geladen werden.';

  @override
  String get notifPrefFailedSave =>
      'Diese Einstellung konnte nicht gespeichert werden. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get notifPrefNoHouseholdDesc =>
      'Tritt einem Haushalt bei oder erstelle einen, um Benachrichtigungseinstellungen zu konfigurieren.';

  @override
  String get notifPrefNoPreferences => 'Noch keine Einstellungen';

  @override
  String get notifPrefNoPreferencesDesc =>
      'Einstellungen werden erstellt, wenn du einem Haushalt beitrittst. Falls du gerade beigetreten bist, sollten sie bald erscheinen.';

  @override
  String get notifPrefGroupName => 'Benachrichtigungen';

  @override
  String get notifPrefChoreDueDayOf =>
      'Meine Aufgaben, morgens am Fälligkeitstag';

  @override
  String get notifPrefListItemAdded => 'Listeneintrag hinzugefügt';

  @override
  String get notifPrefExpenseCreated => 'Geld';

  @override
  String get notifPrefExpenseCreatedDesc =>
      'Ausgaben, wiederkehrende Kosten und Ausgleiche';

  @override
  String get notifPrefMealPlanChanged => 'Essensplan geändert';

  @override
  String get notifPrefWeeklyDigest => 'Wochenübersicht';

  @override
  String get notifPrefPinwallReminders => 'Erinnerungen';

  @override
  String get notifPrefPinwallRemindersDesc =>
      'Wenn eine Notiz auf der Pinnwand oder eine Listenerinnerung fällig wird';

  @override
  String get notifPrefPushNotifications => 'Push-Benachrichtigungen';

  @override
  String get notifPrefEmailNotifications => 'E-Mail-Benachrichtigungen';

  @override
  String get notifPrefEmailNotificationsDesc =>
      'Wichtige Erinnerungen per E-Mail erhalten';

  @override
  String get shoppingTripAppBarTitle => 'Einkauf';

  @override
  String get shoppingTripChooseStore => 'Geschäft wählen';

  @override
  String get shoppingTripNoLists => 'Noch keine Listen';

  @override
  String get shoppingTripNoListsDesc =>
      'Erstelle eine Einkaufsliste, um mit dem Einkauf zu beginnen';

  @override
  String get shoppingTripAllCaughtUp => 'Alles erledigt';

  @override
  String get shoppingTripAllCaughtUpDesc =>
      'Keine offenen Einträge in deinen Listen. Füge Einträge hinzu, um sie hier zu sehen.';

  @override
  String get shoppingTripSortedByAisles => 'Nach Gängen sortiert';

  @override
  String shoppingTripSortedByStoreAisles(String store) {
    return 'Nach $store-Gängen sortiert';
  }

  @override
  String get shoppingTripFinish => 'Einkauf beenden';

  @override
  String shoppingTripBasketBar(num collected, String price) {
    return '/ $collected im Korb$price';
  }

  @override
  String shoppingTripItemsWorthDone(String amount) {
    return 'Einkauf erledigt, $amount im Korb';
  }

  @override
  String get shoppingTripAddExpense => 'Ausgabe hinzufügen';

  @override
  String get shoppingTripFallbackList => 'Liste';

  @override
  String get scannerAppBarTitle => 'Scanner';

  @override
  String get scannerListHint =>
      'Fotografiere eine Einkaufsliste, handgeschrieben oder gedruckt. Sie wird auf diesem Gerät gelesen.';

  @override
  String get scannerTakePhoto => 'Foto aufnehmen';

  @override
  String get scannerChooseFromGallery => 'Aus Galerie wählen';

  @override
  String get smartCaptureBack => 'Zurück';

  @override
  String get smartCaptureShowEnhanced => 'Verbessert anzeigen';

  @override
  String get smartCaptureOriginal => 'Original';

  @override
  String get smartCaptureUseAnyway => 'Trotzdem verwenden';

  @override
  String get smartCaptureUseScan => 'Scan verwenden';

  @override
  String get smartCaptureRetake => 'Neu aufnehmen';

  @override
  String get smartCaptureReady => 'Bereit';

  @override
  String get smartCaptureUsable => 'Brauchbar';

  @override
  String get smartCaptureRetakeSuggested => 'Neuaufnahme empfohlen';

  @override
  String get liveSmartCaptureNoCamera => 'Keine Kamera verfügbar.';

  @override
  String get liveSmartCaptureCouldNotOpen =>
      'Kamera konnte nicht geöffnet werden.';

  @override
  String get liveSmartCaptureFrameList => 'Liste ins Bild nehmen';

  @override
  String get captureHintFindEdges => 'Zeig die Ränder der Liste';

  @override
  String get captureHintMoveCloser => 'Geh näher ran';

  @override
  String get captureHintEdgesFound => 'Ränder erkannt';

  @override
  String get captureHintLeaveRoom => 'Lass etwas Platz um die Ränder';

  @override
  String get guestCheckNotConfigured =>
      'Der Gastzugang ist in dieser Version der App nicht verfügbar. Erstelle stattdessen ein Konto.';

  @override
  String get guestCheckBlocked =>
      'Die Prüfung für die Anmeldung konnte nicht geladen werden. Prüfe, ob ein Blocker aktiv ist, und versuche es erneut.';

  @override
  String get guestCheckFailed =>
      'Der Gastzugang konnte nicht bestätigt werden. Versuche es erneut.';

  @override
  String get inviteScanTorchTooltip => 'Licht an- oder ausschalten';

  @override
  String get captureHintHoldSteady => 'Halt still';

  @override
  String get captureHintClearerPhoto => 'Versuch ein schärferes Foto';

  @override
  String get captureHintMoreLight => 'Such mehr Licht';

  @override
  String get captureHintReduceGlare => 'Vermeide Spiegelungen';

  @override
  String get captureHintReadyToScan => 'Bereit zum Scannen';

  @override
  String get captureHintLooksUsable => 'Sieht brauchbar aus';

  @override
  String get liveSmartCaptureCameraUnavailable => 'Kamera nicht verfügbar';

  @override
  String get liveSmartCaptureGallery => 'Galerie';

  @override
  String get liveSmartCaptureScan => 'Scannen';

  @override
  String get liveSmartCaptureCouldNotCapture =>
      'Foto konnte nicht aufgenommen werden.';

  @override
  String get scanCheckPick =>
      'Tipp an, was dasteht. Offene Zeilen kommen nicht auf die Liste.';

  @override
  String get scanCheckRest => 'Klar gelesen';

  @override
  String get scanCheckMissing => 'Fehlt etwas? Tipp es auf dem Foto an.';

  @override
  String get scanCheckAddLine => 'Zeile hinzufügen';

  @override
  String get scanCheckAddPhoto => 'Noch ein Foto';

  @override
  String get scanCheckRetake => 'Neues Foto machen';

  @override
  String get scanCheckHard =>
      'Dieses Foto ist schwer zu lesen. Näher dran und mit gutem Licht klappt es vielleicht besser.';

  @override
  String get scanCheckNothing => 'Auf diesem Foto ist keine Liste zu finden.';

  @override
  String scanCheckProgress(int n, int count) {
    return 'Zeile $n von $count';
  }

  @override
  String scanCheckOpenLines(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count offene Zeilen bleiben weg',
      one: '$count offene Zeile bleibt weg',
    );
    return '$_temp0';
  }

  @override
  String get scanCheckOnList => 'Schon auf der Liste';

  @override
  String scanCheckTopsUp(String item) {
    return 'Kommt zu $item auf der Liste';
  }

  @override
  String get scanCheckTwice => 'Steht doppelt da, kommt einmal auf die Liste';

  @override
  String scanCheckWhat(int n) {
    return 'Zeile $n: Was steht da?';
  }

  @override
  String get scanCheckWhatField => 'Was dasteht';

  @override
  String get scanCheckType => 'Eintippen';

  @override
  String scanCheckPiece(int n) {
    return 'Foto von Zeile $n';
  }

  @override
  String get scanCheckPhoto => 'Foto der Liste';

  @override
  String scanCheckPhotoNumber(int n) {
    return 'Foto $n';
  }

  @override
  String scanCheckPutBack(String item) {
    return '$item doch hinzufügen';
  }

  @override
  String get liveSmartCaptureRefused =>
      'Die Kamera ist nicht erlaubt. Erlaube sie in den Einstellungen des Telefons oder wähl ein Foto aus der Galerie.';

  @override
  String get scanReviewReviewItems => 'Liste prüfen';

  @override
  String get scanReviewNotSure => 'Nicht sicher gelesen';

  @override
  String scanReviewNotAddedYet(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Zeilen stehen noch nicht auf der Liste',
      one: '$count Zeile steht noch nicht auf der Liste',
    );
    return '$_temp0';
  }

  @override
  String get scanReviewLeaveOut => 'Weglassen';

  @override
  String get scanReviewIgnored => 'Weggelassen';

  @override
  String get scanReviewNewList => 'Neue Liste';

  @override
  String get scanReviewAddToWhichList => 'Zu welcher Liste hinzufügen?';

  @override
  String get scanReviewNewListOption => 'Neue Liste…';

  @override
  String get scanReviewScannedList => 'Gescannte Liste';

  @override
  String get scanReviewCreateList => 'Liste erstellen';

  @override
  String scanReviewRemoveItem(String item) {
    return '$item entfernen';
  }

  @override
  String get scanReviewEditItem => 'Eintrag bearbeiten';

  @override
  String get shareTargetAppBarTitle => 'In mitlist speichern';

  @override
  String get shareTargetSharedText => 'Geteilter Text';

  @override
  String get shareTargetSharedLinkTitle => 'Geteilter Link';

  @override
  String get shareTargetSharedItemsTitle => 'Geteilte Einträge';

  @override
  String get shareTargetPasteHint =>
      'Füge den geteilten Text hier ein oder tippe ihn…';

  @override
  String get shareTargetAddPhotos => 'Fotos hinzufügen';

  @override
  String shareTargetPhotosAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Fotos hinzugefügt',
      one: '$count Foto hinzugefügt',
    );
    return '$_temp0';
  }

  @override
  String get shareTargetDestLists => 'Listen';

  @override
  String get shareTargetDestListsDesc =>
      'In einer Einkaufs- oder To-do-Liste speichern';

  @override
  String get shareTargetDestPinwall => 'Pinnwand';

  @override
  String get shareTargetDestPinwallDesc =>
      'Eine Notiz (gern mit Fotos) für deinen Haushalt anpinnen';

  @override
  String get shareTargetDestRecipes => 'Rezepte';

  @override
  String get shareTargetDestRecipesDesc =>
      'Zu gespeicherten Rezepten hinzufügen';

  @override
  String get shareTargetSelectHousehold => 'Haushalt auswählen';

  @override
  String get shareTargetSaved => 'Gespeichert';

  @override
  String get shareTargetFailedSave =>
      'Speichern fehlgeschlagen. Bitte versuche es erneut.';

  @override
  String get shareTargetValidationText =>
      'Füge etwas ein oder schreib etwas, um es zu speichern.';

  @override
  String get shareTargetValidationNote =>
      'Füge eine Notiz oder mindestens ein Foto hinzu.';

  @override
  String get shareTargetValidationHousehold =>
      'Erstelle zuerst einen Haushalt oder tritt einem bei.';

  @override
  String get expenseCreationTitle => 'Ausgabe hinzufügen';

  @override
  String get expenseCreationAmountHint => '0,00';

  @override
  String expenseCreationRateHint(String currency, String groupCurrency) {
    return 'Kurs: 1 $currency = ? $groupCurrency';
  }

  @override
  String get expenseCreationWhatsItFor => 'Wofür ist das?';

  @override
  String get expenseCreationCategoryLabel => 'Kategorie';

  @override
  String get expenseCreationDatePrefix => 'Datum';

  @override
  String get expenseCategoryGroceries => 'Lebensmittel';

  @override
  String get expenseCategoryDining => 'Essen gehen';

  @override
  String get expenseCategoryTransport => 'Transport';

  @override
  String get expenseCategoryUtilities => 'Nebenkosten';

  @override
  String get expenseCategoryHousehold => 'Haushalt';

  @override
  String get expenseCategoryEntertainment => 'Unterhaltung';

  @override
  String get expenseCategoryHealth => 'Gesundheit';

  @override
  String get expenseCategoryOther => 'Sonstiges';

  @override
  String get expenseCreationNotesHint => 'Notizen (optional)';

  @override
  String expenseCreationStartsOn(String date) {
    return 'Ab $date';
  }

  @override
  String get expenseCreationRepeatNever => 'Wiederholt sich nicht';

  @override
  String get expenseCreationRepeatNeverOption => 'Nie';

  @override
  String get expenseCreationRepeatDaily => 'Wiederholt sich täglich';

  @override
  String get expenseCreationRepeatWeekly => 'Wiederholt sich wöchentlich';

  @override
  String get expenseCreationRepeatBiweekly => 'Wiederholt sich alle 2 Wochen';

  @override
  String get expenseCreationRepeatMonthly => 'Wiederholt sich monatlich';

  @override
  String get expenseCreationRepeatQuarterly =>
      'Wiederholt sich vierteljährlich';

  @override
  String get expenseCreationRepeatYearly => 'Wiederholt sich jährlich';

  @override
  String expenseCreationRepeatCurrencyHint(String currency) {
    return 'Wiederkehrende Ausgaben werden in $currency erfasst.';
  }

  @override
  String get expenseCreationRecurringTitle => 'Neue wiederkehrende Ausgabe';

  @override
  String get expenseCreationRecurringEditTitle =>
      'Wiederkehrende Ausgabe bearbeiten';

  @override
  String get expenseCreationRecurringAdded =>
      'Wiederkehrende Ausgabe hinzugefügt';

  @override
  String get expenseCreationRecurringSaved =>
      'Wiederkehrende Ausgabe aktualisiert';

  @override
  String get recurringEditTooltip => 'Bearbeiten';

  @override
  String get expenseCreationSplitMode => 'Aufteilung';

  @override
  String expenseCreationSplitTotal(String amount) {
    return 'Gesamt $amount';
  }

  @override
  String get expenseCreationSplitEqual => 'Gleichmäßig';

  @override
  String get expenseCreationSplitExact => 'Exakt';

  @override
  String get expenseCreationSplitShares => 'Anteile';

  @override
  String get expenseCreationSplitPercent => 'Prozent';

  @override
  String get expenseCreationSplitHintExact =>
      'Gib für jede Person den genauen Betrag ein, den sie schuldet.';

  @override
  String get expenseCreationSplitHintPercent =>
      'Gib den Anteil jeder Person ein, zusammen 100 %.';

  @override
  String get expenseCreationSplitHintShares =>
      'Nach Anteilen aufteilen, z. B. 2 Anteile zahlen doppelt.';

  @override
  String get expenseCreationSplitHintEqual =>
      'Den Betrag gleichmäßig auf die gewählten Personen aufteilen.';

  @override
  String get expenseCreationSplitSharesLabel => 'Anteile';

  @override
  String get expenseCreationSplitValuesAmount => 'Betrag';

  @override
  String get expenseCreationSplitValuesPercent => '%';

  @override
  String get expenseCreationPaidBy => 'Bezahlt von';

  @override
  String get expenseCreationSplitWith => 'Aufteilen mit';

  @override
  String get expenseCreationSelectSplitter =>
      'Wähle mindestens eine Person zum Aufteilen aus.';

  @override
  String get expenseCreationEnterAmount =>
      'Gib oben einen Betrag ein, um die Anteile zu sehen.';

  @override
  String get expenseCreationValidationAmount =>
      'Gib einen gültigen Betrag größer als null ein.';

  @override
  String expenseCreationAmountAmbiguous(String whole) {
    return 'Meinst du $whole? Lass das Tausendertrennzeichen weg.';
  }

  @override
  String get expenseCreationValidationRate =>
      'Gib einen Umrechnungskurs größer als null ein.';

  @override
  String get expenseCreationRateAutoFilled =>
      'Kurs automatisch ausgefüllt – du kannst ihn ändern.';

  @override
  String get expenseCreationExpenseAdded => 'Ausgabe hinzugefügt';

  @override
  String expenseCreationSummaryPaidBySplit(String payer, String how) {
    return 'Bezahlt von $payer · $how geteilt';
  }

  @override
  String get expenseCreationSummaryYou => 'dir';

  @override
  String get expenseCreationSplitHowEqual => 'gleichmäßig';

  @override
  String get expenseCreationSplitHowExact => 'nach genauen Beträgen';

  @override
  String get expenseCreationSplitHowShares => 'nach Anteilen';

  @override
  String get expenseCreationSplitHowPercent => 'nach Prozentsätzen';

  @override
  String get expenseCreationEditSplitSemantic =>
      'Ändern, wer bezahlt hat und wie aufgeteilt wird';

  @override
  String get pinwallBoardLabel => 'Pinnwand';

  @override
  String get pinwallDragHint =>
      'Notizen zum Verschieben ziehen  ·  Mit zwei Fingern zoomen';

  @override
  String get pinwallAddNote => 'Notiz hinzufügen';

  @override
  String pinwallPresenceHere(String names) {
    return '$names jetzt hier';
  }

  @override
  String get pinwallCloseBoard => 'Pinnwand schließen';

  @override
  String get pinwallEmptyBoard =>
      'Noch nichts angepinnt.\nHinterlass eine Notiz fürs Haus: den WLAN-Code, eine Erinnerung, ein Danke.';

  @override
  String pinwallNoteSemantics(String user, String content) {
    return '$user · $content';
  }

  @override
  String pinwallReminderLabel(String text) {
    return 'Erinnerung · $text';
  }

  @override
  String pinwallRemindedLabel(String text) {
    return 'Erinnert · $text';
  }

  @override
  String get pinwallChooseReminderDate => 'Erinnerungsdatum wählen';

  @override
  String get pinwallChooseReminderTime => 'Erinnerungszeit wählen';

  @override
  String get pinwallLinkTo => 'Verknüpfen mit…';

  @override
  String get pinwallRemoveLink => 'Verknüpfung entfernen';

  @override
  String get pinwallOpenBoard => 'Pinnwand öffnen';

  @override
  String get pinwallLinkToChore => 'Mit Aufgabe, Liste verknüpfen…';

  @override
  String get pinwallPickFutureTime => 'Wähle eine Zeit in der Zukunft.';

  @override
  String get pinwallAllNotes => 'Alle Notizen';

  @override
  String get pinwallPostHint => 'Schreib eine Notiz für den Haushalt…';

  @override
  String get pinwallAddReminder => 'Erinnerung hinzufügen';

  @override
  String pinwallReminderSet(String label) {
    return 'Erinnerung für $label gesetzt. Zum Ändern tippen.';
  }

  @override
  String get pinwallClearReminder => 'Erinnerung löschen';

  @override
  String get pinwallAttachPhoto => 'Foto anhängen';

  @override
  String get pinwallPinIt => 'Anpinnen';

  @override
  String get pinwallCouldNotLoadImage => 'Bild konnte nicht geladen werden.';

  @override
  String get pinwallRemoveFromPost => 'Aus der Notiz entfernen';

  @override
  String get pinwallCouldNotRemovePhoto => 'Foto konnte nicht entfernt werden.';

  @override
  String get pinwallLinkedList => 'Verknüpfte Liste';

  @override
  String get pinwallLinkedChore => 'Verknüpfte Aufgabe';

  @override
  String get pinwallLinkedExpense => 'Verknüpfte Ausgabe';

  @override
  String get pinwallEditNote => 'Notiz bearbeiten';

  @override
  String get pinwallNoteColor => 'Farbe';

  @override
  String get pinwallNoteSize => 'Größe';

  @override
  String get pinwallNoteSizeSmall => 'Klein';

  @override
  String get pinwallNoteSizeMedium => 'Mittel';

  @override
  String get pinwallNoteSizeLarge => 'Groß';

  @override
  String get pinwallColorYellow => 'Gelb';

  @override
  String get pinwallColorPeach => 'Pfirsich';

  @override
  String get pinwallColorMint => 'Mint';

  @override
  String get pinwallColorSky => 'Himmelblau';

  @override
  String get pinwallColorBlush => 'Rosé';

  @override
  String get pinwallColorLavender => 'Lavendel';

  @override
  String get pinwallCouldNotSaveNote =>
      'Notiz konnte nicht gespeichert werden.';

  @override
  String get sheetFailedChangesOpUpdatePinwallPost =>
      'Pinnwand-Notiz bearbeiten';

  @override
  String get pinwallPhotoNote => 'Fotonotiz';

  @override
  String get pinwallAddPhotoMenu => 'Foto hinzufügen';

  @override
  String get tonightBreakfast => 'Heute · Frühstück';

  @override
  String get tonightLunch => 'Heute · Mittagessen';

  @override
  String get accountLanguage => 'Sprache';

  @override
  String get accountLanguageSystem => 'System';

  @override
  String get navHome => 'Start';

  @override
  String get navChores => 'Aufgaben';

  @override
  String get navMoney => 'Geld';

  @override
  String get navLists => 'Listen';

  @override
  String get navKitchen => 'Küche';

  @override
  String get offlineBannerTitle => 'Sync-Status';

  @override
  String get offlineBannerStatusOffline => 'Offline';

  @override
  String get offlineBannerStatusPending => 'Ausstehend';

  @override
  String get offlineBannerStatusFailed => 'Fehlgeschlagen';

  @override
  String get offlineBannerRetryHint =>
      'Änderungen werden automatisch erneut gesendet, sobald die Verbindung wieder da ist.';

  @override
  String get offlineBannerOfflineHint =>
      'Du kannst offline weiter Änderungen vornehmen. Alles wird synchronisiert, sobald du wieder verbunden bist.';

  @override
  String get offlineBannerBarOffline =>
      'Offline – Änderungen werden synchronisiert, sobald du wieder online bist';

  @override
  String offlineBannerSyncingCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Änderungen werden synchronisiert…',
      one: '$count Änderung wird synchronisiert…',
    );
    return '$_temp0';
  }

  @override
  String get initialSyncFailed =>
      'Aktualisierung fehlgeschlagen – zum Wiederholen tippen';

  @override
  String syncLastUpdated(String when) {
    return 'Zuletzt aktualisiert: $when';
  }

  @override
  String initialSyncSavedCopy(String when) {
    return 'Gespeicherter Stand · zuletzt aktualisiert: $when';
  }

  @override
  String offlineBannerFailedCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Änderungen konnten nicht synchronisiert werden',
      one: '$count Änderung konnte nicht synchronisiert werden',
    );
    return '$_temp0';
  }

  @override
  String get offlineBannerFailedOne =>
      'Eine Änderung konnte nicht synchronisiert werden';

  @override
  String offlineBannerConflictCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge zweimal geändert. Was soll bleiben?',
      one: '$count Eintrag zweimal geändert. Was soll bleiben?',
    );
    return '$_temp0';
  }

  @override
  String get offlineBannerConflictOne =>
      'An zwei Stellen geändert. Was soll bleiben?';

  @override
  String get offlineBannerRetry => 'Wiederholen';

  @override
  String get composerScanList => 'Liste scannen';

  @override
  String get composerAddItem => 'Eintrag hinzufügen';

  @override
  String get listItemViewPhoto => 'Foto ansehen';

  @override
  String get listItemAddPhoto => 'Foto hinzufügen';

  @override
  String get listItemRemovePhoto => 'Foto entfernen';

  @override
  String get listItemQuantityAmount => 'Menge';

  @override
  String get listItemNoteLabel => 'Notiz';

  @override
  String listDetailProgress(int done, int total) {
    return '$done von $total erledigt';
  }

  @override
  String listOpenCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count offen',
      one: '$count offen',
      zero: 'Alles erledigt',
    );
    return '$_temp0';
  }

  @override
  String get listSortListView => 'Listenansicht';

  @override
  String listItemAddedBy(String name) {
    return 'Von $name eingetragen';
  }

  @override
  String listItemMarkUnchecked(String name) {
    return '$name als unerledigt markieren';
  }

  @override
  String listItemMarkChecked(String name) {
    return '$name als erledigt markieren';
  }

  @override
  String listItemViewPhotoFor(String name) {
    return 'Foto für $name ansehen';
  }

  @override
  String listItemRetryPhotoFor(String name) {
    return 'Foto für $name nicht gesendet. Erneut versuchen';
  }

  @override
  String get listItemFailedSave =>
      'Speichern fehlgeschlagen – tippe auf die Sync-Leiste zum Wiederholen';

  @override
  String get listItemUnit => 'Einheit';

  @override
  String get listItemMoveUp => 'Nach oben';

  @override
  String get listItemMoveDown => 'Nach unten';

  @override
  String get pinwallMoveLeft => 'Nach links';

  @override
  String get pinwallMoveRight => 'Nach rechts';

  @override
  String listEditDetailsFor(String name) {
    return 'Details zu $name';
  }

  @override
  String get listEditUnitAdd => 'Einheit hinzufügen';

  @override
  String listEditUnitValue(String unit) {
    return 'Einheit: $unit';
  }

  @override
  String get listEditPriceAdd => 'Preis hinzufügen';

  @override
  String listEditPriceValue(String price) {
    return 'Preis: $price';
  }

  @override
  String get listEditNoteAdd => 'Notiz hinzufügen';

  @override
  String listEditNoteValue(String note) {
    return 'Notiz: $note';
  }

  @override
  String get listEditClearUnit => 'Einheit entfernen';

  @override
  String get listEditClearPrice => 'Preis entfernen';

  @override
  String get listEditBack => 'Zurück zu den Details';

  @override
  String listEditDeleteItem(String name) {
    return '$name löschen';
  }

  @override
  String get listEditUnitPieces => 'Stk.';

  @override
  String get listEditUnitPack => 'Pck.';

  @override
  String get listEditUnitCan => 'Dose';

  @override
  String get listEditUnitBottle => 'Flasche';

  @override
  String get listItemOneLess => 'Eins weniger';

  @override
  String get listItemOneMore => 'Eins mehr';

  @override
  String get scanReadingList => 'Liste wird gelesen…';

  @override
  String get scanCouldNotProcess =>
      'Bild konnte nicht verarbeitet werden. Bitte versuche es erneut.';

  @override
  String get scanSnapYourList => 'Liste fotografieren';

  @override
  String get scanTakePhoto => 'Foto aufnehmen';

  @override
  String get scanChooseFromGallery => 'Aus Galerie wählen';

  @override
  String get appDialogClose => 'Schließen';

  @override
  String get shellNotifications => 'Benachrichtigungen';

  @override
  String get shellAccount => 'Konto';

  @override
  String get currencyDropdownLabel => 'Währung';

  @override
  String get passwordStrengthWeak => 'Schwach';

  @override
  String get passwordStrengthFair => 'Mittel';

  @override
  String get passwordStrengthGood => 'Gut';

  @override
  String get passwordStrengthStrong => 'Stark';

  @override
  String get checkToggleChecked => 'Abgehakt';

  @override
  String get checkToggleNotChecked => 'Nicht abgehakt';

  @override
  String get calendarTomorrow => 'Morgen';

  @override
  String get authLoginEmail => 'E-Mail';

  @override
  String get authLoginYouExample => 'du@example.com';

  @override
  String get authLoginPassword => 'Passwort';

  @override
  String get authLoginForgotPassword => 'Passwort vergessen?';

  @override
  String get authLoginFillAllFields => 'Fülle alle Felder aus.';

  @override
  String get authLoginEmailRequired => 'E-Mail ist erforderlich.';

  @override
  String get authLoginPasswordRequired => 'Passwort ist erforderlich.';

  @override
  String get authLoginRememberMe => 'Angemeldet bleiben';

  @override
  String get authLoginGoogle => 'Mit Google fortfahren';

  @override
  String get authLoginApple => 'Mit Apple fortfahren';

  @override
  String get authLoginNoMethods =>
      'Auf diesem Server ist keine Anmeldemethode aktiviert. Wer ihn betreibt, muss die E-Mail-Anmeldung einschalten oder Google bzw. Apple verbinden.';

  @override
  String get authLoginWithEmailButton => 'Mit E-Mail anmelden';

  @override
  String get authSignupWithEmailButton => 'Mit E-Mail registrieren';

  @override
  String get authSignupGuestPrompt => 'Erst mal umschauen?';

  @override
  String get authVerifyTitle => 'E-Mail bestätigen';

  @override
  String authVerifyBody(String email) {
    return 'Gib den Code ein, den wir an $email geschickt haben.';
  }

  @override
  String get authVerifyCodeLabel => 'Bestätigungscode';

  @override
  String get authVerifyCodeHint => '8-stelliger Code aus der E-Mail';

  @override
  String get authVerifyButton => 'Bestätigen';

  @override
  String get authVerifyResend => 'Neuen Code senden';

  @override
  String get authVerifySent =>
      'Ein neuer Code ist unterwegs. Sieh im Posteingang und im Spam-Ordner nach.';

  @override
  String get authVerifyInvalid => 'Dieser Code ist ungültig oder abgelaufen.';

  @override
  String get authVerifyCodeRequired => 'Gib den Code aus deiner E-Mail ein.';

  @override
  String get authLoginUnverified =>
      'Deine E-Mail ist noch nicht bestätigt. Bestätige sie, um dich anzumelden.';

  @override
  String get accountVerifyPendingTitle => 'Konto fertig einrichten';

  @override
  String accountVerifyPendingBody(String email) {
    return 'Wir haben einen Code an $email geschickt. Gib ihn ein, um dein Konto fertigzustellen.';
  }

  @override
  String get accountVerifyEnterCode => 'Code eingeben';

  @override
  String get accountVerifyUseDifferentAddress => 'Andere Adresse verwenden';

  @override
  String get accountVerifyLater =>
      'Du kannst den Code jederzeit auf deiner Kontoseite eingeben.';

  @override
  String get accountUpgradeWithEmail => 'E-Mail und Passwort verwenden';

  @override
  String get oauthBackToAccount => 'Zurück zum Konto';

  @override
  String authLoginOAuthUnsupported(String provider) {
    return '$provider-Anmeldung ist derzeit nur im Web, auf Android und iOS verfügbar.';
  }

  @override
  String get authLoginResetPasswordTitle => 'Passwort zurücksetzen';

  @override
  String get authLoginSendResetCode => 'Code senden';

  @override
  String get authLoginResetCodeLabel => 'Code';

  @override
  String get authLoginResetCodeHint => 'Füge den Code aus deiner E-Mail ein';

  @override
  String get authLoginResetPasswordButton => 'Passwort zurücksetzen';

  @override
  String get authServerLink => 'Server wählen';

  @override
  String get authServerSheetTitle => 'Server wählen';

  @override
  String get authServerSheetBody =>
      'Gib die Adresse ein, unter der du mitlist öffnest, oder scanne den Code aus der Web-App (mitlist auf deinem Handy). Leer lassen für den Standardserver.';

  @override
  String get authServerUrlLabel => 'Serveradresse';

  @override
  String get authServerUrlHint => 'mitlist.example.com';

  @override
  String get authServerUrlInvalid =>
      'Gib die Adresse ein, unter der du mitlist öffnest, zum Beispiel mitlist.example.com. Die Handy-App braucht https.';

  @override
  String get authServerUnreachable =>
      'Unter dieser Adresse hat kein mitlist-Server geantwortet.';

  @override
  String get authServerSave => 'Diesen Server verwenden';

  @override
  String get authServerReset => 'Zurück zum Standardserver';

  @override
  String get authServerNoDefault =>
      'Diese Version hat keinen Standardserver. Gib die Adresse deines Servers ein, um fortzufahren.';

  @override
  String get authLoginResetCodeSent =>
      'Falls es zu dieser E-Mail ein Konto gibt, ist ein Code unterwegs.';

  @override
  String get authEmailDown =>
      'Wir können gerade keine E-Mails verschicken. Bitte versuch es später noch einmal.';

  @override
  String get authEmailDownOthers =>
      'Wir können gerade keine E-Mails verschicken. Nimm einen der anderen Wege oder versuch es später noch einmal.';

  @override
  String get authEmailDelayed =>
      'Gerade gehen keine E-Mails raus. Dein Code kommt, sobald es wieder klappt.';

  @override
  String get authLoginResetUnavailable =>
      'Dieser Server kann keine E-Mails senden, daher lässt sich das Passwort hier nicht zurücksetzen. Wende dich an die Person, die ihn betreibt.';

  @override
  String get authSignupEmailTaken =>
      'Mit dieser E-Mail gibt es schon ein Konto. Melde dich stattdessen an.';

  @override
  String get authLoginResetFillAllFields =>
      'Fülle den Code und beide Passwortfelder aus.';

  @override
  String get authLoginResetSuccess =>
      'Passwort aktualisiert. Du bist angemeldet.';

  @override
  String get authLinkOpenInApp => 'In der mitlist-App öffnen';

  @override
  String get authLinkContinueInBrowser => 'Im Browser fortfahren';

  @override
  String get authLinkBackToLogin => 'Zurück zur Anmeldung';

  @override
  String get authVerifyLinkBody =>
      'Nur noch ein Schritt. Bestätige in der installierten App oder direkt hier im Browser.';

  @override
  String get authVerifyLinkMissing =>
      'Diesem Link fehlt der Code. Gib stattdessen den Code aus deiner E-Mail ein.';

  @override
  String get authVerifyLinkVerifying => 'E-Mail wird bestätigt…';

  @override
  String get authVerifyLinkSuccess => 'E-Mail bestätigt. Du bist dabei.';

  @override
  String get authResetTitle => 'Neues Passwort wählen';

  @override
  String get authResetBody =>
      'Wähle ein neues Passwort für dein Konto. Sobald es gespeichert ist, bist du angemeldet.';

  @override
  String get authResetSubmit => 'Passwort speichern und anmelden';

  @override
  String get authResetInvalidCode =>
      'Dieser Code ist ungültig oder abgelaufen. Fordere auf dem Anmeldebildschirm einen neuen an.';

  @override
  String get authSignupEmail => 'E-Mail';

  @override
  String get authSignupEmailHint => 'du@example.com';

  @override
  String get authSignupPassword => 'Passwort';

  @override
  String get authSignupCreateAccount => 'Konto erstellen';

  @override
  String get authSignupHaveAccount => 'Hast du ein Konto?';

  @override
  String get authSignupClosedTitle =>
      'Dieser Server nimmt keine neuen Konten an';

  @override
  String get authSignupClosedBody =>
      'Melde dich an, wenn du schon ein Konto hast, oder frag, wer diesen Server betreibt.';

  @override
  String get authSignupInviteTitle =>
      'Neue Konten brauchen hier eine Einladung';

  @override
  String get authSignupInviteBody =>
      'Öffne den Einladungslink, den dir jemand aus deinem Haushalt geschickt hat, und registriere dich von dort.';

  @override
  String get authSignupSignInLink => 'Anmelden';

  @override
  String get authSignupFillAllFields => 'Fülle alle Felder aus.';

  @override
  String get authSignupPasswordMinLength =>
      'Passwort muss mindestens 10 Zeichen lang sein.';

  @override
  String get authPasswordTooLong =>
      'Das Passwort ist zu lang. Nutze höchstens 72 Zeichen, mit Umlauten oder Emojis weniger.';

  @override
  String get authEmailInvalid => 'Gib eine gültige E-Mail-Adresse ein.';

  @override
  String get authSignupNameRequired => 'Name ist erforderlich.';

  @override
  String get authSignupEmailRequired => 'E-Mail ist erforderlich.';

  @override
  String get authSignupPasswordRequired => 'Passwort ist erforderlich.';

  @override
  String get passwordRequirementLength => 'Mindestens 10 Zeichen';

  @override
  String get authSignupNameHint => 'Dein Name';

  @override
  String get authSignupTermsPrefix =>
      'Mit der Kontoerstellung stimmst du unseren ';

  @override
  String get authSignupAnd => ' und der ';

  @override
  String get authSignupPeriod => ' zu.';

  @override
  String get authSignupPrivacyPolicy => 'Datenschutzerklärung';

  @override
  String get authSignupTermsP1 =>
      'Nutze mitlist verantwortungsvoll. Geteilte Haushaltsinhalte sind für die Mitglieder dieses Haushalts sichtbar.';

  @override
  String get authSignupTermsP2 =>
      'Lade keine rechtswidrigen Inhalte hoch, gib dich nicht als andere aus und missbrauche den Dienst nicht. Konten und geteilte Daten können bei Missbrauch entfernt werden.';

  @override
  String get authSignupTermsP3 =>
      'Haushalte mit bis zu vier Mitgliedern nutzen den gehosteten Dienst kostenlos. Größere Haushalte brauchen ein Premium-Abo, das du jederzeit kündigen kannst. Bewahre für wichtige Inhalte einen eigenen Export auf.';

  @override
  String get legalReadFullText => 'Vollständigen Text lesen';

  @override
  String get authSignupPrivacyP1 =>
      'mitlist speichert die Kontodaten und Haushaltsinhalte, die für den Betrieb der App erforderlich sind.';

  @override
  String get authSignupPrivacyP2 =>
      'Geteilte Daten wie Listen, Aufgaben, Ausgaben und Rezepte sind für andere Mitglieder desselben Haushalts sichtbar.';

  @override
  String get authSignupPrivacyP3 =>
      'Gib nur Informationen an, die du gern mit deinem Haushalt teilst.';

  @override
  String get authJoinInvitedTo => 'Du bist eingeladen bei';

  @override
  String authJoinMemberCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Mitglieder',
      one: '$count Mitglied',
    );
    return '$_temp0';
  }

  @override
  String get authJoinAccept => 'Einladung annehmen';

  @override
  String get authJoinDecline => 'Ablehnen';

  @override
  String get authJoinCheckingInvite => 'Einladung wird geprüft…';

  @override
  String get authJoinExpired =>
      'Diese Einladung ist abgelaufen. Frag nach einer neuen.';

  @override
  String get authJoinTitle => 'Haushalt beitreten';

  @override
  String get authJoinSignInToJoin => 'Anmelden und beitreten';

  @override
  String get authJoinCreateToJoin => 'Konto erstellen und beitreten';

  @override
  String get authJoinCouldNotLoad =>
      'Einladungsdetails konnten nicht geladen werden.';

  @override
  String get authJoinJoining => 'Beitritt läuft…';

  @override
  String get authJoinYoureIn => 'Du bist dabei.';

  @override
  String authJoinInviteCodeSemantic(String code) {
    return 'Einladungscode: $code';
  }

  @override
  String authJoinErrorWithHint(String error) {
    return '$error\n\nDu kannst auch einen Code über die Haushaltsauswahl eingeben.';
  }

  @override
  String get authOnboardingHaveCode => 'Hast du einen Einladungscode?';

  @override
  String get authOnboardingNameTitle => 'Gib deinem Haushalt einen Namen';

  @override
  String get authOnboardingNameBody => 'Du kannst ihn später ändern.';

  @override
  String get authOnboardingPinIt => 'Haushalt erstellen';

  @override
  String get authOnboardingInviteTitle => 'Hol deine Mitbewohner dazu';

  @override
  String get authOnboardingInviteBody =>
      'Teile diesen Code. Wer ihn eingibt, tritt deinem Haushalt bei.';

  @override
  String get authOnboardingGoToBoard => 'Weiter';

  @override
  String get authOnboardingResolving => 'Dein Haushalt wird geöffnet…';

  @override
  String get hubStatsChores => 'Aufgaben';

  @override
  String get hubStatsDue => 'fällig';

  @override
  String get hubStatsBalance => 'Saldo';

  @override
  String get hubStatsLists => 'Listen';

  @override
  String get hubStatsReminders => 'Erinnerungen';

  @override
  String get hubStatsPinwallReminder => 'Pinnwand-Erinnerung';

  @override
  String get hubStatsPinwallReminders => 'Pinnwand-Erinnerungen';

  @override
  String get hubQuickAddTitle => 'Schnell hinzufügen';

  @override
  String get hubQuickAddChore => 'Aufgabe hinzufügen';

  @override
  String get hubQuickAddExpense => 'Ausgabe hinzufügen';

  @override
  String get hubQuickAddNote => 'Notiz anpinnen';

  @override
  String get hubQuickAddList => 'Neue Liste';

  @override
  String get hubActivityTitle => 'Aktivität';

  @override
  String get hubActivityEmpty =>
      'Noch nichts los.\nAktivitäten aus deinem Haushalt erscheinen hier.';

  @override
  String get hubActivityError =>
      'Aktivität konnte nicht geladen werden. Zum Wiederholen nach unten ziehen.';

  @override
  String get storePickerTitle => 'Geschäft wählen';

  @override
  String get storePickerNoStore => 'Kein Geschäft';

  @override
  String get storePickerNoStoreDesc =>
      'Nach Kategorie statt nach Geschäft sortieren';

  @override
  String get storePickerLoadError => 'Geschäfte konnten nicht geladen werden.';

  @override
  String get smartCaptureLaunchTitle => 'Foto prüfen';

  @override
  String get hubQuickAddToList => 'Zu einer Liste hinzufügen';

  @override
  String get hubQuickAddShoppingTrip => 'Einkauf starten';

  @override
  String get appBottomSheetDiscardTitle => 'Änderungen verwerfen?';

  @override
  String get appBottomSheetDiscardBody => 'Du hast ungespeicherte Änderungen.';

  @override
  String get appBottomSheetKeepEditing => 'Weiter bearbeiten';

  @override
  String get sheetExpenseDetailTitle => 'Ausgabendetails';

  @override
  String get sheetExpenseDetailSplits => 'Aufteilungen';

  @override
  String get sheetSettlementTitle => 'Ausgleich eintragen';

  @override
  String get sheetGroupSettingsTitle => 'Haushaltseinstellungen';

  @override
  String get sheetGroupSettingsName => 'Haushaltsname';

  @override
  String get sheetGroupSettingsSaved => 'Einstellungen gespeichert';

  @override
  String get sheetGroupSettingsCurrencyLocked =>
      'Die Währung lässt sich nicht mehr ändern, sobald der Haushalt eine Ausgabe, eine Zahlung oder eine wiederkehrende Ausgabe erfasst hat.';

  @override
  String get sheetGroupSettingsTimeZone => 'Zeitzone';

  @override
  String get sheetGroupSettingsTimeZoneDesc =>
      'Nach den Tagen dieser Zeitzone werden Aufgaben fällig und wiederkehrende Ausgaben gebucht.';

  @override
  String sheetGroupSettingsUseDeviceTimeZone(String zone) {
    return 'Zeitzone dieses Handys verwenden ($zone)';
  }

  @override
  String get notificationRecurringExpensePausedTitle =>
      'Wiederkehrende Ausgabe pausiert';

  @override
  String notificationRecurringExpensePausedMemberLeft(String expense) {
    return '$expense wurde pausiert: Die Person, die sie bezahlt, hat den Haushalt verlassen. Lege fest, wer jetzt bezahlt, um sie fortzusetzen.';
  }

  @override
  String notificationRecurringExpensePausedCurrency(String expense) {
    return '$expense wurde pausiert, weil der Betrag nicht in der Währung des Haushalts ist. Stelle sie auf die Währung des Haushalts um, um sie fortzusetzen.';
  }

  @override
  String get sheetGroupSettingsLeave => 'Haushalt verlassen';

  @override
  String get sheetGroupSettingsLeaveConfirm =>
      'Was du hinzugefügt hast, bleibt hier für die anderen. Offenes Geld bleibt offen: Du findest es unter „Profil“.';

  @override
  String get sheetGroupSettingsLeaveAction => 'Verlassen';

  @override
  String sheetGroupSettingsLeftHousehold(String name) {
    return 'Du hast $name verlassen';
  }

  @override
  String householdGoneNotice(String name) {
    return 'Du bist nicht mehr in $name';
  }

  @override
  String get sheetGroupSettingsDelete => 'Haushalt löschen';

  @override
  String get sheetGroupSettingsDeleteConfirm =>
      'Der Haushalt und alle zugehörigen Daten werden endgültig gelöscht. Das lässt sich nicht rückgängig machen.';

  @override
  String get sheetRecipeAddToListTitle => 'Zur Liste hinzufügen';

  @override
  String sheetRecipeAddToListAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge hinzugefügt',
      one: '$count Eintrag hinzugefügt',
    );
    return '$_temp0';
  }

  @override
  String get sheetJoinTitle => 'Haushalt beitreten';

  @override
  String get sheetJoinCodeLabel => 'Einladungscode';

  @override
  String get sheetJoinJoin => 'Beitreten';

  @override
  String get joinPasteButton => 'Einfügen';

  @override
  String get joinScanButton => 'Scannen';

  @override
  String get joinScanTitle => 'Einladungscode scannen';

  @override
  String get joinScanHint =>
      'Richte die Kamera auf den Einladungs-QR-Code des Haushalts';

  @override
  String get joinScanCameraError =>
      'Kamera konnte nicht geöffnet werden. Prüfe die Kameraberechtigung und versuche es erneut.';

  @override
  String get joinPasteFilled => 'Einladungscode eingefügt';

  @override
  String get joinPasteNoCode =>
      'Kein Einladungscode oder Link in der Zwischenablage gefunden';

  @override
  String get sheetCreateHouseholdTitle => 'Haushalt erstellen';

  @override
  String get sheetCreateHouseholdName => 'Haushaltsname';

  @override
  String get sheetCreateHouseholdNameHint => 'z. B. WG 4B';

  @override
  String get sheetInviteTitle => 'In den Haushalt einladen';

  @override
  String get sheetInviteCopy => 'Link kopieren';

  @override
  String get sheetInviteCopied => 'Einladungslink kopiert';

  @override
  String get sheetInviteShare => 'Link teilen';

  @override
  String get sheetCreateListTitle => 'Neue Liste';

  @override
  String get sheetCreateListName => 'Listenname';

  @override
  String get sheetCreateListNameHint => 'z. B. Wocheneinkauf';

  @override
  String get sheetCreateListType => 'Typ';

  @override
  String get sheetCreateListTypeShopping => 'Einkauf';

  @override
  String get sheetCreateListTypeTodo => 'To-do';

  @override
  String get sheetCreateListTypeCustom => 'Eigene';

  @override
  String get sheetCostSummaryTitle => 'Kostenübersicht';

  @override
  String get sheetCostSummaryTotal => 'Gesamt';

  @override
  String get sheetConflictTitle => 'Was soll bleiben?';

  @override
  String get sheetConflictKeep => 'Behalten';

  @override
  String get sheetConflictNone => 'Nichts zu klären.';

  @override
  String get sheetConflictItemChanged => 'Ein Eintrag wurde geändert';

  @override
  String get sheetConflictExpenseChanged => 'Eine Ausgabe wurde geändert';

  @override
  String sheetConflictField(String label, String value) {
    return '$label: $value';
  }

  @override
  String get sheetConflictNothingShown => 'Keine sichtbaren Änderungen';

  @override
  String get sheetConflictBought => 'Gekauft';

  @override
  String get sheetConflictNotBought => 'Nicht gekauft';

  @override
  String get sheetConflictDescription =>
      'Das wurde woanders geändert, während du es bearbeitet hast.';

  @override
  String get sheetConflictLocal => 'Deins';

  @override
  String get sheetConflictServer => 'Das andere';

  @override
  String get sheetConflictKeepLocal => 'Deins behalten';

  @override
  String get sheetConflictKeepServer => 'Das andere behalten';

  @override
  String get sheetFailedChangesTitle => 'Fehlgeschlagene Änderungen';

  @override
  String get sheetFailedChangesDescription =>
      'Diese Änderungen konnten nicht gespeichert werden. Du kannst sie erneut senden oder verwerfen.';

  @override
  String get sheetFailedChangesRetryAll => 'Alle wiederholen';

  @override
  String get sheetFailedChangesDiscard => 'Verwerfen';

  @override
  String get sheetFailedChangesRetry => 'Wiederholen';

  @override
  String get sheetFailedChangesEmpty =>
      'Keine fehlgeschlagenen Änderungen. Alles ist synchronisiert oder wartet auf einen neuen Versuch.';

  @override
  String get sheetFailedChangesOpAddItem => 'Eintrag hinzufügen';

  @override
  String get sheetFailedChangesOpUpdateItem => 'Eintrag aktualisieren';

  @override
  String get sheetFailedChangesOpDeleteItem => 'Eintrag löschen';

  @override
  String get sheetFailedChangesOpReorderItems => 'Liste umsortieren';

  @override
  String get sheetFailedChangesOpCreateExpense => 'Ausgabe hinzufügen';

  @override
  String get sheetFailedChangesOpUpdateExpense => 'Ausgabe aktualisieren';

  @override
  String get sheetFailedChangesOpDeleteExpense => 'Ausgabe löschen';

  @override
  String get sheetFailedChangesOpCreateRecipe => 'Rezept hinzufügen';

  @override
  String get sheetFailedChangesOpUpdateRecipe => 'Rezept aktualisieren';

  @override
  String get sheetFailedChangesOpDeleteRecipe => 'Rezept löschen';

  @override
  String get sheetFailedChangesOpCompleteChore => 'Aufgabe erledigen';

  @override
  String get sheetFailedChangesOpSkipChore => 'Aufgabe überspringen';

  @override
  String get sheetFailedChangesOpRescheduleChore => 'Aufgabe neu planen';

  @override
  String get sheetFailedChangesOpUndoChore => 'Erledigung rückgängig machen';

  @override
  String get sheetFailedChangesOpCreatePinwallPost => 'Notiz anpinnen';

  @override
  String get sheetFailedChangesOpDeletePinwallPost => 'Pinnwand-Notiz löschen';

  @override
  String get sheetFailedChangesOpChange => 'Änderung';

  @override
  String get sheetGroupSettingsChoreZonesUpdated =>
      'Aufgabenbereiche aktualisiert';

  @override
  String get sheetGroupSettingsRemoveMember => 'Mitglied entfernen';

  @override
  String sheetGroupSettingsRemoveMemberConfirm(String name) {
    return '$name aus diesem Haushalt entfernen?';
  }

  @override
  String sheetGroupSettingsMemberRemoved(String name) {
    return '$name entfernt';
  }

  @override
  String get sheetGroupSettingsHouseholdDeleted => 'Haushalt gelöscht';

  @override
  String get sheetGroupSettingsDescriptionHint =>
      'Ein paar Worte zu diesem Haushalt';

  @override
  String get sheetGroupSettingsChoreZonesLabel => 'Aufgabenbereiche';

  @override
  String get sheetGroupSettingsChoreZonesDesc =>
      'Bereiche deines Zuhauses, nach denen du Aufgaben gruppierst. Du wählst sie beim Hinzufügen einer Aufgabe.';

  @override
  String get sheetGroupSettingsAddZone => 'Bereich hinzufügen';

  @override
  String get sheetGroupSettingsZoneHint => 'Küche, Bad…';

  @override
  String get sheetGroupSettingsSaveZones => 'Bereiche speichern';

  @override
  String get sheetGroupSettingsMembersLabel => 'Mitglieder';

  @override
  String get sheetGroupSettingsFormerMembersLabel => 'Ehemalige Mitglieder';

  @override
  String get sheetGroupSettingsFormerMember => 'Nicht mehr im Haushalt';

  @override
  String sheetGroupSettingsVeryBigNote(int count) {
    return 'Hier wohnen $count Personen. mitlist ist für Haushalte bis etwa 300 Personen gemacht, manche Ansichten brauchen deshalb einen Moment länger.';
  }

  @override
  String get listSectionMenu => 'Bereich';

  @override
  String get listSectionPickTitle => 'Wessen Liste ist das?';

  @override
  String get listSectionWholeHousehold => 'Der ganze Haushalt';

  @override
  String get sectionsTitle => 'Bereiche';

  @override
  String get sectionsHint =>
      'Stockwerke oder Küchen eines großen Haushalts. Listen und Aufteilungen können für einen Bereich sein.';

  @override
  String get sectionsAdd => 'Bereich hinzufügen';

  @override
  String get sectionsJoin => 'Beitreten';

  @override
  String get sectionsLeave => 'Verlassen';

  @override
  String get sectionsChange => 'Bereich ändern';

  @override
  String get sectionsDelete => 'Bereich löschen';

  @override
  String get sectionsNameHint => 'Küche 2';

  @override
  String sectionsPeople(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Personen',
      one: '1 Person',
      zero: 'Noch niemand',
    );
    return '$_temp0';
  }

  @override
  String get sheetGroupSettingsInvite => 'Einladen';

  @override
  String sheetGroupSettingsRemoveMemberTooltip(String name) {
    return '$name entfernen';
  }

  @override
  String get tonightRecipe => 'Rezept';

  @override
  String get tonightHeader => 'Heute Abend';

  @override
  String get tonightCook => 'Kochen';

  @override
  String get tonightNothingPlanned => 'Nichts für heute Abend geplant';

  @override
  String get tonightPlanDinner => 'Abendessen planen';

  @override
  String activityAddedToList(String name, String when) {
    return '$name zu einer Liste hinzugefügt · $when';
  }

  @override
  String activityAddedToNamedList(String name, String list, String when) {
    return '$name zu $list hinzugefügt · $when';
  }

  @override
  String activityAddedItemToList(String when) {
    return 'Einen Eintrag zu einer Liste hinzugefügt · $when';
  }

  @override
  String activityLoggedExpense(String name, String when) {
    return '$name eingetragen · $when';
  }

  @override
  String activityChangedExpenseAmount(
      String name, String before, String after, String when) {
    return '$name von $before auf $after geändert · $when';
  }

  @override
  String activityEditedExpense(String name, String when) {
    return '$name bearbeitet · $when';
  }

  @override
  String activityEditedExpenseGeneric(String when) {
    return 'Eine Ausgabe bearbeitet · $when';
  }

  @override
  String activityLoggedExpenseGeneric(String when) {
    return 'Eine Ausgabe eingetragen · $when';
  }

  @override
  String activityCompletedChore(String name, String when) {
    return '$name erledigt · $when';
  }

  @override
  String activityCompletedChoreGeneric(String when) {
    return 'Eine Aufgabe erledigt · $when';
  }

  @override
  String activitySavedRecipe(String name, String when) {
    return '$name gespeichert · $when';
  }

  @override
  String activitySavedRecipeGeneric(String when) {
    return 'Ein Rezept gespeichert · $when';
  }

  @override
  String activityPlannedMeal(String name, String when) {
    return '$name geplant · $when';
  }

  @override
  String activityUpdatedMealPlan(String when) {
    return 'Essensplan aktualisiert · $when';
  }

  @override
  String get activityYou => 'Du';

  @override
  String get activityMember => 'Mitglied';

  @override
  String inviteLinkShareText(String link, String code) {
    return 'Tritt meinem Haushalt auf mitlist bei.\nHier tippen: $link\nOder öffne mitlist und gib den Code ein: $code';
  }

  @override
  String get recurringTomorrow => 'Morgen';

  @override
  String get recurringCouldNotUpdate =>
      'Wiederkehrende Ausgabe konnte nicht aktualisiert werden.';

  @override
  String get recurringCouldNotDelete =>
      'Wiederkehrende Ausgabe konnte nicht gelöscht werden.';

  @override
  String get recipeAddToListNoLists => 'Keine Listen';

  @override
  String get recipeAddToListCreateListFirst =>
      'Erstelle zuerst eine Liste, um Zutaten hinzuzufügen';

  @override
  String get costSummaryNoPrices =>
      'Noch keine Preise. Tippe auf einen Eintrag und gib seinen Preis ein, dann siehst du, was der Einkauf kostet.';

  @override
  String get costSummaryNotAvailable => 'k. A.';

  @override
  String get costSummaryEqualShare => 'Gleicher Anteil pro Person';

  @override
  String get costSummaryItemsWithPrices => 'Einträge mit Preis';

  @override
  String get costSummaryNone => 'Keine';

  @override
  String get costSummaryGenerateExpense => 'Ausgabe erstellen';

  @override
  String get createListShoppingDesc =>
      'Ideal für Lebensmitteleinkäufe und Besorgungen mit Mengen.';

  @override
  String get createListNameRequired => 'Listenname ist erforderlich';

  @override
  String get createListCreated => 'Liste erstellt';

  @override
  String get joinCodeFormatHint =>
      'Codes sehen aus wie WORT-WORT-X7WM2K9PQ6R8S. Frag die Person, die dich eingeladen hat.';

  @override
  String get joinCodeFormatHintSpoken =>
      'Die vier Buchstaben oder der Code aus der Einladung.';

  @override
  String inviteCodeLabel(String code) {
    return 'Einladungscode: $code';
  }

  @override
  String get inviteQrTitle => 'QR-Code zur Einladung';

  @override
  String get inviteQrSemantic => 'QR-Code zur Einladung';

  @override
  String get inviteQrHint =>
      'Scanne ihn mit der Handykamera, um beizutreten, oder teile den Code unten.';

  @override
  String get inviteGenerating => 'Wird generiert…';

  @override
  String get inviteNewCode => 'Neuer Code';

  @override
  String get createHouseholdCreated => 'Haushalt erstellt';

  @override
  String get createHouseholdDescriptionOptional => 'Beschreibung (optional)';

  @override
  String get oauthMissingParams => 'Fehlende OAuth-Callback-Parameter.';

  @override
  String get oauthSigningYouIn => 'Du wirst angemeldet';

  @override
  String get expenseCreationSharesNegative =>
      'Anteile dürfen nicht negativ sein.';

  @override
  String get expenseCreationSharesWhole =>
      'Anteile sind ganze Zahlen, etwa 1 oder 2.';

  @override
  String get expenseCreationAssignShare => 'Weise mindestens einen Anteil zu.';

  @override
  String get expenseCreationCouldNotLoadMembers =>
      'Haushaltsmitglieder konnten nicht geladen werden.';

  @override
  String get expenseCreationJoinHouseholdSplit =>
      'Tritt einem Haushalt bei oder erstelle einen, um diese Ausgabe aufzuteilen.';

  @override
  String get expenseDetailFailedLoadReceipt =>
      'Beleg konnte nicht geladen werden';

  @override
  String get expenseDetailReceipt => 'Beleg';

  @override
  String get expenseDetailView => 'Ansehen';

  @override
  String get expenseDetailNotSplitYet =>
      'Diese Ausgabe wurde noch nicht aufgeteilt.';

  @override
  String get expenseDetailAddReceipt => 'Foto vom Beleg hinzufügen';

  @override
  String pinwallLinkedTo(String entity) {
    return 'Verknüpft mit $entity';
  }

  @override
  String get commonView => 'Ansehen';

  @override
  String get notificationsOpenList => 'Liste öffnen';

  @override
  String get notificationsOpenChore => 'Aufgabe öffnen';

  @override
  String get notificationsOpenMoney => 'Ausgaben öffnen';

  @override
  String get notificationsOpenRecipes => 'Rezepte öffnen';

  @override
  String get notificationsOpenHousehold => 'Haushalt öffnen';

  @override
  String get notificationChoreDueSoonTitle => 'Aufgabe bald fällig';

  @override
  String notificationChoreDueSoonBody(String choreName) {
    return '$choreName ist bald fällig';
  }

  @override
  String get notificationChoreDueTodayTitle => 'Deine Aufgabe heute';

  @override
  String notificationChoreDueTodayBody(String choreName) {
    return '$choreName';
  }

  @override
  String get notificationChoreOverdueTitle => 'Aufgabe überfällig';

  @override
  String notificationChoreOverdueBody(String choreName) {
    return '$choreName ist überfällig';
  }

  @override
  String notificationListUpdatedTitle(String listName) {
    return '$listName aktualisiert';
  }

  @override
  String notificationListUpdatedManyBody(
      String actorName, num count, String listName, String groupName) {
    return '$actorName hat $count Einträge zu $listName in $groupName hinzugefügt.';
  }

  @override
  String get notificationExpenseCreatedTitle => 'Ausgabe hinzugefügt';

  @override
  String notificationExpenseCreatedBody(
      String actorName, String expenseName, String groupName) {
    return '$actorName hat $expenseName in $groupName hinzugefügt.';
  }

  @override
  String get notificationRecurringExpenseTitle =>
      'Wiederkehrende Ausgabe hinzugefügt';

  @override
  String notificationRecurringExpenseBody(String expenseName) {
    return '$expenseName wurde hinzugefügt.';
  }

  @override
  String get notificationSettlementRequestTitle =>
      'Eine Zahlung zum Bestätigen';

  @override
  String notificationSettlementMemberLeftBody(
      String actorName, String otherName, String amount, String groupName) {
    return '$actorName sagt, $otherName $amount in $groupName gezahlt zu haben. $otherName ist ausgezogen, daher kannst du es bestätigen.';
  }

  @override
  String notificationSettlementConfirmedTitle(String actorName, String amount) {
    return '$actorName hat $amount bestätigt';
  }

  @override
  String get notificationSettlementConfirmedBody =>
      'Die Zahlung zählt jetzt und eure Salden stimmen.';

  @override
  String notificationSettlementDeclinedTitle(String actorName, String amount) {
    return '$actorName hat $amount nicht bestätigt';
  }

  @override
  String notificationSettlementDeclinedBody(String actorName) {
    return 'Die Zahlung zählt nicht, dein Saldo ist wie vorher. Frag $actorName oder trag sie neu ein.';
  }

  @override
  String get notificationMealPlanTitle => 'Essensplan aktualisiert';

  @override
  String notificationMealPlanBody(String actorName, String groupName) {
    return '$actorName hat den Essensplan in $groupName aktualisiert.';
  }

  @override
  String notificationMealPlanDigestBody(
      String actorName, num count, String groupName) {
    return '$actorName hat $count Änderungen am Essensplan in $groupName vorgenommen.';
  }

  @override
  String notificationMealPlanDigestNamesBody(
      String actorName, num count, String groupName, String itemNames) {
    return '$actorName hat $count Änderungen am Essensplan in $groupName vorgenommen: $itemNames';
  }

  @override
  String get notificationExpensesDigestTitle => 'Ausgaben hinzugefügt';

  @override
  String notificationExpensesDigestBody(
      String actorName, num count, String groupName) {
    return '$actorName hat $count Ausgaben in $groupName hinzugefügt.';
  }

  @override
  String notificationListAddedTitle(String actorName, String listName) {
    return '$actorName hat $listName ergänzt';
  }

  @override
  String notificationListAddedSeveralTitle(
      String actorName, int others, String listName) {
    String _temp0 = intl.Intl.pluralLogic(
      others,
      locale: localeName,
      other: '$others weitere',
      one: 'eine weitere Person',
    );
    return '$actorName und $_temp0 haben $listName ergänzt';
  }

  @override
  String notificationExpenseNewTitle(String actorName, String expenseName) {
    return '$actorName hat $expenseName eingetragen';
  }

  @override
  String notificationExpensePaidTitle(
      String payerName, String amount, String expenseName) {
    return '$payerName hat $amount für $expenseName bezahlt';
  }

  @override
  String notificationExpenseShareBody(String share) {
    return 'Dein Anteil: $share.';
  }

  @override
  String notificationExpenseYouPaidBody(String amount, String owed) {
    return 'Du hast $amount bezahlt und bekommst $owed zurück.';
  }

  @override
  String notificationExpensesNewTitle(String actorName, int count) {
    return '$actorName hat $count Ausgaben eingetragen';
  }

  @override
  String notificationExpensesShareBody(String share, String expenseNames) {
    return 'Dein Anteil ist $share: $expenseNames';
  }

  @override
  String notificationBillTitle(String expenseName) {
    return '$expenseName ist heute fällig';
  }

  @override
  String notificationBillShareBody(
      String payerName, String amount, String share) {
    return '$payerName zahlt $amount. Dein Anteil von $share ist schon im Saldo.';
  }

  @override
  String notificationBillYouPayBody(String amount, String owed) {
    return 'Du zahlst $amount. Die $owed der anderen sind schon im Saldo.';
  }

  @override
  String notificationSettlementPaidYouTitle(String actorName, String amount) {
    return 'Hat $actorName dir $amount gezahlt?';
  }

  @override
  String notificationSettlementYouPaidTitle(String actorName, String amount) {
    return 'Hast du $actorName $amount gezahlt?';
  }

  @override
  String get notificationSettlementAskBody =>
      'Bestätige es, dann stimmen eure Salden.';

  @override
  String notificationMealsTitle(String actorName) {
    return '$actorName hat den Essensplan geändert';
  }

  @override
  String notificationMemberJoinedTitle(String actorName, String groupName) {
    return '$actorName ist jetzt in $groupName';
  }

  @override
  String get notificationMemberJoinedBody =>
      'Ihr seht ab jetzt, was jeder von euch einträgt.';

  @override
  String get notificationWeeklyDigestTitle => 'Wochenübersicht';

  @override
  String notificationWeeklyDigestBody(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Dein Haushalt hatte diese Woche $count Aktivitäten',
      one: 'Dein Haushalt hatte diese Woche $count Aktivität',
      zero: 'Diese Woche gab es keine Haushaltsaktivität',
    );
    return '$_temp0';
  }

  @override
  String notificationWeeklyDigestGroupBody(String groupName, num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$groupName hatte diese Woche $count Aktivitäten',
      one: '$groupName hatte diese Woche 1 Aktivität',
      zero: 'Diese Woche gab es in $groupName keine Aktivität',
    );
    return '$_temp0';
  }

  @override
  String get notificationPinwallReminderTitle => 'Erinnerung';

  @override
  String get notificationListReminderTitle => 'Listenerinnerung';

  @override
  String notificationListReminderBody(String listName, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$listName · $count Einträge offen',
      one: '$listName · $count Eintrag offen',
      zero: '$listName',
    );
    return '$_temp0';
  }

  @override
  String get listReminderMenuSet => 'Erinnerung setzen';

  @override
  String get listReminderMenuChange => 'Erinnerung ändern';

  @override
  String get listReminderMenuClear => 'Erinnerung entfernen';

  @override
  String listReminderSaved(String label) {
    return 'Erinnerung für $label gesetzt.';
  }

  @override
  String get listReminderCleared => 'Erinnerung entfernt.';

  @override
  String get listReminderCouldNotSave =>
      'Erinnerung konnte nicht gespeichert werden. Versuche es erneut.';

  @override
  String get commonPhoto => 'Foto';

  @override
  String cookModeTimerSeconds(String seconds) {
    return '$seconds Sek.';
  }

  @override
  String cookModeTimerMinutes(String minutes) {
    return '$minutes Min.';
  }

  @override
  String cookModeTimerHours(String hours) {
    return '$hours Std.';
  }

  @override
  String cookModeTimerHoursMinutes(String hours, String minutes) {
    return '$hours Std. $minutes Min.';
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
    return 'Timer: $label. Zum Starten tippen';
  }

  @override
  String get errorServerHiccup =>
      'Kurzes Serverproblem. Versuche es gleich noch einmal.';

  @override
  String get errorWifiSignIn =>
      'Für dieses Netzwerk musst du dich vielleicht zuerst anmelden. Öffne dafür eine beliebige Webseite und versuche es dann noch einmal.';

  @override
  String get errorConflict =>
      'Jemand anderes hat das geändert. Aktualisiere und versuche es erneut.';

  @override
  String get errorNotFound =>
      'Nicht gefunden. Es wurde möglicherweise gelöscht.';

  @override
  String get errorNoPermission => 'Du hast keine Berechtigung dafür.';

  @override
  String get errorInviteCodeInvalid =>
      'Dieser Einladungscode funktioniert nicht. Prüfe ihn und versuche es erneut.';

  @override
  String get errorSignInAgain => 'Bitte melde dich erneut an.';

  @override
  String get errorGenericRetry =>
      'Etwas ist schiefgegangen. Bitte versuche es erneut.';

  @override
  String get syncErrorRejected =>
      'Der Server hat diese Änderung nicht angenommen.';

  @override
  String commonNamesAnd(String names, String last) {
    return '$names und $last';
  }

  @override
  String get errorCheckInput =>
      'Da stimmt etwas noch nicht. Prüf deine Eingabe und versuch es noch mal.';

  @override
  String get errorTooManyTries =>
      'Zu viele Versuche. Warte kurz und versuch es dann noch mal.';

  @override
  String get errorManyFromHere =>
      'Aus diesem Netz haben gerade sehr viele angefangen. Nimm ein anderes (mobile Daten oder WLAN) oder versuch es später noch einmal.';

  @override
  String get errorWrongEmailOrPassword =>
      'E-Mail-Adresse und Passwort passen nicht zusammen.';

  @override
  String get errorEmailInvalid =>
      'Diese E-Mail-Adresse sieht nicht richtig aus.';

  @override
  String get errorCurrentPasswordWrong =>
      'Dein aktuelles Passwort stimmt nicht.';

  @override
  String get errorInviteInvalid =>
      'Dieser Einladungscode funktioniert nicht. Prüf ihn oder frag nach einem neuen.';

  @override
  String get errorAlreadyMember => 'Du bist schon in diesem Haushalt.';

  @override
  String get errorHouseholdFull =>
      'Dieser Haushalt ist voll. Erst wenn jemand darin Premium hat, können weitere Personen beitreten.';

  @override
  String get householdRoleAdmin => 'Admin';

  @override
  String get householdRoleMember => 'Mitglied';

  @override
  String get errorLeaveLastMember =>
      'Außer dir ist niemand in diesem Haushalt. Lösche ihn, statt ihn zu verlassen.';

  @override
  String get errorLastAdmin => 'Ein Haushalt braucht mindestens einen Admin.';

  @override
  String get errorCurrencyLocked =>
      'Die Währung lässt sich nur ändern, solange noch nichts ausgegeben oder ausgeglichen wurde.';

  @override
  String get errorAccountInactive => 'Dieses Konto ist nicht mehr aktiv.';

  @override
  String get errorGuestsDisabled => 'Dieser Server erlaubt keine Gastkonten.';

  @override
  String get errorPasswordSignInDisabled =>
      'Auf diesem Server ist die Anmeldung mit E-Mail und Passwort ausgeschaltet.';

  @override
  String get createListTodoDesc =>
      'Eine einfache Checkliste für Dinge, die erledigt werden müssen.';

  @override
  String get createListCustomDesc =>
      'Eine flexible Liste für alles, was nicht ins Schema passt.';

  @override
  String get createListHouseholdLabel => 'Haushalt';

  @override
  String get createListNoHousehold => 'Kein Haushalt verfügbar.';

  @override
  String get authOnboardingCodeHint => 'z. B. SUNNY-TACO-…';

  @override
  String get sheetJoinCodeExample => 'SUNNY-TACO-X7WM2K9PQ6R8S';

  @override
  String get inviteQrUnavailable => 'QR nicht verfügbar';

  @override
  String expenseCreationSplitAssignedOf(String assigned, String total) {
    return '$assigned von $total';
  }

  @override
  String expenseCreationSplitAmountsNegative(String assigned) {
    return '$assigned · Beträge dürfen nicht negativ sein';
  }

  @override
  String expenseCreationSplitLeftToAssign(String assigned, String remaining) {
    return '$assigned · $remaining noch zuzuweisen';
  }

  @override
  String get expenseCreationSplitTooSmall =>
      'Der Betrag ist zu klein für diese Aufteilung';

  @override
  String expenseCreationSplitOver(String assigned, String over) {
    return '$assigned · $over zu viel';
  }

  @override
  String expenseCreationSplitPercentRange(String sum) {
    return '$sum % zugewiesen · jeder Anteil muss zwischen 0 und 100 % liegen';
  }

  @override
  String expenseCreationSplitPercentOf100(String sum) {
    return '$sum % von 100 %';
  }

  @override
  String expenseCreationSplitSharesPerShare(num count, String perShare) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Anteile · $perShare pro Anteil',
      one: '$count Anteil · $perShare pro Anteil',
    );
    return '$_temp0';
  }

  @override
  String expenseCreationSplitEach(String amount) {
    return '$amount pro Person';
  }

  @override
  String expenseCreationSplitApproxEach(String amount) {
    return '≈ $amount pro Person';
  }

  @override
  String expenseCreationRemoveFromSplit(String name) {
    return '$name aus Aufteilung entfernen';
  }

  @override
  String expenseCreationAddToSplit(String name) {
    return '$name zur Aufteilung hinzufügen';
  }

  @override
  String get expenseDetailCouldNotLoadSplits =>
      'Aufteilungen konnten nicht geladen werden.';

  @override
  String get expenseDetailCouldNotLoadReceipts =>
      'Belege konnten nicht geladen werden.';

  @override
  String get expenseDetailCouldNotRemoveReceipt =>
      'Beleg konnte nicht entfernt werden.';

  @override
  String get expenseDetailRemoving => 'Wird entfernt…';

  @override
  String get recipeAddToListTargetList => 'Liste';

  @override
  String get recipeAddToListNoIngredients => 'Keine Zutaten';

  @override
  String get recipeAddToListNoIngredientsDesc =>
      'Dieses Rezept hat keine erkannten Zutaten';

  @override
  String recipeAddToListNoteFrom(String title) {
    return 'Aus dem Rezept: $title';
  }

  @override
  String recipeAddToListRemoveFromSelection(String name) {
    return '$name aus Auswahl entfernen';
  }

  @override
  String recipeAddToListAddToSelection(String name) {
    return '$name zur Auswahl hinzufügen';
  }

  @override
  String get pinwallCouldNotLoad => 'Pinnwand konnte nicht geladen werden.';

  @override
  String get aisleOther => 'Sonstiges';

  @override
  String hubHouseholdsCurrent(String name) {
    return 'Haushalte, aktuell $name';
  }

  @override
  String recipeDetailStepCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Schritte',
      one: '$count Schritt',
    );
    return '$_temp0';
  }

  @override
  String get currencyUsd => 'USD - US-Dollar';

  @override
  String get currencyEur => 'EUR - Euro';

  @override
  String get currencyGbp => 'GBP - Britisches Pfund';

  @override
  String get currencyJpy => 'JPY - Japanischer Yen';

  @override
  String get currencyCad => 'CAD - Kanadischer Dollar';

  @override
  String get currencyAud => 'AUD - Australischer Dollar';

  @override
  String get currencyChf => 'CHF - Schweizer Franken';

  @override
  String get currencySek => 'SEK - Schwedische Krone';

  @override
  String get currencyNok => 'NOK - Norwegische Krone';

  @override
  String get currencyDkk => 'DKK - Dänische Krone';

  @override
  String get currencyPln => 'PLN - Polnischer Złoty';

  @override
  String get currencyCzk => 'CZK - Tschechische Krone';

  @override
  String get currencyHuf => 'HUF - Ungarischer Forint';

  @override
  String restockEveryDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Etwa alle $count Tage',
      one: 'Etwa jeden Tag',
    );
    return '$_temp0';
  }

  @override
  String restockEveryWeeks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Etwa alle $count Wochen',
      one: 'Etwa jede Woche',
    );
    return '$_temp0';
  }

  @override
  String restockEveryMonths(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Etwa alle $count Monate',
      one: 'Etwa jeden Monat',
    );
    return '$_temp0';
  }

  @override
  String restockReasonRhythm(String rhythm, int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$rhythm, zuletzt vor $days Tagen',
      one: '$rhythm, zuletzt gestern',
      zero: '$rhythm, heute gekauft',
    );
    return '$_temp0';
  }

  @override
  String get restockReasonLastYear => 'Letztes Jahr um diese Zeit gekauft';

  @override
  String get restockReasonGoesWith => 'Passt zu dieser Liste';

  @override
  String get householdStorageTitle => 'Haushaltsspeicher';

  @override
  String householdStorageUsedOf(String used, String limit) {
    return '$used von $limit verwendet';
  }

  @override
  String householdStorageUsedUnlimited(String used) {
    return '$used verwendet · ohne Limit';
  }

  @override
  String householdStoragePending(String pending) {
    return '$pending sind für laufende Uploads reserviert.';
  }

  @override
  String get householdStorageProgressLabel => 'Verwendeter Haushaltsspeicher';

  @override
  String get accountSendFeedback => 'Feedback senden';

  @override
  String get feedbackSheetTitle => 'Feedback senden';

  @override
  String get feedbackSheetIntro =>
      'Wünsch dir eine Funktion, melde einen Fehler oder sag uns, was besser laufen könnte. Wir lesen jede Nachricht.';

  @override
  String get feedbackFieldLabel => 'Deine Nachricht';

  @override
  String get feedbackFieldHint => 'Ich wünsche mir, dass mitlist…';

  @override
  String get feedbackSend => 'Senden';

  @override
  String get feedbackSending => 'Wird gesendet…';

  @override
  String get feedbackSent => 'Danke, deine Nachricht wurde gesendet.';

  @override
  String get feedbackEmpty => 'Bitte schreibe zuerst eine kurze Nachricht.';

  @override
  String get feedbackFailed =>
      'Deine Nachricht konnte gerade nicht gesendet werden. Bitte versuche es später erneut.';

  @override
  String get accountTipsEmailsTitle => 'Tipps per E-Mail';

  @override
  String get accountTipsEmailsDescription =>
      'Ein paar E-Mails in den ersten Wochen, wie du mehr aus mitlist herausholst. Konto-E-Mails kommen so oder so an.';

  @override
  String get accountOcrTrainingTitle =>
      'Offline-Handschrifterkennung verbessern';

  @override
  String get accountOcrTrainingDescription =>
      'Manuell geprüfte Zeilenausschnitte bleiben auf diesem Gerät, bis du sie exportierst oder löschst. Es wird nichts hochgeladen.';

  @override
  String get accountOcrTrainingExport => 'OCR-Trainingsdaten exportieren';

  @override
  String accountOcrTrainingSamples(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count korrigierte Zeilen',
      one: '$count korrigierte Zeile',
      zero: 'Keine korrigierten Zeilen',
    );
    return '$_temp0';
  }

  @override
  String get accountOcrTrainingClear => 'OCR-Trainingsdaten löschen';

  @override
  String get accountOcrTrainingExportEmpty =>
      'Es gibt noch keine korrigierten OCR-Zeilen zum Exportieren.';

  @override
  String get accountOcrTrainingClearTitle => 'OCR-Trainingsdaten löschen?';

  @override
  String get accountOcrTrainingClearBody =>
      'Alle gespeicherten Zeilenausschnitte werden endgültig von diesem Gerät gelöscht.';

  @override
  String get billingCoversOneHousehold =>
      'Premium gilt immer für einen Haushalt. Du wählst, für welchen, und kannst jederzeit wechseln.';

  @override
  String billingCoveredBy(String name) {
    return 'Premium für diesen Haushalt, bezahlt von $name.';
  }

  @override
  String get billingPremiumActive => 'Premium ist hier aktiv';

  @override
  String get billingMoveHereTitle => 'Premium hierher verschieben';

  @override
  String get billingMoveHereBody =>
      'Du hast bereits Premium für einen anderen Haushalt. Verschiebe es hierher, statt doppelt zu zahlen – der andere Haushalt behält alle bisherigen Mitglieder, kann aber keine neuen aufnehmen.';

  @override
  String get billingMoveHereAction => 'Premium hierher verschieben';

  @override
  String get billingMoved => 'Premium gilt jetzt für diesen Haushalt.';

  @override
  String get billingMoveFailed =>
      'Premium konnte nicht verschoben werden. Bitte versuche es erneut.';

  @override
  String get billingMonthly => 'Monatlich';

  @override
  String get billingYearly => 'Jährlich';

  @override
  String get billingYearlyBadge => 'Bestes Angebot';

  @override
  String get billingSubscribe => 'Premium holen';

  @override
  String get billingOpeningCheckout => 'Bezahlvorgang wird geöffnet…';

  @override
  String get premiumCannotBuyHere =>
      'Premium kann in dieser App auf diesem Gerät nicht gekauft werden. Hol es dir über mitlist im Web, oder bitte die Person, die Premium bezahlt, es in diesen Haushalt zu verschieben.';

  @override
  String get iapNothingToRestore =>
      'Für dieses Store-Konto gibt es keine Käufe zum Wiederherstellen.';

  @override
  String get billingCheckoutFailed =>
      'Bezahlvorgang konnte nicht gestartet werden. Bitte versuche es erneut.';

  @override
  String get billingManage => 'Abo verwalten';

  @override
  String get billingPortalFailed =>
      'Das Abo-Portal konnte nicht geöffnet werden.';

  @override
  String get billingReturnHint =>
      'Schließe den Vorgang im Browser ab und komm zurück – Premium wird automatisch aktiviert.';

  @override
  String get billingProcessing => 'Dein Kauf wird verarbeitet…';

  @override
  String get billingRestore => 'Käufe wiederherstellen';

  @override
  String get billingAutoRenewDisclosure =>
      'Die Zahlung wird über dein Store-Konto abgerechnet. Das Abo verlängert sich automatisch, wenn es nicht mindestens 24 Stunden vor Ende des laufenden Zeitraums gekündigt wird. Verwalte oder kündige es in deinem App-Store- oder Google-Play-Konto.';

  @override
  String get billingPurchased => 'Premium ist aktiv. Danke.';

  @override
  String get billingAccountCardTitle => 'Premium';

  @override
  String billingAccountCardFree(num limit) {
    return 'Du nutzt den kostenlosen Tarif. Haushalte mit bis zu $limit Personen sind kostenlos.';
  }

  @override
  String billingAccountCardActive(String household) {
    return 'Premium ist für $household aktiv.';
  }

  @override
  String get billingAccountCardUnassigned =>
      'Premium ist aktiv, aber noch keinem Haushalt zugeordnet.';

  @override
  String billingRenewsOn(String date) {
    return 'Verlängert sich am $date';
  }

  @override
  String billingEndsOn(String date) {
    return 'Endet am $date';
  }

  @override
  String billingMemberUsage(num count, num limit) {
    return '$count von $limit kostenlosen Plätzen belegt';
  }

  @override
  String get billingUnlimitedMembers => 'Beliebig viele Mitglieder';

  @override
  String get premiumSeatsEyebrow => 'Dein Haushalt';

  @override
  String get premiumSeatsHeadline => 'Platz für eine Person mehr';

  @override
  String premiumSeatsBody(int limit) {
    return 'Haushalte mit bis zu $limit Personen sind kostenlos. Premium öffnet den nächsten Platz und jeden weiteren danach – und es gilt für alle hier, nicht nur für die Person, die zahlt.';
  }

  @override
  String get premiumSeatsOpenPlace => 'Freier Platz';

  @override
  String get premiumListsEyebrow => 'Listen';

  @override
  String get premiumListsHeadline => 'Niemand kauft die Milch zweimal';

  @override
  String get premiumListsBody =>
      'Eine Liste für alle. Hakst du etwas ab, ist es sofort für den ganzen Haushalt erledigt – auch für die Person, die du aufnehmen willst.';

  @override
  String get premiumMoneyEyebrow => 'Geld';

  @override
  String get premiumMoneyHeadline => 'Eine Person mehr, ein kleinerer Anteil';

  @override
  String get premiumMoneyBody =>
      'Nimm einen Namen aus der Aufteilung und sieh zu, wie der Anteil aller anderen steigt. So viel ist eine Person mehr wert, jede Woche.';

  @override
  String get premiumMoneyExpense => 'Der Großeinkauf';

  @override
  String premiumMoneySplitLine(int ways, String each) {
    return '$ways Personen · je $each';
  }

  @override
  String get premiumChoresEyebrow => 'Aufgaben';

  @override
  String get premiumChoresHeadline => 'Du bist seltener dran';

  @override
  String premiumChoresBody(int count) {
    return 'Ein Wechselplan verteilt sich auf alle, die bei euch wohnen. Hake eine Aufgabe ab, um sie weiterzugeben: Bei $count Personen bist du erst nach $count Runden wieder dran.';
  }

  @override
  String premiumChoresTurnEvery(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'In $count Runden wieder bei dir',
      one: 'In $count Runde wieder bei dir',
    );
    return '$_temp0';
  }

  @override
  String get premiumPlanEyebrow => 'Premium';

  @override
  String get premiumPlanHeadline => 'Mehr Platz im Haushalt';

  @override
  String get premiumSeeThePlan => 'Zum Tarif';

  @override
  String listDetailItemRestored(String name) {
    return '$name wieder auf die Liste gesetzt';
  }

  @override
  String listDetailItemAlreadyOnList(String name) {
    return '$name steht schon auf der Liste';
  }

  @override
  String scanAllAlreadyOnList(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Alle $count Einträge stehen schon auf der Liste',
      one: 'Der Eintrag steht schon auf der Liste',
    );
    return '$_temp0';
  }

  @override
  String get composerSuggestionCheckedOff => 'Abgehakt';

  @override
  String get composerSuggestionOnList => 'Auf der Liste';

  @override
  String get featureBoardTitle => 'Ideensammlung';

  @override
  String get featureBoardBannerTitle =>
      'Was sollen wir als Nächstes entwickeln?';

  @override
  String get featureBoardBannerBody =>
      'Sieh, woran wir arbeiten, schlag Ideen vor und stimme für die Funktionen, die dir wichtig sind.';

  @override
  String get featureBoardBannerAction => 'Ideensammlung öffnen';

  @override
  String get featureBoardAdd => 'Anfrage hinzufügen';

  @override
  String get featureBoardIntroTitle => 'Mit deinen Ideen entwickelt';

  @override
  String get featureBoardIntroBody =>
      'Stimme für deine wichtigsten Ideen, melde Fehler und verfolge, woran wir arbeiten.';

  @override
  String get featureBoardLoadFailed =>
      'Die Ideensammlung konnte nicht geladen werden';

  @override
  String get featureBoardTryAgain =>
      'Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get featureBoardNoFeaturesTitle => 'Noch keine Ideen';

  @override
  String get featureBoardNoFeaturesBody =>
      'Schlag als Erstes etwas vor, das mitlist besser macht.';

  @override
  String get featureBoardNewTitle => 'Neue Anfrage';

  @override
  String get featureBoardNewIntro =>
      'Beschreibe eine Verbesserung, für die auch andere Haushalte stimmen können.';

  @override
  String get featureBoardTitleLabel => 'Titel der Funktion';

  @override
  String get featureBoardTitleHint => 'Vorlagen für gemeinsame Einkaufslisten';

  @override
  String get featureBoardDescriptionLabel =>
      'Warum wäre das hilfreich? (optional)';

  @override
  String get featureBoardDescriptionHint =>
      'Erzähl uns, wie du es nutzen würdest…';

  @override
  String get featureBoardEmpty => 'Gib deiner Idee einen kurzen Titel.';

  @override
  String get featureBoardSubmit => 'Zur Sammlung hinzufügen';

  @override
  String get featureBoardSubmitting => 'Wird hinzugefügt…';

  @override
  String get featureBoardCreated => 'Deine Idee ist jetzt in der Sammlung.';

  @override
  String get featureBoardFailed =>
      'Die Ideensammlung konnte nicht aktualisiert werden. Versuche es erneut.';

  @override
  String get featureBoardInProgress => 'In Arbeit';

  @override
  String get featureBoardShipped => 'Veröffentlicht';

  @override
  String get featureBoardUpvote => 'Dafür stimmen';

  @override
  String get featureBoardRemoveUpvote => 'Stimme zurücknehmen';

  @override
  String featureBoardVotes(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Stimmen',
      one: '$count Stimme',
    );
    return '$_temp0';
  }

  @override
  String get featureBoardUnderReview => 'In Prüfung';

  @override
  String get featureBoardFilterAll => 'Alle';

  @override
  String get featureBoardFilterFeatures => 'Funktionen';

  @override
  String get featureBoardFilterBugs => 'Fehler';

  @override
  String get featureBoardSortTop => 'Beliebt';

  @override
  String get featureBoardSortNew => 'Neu';

  @override
  String get featureBoardAllShippedTitle => 'Alles hier ist veröffentlicht';

  @override
  String get featureBoardAllShippedBody =>
      'Gerade ist nichts offen. Sieh dir an, was schon live ist, oder schlag etwas Neues vor.';

  @override
  String get featureBoardShowShipped => 'Veröffentlichte anzeigen';

  @override
  String get featureBoardKindLabel => 'Worum geht es?';

  @override
  String get featureBoardKindFeature => 'Funktionswunsch';

  @override
  String get featureBoardKindBug => 'Fehlerbericht';

  @override
  String get featureBoardBugChip => 'Fehler';

  @override
  String get featureBoardNewBugIntro =>
      'Erzähl uns, was kaputt ist. Wer dasselbe Problem hat, kann dafür stimmen.';

  @override
  String get featureBoardBugTitleLabel => 'Was ist schiefgelaufen?';

  @override
  String get featureBoardBugTitleHint =>
      'Summen stimmen nach dem Aufteilen einer Ausgabe nicht';

  @override
  String get featureBoardBugDescriptionLabel =>
      'Schritte zum Nachstellen (optional)';

  @override
  String get featureBoardBugDescriptionHint =>
      'Was hast du gemacht, und was ist stattdessen passiert?';

  @override
  String get featureBoardBugEmpty => 'Beschreibe den Fehler kurz.';

  @override
  String get featureBoardBugCreated =>
      'Danke, dein Fehlerbericht ist eingetragen.';

  @override
  String featureBoardComments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Kommentare',
      one: '$count Kommentar',
      zero: 'Keine Kommentare',
    );
    return '$_temp0';
  }

  @override
  String get featureBoardCommentsHeading => 'Unterhaltung';

  @override
  String get featureBoardTeamBadge => 'mitlist-Team';

  @override
  String get featureBoardYou => 'Du';

  @override
  String get featureBoardAnonymous => 'Anonym';

  @override
  String get featureBoardCommentHint => 'Kommentar schreiben…';

  @override
  String get featureBoardCommentSend => 'Kommentar senden';

  @override
  String get featureBoardCommentFailed =>
      'Kommentar konnte nicht gesendet werden. Bitte versuche es erneut.';

  @override
  String get featureBoardNoComments =>
      'Noch keine Kommentare. Hast du eine Frage oder einen Anwendungsfall? Schreib den ersten Kommentar.';

  @override
  String get featureBoardDetailLoadFailed =>
      'Anfrage konnte nicht geladen werden';

  @override
  String get featureBoardTimeJustNow => 'Gerade eben';

  @override
  String featureBoardTimeMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'vor $count Min.',
      one: 'vor $count Min.',
    );
    return '$_temp0';
  }

  @override
  String featureBoardTimeHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'vor $count Stunden',
      one: 'vor $count Stunde',
    );
    return '$_temp0';
  }

  @override
  String featureBoardTimeDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'vor $count Tagen',
      one: 'Gestern',
    );
    return '$_temp0';
  }

  @override
  String get featureBoardStatusInProgressHint => 'Wir arbeiten gerade daran.';

  @override
  String get featureBoardStatusUnderReviewHint =>
      'Wir haben es gesehen und prüfen es. Stimmen und Kommentare helfen.';

  @override
  String get featureBoardStatusShippedHint =>
      'Das ist live. Aktualisiere die App, falls du es noch nicht siehst.';

  @override
  String get weeklySummaryTitle => 'Wochenrückblick';

  @override
  String get weeklySummaryOpenHousehold => 'Haushalt öffnen';

  @override
  String get weeklySummaryEmptyTitle => 'Eine ruhige Woche';

  @override
  String get weeklySummaryEmptyBody =>
      'In den letzten sieben Tagen wurde nichts erfasst. Trage etwas ein, dann erscheint es nächste Woche hier.';

  @override
  String get weeklySummaryLoadFailed =>
      'Deine Woche konnte nicht geladen werden';

  @override
  String get weeklySummaryTryAgain =>
      'Prüfe deine Verbindung und versuche es erneut.';

  @override
  String recipeCreationSharedWithHousehold(String name) {
    return 'Alle in $name können dieses Rezept finden und nutzen.';
  }

  @override
  String get recipeCreationNoHousehold =>
      'Tritt einem Haushalt bei, um Rezepte mit den Leuten zu teilen, mit denen du kochst.';

  @override
  String get recipeDetailShareTooltip => 'Rezept teilen';

  @override
  String recipeShareText(String title, String url) {
    return '$title – zum Nachkochen auf mitlist: $url';
  }

  @override
  String get sharedRecipeTitle => 'Geteiltes Rezept';

  @override
  String sharedRecipeBy(String author) {
    return 'von $author';
  }

  @override
  String get sharedRecipeSavePersonal => 'In meine Küche';

  @override
  String sharedRecipeSaveHousehold(String name) {
    return 'In die Küche von $name';
  }

  @override
  String get sharedRecipeSaved => 'Rezept gespeichert';

  @override
  String get sharedRecipeSignInToSave => 'Anmelden, um das Rezept zu speichern';

  @override
  String get sharedRecipeNotFoundTitle => 'Dieser Link funktioniert nicht mehr';

  @override
  String get sharedRecipeNotFoundBody =>
      'Wer ihn geteilt hat, hat ihn vielleicht deaktiviert. Frag nach einem neuen.';

  @override
  String get sharedRecipeGetAppTitle => 'Koch das mit mitlist';

  @override
  String get sharedRecipeGetAppBody =>
      'Hol dir die App, um Rezepte zu speichern, Mahlzeiten zu planen und mit deinem Haushalt eine Einkaufsliste zu erstellen.';

  @override
  String get recipeQuickCookbooks => 'Kochbücher';

  @override
  String recipeQuickCookbooksDesc(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Kochbücher',
      one: '$count Kochbuch',
      zero: 'Rezepte gruppieren',
    );
    return '$_temp0';
  }

  @override
  String get recipeQuickMealPlan => 'Essensplan';

  @override
  String recipeQuickMealPlanDesc(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Mahlzeiten diese Woche',
      one: '$count Mahlzeit diese Woche',
      zero: 'Woche planen',
    );
    return '$_temp0';
  }

  @override
  String recipeSortChip(String label) {
    return 'Sortierung: $label';
  }

  @override
  String get recipeFiltersClear => 'Filter zurücksetzen';

  @override
  String get cookbooksShareWithHousehold => 'Mit Haushalt teilen';

  @override
  String cookbooksShareWithHouseholdDesc(String name) {
    return 'Alle in $name können dieses Kochbuch sehen und ergänzen.';
  }

  @override
  String get cookbooksPersonalDesc => 'Nur du kannst dieses Kochbuch sehen.';

  @override
  String get cookbooksEditSheetTitle => 'Kochbuch bearbeiten';

  @override
  String get cookbooksEdit => 'Bearbeiten';

  @override
  String get cookbookAddRecipesSearchHint => 'Rezepte suchen';

  @override
  String cookbookAddRecipesSubmit(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Rezepte hinzufügen',
      one: '$count Rezept hinzufügen',
      zero: 'Rezepte auswählen',
    );
    return '$_temp0';
  }

  @override
  String get cookbookAddRecipesNoMatch => 'Keine passenden Rezepte';

  @override
  String get cookbookAddRecipesAlreadyIn => 'Bereits in diesem Kochbuch';

  @override
  String get cookbookDetailPersonal => 'Persönliches Kochbuch';

  @override
  String get recipeDetailAddToCookbook => 'Zu Kochbuch hinzufügen';

  @override
  String get recipeAddToCookbookEmptyTitle => 'Noch keine Kochbücher';

  @override
  String get recipeAddToCookbookEmptyDesc =>
      'Erstelle ein Kochbuch, um Rezepte zu gruppieren.';

  @override
  String get recipeAddToCookbookNewName => 'Name des neuen Kochbuchs';

  @override
  String recipeAddedToCookbook(String name) {
    return 'Zu $name hinzugefügt';
  }

  @override
  String get recipeAddToCookbookFailed =>
      'Konnte nicht zum Kochbuch hinzugefügt werden';

  @override
  String get sharedRecipeOpenInApp => 'In mitlist öffnen';

  @override
  String get openInAppButton => 'In mitlist öffnen';

  @override
  String get recipeShareCopied => 'Link kopiert';

  @override
  String recipeShareSubject(String title) {
    return '$title auf mitlist';
  }

  @override
  String get welcomeGetStarted => 'Loslegen';

  @override
  String get welcomeHaveAccount => 'Ich habe ein Konto';

  @override
  String get tourSkip => 'Überspringen';

  @override
  String get tourNext => 'Weiter';

  @override
  String get tourBack => 'Zurück';

  @override
  String tourStepOf(int step, int total) {
    return 'Schritt $step von $total';
  }

  @override
  String get tourSampleTag => 'Beispiel';

  @override
  String tourListsAddedBy(String name) {
    return 'Von $name eingetragen';
  }

  @override
  String get tourMoneyPaidByYou => 'von dir bezahlt';

  @override
  String get tourMoneySplitBetween => 'Aufgeteilt zwischen';

  @override
  String get tourChoresYourTurn => 'Du bist dran';

  @override
  String tourChoresTurnOf(String name) {
    return '$name ist dran';
  }

  @override
  String get tourSampleYou => 'Du';

  @override
  String get tourSampleListName => 'Wochenendeinkauf';

  @override
  String get tourSampleItemOatMilk => 'Hafermilch';

  @override
  String get tourSampleItemCoffeeBeans => 'Kaffeebohnen';

  @override
  String get tourSampleItemDishSoap => 'Spülmittel';

  @override
  String get tourSampleChoreBins => 'Müll rausbringen';

  @override
  String get tourSampleChoreBathroom => 'Bad putzen';

  @override
  String get premiumSampleItemBinBags => 'Müllbeutel';

  @override
  String get premiumSampleItemWashingPowder => 'Waschpulver';

  @override
  String get premiumSampleChoreShop => 'Großeinkauf machen';

  @override
  String get supporterTitle => 'Unterstützer-Paket';

  @override
  String get supporterCardTitle => 'mitlist unterstützen';

  @override
  String get supporterCardBody =>
      'mitlist ist kostenlos und bleibt es. Ein einmaliger Beitrag hilft, die Server zu bezahlen, und du bekommst ein paar kleine Dankeschöns.';

  @override
  String get supporterCardActiveBody =>
      'Du unterstützt mitlist. Danke, dass du es am Laufen hältst.';

  @override
  String get supporterBuy => 'Unterstützen';

  @override
  String supporterBuyWithPrice(String price) {
    return 'Unterstützen · $price';
  }

  @override
  String get supporterOnce => 'Einmaliger Kauf. Kein Abo, nichts zu kündigen.';

  @override
  String get supporterPerkBadge =>
      'Ein Unterstützer-Abzeichen neben deinem Namen, sichtbar für deinen Haushalt';

  @override
  String get supporterPerkAccent =>
      'Akzentfarben, um die App zu deiner zu machen';

  @override
  String get supporterPerkHosting =>
      'Bezahlt die Server, auf denen der gehostete Dienst läuft';

  @override
  String get supporterBadgeLabel => 'Unterstützer';

  @override
  String get supporterPurchased => 'Du unterstützt mitlist jetzt. Danke.';

  @override
  String get supporterSheetHeadline => 'mitlist am Laufen halten';

  @override
  String get accountAccent => 'Akzentfarbe';

  @override
  String get accentClementine => 'Clementine';

  @override
  String get accentMoss => 'Moos';

  @override
  String get accentSky => 'Himmel';

  @override
  String get accentBerry => 'Beere';

  @override
  String get accentViolet => 'Violett';

  @override
  String get accentLockedHint =>
      'Andere Farben als Clementine gehören zum Unterstützer-Paket.';

  @override
  String get accentUnlock => 'Mit dem Unterstützer-Paket freischalten';

  @override
  String get pushPromptDeniedHint =>
      'Benachrichtigungen für mitlist sind aus. Du kannst sie in den Einstellungen deines Handys einschalten.';

  @override
  String get pushPromptDeniedHintBrowser =>
      'Benachrichtigungen für mitlist sind blockiert. Du kannst sie in den Einstellungen deines Browsers erlauben.';

  @override
  String get notifPrefBrowserCannot =>
      'Dieser Browser kann keine Benachrichtigungen anzeigen. Lege mitlist auf dem iPhone oder iPad auf den Home-Bildschirm (Teilen, dann „Zum Home-Bildschirm“) und öffne es von dort.';

  @override
  String get notifPrefDeviceOffTitle =>
      'Benachrichtigungen sind auf diesem Gerät aus';

  @override
  String get notifPrefDeviceOffBody =>
      'Die Haushaltseinstellungen unten wirken erst, wenn dieses Gerät Benachrichtigungen anzeigen darf.';

  @override
  String get notifPrefDeviceOffAction => 'Einschalten';

  @override
  String get choreZoneAll => 'Alle Bereiche';

  @override
  String get outboxOpAddItemAmount => 'Menge erhöhen';

  @override
  String get outboxOpClearItems => 'Liste leeren';

  @override
  String get outboxOpClearCheckedItems => 'Abgehakte Einträge entfernen';

  @override
  String get outboxOpLearn => 'Korrektur merken';

  @override
  String get outboxOpRecordPurchase => 'Einkauf erfassen';

  @override
  String get outboxOpCreateChore => 'Aufgabe hinzufügen';

  @override
  String get outboxOpCreateSettlement => 'Ausgleich eintragen';

  @override
  String get outboxOpMovePinwallPost => 'Pinnwand-Notiz verschieben';

  @override
  String get outboxOpSetLanguage => 'E-Mail-Sprache aktualisieren';

  @override
  String get outboxOpCheckItem => 'Abhaken';

  @override
  String get outboxOpUncheckItem => 'Haken entfernen';

  @override
  String get outboxOpCreateList => 'Liste anlegen';

  @override
  String get outboxOpUpdateList => 'Liste bearbeiten';

  @override
  String get outboxOpArchiveList => 'Liste archivieren';

  @override
  String get outboxOpDeleteList => 'Liste löschen';

  @override
  String get outboxOpSetListReminder => 'Listenerinnerung setzen';

  @override
  String get outboxOpAddProduct => 'Produkt hinzufügen';

  @override
  String get outboxOpAddShoppingLocation => 'Geschäft hinzufügen';

  @override
  String get outboxOpUpdateChore => 'Aufgabe bearbeiten';

  @override
  String get outboxOpDeleteChore => 'Aufgabe löschen';

  @override
  String get outboxOpAddSubtask => 'Teilaufgabe hinzufügen';

  @override
  String get outboxOpUpdateSubtask => 'Teilaufgabe ändern';

  @override
  String get outboxOpDeleteSubtask => 'Teilaufgabe löschen';

  @override
  String get outboxOpCreateRecurringExpense =>
      'Wiederkehrende Ausgabe hinzufügen';

  @override
  String get outboxOpUpdateRecurringExpense => 'Wiederkehrende Ausgabe ändern';

  @override
  String get outboxOpDeleteRecurringExpense => 'Wiederkehrende Ausgabe löschen';

  @override
  String get outboxOpCancelSettlement => 'Ausgleich zurückziehen';

  @override
  String get outboxOpConfirmSettlement => 'Zahlung bestätigen';

  @override
  String get outboxOpDeclineSettlement => 'Zahlung ablehnen';

  @override
  String get outboxOpAddMeal => 'Mahlzeit planen';

  @override
  String get outboxOpUpdateMeal => 'Mahlzeit ändern';

  @override
  String get outboxOpRemoveMeal => 'Mahlzeit entfernen';

  @override
  String get outboxOpRecordCook => 'Als gekocht markieren';

  @override
  String get outboxOpUndoCook => 'Als nicht gekocht markieren';

  @override
  String get outboxOpCreateCookbook => 'Kochbuch anlegen';

  @override
  String get outboxOpUpdateCookbook => 'Kochbuch bearbeiten';

  @override
  String get outboxOpDeleteCookbook => 'Kochbuch löschen';

  @override
  String get outboxOpAddToCookbook => 'Zum Kochbuch hinzufügen';

  @override
  String get outboxOpRemoveFromCookbook => 'Aus dem Kochbuch entfernen';

  @override
  String get outboxOpUpdateHousehold => 'Haushalt ändern';

  @override
  String get outboxOpUpdateProfile => 'Profil ändern';

  @override
  String get outboxOpMarkNotificationRead =>
      'Benachrichtigung als gelesen markieren';

  @override
  String get outboxOpMarkAllNotificationsRead =>
      'Alle Benachrichtigungen als gelesen markieren';

  @override
  String get outboxOpDeleteNotification => 'Benachrichtigung löschen';

  @override
  String get outboxOpUpdateNotificationPreference =>
      'Benachrichtigungseinstellung ändern';

  @override
  String get offlineBannerQueueHeading => 'Wartet auf Synchronisierung';

  @override
  String get offlineBannerQueueEmpty => 'Nichts ausstehend';

  @override
  String offlineBannerQueueMore(int count) {
    return 'und $count weitere';
  }

  @override
  String offlineBannerQueueAttempt(int count) {
    return 'Versuch $count';
  }

  @override
  String get shortcutAddItem => 'Eintrag hinzufügen';

  @override
  String get shortcutScan => 'Scannen';

  @override
  String get shortcutLogExpense => 'Ausgabe erfassen';

  @override
  String get shortcutChoresToday => 'Aufgaben heute';

  @override
  String get hubStatsNothingOnYou => 'Nichts für dich';

  @override
  String hubBalanceYouOwe(String amount) {
    return 'Du schuldest $amount';
  }

  @override
  String get hubBalanceSettledUp => 'Alles ausgeglichen';

  @override
  String get hubBalanceNoExpenses => 'Noch keine Ausgaben';

  @override
  String get hubBalanceYouOweLabel => 'Du schuldest';

  @override
  String get hubBalanceOwedToYouLabel => 'Du bekommst';

  @override
  String hubStatsItemsLeft(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge offen',
      one: '$count Eintrag offen',
    );
    return '$_temp0';
  }

  @override
  String hubStatsItemsLeftLabel(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Einträge offen',
      one: 'Eintrag offen',
    );
    return '$_temp0';
  }

  @override
  String get hubStatsListsEmpty => 'Listen sind leer';

  @override
  String settlementAlreadySettled(String name) {
    return 'Bei $name ist schon alles ausgeglichen';
  }

  @override
  String get settlementConfirming => 'Wird bestätigt…';

  @override
  String get listItemClaimed => 'übernommen';

  @override
  String get hubQuickAddScan => 'Beleg oder Liste scannen';

  @override
  String get shoppingTripCreateList => 'Einkaufsliste erstellen';

  @override
  String get mealPlanAddRecipe => 'Rezept hinzufügen';

  @override
  String get mealPlanImportRecipe => 'Aus einem Link importieren';

  @override
  String get calendarLongPressHint =>
      'In der Monatsansicht einen Tag lange drücken, um dort etwas hinzuzufügen.';

  @override
  String get emptyStateSuggestionsTitle =>
      'Oder fang mit einem dieser Vorschläge an';

  @override
  String choreGuessedFromName(String what) {
    return 'Aus dem Namen: $what';
  }

  @override
  String get choreEffortLabel => 'Aufwand';

  @override
  String get choreEffortQuick => 'Kurz';

  @override
  String get choreEffortMedium => 'Mittel';

  @override
  String get choreEffortBig => 'Groß';

  @override
  String choreMorePeople(int count) {
    return '$count weitere';
  }

  @override
  String get choreAwayMenu => 'Ich bin weg…';

  @override
  String get choreAwayPickerTitle => 'Wann bist du weg?';

  @override
  String get choreAwaySaved =>
      'Deine Aufgaben in der Zeit übernehmen die anderen';

  @override
  String get choreAwayOffline => 'Zum Eintragen brauchst du Internet';

  @override
  String choreAwayYouUntil(String date) {
    return 'Du bist bis $date weg';
  }

  @override
  String choreAwayYouFrom(String start, String end) {
    return 'Du bist $start – $end weg';
  }

  @override
  String get choreAwayBack => 'Ich bin zurück';

  @override
  String choreAwayOne(String name, String date) {
    return '$name ist bis $date weg';
  }

  @override
  String choreAwayMany(String names) {
    return 'Weg: $names';
  }

  @override
  String get listSuggestionGroceries => 'Lebensmittel';

  @override
  String get listSuggestionSupplies => 'Haushaltsbedarf';

  @override
  String get listSuggestionTodo => 'Zu erledigen';

  @override
  String get needsYouTitle => 'Wartet auf dich';

  @override
  String get needsYouKindChore => 'Aufgabe';

  @override
  String get needsYouKindMoney => 'Geld';

  @override
  String get needsYouKindList => 'Liste';

  @override
  String get needsYouKindReminder => 'Erinnerung';

  @override
  String get needsYouDueToday => 'Heute fällig';

  @override
  String needsYouReminderAt(String time) {
    return 'Heute um $time';
  }

  @override
  String get needsYouSettle => 'Ausgleichen';

  @override
  String get needsYouOpen => 'Öffnen';

  @override
  String get needsYouAllCaughtUp => 'Alles erledigt';

  @override
  String get needsYouAllCaughtUpDesc => 'Gerade liegt nichts bei dir.';

  @override
  String get needsYouLoadError =>
      'Was bei dir ansteht, konnte nicht geladen werden.';

  @override
  String authOnboardingCurrency(String code) {
    return 'Währung: $code';
  }

  @override
  String authOnboardingNameSuggestion(String name) {
    return 'Zuhause von $name';
  }

  @override
  String get authOnboardingCurrencyChange => 'Ändern';

  @override
  String get authOnboardingInviteLater => 'Später';

  @override
  String get authShowPassword => 'Passwort anzeigen';

  @override
  String get authHidePassword => 'Passwort verbergen';

  @override
  String get needsYouNothingYet => 'Noch nichts für dich';

  @override
  String get needsYouNothingYetDesc => 'Daran arbeitet der Haushalt gerade.';

  @override
  String joinLandingOpen(String name) {
    return '$name öffnen';
  }

  @override
  String welcomeInviteFrom(String name) {
    return '$name hat dich eingeladen';
  }

  @override
  String welcomeInviteTo(String household, num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'in $household · $count Personen',
      one: 'in $household · $count Person',
    );
    return '$_temp0';
  }

  @override
  String welcomeInviteJoin(String household) {
    return 'Tritt $household bei, um Listen, Aufgaben und Geld zu teilen.';
  }

  @override
  String get welcomeInviteExpiredTitle => 'Diese Einladung ist abgelaufen';

  @override
  String get welcomeInviteExpiredBody =>
      'Bitte die Person, die sie geschickt hat, um einen neuen Link.';

  @override
  String welcomeInviteExpiredAsk(String name) {
    return 'Bitte $name um einen neuen Link.';
  }

  @override
  String inviteLinkTitle(String name, String household) {
    return '$name lädt dich in $household ein';
  }

  @override
  String inviteLinkTitlePlain(String household) {
    return 'Einladung in $household';
  }

  @override
  String get inviteJoinNameLabel => 'Dein Name';

  @override
  String get inviteJoinNameHint => 'So nennt dich der Haushalt';

  @override
  String inviteJoinHousehold(String household) {
    return '$household beitreten';
  }

  @override
  String get inviteJoinGuestNote =>
      'Keine E-Mail und kein Passwort nötig. Du kannst sie später hinzufügen.';

  @override
  String activityMemberJoined(String when) {
    return 'Dem Haushalt beigetreten · $when';
  }

  @override
  String activityMemberRejoined(String when) {
    return 'Wieder im Haushalt · $when';
  }

  @override
  String activityMemberLeft(String when) {
    return 'Aus dem Haushalt ausgezogen · $when';
  }

  @override
  String get appAreasTitle => 'Was du nutzt';

  @override
  String get appAreasBody =>
      'Ausgeblendetes bleibt erhalten. Wenn jemand eine Ausgabe mit dir einträgt oder du bei einer Aufgabe dran bist, erscheint der Bereich trotzdem.';

  @override
  String get appAreasAll => 'Alles';

  @override
  String get widgetsPageTitle => 'Widgets';

  @override
  String get widgetsPageAccountRowValue => 'Liste und Aufgaben auf einen Blick';

  @override
  String get widgetsPageIntro =>
      'Sieh die Einkaufsliste und die heutigen Aufgaben, ohne die App zu öffnen, und hake direkt auf dem Startbildschirm ab.';

  @override
  String get widgetsPageStepsTitle => 'So fügst du ein Widget hinzu';

  @override
  String get widgetsPageIosStep1 =>
      'Halte eine freie Stelle auf deinem Home-Bildschirm gedrückt und tippe dann auf „Bearbeiten“ und „Widget hinzufügen“.';

  @override
  String get widgetsPageIosStep2 => 'Suche nach „mitlist“.';

  @override
  String get widgetsPageIosStep3 =>
      'Wähle ein Widget, wische zur gewünschten Größe und tippe auf „Widget hinzufügen“.';

  @override
  String get widgetsPageIosStep4 =>
      'Um Haushalt oder Liste zu wählen, halte das Widget gedrückt und tippe auf „Widget bearbeiten“.';

  @override
  String get widgetsPageAndroidStep1 =>
      'Halte eine freie Stelle auf deinem Startbildschirm gedrückt.';

  @override
  String get widgetsPageAndroidStep2 =>
      'Tippe auf „Widgets“ und suche mitlist.';

  @override
  String get widgetsPageAndroidStep3 =>
      'Halte ein Widget gedrückt und zieh es an die gewünschte Stelle.';

  @override
  String get widgetsPageAdd => 'Zum Startbildschirm hinzufügen';

  @override
  String get widgetsPageAdded => 'Hinzugefügt';

  @override
  String get widgetsPagePinFailed =>
      'Dein Startbildschirm konnte es nicht direkt hinzufügen. Folge den Schritten unten.';

  @override
  String get widgetsPageShoppingListName => 'Einkaufsliste';

  @override
  String get widgetsPageShoppingListDesc =>
      'Hake im Laden Einträge ab und füge mit + neue hinzu.';

  @override
  String get widgetsPageChoresName => 'Aufgaben heute';

  @override
  String get widgetsPageChoresDesc =>
      'Was heute fällig ist und wer dran ist. Erledige eine Aufgabe mit einem Tipp.';

  @override
  String get widgetsPageQuickAddName => 'Schnell hinzufügen';

  @override
  String get widgetsPageQuickAddDesc =>
      'Mit einem Tipp etwas auf die Liste setzen.';

  @override
  String get widgetsPageHouseholdName => 'Haushalt heute';

  @override
  String get widgetsPageHouseholdDesc =>
      'Die heutigen Aufgaben, die Einkaufsliste und das Abendessen an einem Ort.';

  @override
  String widgetsPagePreviewLabel(String name) {
    return 'Vorschau des Widgets $name';
  }

  @override
  String get widgetsPageSampleHousehold => 'Unser Zuhause';

  @override
  String get widgetsPageSampleListName => 'Lebensmittel';

  @override
  String get widgetsPageSampleItem1 => 'Hafermilch';

  @override
  String get widgetsPageSampleItem2 => 'Bananen';

  @override
  String get widgetsPageSampleItem3 => 'Kaffeebohnen';

  @override
  String get widgetsPageSampleItem4 => 'Reis';

  @override
  String get widgetsPageSampleChore1 => 'Müll rausbringen';

  @override
  String get widgetsPageSampleChore2 => 'Pflanzen gießen';

  @override
  String get widgetsPageSampleMeal => 'Heute Abend: Nudelauflauf';

  @override
  String get widgetsPageSampleAddHint => 'Zur Liste hinzufügen';

  @override
  String get widgetsPageSampleAddTo => 'Hinzufügen zu';

  @override
  String widgetsPageSampleLeft(int count) {
    return '$count offen';
  }

  @override
  String widgetsPageSampleDue(int count) {
    return '$count fällig';
  }

  @override
  String get widgetPromoHeadline =>
      'Deine Einkaufsliste auf dem Startbildschirm';

  @override
  String get widgetPromoBody =>
      'Hake im Laden ab, ohne die App zu öffnen. Alle zu Hause sehen es sofort.';

  @override
  String get widgetPromoAdd => 'Zum Startbildschirm hinzufügen';

  @override
  String get widgetPromoShowMe => 'Zeig mir, wie es geht';

  @override
  String get widgetPromoNotNow => 'Nicht jetzt';

  @override
  String get listUndoUndoTooltip => 'Rückgängig';

  @override
  String get listUndoChangedElsewhere =>
      'Jemand anderes hat das geändert, deshalb wurde es nicht rückgängig gemacht';

  @override
  String get listUndoRedoChangedElsewhere =>
      'Jemand anderes hat das geändert, deshalb wurde es nicht wiederholt';

  @override
  String listUndoRestoredItems(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge wiederhergestellt',
      one: '$count Eintrag wiederhergestellt',
    );
    return '$_temp0';
  }

  @override
  String get listUndoCouldNotUndo =>
      'Das konnte nicht rückgängig gemacht werden. Bitte versuche es erneut.';

  @override
  String get listUndoCouldNotRedo =>
      'Das konnte nicht wiederholt werden. Bitte versuche es erneut.';

  @override
  String get listUndoOutboxRestoreItem => 'Eintrag wiederherstellen';

  @override
  String get calendarExternalBusy => 'Beschäftigt';

  @override
  String get calendarExternalAllDay => 'Ganztägig';

  @override
  String calendarExternalTimeRange(String start, String end) {
    return '$start – $end';
  }

  @override
  String calendarExternalFrom(String time) {
    return 'ab $time';
  }

  @override
  String calendarExternalUntil(String time) {
    return 'bis $time';
  }

  @override
  String get calendarExternalFree => 'frei';

  @override
  String get calendarExternalYou => 'Du';

  @override
  String get calendarExternalSomeone => 'Jemand aus dem Haushalt';

  @override
  String calendarExternalSemantics(String person, String what, String when) {
    return '$person: $what, $when';
  }

  @override
  String calendarExternalSemanticsFree(
      String person, String what, String when) {
    return '$person: $what, $when, als frei markiert';
  }

  @override
  String calendarWhosAroundTitle(String day) {
    return 'Wer ist da · $day';
  }

  @override
  String get calendarWhosAroundAway => 'Den ganzen Tag weg';

  @override
  String calendarWhosAroundBusy(String times) {
    return 'Beschäftigt $times';
  }

  @override
  String get calendarWhosAroundSelectDay => 'Zeigen, wer an diesem Tag da ist';

  @override
  String get calendarShareHintAction => 'Meinen Kalender teilen';

  @override
  String get sharedCalendarsTitle => 'Geteilte Kalender';

  @override
  String get sharedCalendarsAccountRowValue =>
      'Zeig dem Haushalt, wann du beschäftigt bist';

  @override
  String get sharedCalendarsIntro =>
      'Verbinde deine Kalender, damit dein Haushalt sieht, wann du beschäftigt oder weg bist. Geteilt wird erst, wenn du es unten für einen Haushalt auswählst.';

  @override
  String get sharedCalendarsNoHouseholds =>
      'Tritt einem Haushalt bei oder erstelle einen, um einen Kalender zu teilen.';

  @override
  String get sharedCalendarsEmpty => 'Noch keine Kalender verbunden.';

  @override
  String get sharedCalendarsKindThisPhone => 'Auf diesem Handy';

  @override
  String get sharedCalendarsKindOtherPhone => 'Auf einem anderen Handy';

  @override
  String get sharedCalendarsKindLink => 'Kalenderlink';

  @override
  String get sharedCalendarsSyncing => 'Wird synchronisiert…';

  @override
  String get sharedCalendarsNeverSynced => 'Noch nicht synchronisiert';

  @override
  String sharedCalendarsSyncedAt(String time) {
    return 'Synchronisiert $time';
  }

  @override
  String get sharedCalendarsSyncNow => 'Jetzt synchronisieren';

  @override
  String get sharedCalendarsSyncTooSoon =>
      'Schon aktuell. Versuch es in einer Minute noch einmal.';

  @override
  String get sharedCalendarsSyncFailed =>
      'Die Kalender dieses Handys konnten nicht aktualisiert werden. Wir versuchen es später erneut.';

  @override
  String get sharedCalendarsOtherPhoneNote =>
      'Wird auf einem anderen Handy gelesen. Deine Auswahl gilt sofort; die Termine aktualisieren sich, wenn das Handy mitlist öffnet.';

  @override
  String get sharedCalendarsNoCalendars => 'Noch keine Kalender gefunden.';

  @override
  String get sharedCalendarsUnnamed => 'Kalender';

  @override
  String get sharedCalendarsShareBusy => 'Nur belegt';

  @override
  String get sharedCalendarsShareDetails => 'Mit Titeln';

  @override
  String get sharedCalendarsShareNone => 'Nicht geteilt';

  @override
  String sharedCalendarsExplainBusy(String household) {
    return '$household sieht, wann du beschäftigt bist, aber nie, was es ist.';
  }

  @override
  String sharedCalendarsExplainDetails(String household) {
    return '$household sieht Titel und Zeiten deiner Termine. Als privat markierte Termine erscheinen trotzdem nur als beschäftigt.';
  }

  @override
  String sharedCalendarsExplainNone(String household) {
    return '$household sieht nichts aus diesem Kalender.';
  }

  @override
  String get sharedCalendarsAdd => 'Kalender hinzufügen';

  @override
  String get sharedCalendarsAddPhone => 'Kalender auf diesem Handy';

  @override
  String get sharedCalendarsAddPhoneDesc =>
      'Alle Konten auf diesem Handy: Google, iCloud, Outlook und mehr. Gelesen wird auf dem Handy; nur was du teilst, verlässt es.';

  @override
  String get sharedCalendarsAddLinkDesc =>
      'Füge einen privaten iCal-Link aus Google, iCloud oder Outlook ein. Funktioniert auf jedem Gerät.';

  @override
  String get sharedCalendarsAddedNotShared =>
      'Kalender hinzugefügt. Wähle unten, was jeder Haushalt sieht.';

  @override
  String get sharedCalendarsPhoneDefaultName => 'Dieses Handy';

  @override
  String get sharedCalendarsPermissionDeniedTitle => 'Kalenderzugriff ist aus';

  @override
  String get sharedCalendarsPermissionDeniedBody =>
      'Um Kalender von diesem Handy zu teilen, erlaube mitlist in den Einstellungen, deine Kalender zu lesen. Oder füge stattdessen einen Kalenderlink hinzu.';

  @override
  String get sharedCalendarsPermissionRestricted =>
      'Der Kalenderzugriff ist auf diesem Handy gesperrt (etwa durch Bildschirmzeit oder Geräteverwaltung). Du kannst stattdessen einen Kalenderlink hinzufügen.';

  @override
  String get sharedCalendarsOpenSettings => 'Einstellungen öffnen';

  @override
  String get sharedCalendarsRenameTitle => 'Kalender umbenennen';

  @override
  String sharedCalendarsRemoveTitle(String name) {
    return '$name entfernen?';
  }

  @override
  String get sharedCalendarsRemoveBody =>
      'Die Termine verschwinden aus allen Haushaltskalendern. Dein Kalender selbst bleibt unverändert.';

  @override
  String get sharedCalendarsUpcomingTitle => 'Kommende Termine';

  @override
  String get sharedCalendarsUpcomingIntro =>
      'Was andere im Haushalt von deinen nächsten zwei Wochen sehen. Tippe auf einen Termin, um ihn auszublenden oder mehr oder weniger zu zeigen. Ein wiederkehrender Termin zählt als einer.';

  @override
  String get sharedCalendarsUpcomingFailed =>
      'Kommende Termine konnten nicht geladen werden.';

  @override
  String get sharedCalendarsUpcomingEmpty =>
      'Keine kommenden Termine in deinen geteilten Kalendern.';

  @override
  String sharedCalendarsSeesDetails(String households) {
    return '$households: Titel und Zeit';
  }

  @override
  String sharedCalendarsSeesBusy(String households) {
    return '$households: nur belegt';
  }

  @override
  String get sharedCalendarsSeesNothing => 'Der Haushalt sieht das nicht';

  @override
  String get sharedCalendarsOverrideCalendar => 'Kalendereinstellung';

  @override
  String get sharedCalendarsOverrideHidden => 'Ausgeblendet';

  @override
  String get sharedCalendarsOverrideBusy => 'Beschäftigt';

  @override
  String get sharedCalendarsOverrideDetails => 'Mit Titel';

  @override
  String get sharedCalendarsOverrideCalendarDesc =>
      'So, wie der Kalender mit jedem Haushalt geteilt ist.';

  @override
  String get sharedCalendarsOverrideHiddenDesc => 'Kein Haushalt sieht ihn.';

  @override
  String get sharedCalendarsOverrideBusyDesc =>
      'Haushalte, die diesen Kalender sehen, sehen nur einen belegten Block ohne Titel.';

  @override
  String get sharedCalendarsOverrideDetailsDesc =>
      'Haushalte, die diesen Kalender sehen, sehen den Titel, auch wenn der Termin in deinem Kalender privat ist.';

  @override
  String get sharedCalendarsEventNoTitle => '(Kein Titel)';

  @override
  String sharedCalendarsEventChoice(String choice) {
    return 'Einstellung: $choice';
  }

  @override
  String get calendarConnectionErrorFetchFailed =>
      'Der Kalender konnte zuletzt nicht geladen werden. Wir versuchen es weiter.';

  @override
  String get calendarConnectionErrorNotCalendar =>
      'Dieser Link liefert keinen Kalender mehr. Entferne ihn und füge den aktuellen Link hinzu.';

  @override
  String get calendarConnectionErrorTooLarge =>
      'Dieser Kalender ist zu groß zum Synchronisieren. Versuch es mit einem kleineren Kalender.';

  @override
  String get calendarConnectionErrorUnauthorized =>
      'Dieser Link funktioniert nicht mehr. Er wurde vielleicht zurückgesetzt oder entfernt; füge den neuen Link hinzu.';

  @override
  String get calendarConnectionErrorOther =>
      'Dieser Kalender konnte nicht synchronisiert werden.';

  @override
  String get calendarLinkSheetTitle => 'Kalenderlink hinzufügen';

  @override
  String get calendarLinkAddAction => 'Kalenderlink';

  @override
  String get calendarLinkNameHint => 'Optional, z. B. Arbeit';

  @override
  String get calendarLinkUrlLabel => 'Privater iCal-Link';

  @override
  String get calendarLinkUrlHint => 'https:// oder webcal://';

  @override
  String get calendarLinkPrivacyNote =>
      'Behandle den Link wie ein Passwort: Wer ihn hat, kann den Kalender lesen. mitlist speichert ihn verschlüsselt und zeigt ihn nie wieder an.';

  @override
  String get calendarLinkErrorUrl =>
      'Gib einen Link ein, der mit https:// oder webcal:// beginnt.';

  @override
  String get calendarLinkErrorNotCalendar =>
      'Dieser Link ist kein Kalender. Kopiere die iCal-Adresse (.ics), nicht den Link zur Webseite des Kalenders.';

  @override
  String get calendarLinkErrorFetch =>
      'Der Kalender konnte nicht geladen werden. Prüfe den Link und ob der Kalender noch geteilt oder veröffentlicht ist.';

  @override
  String get calendarLinkStepsTitle => 'Wo du den Link findest';

  @override
  String get calendarLinkStepsGoogleTitle => 'Google Kalender';

  @override
  String get calendarLinkStepsGoogle =>
      'Öffne am Computer die Einstellungen, wähle unter „Einstellungen für meine Kalender“ deinen Kalender und kopiere unter „Kalender integrieren“ die „Privatadresse im iCal-Format“.';

  @override
  String get calendarLinkStepsAppleTitle => 'Apple iCloud-Kalender';

  @override
  String get calendarLinkStepsApple =>
      'Tippe in der Kalender-App auf „Kalender“ und dann auf die Info-Taste neben dem Kalender. Aktiviere „Öffentlicher Kalender“ und kopiere den Link. Alle mit dem Link können ihn sehen; auf diesem Handy ist „Kalender auf diesem Handy“ privater.';

  @override
  String get calendarLinkStepsOutlookTitle => 'Outlook';

  @override
  String get calendarLinkStepsOutlook =>
      'Öffne in Outlook im Web Einstellungen > Kalender > Freigegebene Kalender, veröffentliche den Kalender („Kann alle Details anzeigen“ oder „Kann sehen, wann ich beschäftigt bin“) und kopiere den ICS-Link.';

  @override
  String get sharedCalendarsLimitReached =>
      'Du hast 10 Kalender verbunden, mehr geht nicht. Entferne einen, um einen neuen hinzuzufügen.';

  @override
  String get calendarWhosAroundFreeAllDay => 'Den ganzen Tag frei';

  @override
  String calendarWhosAroundFreeFrom(String time) {
    return 'Frei ab $time';
  }

  @override
  String calendarWhosAroundBusyUntil(String time) {
    return 'Beschäftigt bis $time';
  }

  @override
  String calendarWhosAroundBusyFrom(String time) {
    return 'Beschäftigt ab $time';
  }

  @override
  String get calendarWhosAroundNotSharing => 'Teilt keinen Kalender';

  @override
  String get calendarWhosAroundEveningAll => 'Alle haben den ganzen Abend Zeit';

  @override
  String get calendarWhosAroundSharersEveningAll =>
      'Alle, die teilen, haben den ganzen Abend Zeit';

  @override
  String calendarWhosAroundEveningFrom(String time) {
    return 'Alle haben ab $time Zeit';
  }

  @override
  String calendarWhosAroundSharersEveningFrom(String time) {
    return 'Alle, die teilen, haben ab $time Zeit';
  }

  @override
  String calendarWhosAroundEveningBetween(String start, String end) {
    return 'Alle haben von $start bis $end Zeit';
  }

  @override
  String calendarWhosAroundSharersEveningBetween(String start, String end) {
    return 'Alle, die teilen, haben von $start bis $end Zeit';
  }

  @override
  String get calendarWhosAroundEveningNone => 'Abends haben nicht alle Zeit';

  @override
  String get calendarWhosAroundSharersEveningNone =>
      'Abends haben nicht alle, die teilen, Zeit';

  @override
  String get calendarWhosAroundTapHint =>
      'Tippe auf einen anderen Tag, um ihn anzusehen.';

  @override
  String get calendarTourHome =>
      'Neu: Sieh, wann alle da sind. Öffne den Kalender.';

  @override
  String get calendarTourShare =>
      'Teile hier deinen Kalender, damit der Haushalt weiß, wann du beschäftigt bist.';

  @override
  String get calendarTourAdd =>
      'Füge die Kalender deines Handys oder einen Kalenderlink hinzu. Geteilt wird erst, wenn du es auswählst.';

  @override
  String get calendarTourChoices =>
      'Wähle, was jeder Haushalt sieht: nur belegt oder mit Titeln.';

  @override
  String get calendarTourUpcoming => 'Blende Privates aus, Termin für Termin.';

  @override
  String get coachMarkNext => 'Weiter';

  @override
  String get coachMarkSkip => 'Überspringen';

  @override
  String get coachMarkDone => 'Verstanden';

  @override
  String get sharedCalendarsShowMeHow => 'Zeig mir, wie es geht';

  @override
  String get sharedCalendarsIosPrivateNote =>
      'Das iPhone erkennt keine privaten Termine, Termine können also mit Titel erscheinen. Blende einzelne Termine unten aus.';

  @override
  String get sharedCalendarsHideEvent => 'Für den Haushalt ausblenden';

  @override
  String get sharedCalendarsShowAgain => 'Wieder zeigen';

  @override
  String get sharedCalendarsEventPrivateNote => 'Privat in deinem Kalender';

  @override
  String get sharedCalendarsEventFreeNote =>
      'In deinem Kalender als frei markiert';

  @override
  String get sharedCalendarsNotSharedAnywhere =>
      'Kein Haushalt sieht diesen Kalender.';

  @override
  String get sharedCalendarsSyncedJustNow => 'Gerade synchronisiert';

  @override
  String get sharedCalendarsSyncedYesterday => 'Gestern synchronisiert';

  @override
  String coachMarkStepLabel(int step, int total) {
    return 'Tipp $step von $total';
  }

  @override
  String sharedCalendarsSyncedMinutes(int minutes) {
    return 'Vor $minutes Min. synchronisiert';
  }

  @override
  String sharedCalendarsSyncedHours(int hours) {
    return 'Vor $hours Std. synchronisiert';
  }

  @override
  String sharedCalendarsExplainDetailsNoPrivate(String household) {
    return '$household sieht Titel und Zeiten deiner Termine.';
  }

  @override
  String get calendarWhosAroundExpand => 'Zeiten aller anzeigen';

  @override
  String get calendarWhosAroundCollapse => 'Weniger anzeigen';

  @override
  String sharedCalendarsSummaryBusy(String household) {
    return '$household: nur belegt';
  }

  @override
  String sharedCalendarsSummaryDetails(String household) {
    return '$household: mit Titeln';
  }

  @override
  String sharedCalendarsSummaryNone(String household) {
    return '$household: nicht geteilt';
  }

  @override
  String get sharedCalendarsSummaryNotShared => 'Nicht geteilt';

  @override
  String get sharedCalendarsShowChoices => 'Freigaben anzeigen';

  @override
  String get sharedCalendarsHideChoices => 'Freigaben ausblenden';

  @override
  String get pinwallPhotoUploading => 'Foto wird hochgeladen…';

  @override
  String get pinwallPhotoUploadFailed =>
      'Foto wurde nicht hochgeladen. Zum Wiederholen tippen.';

  @override
  String get expenseReceiptUploading => 'Beleg wird hochgeladen…';

  @override
  String get expenseReceiptUploadFailed => 'Beleg wurde nicht hochgeladen';

  @override
  String needsYouPaidYou(String name, String amount) {
    return '$name hat dir $amount gezahlt';
  }

  @override
  String get needsYouPaidYouDetail => 'Bestätige, sobald es angekommen ist';

  @override
  String needsYouPaidYouConfirmed(String name, String amount) {
    return 'Bestätigt: $name hat dir $amount gezahlt';
  }

  @override
  String shoppingTripItemsDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Einkauf erledigt, $count Einträge',
      one: 'Einkauf erledigt, $count Eintrag',
    );
    return '$_temp0';
  }

  @override
  String scanReviewAddItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge hinzufügen',
      one: '$count Eintrag hinzufügen',
    );
    return '$_temp0';
  }

  @override
  String scanReviewAddItemsToList(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge zu einer Liste hinzufügen',
      one: '$count Eintrag zu einer Liste hinzufügen',
    );
    return '$_temp0';
  }

  @override
  String get accountDeleteNeedsSync =>
      'Einige Änderungen sind noch nicht synchronisiert. Geh online, warte, bis sie synchronisiert sind, und lösche dann dein Konto.';

  @override
  String get accountLogoutNeedsSync =>
      'Einige Änderungen sind noch nicht synchronisiert. Geh online, warte, bis sie synchronisiert sind, und melde dich dann ab.';

  @override
  String accountFailedChangesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Änderungen konnten nicht gespeichert werden',
      one: '1 Änderung konnte nicht gespeichert werden',
    );
    return '$_temp0';
  }

  @override
  String get accountLogoutFailedChangesBody =>
      'Wenn du dich jetzt abmeldest, geht verloren, was nicht gespeichert werden konnte. Prüfe es, um es erneut zu versuchen oder zu verwerfen.';

  @override
  String get accountDeleteFailedChangesBody =>
      'Wenn du dein Konto jetzt löschst, geht verloren, was nicht gespeichert werden konnte. Prüfe es, um es erneut zu versuchen oder zu verwerfen.';

  @override
  String get accountReviewFailedChanges => 'Änderungen prüfen';

  @override
  String get accountLogOutAnyway => 'Trotzdem abmelden';

  @override
  String get accountGuestLogoutTitle => 'Gastkonto abmelden?';

  @override
  String get accountGuestLogoutBody =>
      'In ein Gastkonto kannst du dich nicht wieder anmelden. Erstelle zuerst ein Konto, damit du deine Haushalte und alles darin behältst.';

  @override
  String get accountDeleteAnyway => 'Trotzdem löschen';

  @override
  String get pinwallCouldNotMoveNote => 'Notiz konnte nicht verschoben werden.';

  @override
  String get pinwallDeleteNote => 'Notiz löschen';

  @override
  String pinwallPhotosAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Fotos hinzugefügt',
      one: '$count Foto hinzugefügt',
    );
    return '$_temp0';
  }

  @override
  String get relativeToday => 'heute';

  @override
  String get relativeYesterday => 'gestern';

  @override
  String relativeDaysAgo(int count) {
    return 'vor $count Tagen';
  }

  @override
  String get notifPrefSectionHow => 'Wie wir dich erreichen';

  @override
  String get notifPrefSectionWhat => 'Worüber wir dich informieren';

  @override
  String get authLoginHeading => 'Willkommen zurück';

  @override
  String get authSignupHeading => 'Dein Konto erstellen';

  @override
  String get mealPlanChangeRecipe => 'Rezept ändern';

  @override
  String scanReviewAddItemsTo(int count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge zu $list hinzufügen',
      one: '$count Eintrag zu $list hinzufügen',
    );
    return '$_temp0';
  }

  @override
  String get expenseRowYouPaid => 'Du hast bezahlt';

  @override
  String expenseRowYouOwe(String amount) {
    return 'Du schuldest $amount';
  }

  @override
  String expenseRowYouLent(String amount) {
    return 'Du hast $amount ausgelegt';
  }

  @override
  String expenseSettlementPaidYou(String name) {
    return '$name hat dir gezahlt';
  }

  @override
  String expenseSettlementYouPaid(String name) {
    return 'Du hast $name bezahlt';
  }

  @override
  String expenseSuggestYouPay(String name) {
    return 'Du zahlst an $name';
  }

  @override
  String expenseSuggestPaysYou(String name) {
    return '$name zahlt an dich';
  }

  @override
  String expenseSuggestPays(String payer, String payee) {
    return '$payer zahlt an $payee';
  }

  @override
  String recipeDetailIngredientCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Zutaten',
      one: '$count Zutat',
    );
    return '$_temp0';
  }

  @override
  String get expenseRecordShort => 'Eintragen';

  @override
  String get recurringPaused => 'Pausiert';

  @override
  String get loadErrorExpenses => 'Ausgaben konnten nicht geladen werden';

  @override
  String get loadErrorRecurring =>
      'Wiederkehrende Ausgaben konnten nicht geladen werden';

  @override
  String get loadErrorChores => 'Aufgaben konnten nicht geladen werden';

  @override
  String get loadErrorCalendar => 'Kalender konnte nicht geladen werden';

  @override
  String get authLoginWrongCredentials => 'E-Mail oder Passwort ist falsch.';

  @override
  String get authTooManyAttempts =>
      'Zu viele Versuche. Warte ein paar Minuten und versuche es dann erneut.';

  @override
  String get oauthCancelled => 'Die Anmeldung wurde abgebrochen.';

  @override
  String oauthFailed(String provider) {
    return 'Anmeldung mit $provider fehlgeschlagen. Versuche es erneut oder melde dich anders an.';
  }

  @override
  String get oauthEmailUnconfirmed =>
      'Es gibt schon ein Konto mit dieser E-Mail-Adresse, aber die Adresse wurde nie bestätigt. Melde dich stattdessen mit E-Mail und Passwort an.';

  @override
  String oauthAccountTaken(String provider) {
    return 'Dieses $provider-Konto gehört schon zu einem anderen mitlist-Konto. Versuche es mit einem anderen $provider-Konto.';
  }

  @override
  String get sharedCalendarsUnsupported =>
      'Dieser Server bietet noch keine geteilten Kalender an.';

  @override
  String listItemCheckedToast(String name) {
    return '$name abgehakt';
  }

  @override
  String listItemRemovedToast(String name) {
    return '$name entfernt';
  }

  @override
  String runningLowCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Sachen werden knapp',
      one: '$count Sache wird knapp',
    );
    return '$_temp0';
  }

  @override
  String listDetailProgressShort(int done, int total) {
    return '$done von $total';
  }

  @override
  String get pinwallLinkExpenses => 'Ausgaben';

  @override
  String get pinwallDeleteNoteBody =>
      'Dann sieht sie niemand im Haushalt mehr.';

  @override
  String get notificationsRemoved => 'Benachrichtigung entfernt';

  @override
  String get choreStarterOpen => 'Aus üblichen Aufgaben wählen';

  @override
  String get choreStarterTitle => 'Haushaltsaufgaben';

  @override
  String get choreStarterIntro =>
      'Hakt an, was bei euch anfällt. Alle wechseln sich ab, über die Woche verteilt, und ihr könnt alles später ändern.';

  @override
  String choreStarterAdd(num count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Aufgaben hinzufügen',
      one: '1 Aufgabe hinzufügen',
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
      other: '$countString Aufgaben hinzugefügt',
      one: '1 Aufgabe hinzugefügt',
    );
    return '$_temp0';
  }

  @override
  String get choreAnyoneTitle => 'Wer dazu kommt';

  @override
  String get choreDoneLatelyTitle => 'Zuletzt erledigt';

  @override
  String get choreComingTitle => 'Demnächst';

  @override
  String get choreWhenNeeded => 'Wenn es nötig ist';

  @override
  String get chorePutAwayTitle => 'Weggelegt';

  @override
  String get choreNothingToday => 'Heute nichts für dich';

  @override
  String choreNothingTodayNext(String chore, String day) {
    return 'Als Nächstes für dich: $chore, $day';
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
      other: 'Vor $daysString Tagen von $name',
      one: 'Gestern von $name',
      zero: 'Heute von $name',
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
      other: 'Vor $weeksString Wochen von $name',
      one: 'Vor einer Woche von $name',
    );
    return '$_temp0';
  }

  @override
  String choreLastDoneByLong(String name) {
    return 'Vor längerer Zeit von $name';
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
      other: 'Vor $daysString Tagen von dir',
      one: 'Gestern von dir',
      zero: 'Heute von dir',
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
      other: 'Vor $weeksString Wochen von dir',
      one: 'Vor einer Woche von dir',
    );
    return '$_temp0';
  }

  @override
  String get choreLastDoneYouLong => 'Vor längerer Zeit von dir';

  @override
  String get choreNotDoneYet => 'Noch nicht gemacht';

  @override
  String get choreWhyAlwaysYou => 'Das machst immer du.';

  @override
  String choreWhyAlways(String name) {
    return 'Das macht immer $name.';
  }

  @override
  String choreWhyRound(String name) {
    return 'Es geht reihum, und jetzt ist $name dran.';
  }

  @override
  String get choreWhyLeastYou =>
      'Es bekommt, wer zuletzt am wenigsten zu tun hatte. Diesmal bist du das.';

  @override
  String choreWhyLeast(String name) {
    return 'Es bekommt, wer zuletzt am wenigsten zu tun hatte. Diesmal ist das $name.';
  }

  @override
  String get choreWhyLotYou => 'Das Los entscheidet, und es fiel auf dich.';

  @override
  String choreWhyLot(String name) {
    return 'Das Los entscheidet, und es fiel auf $name.';
  }

  @override
  String choreWhyGivenYou(String name) {
    return '$name war dran und hat an dich weitergegeben.';
  }

  @override
  String choreWhyGiven(String name, String from) {
    return '$from war dran, jetzt ist es $name.';
  }

  @override
  String choreWhyTakenYou(String name) {
    return 'Du hast das von $name übernommen.';
  }

  @override
  String get choreWhyNobody => 'Niemand Bestimmtes. Wer gerade Zeit hat.';

  @override
  String get choreWhyWaiting =>
      'Es wartet schon eine Weile. Wer dazu kommt, macht es.';

  @override
  String get choreTurnNotToday => 'Nicht heute?';

  @override
  String get choreTurnTomorrow => 'Morgen';

  @override
  String get choreTurnNextTime => 'Diesmal nicht';

  @override
  String choreTurnDidItBy(String name) {
    return '$name hat es gemacht';
  }

  @override
  String choreTurnTakesBy(String name) {
    return '$name übernimmt';
  }

  @override
  String get choreTurnTake => 'Ich übernehme';

  @override
  String get choreTurnPlanLabel => 'Plan';

  @override
  String get chorePutAwayAction => 'Weglegen';

  @override
  String get choreTakeUpAction => 'Wieder aufnehmen';

  @override
  String get chorePutAwayWhy =>
      'Vorerst weggelegt. Niemand ist dran, bis ihr sie wieder aufnehmt.';

  @override
  String choreToastGiven(String chore, String name) {
    return '$chore: $name übernimmt';
  }

  @override
  String choreToastTaken(String chore) {
    return '$chore: du übernimmst';
  }

  @override
  String choreToastMoved(String chore, String day) {
    return '$chore: $day';
  }

  @override
  String choreToastPutAway(String chore) {
    return '$chore ist weggelegt';
  }

  @override
  String choreToastTakenUp(String chore) {
    return '$chore ist wieder im Plan';
  }

  @override
  String choreToastDoneBy(String chore, String name) {
    return '$chore: erledigt von $name';
  }

  @override
  String get choreSuppliesRunOut =>
      'Etwas leer? Antippen, und es steht auf der Liste.';

  @override
  String choreSupplyAdded(String supply, String list) {
    return '$supply steht auf $list';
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
      other: '$countString Aufgaben warten schon eine Weile.',
      one: '1 Aufgabe wartet schon eine Weile.',
    );
    return '$_temp0';
  }

  @override
  String get choreStartAgain => 'Ab heute neu anfangen';

  @override
  String get choreStartedAgain => 'Auf die nächsten Tage verteilt';

  @override
  String choreOfferRhythm(String chore, num days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$chore: zuletzt etwa alle $daysString Tage gemacht.',
      one: '$chore: zuletzt etwa jeden Tag gemacht.',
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
      other: '$chore: die letzten $timesString Male an einem $day gemacht.',
      one: '$chore: zuletzt an einem $day gemacht.',
    );
    return '$_temp0';
  }

  @override
  String choreOfferWeekdayYes(String day) {
    return 'Auf $day legen';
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
      other: '$chore: die letzten $timesString Male hast du es gemacht.',
      one: '$chore: zuletzt hast du es gemacht.',
    );
    return '$_temp0';
  }

  @override
  String get choreOfferMineYes => 'Immer ich';

  @override
  String choreOfferPutAway(String chore, num weeks) {
    final intl.NumberFormat weeksNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String weeksString = weeksNumberFormat.format(weeks);

    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: '$chore: seit $weeksString Wochen hat es niemand gebraucht.',
      one: '$chore: seit einer Woche hat es niemand gebraucht.',
    );
    return '$_temp0';
  }

  @override
  String get choreOfferNo => 'So lassen';

  @override
  String choreOfferTaken(String chore) {
    return '$chore: Plan geändert';
  }

  @override
  String get choreWeeksTitle => 'Die letzten vier Wochen';

  @override
  String get choreWeeksThis => 'Diese Woche';

  @override
  String get choreWeeksEmpty =>
      'Noch nichts. Was erledigt wird, steht dann hier, mit wem.';

  @override
  String get choreHowOften => 'Wie oft';

  @override
  String get choreOtherRhythm => 'Anderer Rhythmus';

  @override
  String get choreWhichDay => 'Tag';

  @override
  String get choreCollectionDay => 'Rausstellen am';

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
    return 'Du warst dran, jetzt ist es $name.';
  }

  @override
  String choreAxisWeeks(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'vor $weeks Wochen',
      one: 'vor 1 Woche',
    );
    return '$_temp0';
  }

  @override
  String get choreAxisToday => 'heute';

  @override
  String choreShowAll(int count) {
    return 'Alle $count zeigen';
  }

  @override
  String get choreTurnOtherDay => 'Anderer Tag?';

  @override
  String get choreAroundTitle => 'Im Haus';

  @override
  String get choreGiveTo => 'Abgeben an';

  @override
  String get choreDoneByOther => 'Schon gemacht von';

  @override
  String get choreEveryHowMany => 'Alle wie viele';

  @override
  String get expenseEditTitle => 'Ausgabe bearbeiten';

  @override
  String get expenseEditAction => 'Bearbeiten';

  @override
  String get expenseEditSaved => 'Ausgabe aktualisiert';

  @override
  String get expenseEditSplitNeedsServerUpdate =>
      'Die Aufteilung lässt sich ändern, sobald dieser Server aktualisiert ist.';

  @override
  String get balanceExplainTitle => 'So setzt sich dein Saldo zusammen';

  @override
  String get balanceExplainLink => 'Aufschlüsselung ansehen';

  @override
  String get balanceExplainEarlier => 'Frühere Ausgaben und Zahlungen';

  @override
  String get balanceExplainWaiting => 'Zählt erst nach dem Abgleich';

  @override
  String balanceExplainYouPaidOn(String date) {
    return 'Du hast bezahlt · $date';
  }

  @override
  String balanceExplainPaidOn(String name, String date) {
    return '$name hat bezahlt · $date';
  }

  @override
  String get balanceExplainEmpty => 'Noch hat nichts deinen Saldo verändert.';

  @override
  String get balanceExplainPooled =>
      'Im Haushalt wird alles zusammengerechnet. So kann die kürzeste Abrechnung dein Geld an jemanden schicken, mit dem du nie etwas geteilt hast. Am Ende sind trotzdem alle quitt.';

  @override
  String get expenseCreationSplitLikeLastTime =>
      'Aufgeteilt wie beim letzten Mal';

  @override
  String get splitByItemTitle => 'Nach Posten aufteilen';

  @override
  String splitByItemLine(int count) {
    return 'Nach Posten aufteilen · $count Posten';
  }

  @override
  String splitByItemLineParts(String parts) {
    return 'Nach Posten · $parts';
  }

  @override
  String get splitByItemHint =>
      'Tippe auf Namen, um festzulegen, für wen jeder Posten ist. Ein Posten gehört allen, bis du es änderst.';

  @override
  String get monthSpendingTitle => 'Ausgaben';

  @override
  String monthSpendingLink(String amount) {
    return 'Diesen Monat ausgegeben · $amount';
  }

  @override
  String get monthSpendingLinkPlain => 'Ausgaben diesen Monat';

  @override
  String monthSpendingLastMonth(String amount) {
    return '$amount im Vormonat';
  }

  @override
  String monthSpendingNothing(String month) {
    return 'Nichts ausgegeben im $month';
  }

  @override
  String get monthSpendingPrevious => 'Vorheriger Monat';

  @override
  String get monthSpendingNext => 'Nächster Monat';

  @override
  String repeatingRow(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Wiederkehrend · $count Rechnungen',
      one: 'Wiederkehrend · 1 Rechnung',
    );
    return '$_temp0';
  }

  @override
  String get splitByItemEveryone => 'Alle';

  @override
  String splitByItemSomeMore(String names, int more) {
    return '$names +$more';
  }

  @override
  String get repeatOfferMonthly => 'Zuletzt jeden Monat eingetragen';

  @override
  String get repeatOfferWeekly => 'Zuletzt jede Woche eingetragen';

  @override
  String get repeatOfferAction => 'Wiederholen';

  @override
  String get repeatOfferDismiss => 'Hierfür nicht vorschlagen';

  @override
  String repeatOfferDoneMonthly(String date) {
    return 'Wiederholt sich monatlich ab $date';
  }

  @override
  String repeatOfferDoneWeekly(String date) {
    return 'Wiederholt sich wöchentlich ab $date';
  }

  @override
  String get splitByItemHintMany =>
      'Tippe auf einen Posten, um zu wählen, für wen er ist. Ein Posten gehört allen, bis du es änderst.';

  @override
  String get listDetailStartShopping => 'Einkauf starten';

  @override
  String listShoppingNow(String name) {
    return '$name kauft gerade ein';
  }

  @override
  String listShoppingNowMore(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count weitere',
      one: '1 weitere Person',
    );
    return '$name und $_temp0 kaufen gerade ein';
  }

  @override
  String get groceryCategoryPantry => 'Vorrat';

  @override
  String get groceryCategoryMeat => 'Fleisch';

  @override
  String get groceryCategoryDairy => 'Milchprodukte';

  @override
  String get groceryCategoryBeverages => 'Getränke';

  @override
  String get groceryCategoryInternational => 'International';

  @override
  String get groceryCategoryBakery => 'Backwaren';

  @override
  String get groceryCategoryProduce => 'Obst und Gemüse';

  @override
  String get groceryCategorySpreads => 'Aufstriche';

  @override
  String get groceryCategoryHealth => 'Gesundheit';

  @override
  String get groceryCategoryFlowers => 'Blumen';

  @override
  String get groceryCategoryPersonalCare => 'Körperpflege';

  @override
  String get groceryCategoryFrozen => 'Tiefkühl';

  @override
  String get groceryCategoryBaby => 'Baby';

  @override
  String get groceryCategoryHousehold => 'Haushalt';

  @override
  String get groceryCategoryFish => 'Fisch';

  @override
  String get groceryCategorySnacks => 'Snacks';

  @override
  String get groceryCategoryPet => 'Tierbedarf';

  @override
  String get mealPlanShopForWeek => 'Für diese Woche einkaufen';

  @override
  String get mealPlanNewListName => 'Einkauf';

  @override
  String listPlanItemsInto(int count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Artikel auf $list',
      one: '1 Artikel auf $list',
    );
    return '$_temp0';
  }

  @override
  String listPlanAlreadyOn(int count) {
    return '$count schon drauf';
  }

  @override
  String get listPlanProbablyHave => 'Wahrscheinlich da';

  @override
  String get listPlanBoughtToday => 'Heute gekauft';

  @override
  String get listPlanBoughtYesterday => 'Gestern gekauft';

  @override
  String listPlanBoughtOn(String weekday) {
    return 'Am $weekday gekauft';
  }

  @override
  String get listPlanStaple => 'Meist im Vorrat';

  @override
  String listPlanSkipped(String recipes) {
    return 'Auf diesem Gerät nicht gelesen, daher weggelassen: $recipes';
  }

  @override
  String listPlanAddButton(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Artikel hinzufügen',
      one: '1 Artikel hinzufügen',
      zero: 'Nichts hinzuzufügen',
    );
    return '$_temp0';
  }

  @override
  String listPlanAdded(int count, String list) {
    return '$count zu $list hinzugefügt';
  }

  @override
  String listPlanAddedAlready(int count, String list, int already) {
    return '$count zu $list hinzugefügt, $already schon drauf';
  }

  @override
  String listPlanAllThere(String list) {
    return 'Alles steht schon auf $list';
  }

  @override
  String get commonOpen => 'Öffnen';

  @override
  String get recipePlanForDinner => 'Zum Abendessen planen';

  @override
  String recipePlanOn(String day) {
    return 'Für $day planen';
  }

  @override
  String get recipePlanDinnerPlanned => 'Abendessen geplant';

  @override
  String recipePlannedFor(String day) {
    return 'Geplant für $day';
  }

  @override
  String get cookModeTimerAlarmChannel => 'Kochmodus-Timer';

  @override
  String cookModeTimerDoneStep(int step, String time) {
    return 'Schritt $step: Timer für $time ist abgelaufen';
  }

  @override
  String recipeSuggestedTagsFrom(String words) {
    return 'Vorgeschlagen aus $words';
  }

  @override
  String recipeSuggestedTagSemantics(String tag, String words) {
    return 'Vorgeschlagener Tag $tag, aus $words';
  }

  @override
  String get recipeSuggestedTagRemove => 'Entfernen';

  @override
  String recipeDuplicateFound(String title) {
    return '„$title“ ist schon in euren Rezepten.';
  }

  @override
  String get recipeDuplicateOpen => 'Öffnen';

  @override
  String get needsYouDueTomorrow => 'Morgen fällig';

  @override
  String get needsYouTomorrow => 'Morgen';

  @override
  String get needsYouKindBill => 'Rechnung';

  @override
  String needsYouBillDueToday(String amount) {
    return '$amount · heute fällig';
  }

  @override
  String needsYouBillDueTomorrow(String amount) {
    return '$amount · morgen fällig';
  }

  @override
  String needsYouBillDueOn(String amount, String weekday) {
    return '$amount · fällig am $weekday';
  }

  @override
  String get notificationChoresTodayTitle => 'Deine Aufgaben heute';

  @override
  String notificationChoresTodayBody(String chores) {
    return '$chores';
  }

  @override
  String get aisleVegetables => 'Gemüse';

  @override
  String get aisleFruit => 'Obst';

  @override
  String get aisleHerbs => 'Kräuter';

  @override
  String get aisleMeatAndFish => 'Fleisch und Fisch';

  @override
  String get memberSearchHint => 'Person suchen';

  @override
  String get memberSearchNoMatch => 'Niemand mit diesem Namen';

  @override
  String memberListShowAll(int count) {
    return 'Alle $count zeigen';
  }

  @override
  String get memberListShowFewer => 'Weniger zeigen';

  @override
  String sheetGroupSettingsFormerMembersCount(int count) {
    return 'Frühere Mitglieder ($count)';
  }

  @override
  String get expenseCreationSplitEveryone => 'Alle';

  @override
  String get expenseCreationSplitNoOne => 'Niemand';

  @override
  String calendarWhosAroundOthersNotSharing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count weitere teilen keinen Kalender',
      one: '1 weitere Person teilt keinen Kalender',
    );
    return '$_temp0';
  }

  @override
  String get weekStoryTitle => 'Deine Woche zu Hause';

  @override
  String weekStoryLastWeek(String parts) {
    return 'Letzte Woche: $parts.';
  }

  @override
  String weekStoryThisWeek(String parts) {
    return 'Diese Woche: $parts.';
  }

  @override
  String weekStoryChoresDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Aufgaben erledigt',
      one: '1 Aufgabe erledigt',
    );
    return '$_temp0';
  }

  @override
  String weekStoryItemsBought(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Sachen gekauft',
      one: '1 Sache gekauft',
    );
    return '$_temp0';
  }

  @override
  String weekStoryMealsHad(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Essen auf dem Plan',
      one: '1 Essen auf dem Plan',
    );
    return '$_temp0';
  }

  @override
  String weekStoryBillToday(String name) {
    return '$name heute fällig';
  }

  @override
  String weekStoryBillTomorrow(String name) {
    return '$name morgen fällig';
  }

  @override
  String weekStoryBillOn(String name, String day) {
    return '$name fällig am $day';
  }

  @override
  String weekStoryChoresAhead(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Aufgaben fällig',
      one: '1 Aufgabe fällig',
    );
    return '$_temp0';
  }

  @override
  String weekStoryMealsAhead(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Essen geplant',
      one: '1 Essen geplant',
    );
    return '$_temp0';
  }

  @override
  String get weekStoryLastWeekHeader => 'Letzte Woche';

  @override
  String get weekStoryThisWeekHeader => 'Diese Woche';

  @override
  String get weekStoryQuietWeek => 'Eine ruhige Woche.';

  @override
  String get weekStoryNothingAhead => 'Noch nichts geplant.';

  @override
  String get listNotifyMe => 'Mich benachrichtigen';

  @override
  String listNotifyMeOn(String listName) {
    return 'Du erfährst, wenn jemand etwas zu $listName hinzufügt';
  }

  @override
  String listNotifyMeOff(String listName) {
    return 'Keine Benachrichtigungen mehr von $listName';
  }

  @override
  String get listNotifyMeFailed =>
      'Das hat nicht geklappt. Versuch es noch einmal.';

  @override
  String notificationListUpdatedSeveralBody(String actorName, int others,
      int count, String listName, String groupName) {
    String _temp0 = intl.Intl.pluralLogic(
      others,
      locale: localeName,
      other: '$others weitere',
      one: 'eine weitere Person',
    );
    return '$actorName und $_temp0 haben $count Einträge zu $listName in $groupName hinzugefügt.';
  }

  @override
  String weekStoryGroupTitle(String groupName) {
    return 'Deine Woche in $groupName';
  }

  @override
  String memberStayTooltip(String name) {
    return 'Wann $name geht';
  }

  @override
  String get memberStayTitle => 'Bleibt bis';

  @override
  String get memberStayExplain =>
      'Für Gäste oder Untermieter. Nach ihrem letzten Tag verlassen sie den Haushalt wie alle, die gehen: Offene Beträge bleiben und lassen sich ausgleichen, ihre Aufgaben gehen an die anderen.';

  @override
  String get memberStayPick => 'Tag wählen';

  @override
  String get memberStayChange => 'Tag ändern';

  @override
  String get memberStayKeep => 'Bleibt doch';

  @override
  String memberLeavesOn(String date) {
    return 'Geht am $date';
  }

  @override
  String memberStaySet(String name, String date) {
    return '$name geht am $date';
  }

  @override
  String memberStaySetYou(String date) {
    return 'Du gehst am $date';
  }

  @override
  String memberStayCleared(String name) {
    return '$name bleibt';
  }

  @override
  String get memberStayClearedYou => 'Du bleibst';

  @override
  String memberStayMany(String names) {
    return 'Gehen bald: $names';
  }

  @override
  String moneyStaySettleYou(String date) {
    return 'Du gehst am $date. Gleich vorher aus, was offen ist.';
  }

  @override
  String moneyStaySettleOne(String name, String date) {
    return '$name geht am $date. Gleicht vorher aus, was offen ist.';
  }

  @override
  String get notificationStayEndingYouTitle => 'Vor dem Gehen ausgleichen';

  @override
  String notificationStayEndingYouBody(String groupName) {
    return 'Dein Aufenthalt in $groupName endet bald. Sieh dir deinen Saldo an und gleich aus.';
  }

  @override
  String notificationStayEndingHousemateTitle(String actorName) {
    return 'Mit $actorName ausgleichen';
  }

  @override
  String notificationStayEndingHousemateBody(
      String actorName, String groupName) {
    return '$actorName verlässt $groupName bald. Gleicht vorher aus, was offen ist.';
  }

  @override
  String notificationMovedOutTitle(String groupName) {
    return 'Aus $groupName ausgezogen?';
  }

  @override
  String notificationMovedOutBody(
      String actorName, String groupName, String date) {
    return '$actorName sagt, du bist aus $groupName ausgezogen. Dein letzter Tag ist der $date, außer du wohnst noch dort.';
  }

  @override
  String notificationMemberClaimTitle(String actorName) {
    return 'Ist $actorName zweimal hier?';
  }

  @override
  String notificationMemberClaimBody(
      String actorName, String guestName, String groupName) {
    return '$actorName sagt, das Gastkonto $guestName in $groupName sei das eigene gewesen, auf einem anderen Handy. Sag in den Haushaltseinstellungen, ob das stimmt.';
  }

  @override
  String get notificationMemberClaimYouTitle => 'Bist du das noch?';

  @override
  String notificationMemberClaimYouBody(String actorName, String groupName) {
    return '$actorName sagt, dieses Gastkonto in $groupName sei das eigene gewesen. Wenn es deins ist, öffne mitlist, dann bleibt es deins.';
  }

  @override
  String get recurringSplitEveryone => 'Geteilt durch alle, die hier wohnen';

  @override
  String activityAddedManyToList(int count, String list, String when) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Sachen',
      one: '1 Sache',
    );
    return '$_temp0 zu $list hinzugefügt · $when';
  }

  @override
  String activityTickedOff(String name, String list, String when) {
    return '$name auf $list abgehakt · $when';
  }

  @override
  String activityTickedOffMany(int count, String list, String when) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Sachen',
      one: '1 Sache',
    );
    return '$_temp0 auf $list abgehakt · $when';
  }

  @override
  String activityDeletedExpense(String name, String amount, String when) {
    return '$name ($amount) gelöscht · $when';
  }

  @override
  String activityDeletedExpenseGeneric(String when) {
    return 'Eine Ausgabe gelöscht · $when';
  }

  @override
  String activityPaid(String name, String amount, String when) {
    return '$name $amount gezahlt · $when';
  }

  @override
  String activityConfirmedPaymentFrom(String amount, String name, String when) {
    return '$amount von $name bestätigt · $when';
  }

  @override
  String activityConfirmedPaymentTo(String name, String amount, String when) {
    return 'Bestätigt, $name $amount gezahlt zu haben · $when';
  }

  @override
  String activityDeclinedPaymentFrom(String amount, String name, String when) {
    return '$amount von $name abgelehnt · $when';
  }

  @override
  String activityDeclinedPaymentTo(String name, String amount, String when) {
    return 'Abgelehnt, $name $amount gezahlt zu haben · $when';
  }

  @override
  String get activityYouObject => 'dir';

  @override
  String activitySkippedChore(String name, String when) {
    return '$name ausgelassen · $when';
  }

  @override
  String activityMovedChore(String name, String day, String when) {
    return '$name auf $day verschoben · $when';
  }

  @override
  String activityHandedOnChore(String name, String person, String when) {
    return '$name an $person abgegeben · $when';
  }

  @override
  String activityHandedOnChoreToYou(String name, String when) {
    return '$name an dich abgegeben · $when';
  }

  @override
  String activityPinnedNote(String text, String when) {
    return 'Notiz angepinnt: $text · $when';
  }

  @override
  String activityPinnedNoteGeneric(String when) {
    return 'Eine Notiz angepinnt · $when';
  }

  @override
  String get hubActivitySeeAll => 'Alle ansehen';

  @override
  String get activityFeedLoadMoreError => 'Mehr konnte nicht geladen werden.';

  @override
  String get tabIntroChoresTurns =>
      'Hier wird reihum gewechselt. Wer bringt zuerst den Müll raus?';

  @override
  String get tabIntroChoresSolo =>
      'Aufgaben kommen von selbst wieder. Fängst du mit dem Müll an?';

  @override
  String get tabIntroChoresSoloAction => 'Müll, jede Woche';

  @override
  String tabIntroChoresAdded(String chore, String name) {
    return 'Aufgabe hinzugefügt: $chore. $name fängt an.';
  }

  @override
  String tabIntroChoresAddedYou(String chore) {
    return 'Aufgabe hinzugefügt: $chore. Du fängst an.';
  }

  @override
  String get tabIntroMoney =>
      'Etwas für den Haushalt bezahlt? Trag es ein, es teilt sich von selbst.';

  @override
  String get tabIntroKitchen =>
      'Fang mit einem Gericht an, das du oft kochst: Wochenplan und Einkaufsliste ergeben sich daraus.';

  @override
  String get tabIntroCalendar =>
      'Teile deinen Kalender und sieh, wann alle da sind. Du entscheidest, was die anderen sehen.';

  @override
  String get coldStartHouseholdName => 'Zuhause';

  @override
  String get coldStartListName => 'Einkäufe';

  @override
  String get coldStartComposerHint => 'Was brauchst du?';

  @override
  String get coldStartHaveInvite => 'Einladung';

  @override
  String get coldStartSignIn => 'Anmelden';

  @override
  String get coldStartOffline =>
      'Auf diesem Handy gespeichert. Es kommt in deinen Haushalt, sobald du online bist.';

  @override
  String get coldStartRefused =>
      'Diese Liste ist nur auf diesem Handy. Mit einem Konto behältst du sie und kannst sie teilen.';

  @override
  String get stapleMilk => 'Milch';

  @override
  String get stapleBread => 'Brot';

  @override
  String get stapleEggs => 'Eier';

  @override
  String get stapleButter => 'Butter';

  @override
  String get stapleBananas => 'Bananen';

  @override
  String get stapleCoffee => 'Kaffee';

  @override
  String listStapleAdd(String item) {
    return '$item hinzufügen';
  }

  @override
  String get haveInviteTitle => 'Ich habe eine Einladung';

  @override
  String get haveInviteContinue => 'Weiter';

  @override
  String joinPreviewHousehold(String household, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Personen',
      one: '1 Person',
    );
    return 'Du trittst gleich $household bei · $_temp0';
  }

  @override
  String joinPreviewInviter(String inviter, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Personen',
      one: '1 Person',
    );
    return 'Du trittst gleich dem Haushalt von $inviter bei · $_temp0';
  }

  @override
  String get shareCopied => 'Kopiert. Füge es in eine Nachricht ein.';

  @override
  String get shareCopyByHand => 'Kopieren und verschicken';

  @override
  String listShareHeader(String list) {
    return 'Auf unserer Liste „$list“:';
  }

  @override
  String listShareMore(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '…und $count weitere',
      one: '…und 1 weiteres',
    );
    return '$_temp0';
  }

  @override
  String listShareJoin(String link) {
    return 'Schreib mit mir in mitlist dazu: $link';
  }

  @override
  String listShareSpokenCode(String code) {
    return 'Oder öffne mitlist und gib den Code $code ein.';
  }

  @override
  String get yourNameTitle => 'Wie sollen dich die anderen nennen?';

  @override
  String get yourNameBody =>
      'Deine Mitbewohner sehen diesen Namen bei allem, was du hinzufügst.';

  @override
  String get yourNameSave => 'Weiter';

  @override
  String inviteCodeScreenTitle(String household) {
    return '$household beitreten';
  }

  @override
  String get inviteCodeScreenSay =>
      'Scanne das oder gib diese Buchstaben in mitlist ein:';

  @override
  String get inviteCodeScreenType =>
      'Scanne das oder gib diesen Code in mitlist ein:';

  @override
  String get inviteCodeScreenValid => '48 Stunden gültig.';

  @override
  String saveAccountTitle(String household) {
    return '$household sichern';
  }

  @override
  String get saveAccountBody =>
      'Sichere dein Konto, damit du auch auf einem neuen Handy wieder reinkommst. Deine Listen bleiben, wie sie sind.';

  @override
  String get handoverTitle => 'mitlist auf einem anderen Gerät';

  @override
  String get handoverPageTitle => 'Anderes Gerät';

  @override
  String handoverRowValue(String name) {
    return 'Handy oder Computer, und du bleibst $name';
  }

  @override
  String handoverIntroPhoneBrowser(String name) {
    return 'Hol dir die App, komm hierher zurück und öffne sie. Du machst als $name weiter, mit allem, was du hier hast.';
  }

  @override
  String handoverIntroScan(String name) {
    return 'Scanne das mit der Kamera deines Handys. Dort machst du als $name weiter, mit allem, was du hier hast.';
  }

  @override
  String handoverIntroApp(String address, String signIn, String device) {
    return 'Öffne am Computer $address, wähle „$signIn“ und dann „$device“ und tipp diesen Code ein.';
  }

  @override
  String get handoverOtherPhone =>
      'Mit einem anderen Handy scannst du ihn mit der Kamera.';

  @override
  String get handoverGetApp => 'App holen';

  @override
  String handoverOpenApp(String name) {
    return 'App als $name öffnen';
  }

  @override
  String handoverTypeCode(String signIn, String device) {
    return 'Oder öffne die App, wähle „$signIn“ und dann „$device“ und tipp diesen Code ein:';
  }

  @override
  String handoverOnce(String time) {
    return 'Er gilt einmal, bis $time. Zeig ihn sonst niemandem: Wer ihn benutzt, ist du.';
  }

  @override
  String get handoverRanOut => 'Dieser Code ist abgelaufen.';

  @override
  String get handoverNewCode => 'Neuer Code';

  @override
  String handoverTaken(String name) {
    return 'Du bist jetzt auch auf deinem anderen Gerät $name.';
  }

  @override
  String handoverNotYou(String button) {
    return 'Warst du das nicht? Dann wähle „$button“.';
  }

  @override
  String get signOutOthers => 'Überall sonst abmelden';

  @override
  String get signOutOthersBody =>
      'Alle anderen Handys und Browser, in denen du mitlist nutzt, werden sofort abgemeldet. Hier bleibst du angemeldet.';

  @override
  String get signOutOthersGuest =>
      'Um dort zurückzukommen, brauchst du einen neuen Code von hier.';

  @override
  String get signOutOthersDone => 'Überall sonst abgemeldet';

  @override
  String handoverAskTitle(String name) {
    return 'Als $name weitermachen?';
  }

  @override
  String get handoverAskTitlePlain => 'Hier weitermachen?';

  @override
  String handoverAskWith(String households) {
    return 'Mit $households, genau wie auf deinem anderen Gerät.';
  }

  @override
  String handoverAskButton(String name) {
    return 'Als $name weiter';
  }

  @override
  String get handoverAskButtonPlain => 'Hier weiter';

  @override
  String handoverNotYours(String name) {
    return 'Du bist nicht $name? Dann mach hier nicht weiter, sondern frag $name nach einer Einladung.';
  }

  @override
  String get handoverLeavesList =>
      'Die Liste, die du auf diesem Gerät angefangen hast, geht verloren. Sie gehört zu keinem Konto.';

  @override
  String handoverLeavesAccount(String other) {
    return 'Hier ist gerade $other angemeldet und wird abgemeldet.';
  }

  @override
  String handoverAlready(String name) {
    return 'Hier bist du schon $name.';
  }

  @override
  String get handoverOpen => 'mitlist öffnen';

  @override
  String get handoverGoneTitle => 'Dieser Code gilt nicht mehr';

  @override
  String handoverGoneBody(String page) {
    return 'Ein Code gilt einmal und zehn Minuten lang. Hol dir auf dem anderen Gerät einen neuen: dort dein Profil öffnen, dann „$page“.';
  }

  @override
  String get handoverUseCode => 'Code vom anderen Gerät';

  @override
  String handoverUseCodeHint(String page) {
    return 'Auf dem Gerät, auf dem du mitlist nutzt: Profil öffnen, dann „$page“.';
  }

  @override
  String get saveAccountInApp => 'In der App weitermachen';

  @override
  String saveAccountLine(String household) {
    return 'Damit $household nicht verloren geht: sichere dein Konto';
  }

  @override
  String get saveAccountAction => 'Konto sichern';

  @override
  String get inviteExpiredNewCode => 'Ich habe einen neueren Code';

  @override
  String get inviteExpiredOwnList => 'Eine eigene Liste anfangen';

  @override
  String guestBackTitle(String name) {
    return 'Willkommen zurück, $name';
  }

  @override
  String get guestBackBody =>
      'Du warst ohne Konto hier, darum kann dich dieses Gerät nicht wieder anmelden. Öffne eine Einladung aus deinem Haushalt oder gib einen Code von einem anderen Gerät ein, auf dem du mitlist benutzt.';

  @override
  String get guestBackEnterCode => 'Code eingeben';

  @override
  String sameNameAsk(String name) {
    return 'Hier gibt es schon $name. Warst du das, auf einem anderen Gerät?';
  }

  @override
  String get sameNameNo => 'Nein, jemand anderes';

  @override
  String saveAccountLineBrowser(String name) {
    return 'Nur dieser Browser weiß, dass du $name bist. Sichere dein Konto, damit du immer wieder reinkommst.';
  }

  @override
  String get saveAccountBodyBrowser =>
      'Ein Browser kann dich vergessen, zum Beispiel wenn seine Daten gelöscht werden. Mit einem gesicherten Konto kommst du immer wieder rein. Deine Listen bleiben, wie sie sind.';

  @override
  String listShareWaiting(String day) {
    return 'Noch ist niemand dabei. Dein Link gilt bis $day.';
  }

  @override
  String get listShareRanOut =>
      'Niemand ist beigetreten, und dein Link ist abgelaufen. Einen neuen schicken?';

  @override
  String get listShareAgain => 'Noch mal teilen';

  @override
  String listPeopleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Personen teilen diese Liste',
      one: 'Nur du bist hier',
    );
    return '$_temp0';
  }

  @override
  String get listStartedJustNow => 'gerade eben';

  @override
  String listStartedMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'vor $count Min.',
      one: 'vor 1 Min.',
    );
    return '$_temp0';
  }

  @override
  String listStartedHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Stunden',
      one: '1 Stunde',
    );
    return 'vor $_temp0';
  }

  @override
  String listStartedDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'vor $count Tagen',
      one: 'gestern',
    );
    return '$_temp0';
  }

  @override
  String listStartedWhen(String when) {
    return 'Angelegt $when';
  }

  @override
  String listStartedBy(String name, String when) {
    return '$name hat die Liste angelegt · $when';
  }

  @override
  String listStartedByYou(String when) {
    return 'Du hast die Liste angelegt · $when';
  }

  @override
  String get listSomeone => 'Jemand';

  @override
  String listMemberJoined(String name) {
    return '$name ist dabei';
  }

  @override
  String listMemberJoinedAdded(String name, String item) {
    return '$name ist dabei · hat $item hinzugefügt';
  }

  @override
  String listNotifyAsk(String name, String item) {
    return '$name hat $item hinzugefügt. Willst du von solchen Änderungen erfahren?';
  }

  @override
  String listNotifyAskSomeone(String item) {
    return 'Jemand hat $item hinzugefügt. Willst du von solchen Änderungen erfahren?';
  }

  @override
  String get listNotifyAskYes => 'Mitteilungen einschalten';

  @override
  String get listShareLine =>
      'Mit wem wohnst du zusammen? Teile diese Liste mit ihnen.';

  @override
  String get listShareAction => 'Liste teilen';

  @override
  String get listShowCodeAction => 'Code zeigen';

  @override
  String get listShareJustMe => 'Nur ich';

  @override
  String get listShareJustMeDone =>
      'Alles klar. Teilen kannst du später über das Listenmenü.';

  @override
  String get listSignInInsteadTitle => 'Mit einem anderen Konto anmelden?';

  @override
  String get listSignInInsteadBody =>
      'Diese Liste gehört zu dem Gastkonto, das du gerade nutzt. Wenn du dich anmeldest, bleibt sie zurück.';

  @override
  String get listSplitShopLine => 'Diesen Einkauf mit dem Haushalt teilen?';

  @override
  String get listSplitShopAction => 'Aufteilen';

  @override
  String listNameAsk(String name) {
    return 'Deine Mitbewohner sehen dich als $name.';
  }

  @override
  String get listNameAskAction => 'Namen eintragen';

  @override
  String movedOutAskLine(String name, String date) {
    return '$name sagt, du bist ausgezogen. Du gehst am $date';
  }

  @override
  String get movedOutAskStillHere => 'Ich wohne noch hier';

  @override
  String get movedOutAskConfirm => 'Stimmt';

  @override
  String get movedOutStillHereDone => 'Alles klar: Du wohnst noch hier';

  @override
  String movedOutSheetTitle(String name) {
    return 'Ist $name ausgezogen?';
  }

  @override
  String movedOutSheetBody(String name, String date) {
    return '$name wird benachrichtigt und hat 7 Tage Zeit, mit „Ich wohne noch hier“ zu antworten. Ohne Antwort ist der $date der letzte Tag.';
  }

  @override
  String get movedOutSheetMoney =>
      'Offene Beträge bleiben sichtbar und lassen sich weiter ausgleichen.';

  @override
  String get movedOutSheetConfirm => 'Ja, ausgezogen';

  @override
  String movedOutAskedToast(String name, String date) {
    return '$name kann bis zum $date antworten';
  }

  @override
  String get movedOutWithdraw => 'Zurücknehmen';

  @override
  String movedOutWithdrawnToast(String name) {
    return '$name bleibt';
  }

  @override
  String get memberRestoreAction => 'Zurückholen';

  @override
  String memberRestoredToast(String name) {
    return '$name ist wieder da';
  }

  @override
  String memberLastHere(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Zuletzt vor $count Tagen hier',
      one: 'Zuletzt gestern hier',
    );
    return '$_temp0';
  }

  @override
  String memberMovedIn(String month) {
    return 'Eingezogen im $month';
  }

  @override
  String memberAskedMovedOut(String date) {
    return 'Ausgezogen? Geht am $date';
  }

  @override
  String get memberMovedOutAction => 'Ausgezogen';

  @override
  String formerMoneyTitle(String name) {
    return 'Deine Abrechnung mit $name';
  }

  @override
  String get formerMoneyIntro =>
      'Du wohnst hier nicht mehr. Was du schuldest und was dir zusteht, siehst du weiterhin und kannst es ausgleichen.';

  @override
  String get formerMoneyPayments => 'Zahlungen';

  @override
  String get formerMoneyExpenses => 'Ausgaben mit dir';

  @override
  String get formerHouseholdsSection => 'Haushalte, die du verlassen hast';

  @override
  String activityRemovedMember(String person, String when) {
    return '$person entfernt · $when';
  }

  @override
  String activityRestoredMember(String person, String when) {
    return '$person zurückgeholt · $when';
  }

  @override
  String activityAskedMovedOut(String person, String when) {
    return 'Gemeldet: $person ist ausgezogen · $when';
  }

  @override
  String activityAskedMovedOutYou(String when) {
    return 'Sagt, du bist ausgezogen · $when';
  }

  @override
  String activityStillLivesHere(String when) {
    return 'Weiterhin hier zu Hause · $when';
  }

  @override
  String activityMovedOutWithdrawn(String person, String when) {
    return '$person bleibt doch · $when';
  }

  @override
  String activityHouseholdRenamed(String name, String when) {
    return 'Haushalt in $name umbenannt · $when';
  }

  @override
  String activityHouseholdEdited(String when) {
    return 'Haushaltseinstellungen geändert · $when';
  }

  @override
  String activitySectionEdited(String name, String when) {
    return 'Bereich $name geändert · $when';
  }

  @override
  String get memberClaimAction => 'Das war ich';

  @override
  String get memberClaimTakeBack => 'Zurücknehmen';

  @override
  String get memberClaimReview => 'Ansehen';

  @override
  String get memberClaimMineWaiting =>
      'Du hast gesagt, das warst du. Jemand aus dem Haushalt bestätigt es';

  @override
  String memberClaimMineOn(String date) {
    return 'Du hast gesagt, das warst du. Ab $date deins';
  }

  @override
  String memberClaimTheirs(String person) {
    return '$person sagt, das sei das eigene Konto gewesen';
  }

  @override
  String memberClaimLine(String person, String guest) {
    return '$person sagt, das Gastkonto $guest sei das eigene gewesen, auf einem anderen Handy.';
  }

  @override
  String thatWasMeTitle(String guest) {
    return 'Warst du $guest?';
  }

  @override
  String thatWasMeConfirmTitle(String person) {
    return 'Ist $person zweimal hier?';
  }

  @override
  String thatWasMeIntro(String guest) {
    return 'Wenn du mitlist auf einem anderen Handy als $guest benutzt hast, wird alles, was $guest hier gemacht hat, deins.';
  }

  @override
  String thatWasMeConfirmIntro(String person, String guest) {
    return '$person sagt, das Gastkonto $guest sei das eigene gewesen, auf einem anderen Handy. Wenn das stimmt, gehört alles, was damit hier gemacht wurde, $person.';
  }

  @override
  String get thatWasMeMovesLabel => 'Was übergeht';

  @override
  String thatWasMeItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Sachen auf Listen',
      one: '1 Sache auf einer Liste',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeExpenses(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Ausgaben',
      one: '1 Ausgabe',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeChores(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count offene Aufgaben',
      one: '1 offene Aufgabe',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeRecipes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Rezepte',
      one: '1 Rezept',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeNotes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Notizen',
      one: '1 Notiz',
    );
    return '$_temp0';
  }

  @override
  String get thatWasMeNothing => 'Außer dem Platz hier noch nichts';

  @override
  String thatWasMeBalanceOwed(String guest, String amount) {
    return '$guest bekommt $amount';
  }

  @override
  String thatWasMeBalanceOwes(String guest, String amount) {
    return '$guest schuldet $amount';
  }

  @override
  String thatWasMeBalanceEven(String guest) {
    return '$guest ist ausgeglichen';
  }

  @override
  String get thatWasMeBalanceNoteYou =>
      'Das kommt zu deinem Saldo dazu. Zahlungen zwischen euch beiden fallen weg.';

  @override
  String thatWasMeBalanceNoteThem(String person) {
    return 'Das kommt zum Saldo von $person dazu. Zahlungen zwischen den beiden fallen weg.';
  }

  @override
  String thatWasMeMovedInYou(String date) {
    return 'Du giltst als eingezogen seit $date.';
  }

  @override
  String thatWasMeMovedInThem(String person, String date) {
    return '$person gilt als eingezogen seit $date.';
  }

  @override
  String thatWasMeWaits(String guest) {
    return 'Jemand aus dem Haushalt bestätigt es. Benutzt $guest mitlist wieder, fällt es weg.';
  }

  @override
  String thatWasMeCompletesOn(String date, String guest) {
    return 'Es passiert am $date, außer $guest benutzt mitlist wieder.';
  }

  @override
  String thatWasMeEarlier(String name) {
    return '$name (früher)';
  }

  @override
  String get thatWasMeNoUndo => 'Das lässt sich nicht rückgängig machen.';

  @override
  String get thatWasMeYes => 'Ja, das war ich';

  @override
  String thatWasMeConfirmYes(String person) {
    return 'Ja, das war $person';
  }

  @override
  String get thatWasMeConfirmNo => 'Nein';

  @override
  String get thatWasMeAskedToast => 'Dein Haushalt wird gefragt';

  @override
  String thatWasMePairToast(String date) {
    return 'Es passiert am $date';
  }

  @override
  String thatWasMeMergedToast(String person) {
    return 'Jetzt ein Konto: $person';
  }

  @override
  String get thatWasMeRefusedToast => 'Es bleibt alles, wie es ist';

  @override
  String get thatWasMeTakenBackToast => 'Zurückgenommen';

  @override
  String thatWasMeSeenRecently(String guest) {
    return '$guest hat mitlist in der letzten Stunde benutzt und ist noch in Gebrauch.';
  }

  @override
  String thatWasMeReturned(String guest) {
    return '$guest hat mitlist seitdem benutzt, es ist also jemand anderes.';
  }

  @override
  String thatWasMeRefusedRecently(String guest) {
    return 'Jemand aus dem Haushalt hat zu $guest kürzlich Nein gesagt. In einem Monat kannst du wieder fragen.';
  }

  @override
  String activityClaimedMember(String person, String when) {
    return '„Das war ich“: $person · $when';
  }

  @override
  String activityMergedMember(String person, String when) {
    return 'Dieselbe Person wie $person · $when';
  }

  @override
  String get accountGuestSaveRow => 'Konto sichern';

  @override
  String get accountSwitchHousehold => 'Haushalt wechseln';

  @override
  String get accountNotificationsRow => 'Benachrichtigungen';

  @override
  String get accountConnectionsRow => 'Verbindungen';

  @override
  String get accountAccountSection => 'Konto';

  @override
  String get accountYourDataRow => 'Deine Daten';

  @override
  String get accountYourDataRowValue => 'Export, Datenschutz, Konto löschen';

  @override
  String get accountYourDataTitle => 'Deine Daten';

  @override
  String get accountAboutSupportRow => 'Über mitlist und Hilfe';

  @override
  String householdChoreZonesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Bereiche',
      one: '1 Bereich',
      zero: 'Noch keine',
    );
    return '$_temp0';
  }

  @override
  String householdSectionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Bereiche',
      one: '1 Bereich',
      zero: 'Noch keine',
    );
    return '$_temp0';
  }

  @override
  String momentListFinished(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Alle $count erledigt.',
      two: 'Beide erledigt.',
      one: 'Das war das Letzte.',
    );
    return '$_temp0';
  }

  @override
  String momentListFinishedWith(num count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Alle $count erledigt, zusammen mit $name.',
      two: 'Beide erledigt, zusammen mit $name.',
      one: 'Erledigt, zusammen mit $name.',
    );
    return '$_temp0';
  }

  @override
  String momentListFinishedTogether(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Alle $count erledigt, von euch allen.',
      two: 'Beide erledigt, von euch allen.',
      one: 'Erledigt, von euch allen.',
    );
    return '$_temp0';
  }

  @override
  String momentTripFinished(num count, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Sachen',
      one: 'Eine Sache',
    );
    return 'Das war der Einkauf. $_temp0, $total.';
  }

  @override
  String momentTripFinishedNoTotal(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Sachen besorgt.',
      one: 'Eine Sache besorgt.',
    );
    return 'Das war der Einkauf. $_temp0';
  }

  @override
  String momentScanAdded(num count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Sachen stehen jetzt auf $list.',
      one: 'Eine Sache steht jetzt auf $list.',
    );
    return '$_temp0';
  }

  @override
  String momentTickedBy(String item, String name) {
    return '$item, abgehakt von $name';
  }

  @override
  String get momentDayToday => 'heute';

  @override
  String get momentDayTomorrow => 'morgen';

  @override
  String get momentChoresWeekDone => 'Diese Woche ist alles erledigt.';

  @override
  String momentChoreDoneBy(String chore, String name) {
    return '$chore, erledigt von $name';
  }

  @override
  String momentBalanceEven(String name) {
    return 'Du und $name seid quitt.';
  }

  @override
  String get momentBalanceEvenAll => 'Du bist mit allen quitt.';

  @override
  String momentPaidYou(String name, String amount) {
    return '$name hat dir $amount gezahlt';
  }

  @override
  String get momentCookFirst => 'Hier zum ersten Mal gekocht.';

  @override
  String momentCookTimes(String nth) {
    return 'Hier zum $nth Mal gekocht.';
  }

  @override
  String momentCookedOn(String date) {
    return 'Gekocht am $date';
  }

  @override
  String momentDinnersPlanned(String day) {
    return 'Abendessen bis $day geplant.';
  }

  @override
  String get momentKeepsakeMonth => 'Seit einem Monat hier.';

  @override
  String momentKeepsakeYears(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Seit $count Jahren hier.',
      one: 'Seit einem Jahr hier.',
    );
    return '$_temp0';
  }

  @override
  String momentKeepsakeCooks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Hier $count-mal gekocht.',
      one: 'Hier einmal gekocht.',
    );
    return '$_temp0';
  }

  @override
  String get momentKeepsakeTakeDown => 'Abnehmen';

  @override
  String get momentPinned => 'Angepinnt.';

  @override
  String momentPinnedBy(String name) {
    return '$name hat das angepinnt.';
  }

  @override
  String momentMovedBy(String name) {
    return '$name hat das verschoben.';
  }

  @override
  String momentLineForMeal(String day, String recipe) {
    return 'für $recipe am $day';
  }

  @override
  String momentLineForMealToday(String recipe) {
    return 'für $recipe heute';
  }

  @override
  String momentMealAllIn(String day, String recipe) {
    return 'Alles für $recipe am $day ist da.';
  }

  @override
  String momentMealAllInToday(String recipe) {
    return 'Alles für $recipe heute ist da.';
  }

  @override
  String get momentMealAllInLabel => 'Alles dafür ist da';

  @override
  String momentLeftoversOffer(String recipe) {
    return 'Reste von $recipe zum Mittagessen?';
  }

  @override
  String get momentLeftoversPlan => 'Fürs Mittagessen planen';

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
          'Der Beleg hat $count Sachen auf $list abgehakt und $amount aufgeteilt.',
      one:
          'Der Beleg hat eine Sache auf $list abgehakt und $amount aufgeteilt.',
    );
    return '$_temp0';
  }

  @override
  String momentReceiptTickedLists(num count, String amount) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Der Beleg hat $count Sachen auf den Listen abgehakt und $amount aufgeteilt.',
      one:
          'Der Beleg hat eine Sache auf den Listen abgehakt und $amount aufgeteilt.',
    );
    return '$_temp0';
  }

  @override
  String get momentSuppliesIn => 'Materialien sind da';

  @override
  String momentRippleRotaFrom(String name, String day) {
    return '$name ist ab $day mit im Plan.';
  }

  @override
  String momentRippleRotaNow(String name) {
    return '$name ist jetzt mit im Plan.';
  }

  @override
  String momentRippleTurnsPassed(String name) {
    return 'Die Aufgaben von $name übernehmen jetzt die anderen.';
  }

  @override
  String momentRippleAwayLater(String name, String start, String end) {
    return '$name ist vom $start bis $end weg. Solange übernehmen die anderen.';
  }

  @override
  String momentRippleAway(String name, String date) {
    return '$name ist bis $date weg. Solange übernehmen die anderen.';
  }

  @override
  String momentRippleBillsJoin(String name) {
    return 'Wiederkehrende Rechnungen teilt $name ab der nächsten mit.';
  }

  @override
  String momentRippleBillsLeave(String name) {
    return 'Wiederkehrende Rechnungen laufen ab der nächsten ohne $name.';
  }

  @override
  String get listItemTickedByReceipt => 'Vom Beleg abgehakt';

  @override
  String get listItemReceiptOpen => 'Ausgabe öffnen';

  @override
  String momentAwayHandedDay(String name, String day) {
    return '$name ist weg, bis $day machst du das.';
  }

  @override
  String momentAwayHandedDate(String name, String date) {
    return '$name ist weg, bis $date machst du das.';
  }

  @override
  String get momentAwayBack => 'Deine Aufgaben gehören wieder dir.';

  @override
  String get errorServerOlder =>
      'Dieser Server läuft mit einer älteren mitlist-Version als die App. Bitte die Person, die ihn betreibt, ihn zu aktualisieren.';

  @override
  String get errorAppOlder =>
      'Dieser Server läuft mit einer neueren mitlist-Version als die App. Aktualisiere die App.';

  @override
  String get serverOlderNote =>
      'Älter als diese App: Manches fehlt, bis er aktualisiert wird';

  @override
  String get serverAppOlderNote => 'Neuer als diese App: Aktualisiere die App';

  @override
  String connectTitle(String host) {
    return '$host verwenden?';
  }

  @override
  String get connectInvite => 'Du bist dort in einen Haushalt eingeladen.';

  @override
  String connectBody(String current) {
    return 'Das ist ein mitlist-Server. Die App nutzt ihn dann statt $current.';
  }

  @override
  String get connectBodyFirst =>
      'Das ist ein mitlist-Server. Die App nutzt ihn dann.';

  @override
  String connectSignedIn(String current) {
    return 'Du wirst auf diesem Handy von $current abgemeldet. Was du dort hast, bleibt dort.';
  }

  @override
  String connectGuest(String current) {
    return 'Du nutzt $current ohne Konto und kommst danach nicht mehr an deine Listen dort.';
  }

  @override
  String connectNeedsHttps(String url) {
    return 'Die Handy-App nutzt nur Adressen, die mit https:// beginnen. Öffne $url stattdessen im Browser deines Handys.';
  }

  @override
  String get connectButton => 'Verbinden';

  @override
  String get connectPhoneTitle => 'mitlist auf deinem Handy';

  @override
  String get connectPhoneScan =>
      'Hol dir die mitlist-App im App Store oder bei Google Play. Scanne dann das hier mit der Kamera deines Handys.';

  @override
  String get connectPhoneScanHttp =>
      'Scanne das mit der Kamera deines Handys, um mitlist dort im Browser zu öffnen. Die Handy-App braucht eine Adresse, die mit https:// beginnt.';

  @override
  String get connectPhoneHere =>
      'Hol dir die mitlist-App im App Store oder bei Google Play, komm dann hierher zurück und öffne sie. Sie nutzt dann diesen Server.';

  @override
  String get connectStayInBrowser => 'Im Browser weitermachen';

  @override
  String get serverScanButton => 'Code scannen';

  @override
  String get serverStatusTitle => 'Dein Server';

  @override
  String get serverStatusAllWell => 'Alles in Ordnung.';

  @override
  String serverStatusToLookAt(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Dinge brauchen dich.',
      one: 'Eine Sache braucht dich.',
    );
    return '$_temp0';
  }

  @override
  String get serverStatusOnlyYou => 'Nur du siehst diese Seite.';

  @override
  String get serverStatusFailed => 'Der Server konnte nicht gefragt werden.';

  @override
  String get serverBackupNow => 'Jetzt sichern';

  @override
  String get serverBackupStarted => 'Sicherung gestartet.';

  @override
  String get serverBackupRefused =>
      'Die Sicherung konnte nicht starten. ./mitlist backup auf dem Server sagt, warum.';

  @override
  String get serverCheckAddress => 'Adresse';

  @override
  String serverAddressOk(String url) {
    return 'mitlist ist unter $url zu erreichen.';
  }

  @override
  String serverAddressUnreachable(String url) {
    return 'Der Server kann $url selbst nicht öffnen. Geht es auf einem Handy ohne WLAN, ist alles gut. Sonst prüfe MITLIST_URL.';
  }

  @override
  String serverAddressOther(String url) {
    return 'Unter $url antwortet etwas anderes. Prüfe MITLIST_URL und wohin die Adresse zeigt.';
  }

  @override
  String get serverCheckHttps => 'HTTPS';

  @override
  String get serverHttpsNone =>
      'Aus. Handy-App, Kamera und Mitteilungen brauchen es. Am schnellsten geht es mit Tailscale.';

  @override
  String get serverHttpsBad =>
      'Das Zertifikat ist nicht gültig. Sieh beim Proxy oder Tunnel nach, der es erstellt.';

  @override
  String serverHttpsSoon(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other:
          'Das Zertifikat endet in $days Tagen und wurde nicht erneuert. Sieh nach, was es erstellt.',
      one:
          'Das Zertifikat endet morgen und wurde nicht erneuert. Sieh nach, was es erstellt.',
    );
    return '$_temp0';
  }

  @override
  String get serverCheckLive => 'Live-Aktualisierung';

  @override
  String get serverLiveOk => 'Änderungen sind sofort auf den anderen Handys.';

  @override
  String get serverLiveBuffered =>
      'Der Proxy davor hält Änderungen zurück. Schalte dort das Puffern der Antworten aus.';

  @override
  String get serverCheckDatabase => 'Datenbank';

  @override
  String serverDatabaseOk(String size) {
    return 'Läuft, $size.';
  }

  @override
  String get serverDatabaseDown =>
      'Läuft nicht. Starte auf dem Server ./mitlist doctor.';

  @override
  String get serverCheckStorage => 'Fotos und Speicherplatz';

  @override
  String serverStorageOk(String size) {
    return '$size frei.';
  }

  @override
  String serverStorageLow(String size) {
    return 'Nur noch $size frei. Schaffe Platz auf dem Server.';
  }

  @override
  String get serverStorageS3 => 'In deinem S3-Speicher.';

  @override
  String get serverStorageOff =>
      'Fotos lassen sich nicht speichern. Starte auf dem Server ./mitlist doctor.';

  @override
  String get serverCheckBackup => 'Sicherungen';

  @override
  String serverBackupOk(String when, String size) {
    return 'Letzte $when, $size. Kopiere den Ordner backups ab und zu auf ein anderes Gerät.';
  }

  @override
  String get serverBackupRunning => 'Wird gerade gemacht.';

  @override
  String get serverBackupNone =>
      'Noch keine. Die erste wird heute Nacht gemacht.';

  @override
  String serverBackupOld(String when) {
    return 'Die letzte ist vom $when. Mach jetzt eine, um zu sehen, woran es liegt.';
  }

  @override
  String get serverBackupFailed =>
      'Die letzte ist fehlgeschlagen. ./mitlist backup auf dem Server sagt, warum.';

  @override
  String get serverBackupOff =>
      'Aus. Geht die Festplatte kaputt, ist alles weg.';

  @override
  String get serverCheckVersion => 'Version';

  @override
  String serverVersionCurrent(String version) {
    return '$version, die neueste.';
  }

  @override
  String serverVersionNewer(String version, String latest) {
    return '$version. $latest ist da: Starte auf dem Server ./mitlist update.';
  }

  @override
  String get serverCheckClock => 'Uhr';

  @override
  String serverClockWrong(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other:
          '$minutes Minuten daneben, Anmeldungen und Erinnerungen gehen schief. Schalte auf dem Server die automatische Uhrzeit ein.',
      one:
          'Eine Minute daneben, Anmeldungen und Erinnerungen gehen schief. Schalte auf dem Server die automatische Uhrzeit ein.',
    );
    return '$_temp0';
  }

  @override
  String get serverCheckMail => 'E-Mail';

  @override
  String get serverMailOff =>
      'Aus. Ein vergessenes Passwort lässt sich nur auf dem Server zurücksetzen.';

  @override
  String get serverMailFailed =>
      'Der Mailserver lehnt ab. Prüfe die SMTP-Zeilen in .env.';

  @override
  String get serverCheckPhonePush => 'Mitteilungen auf dem Handy';

  @override
  String get serverPhonePushOff =>
      'Aus. PUSH_RELAY_URL in .env schaltet sie ein, die Anleitung sagt wie.';

  @override
  String get serverPhonePushDown =>
      'Der Vermittler antwortet gerade nicht. Nur etwas tun, wenn es so bleibt.';

  @override
  String get serverCheckWebPush => 'Mitteilungen im Browser';

  @override
  String get serverNeedsHttps => 'Aus, solange HTTPS fehlt.';

  @override
  String serverMailDown(String when, String why) {
    return 'Seit $when ist keine E-Mail rausgegangen. $why';
  }

  @override
  String serverPushDown(String when, String why) {
    return 'Seit $when gehen keine Mitteilungen raus. $why';
  }

  @override
  String serverStorageDown(String when, String why) {
    return 'Seit $when werden keine Fotos gespeichert. $why';
  }

  @override
  String get serverCheckSignin => 'Google und Apple';

  @override
  String serverSigninDown(String provider, String when, String why) {
    return 'Seit $when kann sich niemand mit $provider anmelden. $why';
  }

  @override
  String get serverCheckPeople => 'Reinkommen';

  @override
  String serverPeopleGuests(String when) {
    return 'Seit $when kommt kaum jemand als Gast rein. Probier es auf einem Handy.';
  }

  @override
  String serverPeopleSignin(String when) {
    return 'Seit $when klappt die Anmeldung kaum noch. Probier es selbst.';
  }

  @override
  String serverPeopleCodes(String when) {
    return 'Seit $when kommt kaum jemand mit einem Code per E-Mail weiter. Prüfe, ob E-Mails ankommen, auch im Spam.';
  }

  @override
  String serverPeoplePhotos(String when) {
    return 'Seit $when kommt kaum ein Foto an. Füg eins hinzu und schau, was passiert.';
  }

  @override
  String serverPeoplePushes(String when) {
    return 'Seit $when erreicht kaum eine Mitteilung ein Handy. Starte auf dem Server ./mitlist doctor.';
  }

  @override
  String get serverCheckJobs => 'Was er von selbst erledigt';

  @override
  String serverJobFailing(String job, String when) {
    return '$job klappt seit $when nicht mehr. Warum, steht im Log des Servers.';
  }

  @override
  String get serverCheckHelpers => 'Andere Dienste';

  @override
  String serverHelperGuestCheck(String when, String why) {
    return 'Neue Gäste lassen sich seit $when nicht prüfen, also kommt keiner rein. $why';
  }

  @override
  String serverHelperRecipes(String when, String why) {
    return 'Manche Rezeptlinks lassen sich seit $when nicht lesen. $why';
  }

  @override
  String serverHelperRates(String when, String why) {
    return 'Seit $when keine Wechselkurse. $why';
  }

  @override
  String serverHelperReports(String when, String why) {
    return 'Fehlerberichte kommen seit $when nicht an. $why';
  }

  @override
  String serverHelperWidgets(String when, String why) {
    return 'iPhone-Widgets werden seit $when nicht aktualisiert. $why';
  }

  @override
  String get serverWhyKey =>
      'Der Schlüssel oder das Passwort wird nicht angenommen: Trag einen neuen in .env ein.';

  @override
  String get serverWhyAccount =>
      'Das Konto dort ist gesperrt oder darf das nicht: Sieh dort nach.';

  @override
  String get serverWhyLimit =>
      'Das Limit ist aufgebraucht oder die Platte ist voll.';

  @override
  String get serverWhySilent =>
      'Der Dienst antwortet nicht. Nur etwas tun, wenn es so bleibt.';

  @override
  String get serverWhyDoctor => 'Starte auf dem Server ./mitlist doctor.';

  @override
  String get serverCheckSignup => 'Neue Konten';

  @override
  String get serverSignupOpen =>
      'Wer die Adresse öffnen kann, kann eins anlegen.';

  @override
  String get serverSignupInvite => 'Nur für Eingeladene.';

  @override
  String get serverSignupClosed => 'Niemand Neues kann eins anlegen.';

  @override
  String get serverCheckOn => 'An.';

  @override
  String get serverCheckOff => 'Aus.';

  @override
  String get serverCheckUnknown => 'Ließ sich gerade nicht prüfen.';

  @override
  String get outboxOpThankForChore => 'Danke sagen';

  @override
  String get choreNoteEmpty => 'Was ist zu Hause zu tun?';

  @override
  String choreNoteMine(String chores) {
    return 'Heute bist du dran: $chores.';
  }

  @override
  String choreNoteStill(String chores) {
    return 'Du hast noch: $chores.';
  }

  @override
  String choreNoteJust(String chores) {
    return 'Nur noch: $chores.';
  }

  @override
  String get choreNoteFinished => 'Für heute bist du fertig.';

  @override
  String get choreNoteNothing => 'Heute ist nichts für dich dabei.';

  @override
  String get choreNoteCalm => 'Heute ist nichts zu tun.';

  @override
  String choreNoteHas(String name, String chores) {
    return '$name ist dran: $chores.';
  }

  @override
  String choreNoteOn(String name, String chores) {
    return '$name macht gerade: $chores.';
  }

  @override
  String choreNoteDid(String name, String chores) {
    return '$name hat erledigt: $chores.';
  }

  @override
  String choreNoteFree(String name) {
    return '$name hat heute nichts.';
  }

  @override
  String choreNoteAnyone(String chores) {
    return 'Wer mag: $chores.';
  }

  @override
  String choreNoteAwayDay(int count, String name, String day, String chores) {
    return '$name ist bis $day weg. Du übernimmst: $chores.';
  }

  @override
  String choreNoteAwayDate(int count, String name, String date, String chores) {
    return '$name ist bis $date weg. Du übernimmst: $chores.';
  }

  @override
  String choreNoteOthers(int open, int done) {
    return 'Alle anderen: $open offen, $done erledigt.';
  }

  @override
  String choreNoteOthersOpen(int open) {
    return 'Alle anderen: $open offen.';
  }

  @override
  String get choreNoteOthersDone => 'Alle anderen sind fertig.';

  @override
  String get choreNoteOthersFree => 'Alle anderen haben heute nichts.';

  @override
  String choreNoteThanks(String name, String chores) {
    return '$name sagt danke: $chores';
  }

  @override
  String choreNoteAnd(String first, String last, String sound) {
    return '$first und $last';
  }

  @override
  String choreNoteMore(int count) {
    return '$count weitere';
  }

  @override
  String get choreNoteHint =>
      'Tippen zum Abhaken. Ziehen zum Weitergeben. Halten für mehr.';

  @override
  String get choreNoteHintAlone => 'Tippen zum Abhaken. Halten für mehr.';

  @override
  String get choreThanks => 'Danke';

  @override
  String choreThanksFor(String name, String chore) {
    return '$name danken für: $chore';
  }

  @override
  String choreNoteParts(int done, int total) {
    return '$done von $total Teilaufgaben erledigt';
  }

  @override
  String choreNoteGive(String name) {
    return 'An $name weitergeben';
  }

  @override
  String get choreNoteOpen => 'Mehr';

  @override
  String get chorePiled => 'Da hat sich etwas angesammelt.';

  @override
  String choreDidFor(String name, String other) {
    return '$name, für $other';
  }

  @override
  String choreDidForYou(String name) {
    return '$name, für dich';
  }

  @override
  String choreYouDidFor(String other) {
    return 'Du, für $other';
  }

  @override
  String choreThanksFrom(String names) {
    return 'Danke von $names';
  }

  @override
  String get choreLatelyEmpty => 'Noch nichts.';

  @override
  String get choreWhyRoundYou => 'Es geht reihum, und jetzt bist du dran.';

  @override
  String get choreComingEmpty => 'Sonst steht nichts an.';

  @override
  String get choreWhoAlwaysYou => 'Immer du';

  @override
  String chorePutOutOn(String day) {
    return 'Rausstellen am $day';
  }

  @override
  String get choreSuppliesLead => 'Material:';

  @override
  String get choreAddSupply => 'Material hinzufügen';
}
