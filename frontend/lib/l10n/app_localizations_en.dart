// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonDelete => 'Delete';

  @override
  String get commonRetry => 'Retry';

  @override
  String get commonSave => 'Save';

  @override
  String get commonBack => 'Back';

  @override
  String get commonClose => 'Close';

  @override
  String get commonNotNow => 'Not now';

  @override
  String get commonDone => 'Done';

  @override
  String get commonUndo => 'Undo';

  @override
  String get commonAdd => 'Add';

  @override
  String get commonConfirm => 'Confirm';

  @override
  String get commonSearch => 'Search';

  @override
  String get commonRemove => 'Remove';

  @override
  String get commonDismiss => 'Dismiss';

  @override
  String get commonClear => 'Clear';

  @override
  String get commonChange => 'Change';

  @override
  String get commonCreate => 'Create';

  @override
  String get commonRename => 'Rename';

  @override
  String get commonArchive => 'Archive';

  @override
  String get commonOptions => 'Options';

  @override
  String get commonName => 'Name';

  @override
  String get commonDescription => 'Description';

  @override
  String get commonCopy => 'Copy';

  @override
  String get commonListName => 'List name';

  @override
  String get commonSaving => 'Saving…';

  @override
  String get commonAdding => 'Adding…';

  @override
  String get commonDeleting => 'Deleting…';

  @override
  String get commonNoHousehold => 'No household yet';

  @override
  String get commonCreateJoinHousehold =>
      'Create or join a household before adding items.';

  @override
  String get commonGoToHouseholds => 'Go to households';

  @override
  String get commonSomethingWentWrong => 'Something went wrong';

  @override
  String get commonFailedToLoad => 'Failed to load. Please try again.';

  @override
  String get commonCheckConnection => 'Check your connection and try again.';

  @override
  String get commonClearSearch => 'Clear search';

  @override
  String commonMember(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count members',
      one: '$count member',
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
  String get integrationsTitle => 'Integrations';

  @override
  String get homeAssistantTitle => 'Home Assistant';

  @override
  String get homeAssistantDescription =>
      'Connect your household to dashboards, voice control, and automations.';

  @override
  String get homeAssistantConnections => 'Connections';

  @override
  String get homeAssistantNoConnections => 'No Home Assistant connections yet.';

  @override
  String get homeAssistantCreateConnection => 'Create connection';

  @override
  String get homeAssistantConnectionName => 'Connection name';

  @override
  String get homeAssistantConnectionNameHint => 'Home Assistant';

  @override
  String get homeAssistantHouseholds => 'Households';

  @override
  String get homeAssistantPermissions => 'Permissions';

  @override
  String get homeAssistantWriteAccess => 'Allow Home Assistant to make changes';

  @override
  String get homeAssistantFinanceAccess => 'Include financial data';

  @override
  String get homeAssistantTokenTitle => 'Connection token';

  @override
  String get homeAssistantTokenBody =>
      'Copy this token into Home Assistant now. For security, mitlist cannot show it again.';

  @override
  String get homeAssistantTokenCopied => 'Connection token copied';

  @override
  String get homeAssistantRevoke => 'Revoke connection';

  @override
  String get homeAssistantRevokeConfirm =>
      'This immediately disconnects Home Assistant. You can create a new connection later.';

  @override
  String get homeAssistantRevoked => 'Revoked';

  @override
  String get homeAssistantNeverUsed => 'Never used';

  @override
  String homeAssistantLastUsed(String date) {
    return 'Last used $date';
  }

  @override
  String get homeAssistantSelectHousehold => 'Select at least one household.';

  @override
  String get homeAssistantRevokedSuccess => 'Home Assistant connection revoked';

  @override
  String get homeAssistantLoadFailed =>
      'Could not load Home Assistant connections.';

  @override
  String get homeAssistantReadOnly => 'Read only';

  @override
  String get homeAssistantReadWrite => 'Read and write';

  @override
  String get welcomeTagline => 'The trick to living together.';

  @override
  String get welcomeSignIn => 'Sign in';

  @override
  String get welcomeGuestLoading => 'Setting up...';

  @override
  String get welcomeContinueAsGuest => 'Continue as guest';

  @override
  String get welcomeInviteHeadline => 'You\'re invited';

  @override
  String get welcomeInviteSubtitle =>
      'Join the household to share lists, chores, and money.';

  @override
  String get welcomeGuestFootnote =>
      'No sign-up needed. Add an account later to keep your data.';

  @override
  String get hubAppBarTitle => 'Home';

  @override
  String get hubHouseholdsSheetTitle => 'Households';

  @override
  String hubSwitchToHousehold(String name) {
    return 'Switch to $name';
  }

  @override
  String get hubCreateHousehold => 'Create household';

  @override
  String get hubJoinHousehold => 'Join household';

  @override
  String get hubInviteToHousehold => 'Invite to household';

  @override
  String get hubHouseholdSettings => 'Household settings';

  @override
  String get hubQuickAdd => 'Quick add';

  @override
  String get hubLoadErrorTitle => 'Couldn\'t load your household';

  @override
  String get hubCalendarTooltip => 'Calendar';

  @override
  String get myHouseholdsTitle => 'My households';

  @override
  String get groupsJoinWithCode => 'Join with code';

  @override
  String get groupsFailedLoad => 'Failed to load households';

  @override
  String get groupsFailedMore => 'Failed to load more households';

  @override
  String get groupsEmptyTitle => 'No households yet';

  @override
  String get groupsEmptyDesc => 'Create one to start organizing your home.';

  @override
  String get groupsCreateHousehold => 'Create household';

  @override
  String get choreAppBarTitle => 'Chores';

  @override
  String get choreManageZones => 'Manage zones';

  @override
  String get choreAddChore => 'Add chore';

  @override
  String get choreAddHouseholds => 'Households';

  @override
  String get choreNoHouseholdTitle => 'No household yet';

  @override
  String get choreNoHouseholdDesc =>
      'Create or join a household before adding chores.';

  @override
  String get choreGoToHouseholds => 'Go to households';

  @override
  String get choreNoChoresTitle => 'No chores yet';

  @override
  String get choreNoChoresDesc =>
      'Track repeating household tasks. Assign them to anyone in your group.';

  @override
  String get choreAddAChore => 'Add a chore';

  @override
  String get choreSectionThisWeek => 'This week';

  @override
  String get choreSectionLater => 'Later';

  @override
  String choreDoneSnackbar(String choreTitle) {
    return '$choreTitle done';
  }

  @override
  String get choreLedgerSomeone => 'Someone';

  @override
  String choreMovedToTomorrowSnackbar(String choreTitle) {
    return '$choreTitle moved to tomorrow';
  }

  @override
  String choreUndoneSnackbar(String choreTitle) {
    return '$choreTitle is open again';
  }

  @override
  String get choreWhoEveryone => 'Everyone';

  @override
  String choreWhoAlways(String name) {
    return 'Always $name';
  }

  @override
  String choreWhoAmongSelected(int count) {
    return 'Rotates between the $count people you picked.';
  }

  @override
  String get choreWhoOrderLabel => 'Order';

  @override
  String get choreFailedComplete =>
      'Failed to complete chore. Please try again.';

  @override
  String get choreFailedUndo =>
      'Failed to undo chore execution. Please try again.';

  @override
  String get choreFailedUpdateSubtask =>
      'Failed to update subtask. Please try again.';

  @override
  String get choreFailedAddSubtask =>
      'Failed to add subtask. Please try again.';

  @override
  String get choreCreateListFirst => 'Create a shopping list first.';

  @override
  String get choreFailedAddSupplies =>
      'Failed to add supplies. Please try again.';

  @override
  String get choreFailedReschedule =>
      'Failed to reschedule chore. Please try again.';

  @override
  String get choreStatusDone => 'Done';

  @override
  String get choreYourTurn => 'Your turn';

  @override
  String choreSomeonesTurn(String name) {
    return '$name\'s turn';
  }

  @override
  String get choreRefreshFailed => 'Couldn\'t refresh. Showing saved chores.';

  @override
  String choreSupplySingular(num count) {
    return '$count supply';
  }

  @override
  String choreSupplyPlural(num count) {
    return '$count supplies';
  }

  @override
  String get choreFrequencyHourly => 'Hourly';

  @override
  String get choreFrequencyDaily => 'Daily';

  @override
  String get choreFrequencyWeekly => 'Weekly';

  @override
  String get choreFrequencyMonthly => 'Monthly';

  @override
  String get choreFrequencyYearly => 'Yearly';

  @override
  String get choreFrequencyAsNeeded => 'As needed';

  @override
  String get choreFrequencyOneOff => 'One-off';

  @override
  String choreEveryHours(num count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Every $countString hours',
      one: 'Every hour',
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
      other: 'Every $countString days',
      one: 'Every day',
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
      other: 'Every $countString weeks',
      one: 'Every week',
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
      other: 'Every $countString months',
      one: 'Every month',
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
      other: 'Every $countString years',
      one: 'Every year',
    );
    return '$_temp0';
  }

  @override
  String choreMarkDone(String title) {
    return 'Mark $title as done';
  }

  @override
  String get choreCreationTitle => 'Add chore';

  @override
  String get choreEditTitle => 'Edit chore';

  @override
  String get choreEditSaved => 'Chore updated';

  @override
  String get choreCreationNameHint => 'Chore name';

  @override
  String get choreCreationZoneLabel => 'Zone';

  @override
  String get choreCreationZoneManageHint => 'Long-press a zone to remove it';

  @override
  String get choreCreationRemoveZoneTitle => 'Remove zone?';

  @override
  String choreCreationRemoveZoneBody(String zone) {
    return '$zone will no longer be offered when adding a chore. Chores already in it keep it.';
  }

  @override
  String get choreCreationMoreOptions => 'More options';

  @override
  String get choreCreationAssignLabel => 'Who';

  @override
  String get choreCreationAssignTakeTurns => 'Take turns';

  @override
  String get choreCreationAssignLeastDone => 'Least done';

  @override
  String get choreCreationAssignAlphabetical => 'Alphabetical';

  @override
  String get choreCreationAssignRandom => 'Random';

  @override
  String get choreCreationAssignHintTurns =>
      'Rotates to the next person each time.';

  @override
  String get choreCreationAssignHintAlpha =>
      'Goes in alphabetical order of names.';

  @override
  String get choreCreationAssignHintLeast =>
      'Goes to whoever has done it least.';

  @override
  String get choreCreationAssignHintRandom =>
      'Picks someone at random each time.';

  @override
  String get choreCreationLogWhenDone => 'Log when done, don\'t tick off';

  @override
  String get choreCreationLogWhenDoneHelper =>
      'Records the date without marking it complete. Good for tasks you want a history of.';

  @override
  String get choreCreationRollOver => 'Roll over if missed';

  @override
  String get choreCreationRollOverHelper =>
      'If nobody gets to it, it moves on to its next day instead of waiting.';

  @override
  String get choreCreationNotesHint =>
      'Notes (optional): steps, reminders, anything useful';

  @override
  String get choreCreationChoreAdded => 'Chore added';

  @override
  String get choreCreationJoinFirst => 'Create or join a household first.';

  @override
  String get choreDayMon => 'Mon';

  @override
  String get choreDayTue => 'Tue';

  @override
  String get choreDayWed => 'Wed';

  @override
  String get choreDayThu => 'Thu';

  @override
  String get choreDayFri => 'Fri';

  @override
  String get choreDaySat => 'Sat';

  @override
  String get choreDaySun => 'Sun';

  @override
  String get choreDetailSubtasks => 'Subtasks';

  @override
  String get choreDetailNewSubtask => 'New subtask';

  @override
  String get choreDetailSupplies => 'Supplies';

  @override
  String get choreDetailMarkDone => 'Mark done';

  @override
  String get choreDetailUndoLast => 'Undo the last turn';

  @override
  String get choreDetailDeleteTitleDialog => 'Delete chore';

  @override
  String get choreDetailDeleteBody =>
      'This will permanently delete this chore and its history.';

  @override
  String get choreDetailDeleteSubtask => 'Delete subtask';

  @override
  String get choreDetailSubtaskMarkNotDone => 'Mark subtask as not done';

  @override
  String get choreDetailSubtaskMarkDone => 'Mark subtask as done';

  @override
  String get recipeAppBarTitle => 'Kitchen';

  @override
  String get recipeSearchHint => 'Recipe, tag, ingredient';

  @override
  String get recipeSortLabel => 'Sort recipes';

  @override
  String get recipeSortNewest => 'Newest';

  @override
  String get recipeSortOldest => 'Oldest';

  @override
  String get recipeSortAZ => 'A-Z';

  @override
  String get recipeSortMostCooked => 'Most cooked';

  @override
  String get recipeFavourite => 'Favourite';

  @override
  String recipeCookedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cooked $count times',
      one: 'Cooked once',
    );
    return '$_temp0';
  }

  @override
  String recipeCookedLast(String when) {
    return 'last $when';
  }

  @override
  String recipeCookedDaysAgo(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days ago',
      one: 'yesterday',
      zero: 'today',
    );
    return '$_temp0';
  }

  @override
  String recipeCookedWeeksAgo(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: '$weeks weeks ago',
      one: 'a week ago',
    );
    return '$_temp0';
  }

  @override
  String recipeCookedMonthsAgo(int months) {
    String _temp0 = intl.Intl.pluralLogic(
      months,
      locale: localeName,
      other: '$months months ago',
      one: 'a month ago',
    );
    return '$_temp0';
  }

  @override
  String get recipeAddRecipe => 'Add recipe';

  @override
  String get recipeFailedLoad => 'Your kitchen didn\'t load';

  @override
  String get recipeFailedMore => 'The rest of your recipes didn\'t load';

  @override
  String get recipeBuildKitchen => 'Build your kitchen';

  @override
  String get recipeBuildKitchenDesc =>
      'Import recipes, group cookbooks, plan meals, and turn the week into a shopping list.';

  @override
  String get recipeNoMatchTitle => 'No recipes match';

  @override
  String get recipeNoMatchDesc => 'Try a different search or filter.';

  @override
  String get recipeShowAllRecipes => 'Show all recipes';

  @override
  String recipeCountLabel(num visible, num total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total recipes',
      one: '$total recipe',
    );
    return '$visible of $_temp0';
  }

  @override
  String get recipeFilterAll => 'All';

  @override
  String get recipeFilterShared => 'Shared';

  @override
  String get recipeFilterPrivate => 'Private';

  @override
  String recipeImageSemantics(String title) {
    return 'Image of $title';
  }

  @override
  String recipeMinLabel(num minutes) {
    return '$minutes min';
  }

  @override
  String recipeServesLabel(num servings) {
    return 'Serves $servings';
  }

  @override
  String get recipeAddToList => 'Add to list';

  @override
  String get recipeAddOnlyMissing => 'Add only what\'s missing';

  @override
  String recipeAddMissingAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count missing items added',
      one: '$count missing item added',
      zero: 'Nothing missing — you\'re all set',
    );
    return '$_temp0';
  }

  @override
  String get cookbooksTitle => 'Cookbooks';

  @override
  String get cookbooksEmptyTitle => 'No cookbooks yet';

  @override
  String get cookbooksEmptyDesc =>
      'Group your recipes into cookbooks to find them faster.';

  @override
  String get cookbooksAdd => 'New cookbook';

  @override
  String get cookbooksSheetTitle => 'New cookbook';

  @override
  String get cookbooksFieldName => 'Name';

  @override
  String get cookbooksValidationName => 'Enter a cookbook name';

  @override
  String get cookbooksCouldNotCreate => 'Couldn\'t create cookbook';

  @override
  String get cookbooksCouldNotRename => 'Couldn\'t rename cookbook';

  @override
  String get cookbooksCouldNotDelete => 'Couldn\'t delete cookbook';

  @override
  String get cookbooksDeleteTitle => 'Delete cookbook?';

  @override
  String get cookbooksDeleteBody =>
      'This removes the cookbook. Your recipes stay in your kitchen.';

  @override
  String cookbooksRecipeCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recipes',
      one: '$count recipe',
      zero: 'No recipes',
    );
    return '$_temp0';
  }

  @override
  String get cookbooksNoHouseholdDesc =>
      'Join or create a household to build cookbooks.';

  @override
  String get cookbookDetailEmptyTitle => 'No recipes here yet';

  @override
  String get cookbookDetailEmptyDesc =>
      'Add recipes to this cookbook to see them here.';

  @override
  String get cookbookDetailAddRecipes => 'Add recipes';

  @override
  String get cookbookAddRecipesSheetTitle => 'Add recipes';

  @override
  String get cookbookRemoveRecipe => 'Remove from cookbook';

  @override
  String get cookbookRecipeRemoved => 'Removed from cookbook';

  @override
  String cookbookRecipesAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recipes added',
      one: '$count recipe added',
    );
    return '$_temp0';
  }

  @override
  String recipeRatingLabel(String rating, num count) {
    return '$rating ($count)';
  }

  @override
  String get recipeCreationTitle => 'New recipe';

  @override
  String get recipeCreationStartHeadline => 'Start your recipe';

  @override
  String get recipeCreationMoreDetails => 'More details';

  @override
  String get recipeCreationImportURL => 'Paste a link or recipe';

  @override
  String get recipeCreationImportURLDesc =>
      'Paste a link, a video\'s caption or a recipe someone sent you';

  @override
  String get recipeCreationTypeItIn => 'Type it in';

  @override
  String get recipeCreationTypeItInDesc =>
      'Start with a title and add ingredients later';

  @override
  String get recipeCreationFromPhoto => 'Read a photo';

  @override
  String get recipeCreationFromPhotoDesc =>
      'Take a photo of a recipe card or cookbook page. The text is read on this device, not sent anywhere';

  @override
  String get recipePhotoTitle => 'Photograph the recipe';

  @override
  String get recipePhotoReading => 'Reading the recipe…';

  @override
  String get recipePhotoNothingFound =>
      'Couldn\'t find a recipe in that photo. Try a closer, straighter shot.';

  @override
  String recipePhotoRead(int ingredients, int steps) {
    String _temp0 = intl.Intl.pluralLogic(
      ingredients,
      locale: localeName,
      other: '$ingredients ingredients',
      one: '$ingredients ingredient',
    );
    String _temp1 = intl.Intl.pluralLogic(
      steps,
      locale: localeName,
      other: '$steps steps',
      one: '$steps step',
    );
    return 'Read $_temp0 and $_temp1. Check them before saving.';
  }

  @override
  String get receiptScanTitle => 'Photograph the receipt';

  @override
  String get receiptScanReading => 'Reading the receipt…';

  @override
  String get receiptScanNoTotal =>
      'Couldn\'t find a total on the receipt. Enter the amount yourself.';

  @override
  String get receiptScanCheckTotal =>
      'The receipt lines don\'t add up to its total. Check the amount and notes.';

  @override
  String get receiptRememberPurchases => 'Remember what was bought';

  @override
  String receiptRememberPurchasesDesc(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '$count item',
    );
    return 'Count $_temp0 you usually buy as bought, for restock and suggestions';
  }

  @override
  String receiptTickListItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '$count item',
    );
    return 'Tick off $_temp0 on your lists';
  }

  @override
  String get recipeCreationURLInput => 'Link or recipe text';

  @override
  String get recipeCreationURLHint =>
      'Paste a link, a video\'s caption or a whole recipe';

  @override
  String get recipeCreationFetching => 'Fetching…';

  @override
  String get recipeCreationFetchDetails => 'Fetch details';

  @override
  String get recipeCreationChooseImage => 'Choose an image';

  @override
  String recipeCreationSelectImage(num index) {
    return 'Select image $index';
  }

  @override
  String get recipeCreationTitleInput => 'Recipe title';

  @override
  String get recipeCreationTitleHint => 'Sunday pancakes';

  @override
  String get recipeCreationDiscardTitle => 'Discard recipe?';

  @override
  String get recipeCreationDiscardBody =>
      'You have unsaved content in this recipe.';

  @override
  String get recipeCreationKeepEditing => 'Keep editing';

  @override
  String get recipeCreationDiscard => 'Discard';

  @override
  String recipeListItemNote(String title) {
    return 'From recipe: $title';
  }

  @override
  String recipeCreationImportedCounts(int ingredients, int steps) {
    String _temp0 = intl.Intl.pluralLogic(
      ingredients,
      locale: localeName,
      other: '$ingredients ingredients',
      one: '$ingredients ingredient',
      zero: 'no ingredients',
    );
    String _temp1 = intl.Intl.pluralLogic(
      steps,
      locale: localeName,
      other: '$steps steps',
      one: '$steps step',
      zero: 'no steps',
    );
    return 'Imported $_temp0 and $_temp1';
  }

  @override
  String get recipeImportWhenOnline => 'Import when online';

  @override
  String recipeImportQueued(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count links saved. The recipes import when you\'re online.',
      one: 'Link saved. The recipe imports when you\'re online.',
    );
    return '$_temp0';
  }

  @override
  String recipeImportQueueImported(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Imported $count recipes from saved links.',
      one: 'Imported $count recipe from a saved link.',
    );
    return '$_temp0';
  }

  @override
  String recipeImportQueueSavedAsLinks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages couldn\'t be read, so they\'re saved as links.',
      one: '$count page couldn\'t be read, so it\'s saved as a link.',
    );
    return '$_temp0';
  }

  @override
  String get recipeCreationCouldNotFetch =>
      'Couldn\'t fetch details from that link.';

  @override
  String get recipeImportVideoNoRecipe =>
      'This video has no written recipe. Copy its caption, then paste it here.';

  @override
  String get recipeImportPasteCaption => 'Paste caption';

  @override
  String get recipeImportCopyCaptionFirst =>
      'Nothing to paste yet. Copy the video\'s caption first.';

  @override
  String get recipeImportTextNoRecipe =>
      'Couldn\'t find a recipe in that text.';

  @override
  String get recipeImportTextUnsupported =>
      'This server can\'t read pasted recipes yet. Paste a link, or type the recipe in.';

  @override
  String get recipeImportTextReadOnDevice =>
      'This server can\'t read pasted recipes yet, so the app read it. Check what it found.';

  @override
  String get recipeImportTextReadOffline =>
      'You\'re offline, so the app read it. Check what it found.';

  @override
  String recipeImportQueueVideos(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count videos have no written recipe, so they\'re saved with their links.',
      one: '$count video has no written recipe, so it\'s saved with its link.',
    );
    return '$_temp0';
  }

  @override
  String get recipeCreationCreated => 'Recipe created';

  @override
  String get recipeCreationCouldNotCreate => 'Couldn\'t create recipe.';

  @override
  String get recipeCreationImportedTitle => 'Imported recipe';

  @override
  String recipeCreationFromHost(String host) {
    return 'Recipe from $host';
  }

  @override
  String get recipeCreationNotesInput => 'Notes';

  @override
  String get recipeCreationNotesHint => 'What makes this recipe worth saving';

  @override
  String get recipeCreationPrepLabel => 'Prep (min)';

  @override
  String get recipeCreationCookLabel => 'Cook (min)';

  @override
  String get recipeCreationServingsLabel => 'Servings';

  @override
  String get recipeCreationTagsInput => 'Tags';

  @override
  String get recipeCreationTagsHint => 'quick, vegetarian';

  @override
  String get recipeCreationSaveForHousehold => 'Save for household';

  @override
  String get recipeCreationSaveForHouseholdPrivate =>
      'Keep it private for now. You can share it later.';

  @override
  String get recipeCreationIngredients => 'Ingredients';

  @override
  String get recipeCreationIngredientsHelper => 'Add one ingredient per row.';

  @override
  String get recipeCreationAddIngredient => 'Add ingredient';

  @override
  String get recipeCreationIngredientHint => '2 cups flour';

  @override
  String get recipeCreationSteps => 'Steps';

  @override
  String get recipeCreationStepsHelper =>
      'Keep each step short enough to follow while cooking.';

  @override
  String get recipeCreationAddStep => 'Add step';

  @override
  String get recipeCreationStepHint => 'Mix batter';

  @override
  String get recipeCreationNutritionInput => 'Nutrition';

  @override
  String get recipeCreationNutritionHint => '520 kcal, 24g protein, high fiber';

  @override
  String get recipeCreationCreating => 'Creating…';

  @override
  String get recipeCreationCreateRecipe => 'Create recipe';

  @override
  String get recipeDetailEdit => 'Edit';

  @override
  String get recipeEditTitle => 'Edit recipe';

  @override
  String get recipeEditSaved => 'Recipe saved';

  @override
  String get recipeEditCouldNotSave => 'Couldn\'t save the recipe.';

  @override
  String get recipeEditContentNeedsServerUpdate =>
      'Ingredients and steps can be changed once this server is updated.';

  @override
  String recipeCreationRemoveIngredient(int index) {
    return 'Remove ingredient $index';
  }

  @override
  String recipeCreationRemoveStep(int index) {
    return 'Remove step $index';
  }

  @override
  String get recipeDetailTitle => 'Recipe';

  @override
  String get recipeDetailDeleteTooltip => 'Delete recipe';

  @override
  String get recipeDetailAddToList => 'Add to list';

  @override
  String get recipeDetailCook => 'Cook';

  @override
  String get recipeDetailGone => 'This recipe is gone';

  @override
  String get recipeDetailGoneDesc =>
      'It was deleted, or it isn’t shared with you.';

  @override
  String get pageNotFoundTitle => 'This page doesn’t exist';

  @override
  String get pageNotFoundDesc => 'The link may be old or mistyped.';

  @override
  String get recipeDetailCouldNotLoad => 'This recipe didn\'t load';

  @override
  String get recipeDetailDeleteTitle => 'Delete recipe';

  @override
  String get recipeDetailDeleteBody =>
      'This will permanently delete this recipe. This cannot be undone.';

  @override
  String get recipeDetailSharedLabel => 'Shared';

  @override
  String get recipeDetailPrivateLabel => 'Only you';

  @override
  String recipeDetailBy(String author) {
    return 'By $author';
  }

  @override
  String get recipeDetailTotal => 'Total';

  @override
  String get recipeDetailPrep => 'Prep';

  @override
  String get recipeDetailServings => 'Servings';

  @override
  String get recipeDetailUpdated => 'Updated';

  @override
  String get recipeDetailNutrition => 'Nutrition';

  @override
  String get recipeNutritionPerServing => 'Nutrition per serving';

  @override
  String recipeNutritionPerServingSize(String size) {
    return 'Nutrition per serving ($size)';
  }

  @override
  String recipeNutritionPer(String size) {
    return 'Nutrition per $size';
  }

  @override
  String recipeNutritionProtein(String amount) {
    return '$amount protein';
  }

  @override
  String recipeNutritionCarbs(String amount) {
    return '$amount carbs';
  }

  @override
  String recipeNutritionFat(String amount) {
    return '$amount fat';
  }

  @override
  String recipeNutritionSaturated(String amount) {
    return '$amount saturated fat';
  }

  @override
  String recipeNutritionSugar(String amount) {
    return '$amount sugar';
  }

  @override
  String recipeNutritionFiber(String amount) {
    return '$amount fiber';
  }

  @override
  String recipeNutritionSodium(String amount) {
    return '$amount sodium';
  }

  @override
  String recipeNutritionCholesterol(String amount) {
    return '$amount cholesterol';
  }

  @override
  String get recipeDetailEquipment => 'Equipment';

  @override
  String get recipeDetailIngredients => 'Ingredients';

  @override
  String get recipeDetailSteps => 'Steps';

  @override
  String get recipeDetailWatchVideo => 'Watch video';

  @override
  String get recipeDetailWatchVideoSemantics => 'Watch recipe video';

  @override
  String get recipeDetailViewOriginal => 'View original recipe';

  @override
  String get recipeDetailViewOriginalSemantics =>
      'View original recipe in browser';

  @override
  String get cookModeCouldNotLoad => 'This recipe didn\'t load';

  @override
  String get cookModeClose => 'Close';

  @override
  String get cookModeDecreaseServings => 'Decrease servings';

  @override
  String get cookModeIncreaseServings => 'Increase servings';

  @override
  String get cookModeStartCooking => 'Start cooking';

  @override
  String get cookModeGathered => 'gathered';

  @override
  String get cookModeNotGathered => 'not gathered';

  @override
  String cookModeStepOf(num step, num total) {
    return 'Step $step of $total';
  }

  @override
  String get cookModeExitTooltip => 'Exit cook mode';

  @override
  String get cookModeLeaveTitle => 'Stop cooking?';

  @override
  String get cookModeLeaveBody => 'Your running timers will stop.';

  @override
  String get cookModeLeaveConfirm => 'Stop cooking';

  @override
  String get cookModeKeepCooking => 'Keep cooking';

  @override
  String get cookModeTimerDone => 'Timer done';

  @override
  String get cookModeDoneArrow => 'Next step';

  @override
  String get cookModeFinish => 'Finish';

  @override
  String cookModeStepLabel(num number) {
    return 'Step $number';
  }

  @override
  String cookModeStepDone(num number) {
    return 'Step $number done. Tap to revisit';
  }

  @override
  String cookModeCurrentStep(num number) {
    return 'Current step $number';
  }

  @override
  String cookModeStepJump(num number, String description) {
    return 'Step $number: $description. Tap to jump to this step';
  }

  @override
  String cookModeBackToStep(num step) {
    return 'Back to step $step';
  }

  @override
  String get cookModeShowIngredients => 'Show ingredients';

  @override
  String get cookModeIngredients => 'Ingredients';

  @override
  String get cookModeFinished => 'Finished. Enjoy your meal.';

  @override
  String get cookModeRecordedCooked => 'Recorded as cooked';

  @override
  String get cookModeCouldNotRecord => 'Couldn\'t record that you cooked this.';

  @override
  String get cookModeFinishCooking => 'Finish cooking';

  @override
  String get cookModeAdvanceStep => 'Done, advance to next step';

  @override
  String get expenseAppBarTitle => 'Money';

  @override
  String get expenseScanReceiptTooltip => 'Scan receipt';

  @override
  String get expenseAddExpense => 'Add expense';

  @override
  String get expenseSettleUp => 'Settle up';

  @override
  String get expenseYouAreOwed => 'You are owed';

  @override
  String get expenseYouOwe => 'You owe';

  @override
  String get expenseAllSquare => 'All square';

  @override
  String expenseSuggestedPayments(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count suggested payments',
      one: '$count suggested payment',
    );
    return '$_temp0 to settle up';
  }

  @override
  String expenseOpenBalances(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count open balances',
      one: '$count open balance',
    );
    return '$_temp0 in the household';
  }

  @override
  String get expenseBalanceUncountedTitle => 'Your balance';

  @override
  String get expenseBalanceUncounted =>
      'Your latest changes are counted once they sync';

  @override
  String get expenseNoOneOwes => 'No one needs to pay anyone right now';

  @override
  String get expenseTabTimeline => 'Timeline';

  @override
  String get expenseTabSettlements => 'Settlements';

  @override
  String get expenseToday => 'Today';

  @override
  String get expenseYesterday => 'Yesterday';

  @override
  String get expenseNoExpensesTitle => 'No expenses yet';

  @override
  String get expenseNoExpensesDesc => 'Track shared costs with your household.';

  @override
  String get expenseAddFirstExpense => 'Add first expense';

  @override
  String get expenseLoadError =>
      'Couldn\'t load expenses. Check your connection.';

  @override
  String get expenseLoadMoreError => 'Failed to load more expenses.';

  @override
  String expensePaidBy(String payer) {
    return 'Paid by $payer';
  }

  @override
  String expenseConvertedAmount(String amount) {
    return '≈ $amount';
  }

  @override
  String get expenseDeleteTitle => 'Delete expense';

  @override
  String get expenseDeleteBody =>
      'This will permanently delete this expense and all associated receipts. This cannot be undone.';

  @override
  String get expenseSettlementRecorded =>
      'Settlement recorded — awaiting confirmation';

  @override
  String get expenseSettlementFailed => 'Couldn\'t record settlement.';

  @override
  String get expenseSettlementNeedsYou => 'Needs your confirmation';

  @override
  String get expenseSettlementWaiting => 'Waiting for confirmation';

  @override
  String get expenseSettlementHistory => 'Recent settlements';

  @override
  String expenseSettlementRow(String from, String to) {
    return '$from paid $to';
  }

  @override
  String get expenseSettlementConfirmAction => 'Confirm';

  @override
  String get expenseSettlementDeclineAction => 'Decline';

  @override
  String get expenseSettlementCancelAction => 'Cancel request';

  @override
  String get expenseSettlementStatusConfirmed => 'Confirmed';

  @override
  String get expenseSettlementStatusDeclined => 'Declined';

  @override
  String get expenseSettlementResponseFailed =>
      'Couldn\'t update the settlement.';

  @override
  String get expenseSettlementCancelFailed =>
      'Couldn\'t cancel the settlement.';

  @override
  String get expenseSuggestedPaymentsTitle => 'Suggested payments';

  @override
  String get expenseSuggestedPaymentsDesc =>
      'The fewest payments that settle every balance. Record one once it is paid.';

  @override
  String get expenseAllSettled => 'All settled up';

  @override
  String get expenseNoOneOwesRight => 'No one owes anyone right now.';

  @override
  String get expenseRecordHelper =>
      'Record this settlement after the payment is made.';

  @override
  String get expenseRecordSettlement => 'Record settlement';

  @override
  String get expenseBalances => 'Balances';

  @override
  String expenseBalancesOpen(num count) {
    return '$count open';
  }

  @override
  String get expenseNoBalances =>
      'No balances yet. Add an expense with splits to start the ledger.';

  @override
  String get expenseIsOwed => 'is owed';

  @override
  String get expenseOwes => 'owes';

  @override
  String get expenseSettled => 'settled';

  @override
  String get recurringAppBarTitle => 'Repeating';

  @override
  String get recurringAddRecurring => 'Add repeating expense';

  @override
  String get recurringAddRecurringTooltip => 'Add repeating expense';

  @override
  String get recurringNoRecurringTitle => 'No repeating expenses';

  @override
  String get recurringNoRecurringDesc =>
      'Rent, subscriptions, the internet bill: add each once and it lands on the timeline when it is due.';

  @override
  String get recurringPauseTooltip => 'Pause';

  @override
  String get recurringResumeTooltip => 'Resume';

  @override
  String get recurringDeleteTooltip => 'Delete';

  @override
  String recurringNextDate(String date) {
    return 'Next: $date';
  }

  @override
  String get recurringDeleteTitle => 'Delete repeating expense';

  @override
  String get recurringDeleteBody =>
      'This will stop future expenses from being created.';

  @override
  String get recurringFrequencyDaily => 'Daily';

  @override
  String get recurringFrequencyWeekly => 'Weekly';

  @override
  String get recurringFrequencyBiweekly => 'Every 2 weeks';

  @override
  String get recurringFrequencyMonthly => 'Monthly';

  @override
  String get recurringFrequencyQuarterly => 'Quarterly';

  @override
  String get recurringFrequencyYearly => 'Yearly';

  @override
  String get recurringNoHouseholdDesc =>
      'Join or create a household to manage repeating expenses';

  @override
  String get listAppBarTitle => 'Lists';

  @override
  String get listShoppingTripTooltip => 'Shopping trip';

  @override
  String get listSearchLabel => 'Search lists';

  @override
  String get listSearchHint => 'Name, e.g. groceries';

  @override
  String get listScanTooltip => 'Scan receipt or list';

  @override
  String get listSortLabel => 'Sort';

  @override
  String get listSortNewest => 'Newest';

  @override
  String get listSortOldest => 'Oldest';

  @override
  String get listSortAZ => 'A–Z';

  @override
  String get listSortMostItems => 'Most items';

  @override
  String get listSortGridView => 'Grid view';

  @override
  String get listNewList => 'New list';

  @override
  String get listFilterAll => 'All';

  @override
  String get listFilterShopping => 'Shopping';

  @override
  String get listFilterTodo => 'To-do';

  @override
  String get listFilterCustom => 'Custom';

  @override
  String get listEmptyShopping => 'No shopping lists';

  @override
  String get listEmptyTodo => 'No to-do lists';

  @override
  String get listEmptyCustom => 'No custom lists';

  @override
  String get listEmptyAll => 'No lists yet';

  @override
  String get listEmptyShoppingDesc =>
      'Great for groceries, meal prep, weekend errands.';

  @override
  String get listEmptyTodoDesc => 'Tasks, chores, anything with a checkbox.';

  @override
  String get listEmptyCustomDesc => 'Free-form — your list, your rules.';

  @override
  String get listEmptyAllDesc =>
      'Shopping and to-dos in one place that everyone in the house can add to and tick off.';

  @override
  String get listCreateShopping => 'Create a shopping list';

  @override
  String get listCreateTodo => 'Create a to-do list';

  @override
  String get listCreateCustom => 'Create a custom list';

  @override
  String get listCreateFirst => 'Create your first list';

  @override
  String get listStartShopping => 'Start a shopping list';

  @override
  String get listNewShoppingName => 'Shopping list';

  @override
  String listNoMatch(String query) {
    return 'No lists match \"$query\"';
  }

  @override
  String get listSearchDesc => 'Names and list items are searched.';

  @override
  String get listRenameTitle => 'Rename list';

  @override
  String get listCouldNotRename => 'Couldn\'t rename list.';

  @override
  String get listDeleteTitle => 'Delete list';

  @override
  String get listDeleteBody =>
      'This will permanently delete this list and all its items.';

  @override
  String get listCouldNotDelete => 'Couldn\'t delete list.';

  @override
  String get listQuickAddItemTooltip => 'Quick add item';

  @override
  String listQuickAddItemSemantics(String name) {
    return 'Quick add item to $name';
  }

  @override
  String get listOptionsTooltip => 'List options';

  @override
  String listSharedWith(String name) {
    return 'Shared with $name';
  }

  @override
  String listDetailEditName(String name) {
    return 'Edit list name, $name';
  }

  @override
  String get listDetailAllCheckedOff => 'All done';

  @override
  String get listDetailClearChecked => 'Clear checked';

  @override
  String get listDetailCheckedOff => 'Checked off';

  @override
  String get listDetailGone => 'This list is gone';

  @override
  String get listDetailGoneDesc =>
      'It was deleted, or it isn’t shared with you.';

  @override
  String get listDetailCouldNotLoad => 'This list didn\'t load';

  @override
  String get listDetailCouldNotUpdate => 'Couldn\'t update. Please try again.';

  @override
  String get listDetailCouldNotAddItem =>
      'Couldn\'t add item. Please try again.';

  @override
  String get listDetailCouldNotClear =>
      'Couldn\'t clear items. Please try again.';

  @override
  String get listDetailCouldNotReorder =>
      'Couldn\'t reorder items. Please try again.';

  @override
  String listDetailItemsAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items added to list',
      one: '$count item added to list',
    );
    return '$_temp0';
  }

  @override
  String get listDetailCouldNotStartScan => 'Couldn\'t start scan. Try again.';

  @override
  String get listDetailPriceInput => 'Price';

  @override
  String get listDetailPriceHint => '0.00';

  @override
  String get listDetailCouldNotSetPrice => 'Couldn\'t set price.';

  @override
  String get listDetailClearTitle => 'Clear list';

  @override
  String listDetailClearBody(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'all $count items',
      one: 'the item',
    );
    return 'This will remove $_temp0. You can take it back with the undo arrow until you leave the list.';
  }

  @override
  String get listDetailClearConfirm => 'Clear list';

  @override
  String get listDetailArchiveTitle => 'Archive list';

  @override
  String get listDetailArchiveBody =>
      'This list will be hidden from your household.';

  @override
  String get listDetailFailedArchive => 'Failed to archive list.';

  @override
  String get listDetailDeleteTitle => 'Delete list';

  @override
  String get listDetailDeleteBody =>
      'This will permanently delete this list and all its items. This cannot be undone.';

  @override
  String get listDetailCouldNotDelete => 'Couldn\'t delete list.';

  @override
  String get listDetailExpenseGenerated => 'Expense generated';

  @override
  String listDetailExpenseAlreadyRecorded(String description) {
    return 'Already recorded: $description';
  }

  @override
  String listDetailExpenseGeneratedNewOnly(String amount) {
    return 'Added $amount: the rest is already in an expense';
  }

  @override
  String get listDetailCouldNotLoadCostSummary =>
      'Couldn\'t load cost summary.';

  @override
  String get listDetailCouldNotAddPhoto => 'Couldn\'t add photo.';

  @override
  String get listDetailCouldNotRemovePhoto => 'Couldn\'t remove photo.';

  @override
  String get listDetailListImage => 'List image';

  @override
  String get listDetailCheckAll => 'Check all';

  @override
  String get listDetailCostSummary => 'Cost summary';

  @override
  String get calendarAppBarTitle => 'Calendar';

  @override
  String get calendarViewWeek => 'Week';

  @override
  String get calendarViewMonth => 'Month';

  @override
  String get calendarViewAgenda => 'Agenda';

  @override
  String get calendarWeekView => 'Week view';

  @override
  String get calendarMonthView => 'Month view';

  @override
  String get calendarAgendaView => 'Agenda view';

  @override
  String get calendarPreviousWeek => 'Previous week';

  @override
  String get calendarNextWeek => 'Next week';

  @override
  String get calendarPreviousMonth => 'Previous month';

  @override
  String get calendarNextMonth => 'Next month';

  @override
  String get calendarMonthJanuary => 'January';

  @override
  String get calendarMonthFebruary => 'February';

  @override
  String get calendarMonthMarch => 'March';

  @override
  String get calendarMonthApril => 'April';

  @override
  String get calendarMonthMay => 'May';

  @override
  String get calendarMonthJune => 'June';

  @override
  String get calendarMonthJuly => 'July';

  @override
  String get calendarMonthAugust => 'August';

  @override
  String get calendarMonthSeptember => 'September';

  @override
  String get calendarMonthOctober => 'October';

  @override
  String get calendarMonthNovember => 'November';

  @override
  String get calendarMonthDecember => 'December';

  @override
  String get calendarShortMon => 'Mon';

  @override
  String get calendarShortTue => 'Tue';

  @override
  String get calendarShortWed => 'Wed';

  @override
  String get calendarShortThu => 'Thu';

  @override
  String get calendarShortFri => 'Fri';

  @override
  String get calendarShortSat => 'Sat';

  @override
  String get calendarShortSun => 'Sun';

  @override
  String get calendarToday => 'Today';

  @override
  String calendarDayLabel(num day) {
    return 'Day $day';
  }

  @override
  String calendarDayEvents(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count events',
      one: '$count event',
    );
    return '$_temp0';
  }

  @override
  String get calendarDayMenuHint => 'Opens day options';

  @override
  String get calendarNothingPlanned => 'Nothing planned';

  @override
  String get calendarNothingAhead => 'Nothing ahead';

  @override
  String get calendarNothingAheadDesc =>
      'Upcoming chores, meal plans, and repeating expenses will appear here.';

  @override
  String get calendarAddChore => 'Add chore';

  @override
  String get calendarAddExpense => 'Add expense';

  @override
  String get calendarViewInWeek => 'View in week';

  @override
  String get calendarEventMeal => 'Meal';

  @override
  String get mealPlanSuggested => 'Suggested';

  @override
  String get mealPlanAllRecipes => 'All recipes';

  @override
  String mealSuggestionUsuallyEvery(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'Usually every $weeks weeks',
      one: 'Usually every week',
    );
    return '$_temp0';
  }

  @override
  String mealSuggestionNotHadInWeeks(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'Not had in $weeks weeks',
      one: 'Not had in a week',
    );
    return '$_temp0';
  }

  @override
  String get mealSuggestionNew => 'New, not planned yet';

  @override
  String mealSuggestionFavourite(int count) {
    return 'A favourite, planned $count times';
  }

  @override
  String mealSuggestionFavouriteCooked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'A favourite, cooked $count times',
      one: 'A favourite, cooked once',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanFillDinners => 'Fill empty dinners';

  @override
  String mealPlanHomeCount(int home, int total) {
    return '$home of $total home';
  }

  @override
  String mealPlanHomeAway(num count, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$names away',
    );
    return '$_temp0';
  }

  @override
  String mealPlanHomeNamesPair(String first, String second) {
    return '$first and $second';
  }

  @override
  String mealPlanOnlyHome(String name) {
    return 'Only $name home';
  }

  @override
  String get mealPlanNobodyHome => 'Nobody home';

  @override
  String mealPlanMakeServings(int count) {
    return 'Make it $count';
  }

  @override
  String mealPlanMakeServingsHint(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Plan for the $count people home',
      one: 'Plan for the one person home',
    );
    return '$_temp0';
  }

  @override
  String mealPlanFilledDinners(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Planned $count dinners',
      one: 'Planned 1 dinner',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanNothingToFill => 'No recipe left to suggest this week';

  @override
  String get mealEntryLeftovers => 'Leftovers';

  @override
  String mealEntryLeftoversOf(String title) {
    return 'Leftovers: $title';
  }

  @override
  String get mealEntryEatingOut => 'Eating out';

  @override
  String mealEntryCookedOn(String day) {
    return 'Cooked $day';
  }

  @override
  String get mealPlanChangeMeal => 'Change meal';

  @override
  String get mealPlanAddNote => 'Add a note';

  @override
  String get mealPlanEditNote => 'Edit note';

  @override
  String get mealPlanNoteHint => 'Like “at Mira\'s” or “pizza night”';

  @override
  String get mealPlanEntriesUnsupported =>
      'This server can\'t save leftovers or eating out yet. It stays on this device until the server is updated.';

  @override
  String get calendarPlanMeal => 'Plan a meal';

  @override
  String get calendarEventChore => 'Chore';

  @override
  String get calendarEventRecurring => 'Repeating';

  @override
  String get calendarEventExpense => 'Expense';

  @override
  String get calendarEventListReminder => 'List reminder';

  @override
  String get calendarEventReminder => 'Reminder';

  @override
  String calendarServingsPpl(num servings) {
    String _temp0 = intl.Intl.pluralLogic(
      servings,
      locale: localeName,
      other: '$servings servings',
      one: '$servings serving',
    );
    return '$_temp0';
  }

  @override
  String get calendarNoHouseholdDesc =>
      'Join or create a household to view the calendar';

  @override
  String get calendarCreateHousehold => 'Create household';

  @override
  String calendarWeekHeader(String weekStart, String weekEnd) {
    return '$weekStart – $weekEnd';
  }

  @override
  String calendarMonthHeader(String month, num year) {
    return '$month $year';
  }

  @override
  String get mealPlanAppBarTitle => 'Meal plan';

  @override
  String get mealPlanPreviousWeek => 'Previous week';

  @override
  String get mealPlanNextWeek => 'Next week';

  @override
  String get mealPlanBreakfast => 'Breakfast';

  @override
  String get mealPlanLunch => 'Lunch';

  @override
  String get mealPlanDinner => 'Dinner';

  @override
  String get mealPlanAddMeal => 'Add meal';

  @override
  String get mealPlanRecipeFallback => 'Recipe';

  @override
  String mealPlanServings(num servings) {
    String _temp0 = intl.Intl.pluralLogic(
      servings,
      locale: localeName,
      other: '$servings servings',
      one: '$servings serving',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanCooked => 'Cooked';

  @override
  String get mealPlanMarkCooked => 'Mark as cooked';

  @override
  String get mealPlanUnmarkCooked => 'Mark as not cooked';

  @override
  String mealPlanShoppingListCreated(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Shopping list created with $count items',
      one: 'Shopping list created with $count item',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanCouldNotAdd => 'Couldn\'t add meal.';

  @override
  String get mealPlanCouldNotRemove => 'Couldn\'t remove meal.';

  @override
  String mealPlanRemovedSnackbar(String title) {
    return '$title removed';
  }

  @override
  String get mealPlanCouldNotUpdate => 'Couldn\'t update meal.';

  @override
  String get mealPlanPickRecipe => 'Pick a recipe';

  @override
  String get mealPlanCouldNotLoadRecipes => 'Couldn\'t load recipes';

  @override
  String get mealPlanNoRecipes => 'No recipes yet';

  @override
  String get mealPlanAddRecipesDesc => 'Add recipes to plan meals';

  @override
  String get mealPlanSearchRecipes => 'Search recipes...';

  @override
  String mealPlanNoMatch(String query) {
    return 'No recipes match \"$query\"';
  }

  @override
  String get mealPlanServingsSheet => 'Servings';

  @override
  String get mealPlanFewerServings => 'Fewer servings';

  @override
  String get mealPlanMoreServings => 'More servings';

  @override
  String get accountAppBarTitle => 'You';

  @override
  String get accountFailedLoadProfile =>
      'Failed to load profile. Please try again.';

  @override
  String get accountFailedSaveName => 'Failed to save name';

  @override
  String get accountEditYourName => 'Edit your name';

  @override
  String get accountChangePassword => 'Change password';

  @override
  String get accountFillPasswordFields => 'Fill out all password fields.';

  @override
  String get accountPasswordMinLength =>
      'New password must be at least 10 characters.';

  @override
  String get accountPasswordsMismatch => 'New passwords do not match.';

  @override
  String get accountPasswordChanged => 'Password changed';

  @override
  String get accountCurrentPassword => 'Current password';

  @override
  String get accountNewPassword => 'New password';

  @override
  String get accountConfirmPassword => 'Confirm new password';

  @override
  String get accountChangePasswordButton => 'Change password';

  @override
  String get accountTermsTitle => 'Terms of Service';

  @override
  String get accountTermsBody =>
      'mitlist is provided by tropicalthink under the Terms of Service published at mitlist.me/terms. Households of up to four members use the hosted service for free; larger households need a Premium subscription. Use the service responsibly and respect the privacy of the people you share a household with.';

  @override
  String get accountDeleteAccount => 'Delete account';

  @override
  String get accountDeleteAccountBody =>
      'This permanently removes your account, revokes all sessions, deletes credentials, and anonymizes your shared household history. This cannot be undone.';

  @override
  String get accountLogOut => 'Log out';

  @override
  String get accountDeleteAppStoreWarning =>
      'You subscribe through the App Store. Deleting your account does not cancel it: cancel it in the App Store first, or it keeps renewing.';

  @override
  String get accountDeletePlayWarning =>
      'You subscribe through Google Play. Deleting your account does not cancel it: cancel it in Google Play first, or it keeps renewing.';

  @override
  String get accountDeleteAccountButton => 'Delete account';

  @override
  String get accountPreferencesSection => 'Preferences';

  @override
  String get accountProductEventsTitle => 'Share how you use mitlist';

  @override
  String get accountProductEventsBody =>
      'Sends which setup steps and Home actions you use to mitlist\'s own server, with your account. Never names, lists or anything you write.';

  @override
  String get accountAboutSection => 'About';

  @override
  String get accountExportRow => 'Export';

  @override
  String get accountAdvancedRow => 'Advanced';

  @override
  String get accountHouseholdSection => 'Household';

  @override
  String accountSwitchToHousehold(String name) {
    return 'Switch to $name';
  }

  @override
  String get accountAppearance => 'Appearance';

  @override
  String get accountAppearanceSystem => 'System';

  @override
  String get accountAppearanceLight => 'Light';

  @override
  String get accountAppearanceDark => 'Dark';

  @override
  String get accountTextSize => 'Text size';

  @override
  String get accountTextSizeSmall => 'Small';

  @override
  String get accountTextSizeDefault => 'Default';

  @override
  String get accountTextSizeLarge => 'Large';

  @override
  String get accountTextSizeExtraLarge => 'Extra large';

  @override
  String get accountBoldText => 'Bold text';

  @override
  String get accountBoldTextHint =>
      'Heavier type across the app for easier reading';

  @override
  String get accountChangePasswordRow => 'Change password';

  @override
  String get accountVersion => 'Version';

  @override
  String get accountDisplayRow => 'Display and language';

  @override
  String get accountTermsRow => 'Terms of Service';

  @override
  String get accountOpenDataRow => 'Open data';

  @override
  String get accountSupportRow => 'Support mitlist';

  @override
  String get accountServerRow => 'Server';

  @override
  String get accountOpenDataTitle => 'Open data attribution';

  @override
  String get accountOpenDataBody =>
      'mitlist reads grocery words on your device. It learned them from Wikidata (wikidata.org), which is free for everyone to use (CC0), and from the food list of the US Department of Agriculture (USDA FoodData Central), which is in the public domain.';

  @override
  String get accountGuestTitle => 'You\'re on a guest account';

  @override
  String get accountCreateFullAccount => 'Create full account';

  @override
  String get accountExportEverything => 'All my data (JSON)';

  @override
  String get accountExportUnsupported =>
      'This server doesn\'t offer exporting all your data yet.';

  @override
  String get accountExportCSV => 'Export expenses (CSV)';

  @override
  String get accountShareJSON => 'Share expenses (JSON)';

  @override
  String get accountCopyJSON => 'Copy expenses (JSON)';

  @override
  String get accountExportCalendar => 'Export calendar (.ics)';

  @override
  String get accountJSONCopied => 'Expenses JSON copied to clipboard';

  @override
  String get accountCreateAccountTitle => 'Create your account';

  @override
  String get accountFillAllFields => 'Please fill in all fields.';

  @override
  String get accountYourName => 'Your name';

  @override
  String get accountYourNameHint => 'e.g. Alex Smith';

  @override
  String get accountEmail => 'Email';

  @override
  String get accountEmailHint => 'you@example.com';

  @override
  String get accountPassword => 'Password';

  @override
  String get accountCreatingAccount => 'Creating account…';

  @override
  String get accountCreateAccount => 'Create account';

  @override
  String get accountCreatedWelcome => 'Account created. Welcome.';

  @override
  String get notificationsAppBarTitle => 'Notifications';

  @override
  String get notificationsMarkAllRead => 'Mark all read';

  @override
  String get notificationsFailedLoad =>
      'Couldn\'t load your notifications. Check your connection and try again.';

  @override
  String get notificationsFailedLoadMore =>
      'Couldn\'t load older notifications. Try again in a moment.';

  @override
  String get notificationsFailedMarkAllRead =>
      'Couldn\'t mark them as read. Try again in a moment.';

  @override
  String get notificationsFailedMarkRead => 'Failed to mark as read.';

  @override
  String get notificationsNoHouseholdDesc =>
      'Create or join a household to receive notifications.';

  @override
  String get notificationsNoNotifications => 'No notifications yet';

  @override
  String get notificationsNoNotificationsDesc =>
      'When someone adds a chore, splits a bill, or mentions you, it will show up here.';

  @override
  String notificationsUnreadLabel(String title) {
    return 'Unread, $title';
  }

  @override
  String get notificationsSectionToday => 'Today';

  @override
  String get notificationsSectionYesterday => 'Yesterday';

  @override
  String get notificationsSectionEarlier => 'Earlier';

  @override
  String get notificationsTimeNow => 'now';

  @override
  String notificationsTimeMinutes(int minutes) {
    return '${minutes}m';
  }

  @override
  String notificationsTimeHours(int hours) {
    return '${hours}h';
  }

  @override
  String notificationsTimeDays(int days) {
    return '${days}d';
  }

  @override
  String get notifPrefAppBarTitle => 'Notification preferences';

  @override
  String get notifPrefFailedLoad => 'Failed to load notification preferences.';

  @override
  String get notifPrefFailedSave =>
      'Couldn’t save that preference. Check your connection and try again.';

  @override
  String get notifPrefNoHouseholdDesc =>
      'Join or create a household to configure notification preferences.';

  @override
  String get notifPrefNoPreferences => 'No preferences yet';

  @override
  String get notifPrefNoPreferencesDesc =>
      'Preferences are created when you join a household. If you just joined, they should appear shortly.';

  @override
  String get notifPrefGroupName => 'Notifications';

  @override
  String get notifPrefChoreDueDayOf => 'My chores, on the morning they\'re due';

  @override
  String get notifPrefListItemAdded => 'List item added';

  @override
  String get notifPrefExpenseCreated => 'Money activity';

  @override
  String get notifPrefExpenseCreatedDesc =>
      'Expenses, repeating charges, and settlements';

  @override
  String get notifPrefMealPlanChanged => 'Meal plan changed';

  @override
  String get notifPrefWeeklyDigest => 'Weekly digest';

  @override
  String get notifPrefPinwallReminders => 'Reminders';

  @override
  String get notifPrefPinwallRemindersDesc =>
      'When a pinwall note or a list reminder comes due';

  @override
  String get notifPrefPushNotifications => 'Push notifications';

  @override
  String get notifPrefEmailNotifications => 'Email notifications';

  @override
  String get notifPrefEmailNotificationsDesc =>
      'Receive important reminders by email';

  @override
  String get shoppingTripAppBarTitle => 'Shopping trip';

  @override
  String get shoppingTripChooseStore => 'Choose store';

  @override
  String get shoppingTripNoLists => 'No lists yet';

  @override
  String get shoppingTripNoListsDesc =>
      'Create a shopping list to start a trip';

  @override
  String get shoppingTripAllCaughtUp => 'All caught up';

  @override
  String get shoppingTripAllCaughtUpDesc =>
      'No open items across your lists. Add items to a list to see them here.';

  @override
  String get shoppingTripSortedByAisles => 'Sorted by store aisles';

  @override
  String shoppingTripSortedByStoreAisles(String store) {
    return 'Sorted by $store aisles';
  }

  @override
  String get shoppingTripFinish => 'Finish trip';

  @override
  String shoppingTripBasketBar(num collected, String price) {
    return '/ $collected collected$price';
  }

  @override
  String shoppingTripItemsWorthDone(String amount) {
    return 'Trip done, $amount in the basket';
  }

  @override
  String get shoppingTripAddExpense => 'Add expense';

  @override
  String get shoppingTripFallbackList => 'List';

  @override
  String get scannerAppBarTitle => 'Scanner';

  @override
  String get scannerListHint =>
      'Take a photo of a shopping list, handwritten or printed. It is read on this device.';

  @override
  String get scannerTakePhoto => 'Take a photo';

  @override
  String get scannerChooseFromGallery => 'Choose from gallery';

  @override
  String get smartCaptureBack => 'Back';

  @override
  String get smartCaptureShowEnhanced => 'Show enhanced';

  @override
  String get smartCaptureOriginal => 'Original';

  @override
  String get smartCaptureUseAnyway => 'Use anyway';

  @override
  String get smartCaptureUseScan => 'Use scan';

  @override
  String get smartCaptureRetake => 'Retake';

  @override
  String get smartCaptureReady => 'Ready';

  @override
  String get smartCaptureUsable => 'Usable';

  @override
  String get smartCaptureRetakeSuggested => 'Retake suggested';

  @override
  String get liveSmartCaptureNoCamera => 'No camera available.';

  @override
  String get liveSmartCaptureCouldNotOpen => 'Couldn\'t open the camera.';

  @override
  String get liveSmartCaptureFrameList => 'Frame the list';

  @override
  String get captureHintFindEdges => 'Find the list edges';

  @override
  String get captureHintMoveCloser => 'Move closer';

  @override
  String get captureHintEdgesFound => 'Edges found';

  @override
  String get captureHintLeaveRoom => 'Leave room around the edges';

  @override
  String get guestCheckNotConfigured =>
      'Guest sign-up isn\'t available in this version of the app. Create an account instead.';

  @override
  String get guestCheckBlocked =>
      'The sign-up check couldn\'t load. Check for a blocker and try again.';

  @override
  String get guestCheckFailed =>
      'Guest sign-up couldn\'t be verified. Try again.';

  @override
  String get inviteScanTorchTooltip => 'Turn the light on or off';

  @override
  String get captureHintHoldSteady => 'Hold steady';

  @override
  String get captureHintClearerPhoto => 'Try a clearer photo';

  @override
  String get captureHintMoreLight => 'Find more light';

  @override
  String get captureHintReduceGlare => 'Avoid the glare';

  @override
  String get captureHintReadyToScan => 'Ready to scan';

  @override
  String get captureHintLooksUsable => 'Looks usable';

  @override
  String get liveSmartCaptureCameraUnavailable => 'Camera unavailable';

  @override
  String get liveSmartCaptureGallery => 'Gallery';

  @override
  String get liveSmartCaptureScan => 'Scan';

  @override
  String get liveSmartCaptureCouldNotCapture => 'Couldn\'t capture that photo.';

  @override
  String get scanCheckPick =>
      'Tap what each one says. A line you leave open stays off the list.';

  @override
  String get scanCheckRest => 'Read clearly';

  @override
  String get scanCheckMissing => 'Something missing? Tap it on the photo.';

  @override
  String get scanCheckAddLine => 'Add a line';

  @override
  String get scanCheckAddPhoto => 'Add another photo';

  @override
  String get scanCheckRetake => 'Take a new photo';

  @override
  String get scanCheckHard =>
      'This photo is hard to read. One taken closer, in good light, may read better.';

  @override
  String get scanCheckNothing => 'No list found on this photo.';

  @override
  String scanCheckProgress(int n, int count) {
    return 'Line $n of $count';
  }

  @override
  String scanCheckOpenLines(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count open lines stay off',
      one: '$count open line stays off',
    );
    return '$_temp0';
  }

  @override
  String get scanCheckOnList => 'Already on the list';

  @override
  String scanCheckTopsUp(String item) {
    return 'Goes onto $item on the list';
  }

  @override
  String get scanCheckTwice => 'Stands there twice, added once';

  @override
  String scanCheckWhat(int n) {
    return 'Line $n: what does it say?';
  }

  @override
  String get scanCheckWhatField => 'What it says';

  @override
  String get scanCheckType => 'Type it';

  @override
  String scanCheckPiece(int n) {
    return 'Photo of line $n';
  }

  @override
  String get scanCheckPhoto => 'Photo of the list';

  @override
  String scanCheckPhotoNumber(int n) {
    return 'Photo $n';
  }

  @override
  String scanCheckPutBack(String item) {
    return 'Put $item back';
  }

  @override
  String get liveSmartCaptureRefused =>
      'The camera isn’t allowed. Allow it in the phone’s settings, or pick a photo from the gallery.';

  @override
  String get scanReviewReviewItems => 'Check your list';

  @override
  String get scanReviewNotSure => 'Not sure about these';

  @override
  String scanReviewNotAddedYet(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lines are not on the list yet',
      one: '$count line is not on the list yet',
    );
    return '$_temp0';
  }

  @override
  String get scanReviewLeaveOut => 'Leave out';

  @override
  String get scanReviewIgnored => 'Left out';

  @override
  String get scanReviewNewList => 'New list';

  @override
  String get scanReviewAddToWhichList => 'Add to which list?';

  @override
  String get scanReviewNewListOption => 'New list…';

  @override
  String get scanReviewScannedList => 'Scanned list';

  @override
  String get scanReviewCreateList => 'Create list';

  @override
  String scanReviewRemoveItem(String item) {
    return 'Remove $item';
  }

  @override
  String get scanReviewEditItem => 'Edit item';

  @override
  String get shareTargetAppBarTitle => 'Save to mitlist';

  @override
  String get shareTargetSharedText => 'Shared text';

  @override
  String get shareTargetSharedLinkTitle => 'Shared link';

  @override
  String get shareTargetSharedItemsTitle => 'Shared items';

  @override
  String get shareTargetPasteHint => 'Paste or type the shared text here…';

  @override
  String get shareTargetAddPhotos => 'Add photos';

  @override
  String shareTargetPhotosAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos added',
      one: '$count photo added',
    );
    return '$_temp0';
  }

  @override
  String get shareTargetDestLists => 'Lists';

  @override
  String get shareTargetDestListsDesc => 'Save to a shopping or to-do list';

  @override
  String get shareTargetDestPinwall => 'Pinwall';

  @override
  String get shareTargetDestPinwallDesc =>
      'Post a note (and optional photos) to your household';

  @override
  String get shareTargetDestRecipes => 'Recipes';

  @override
  String get shareTargetDestRecipesDesc => 'Add to saved recipes';

  @override
  String get shareTargetSelectHousehold => 'Select household';

  @override
  String get shareTargetSaved => 'Saved';

  @override
  String get shareTargetFailedSave => 'Failed to save. Please try again.';

  @override
  String get shareTargetValidationText => 'Paste or type something to save.';

  @override
  String get shareTargetValidationNote => 'Add a note or at least one photo.';

  @override
  String get shareTargetValidationHousehold =>
      'Create or join a household first.';

  @override
  String get expenseCreationTitle => 'Add expense';

  @override
  String get expenseCreationAmountHint => '0.00';

  @override
  String expenseCreationRateHint(String currency, String groupCurrency) {
    return 'Rate: 1 $currency = ? $groupCurrency';
  }

  @override
  String get expenseCreationWhatsItFor => 'What\'s this for?';

  @override
  String get expenseCreationCategoryLabel => 'Category';

  @override
  String get expenseCreationDatePrefix => 'Date';

  @override
  String get expenseCategoryGroceries => 'Groceries';

  @override
  String get expenseCategoryDining => 'Dining';

  @override
  String get expenseCategoryTransport => 'Transport';

  @override
  String get expenseCategoryUtilities => 'Utilities';

  @override
  String get expenseCategoryHousehold => 'Household';

  @override
  String get expenseCategoryEntertainment => 'Entertainment';

  @override
  String get expenseCategoryHealth => 'Health';

  @override
  String get expenseCategoryOther => 'Other';

  @override
  String get expenseCreationNotesHint => 'Notes (optional)';

  @override
  String expenseCreationStartsOn(String date) {
    return 'Starts $date';
  }

  @override
  String get expenseCreationRepeatNever => 'Doesn\'t repeat';

  @override
  String get expenseCreationRepeatNeverOption => 'Never';

  @override
  String get expenseCreationRepeatDaily => 'Repeats daily';

  @override
  String get expenseCreationRepeatWeekly => 'Repeats weekly';

  @override
  String get expenseCreationRepeatBiweekly => 'Repeats every 2 weeks';

  @override
  String get expenseCreationRepeatMonthly => 'Repeats monthly';

  @override
  String get expenseCreationRepeatQuarterly => 'Repeats quarterly';

  @override
  String get expenseCreationRepeatYearly => 'Repeats yearly';

  @override
  String expenseCreationRepeatCurrencyHint(String currency) {
    return 'Repeating expenses are recorded in $currency.';
  }

  @override
  String get expenseCreationRecurringTitle => 'New repeating expense';

  @override
  String get expenseCreationRecurringEditTitle => 'Edit repeating expense';

  @override
  String get expenseCreationRecurringAdded => 'Repeating expense added';

  @override
  String get expenseCreationRecurringSaved => 'Repeating expense updated';

  @override
  String get recurringEditTooltip => 'Edit';

  @override
  String get expenseCreationSplitMode => 'Split mode';

  @override
  String expenseCreationSplitTotal(String amount) {
    return 'Total $amount';
  }

  @override
  String get expenseCreationSplitEqual => 'Equal';

  @override
  String get expenseCreationSplitExact => 'Exact';

  @override
  String get expenseCreationSplitShares => 'Shares';

  @override
  String get expenseCreationSplitPercent => 'Percent';

  @override
  String get expenseCreationSplitHintExact =>
      'Enter the exact amount each person owes.';

  @override
  String get expenseCreationSplitHintPercent =>
      'Enter each person\'s share; must total 100%.';

  @override
  String get expenseCreationSplitHintShares =>
      'Split by shares, e.g. 2 shares pays double.';

  @override
  String get expenseCreationSplitHintEqual =>
      'Split the total evenly among selected members.';

  @override
  String get expenseCreationSplitSharesLabel => 'Shares';

  @override
  String get expenseCreationSplitValuesAmount => 'Amount';

  @override
  String get expenseCreationSplitValuesPercent => '%';

  @override
  String get expenseCreationPaidBy => 'Paid by';

  @override
  String get expenseCreationSplitWith => 'Split with';

  @override
  String get expenseCreationSelectSplitter =>
      'Select at least one person to split with.';

  @override
  String get expenseCreationEnterAmount =>
      'Enter an amount above to preview each share.';

  @override
  String get expenseCreationValidationAmount =>
      'Enter a valid amount greater than zero.';

  @override
  String expenseCreationAmountAmbiguous(String whole) {
    return 'Did you mean $whole? Leave out the thousands separator.';
  }

  @override
  String get expenseCreationValidationRate =>
      'Enter a conversion rate greater than zero.';

  @override
  String get expenseCreationRateAutoFilled =>
      'Rate auto-filled — you can edit it.';

  @override
  String get expenseCreationExpenseAdded => 'Expense added';

  @override
  String expenseCreationSummaryPaidBySplit(String payer, String how) {
    return 'Paid by $payer · split $how';
  }

  @override
  String get expenseCreationSummaryYou => 'you';

  @override
  String get expenseCreationSplitHowEqual => 'equally';

  @override
  String get expenseCreationSplitHowExact => 'by exact amounts';

  @override
  String get expenseCreationSplitHowShares => 'by shares';

  @override
  String get expenseCreationSplitHowPercent => 'by percentages';

  @override
  String get expenseCreationEditSplitSemantic =>
      'Edit who paid and how it\'s split';

  @override
  String get pinwallBoardLabel => 'Pinwall';

  @override
  String get pinwallDragHint => 'Drag notes to move  ·  Pinch to zoom';

  @override
  String get pinwallAddNote => 'Add a note';

  @override
  String pinwallPresenceHere(String names) {
    return '$names here now';
  }

  @override
  String get pinwallCloseBoard => 'Close board';

  @override
  String get pinwallEmptyBoard =>
      'Nothing pinned yet.\nAdd a note for the house: the WiFi code, a reminder, a thank-you.';

  @override
  String pinwallNoteSemantics(String user, String content) {
    return '$user · $content';
  }

  @override
  String pinwallReminderLabel(String text) {
    return 'Reminder · $text';
  }

  @override
  String pinwallRemindedLabel(String text) {
    return 'Reminded · $text';
  }

  @override
  String get pinwallChooseReminderDate => 'Choose reminder date';

  @override
  String get pinwallChooseReminderTime => 'Choose reminder time';

  @override
  String get pinwallLinkTo => 'Link to…';

  @override
  String get pinwallRemoveLink => 'Remove link';

  @override
  String get pinwallOpenBoard => 'Open pinwall board';

  @override
  String get pinwallLinkToChore => 'Link to a chore, list…';

  @override
  String get pinwallPickFutureTime => 'Pick a time in the future.';

  @override
  String get pinwallAllNotes => 'All notes';

  @override
  String get pinwallPostHint => 'Post a note to the household…';

  @override
  String get pinwallAddReminder => 'Add reminder';

  @override
  String pinwallReminderSet(String label) {
    return 'Reminder set for $label. Tap to change.';
  }

  @override
  String get pinwallClearReminder => 'Clear reminder';

  @override
  String get pinwallAttachPhoto => 'Attach photo';

  @override
  String get pinwallPinIt => 'Pin it';

  @override
  String get pinwallCouldNotLoadImage => 'Couldn\'t load image.';

  @override
  String get pinwallRemoveFromPost => 'Remove from post';

  @override
  String get pinwallCouldNotRemovePhoto => 'Couldn\'t remove photo.';

  @override
  String get pinwallLinkedList => 'Linked list';

  @override
  String get pinwallLinkedChore => 'Linked chore';

  @override
  String get pinwallLinkedExpense => 'Linked expense';

  @override
  String get pinwallEditNote => 'Edit note';

  @override
  String get pinwallNoteColor => 'Color';

  @override
  String get pinwallNoteSize => 'Size';

  @override
  String get pinwallNoteSizeSmall => 'Small';

  @override
  String get pinwallNoteSizeMedium => 'Medium';

  @override
  String get pinwallNoteSizeLarge => 'Large';

  @override
  String get pinwallColorYellow => 'Yellow';

  @override
  String get pinwallColorPeach => 'Peach';

  @override
  String get pinwallColorMint => 'Mint';

  @override
  String get pinwallColorSky => 'Sky';

  @override
  String get pinwallColorBlush => 'Blush';

  @override
  String get pinwallColorLavender => 'Lavender';

  @override
  String get pinwallCouldNotSaveNote => 'Couldn\'t save the note.';

  @override
  String get sheetFailedChangesOpUpdatePinwallPost => 'Edit pinwall post';

  @override
  String get pinwallPhotoNote => 'Photo note';

  @override
  String get pinwallAddPhotoMenu => 'Add photo';

  @override
  String get tonightBreakfast => 'Today · Breakfast';

  @override
  String get tonightLunch => 'Today · Lunch';

  @override
  String get accountLanguage => 'Language';

  @override
  String get accountLanguageSystem => 'System';

  @override
  String get navHome => 'Home';

  @override
  String get navChores => 'Chores';

  @override
  String get navMoney => 'Money';

  @override
  String get navLists => 'Lists';

  @override
  String get navKitchen => 'Kitchen';

  @override
  String get offlineBannerTitle => 'Sync status';

  @override
  String get offlineBannerStatusOffline => 'Offline';

  @override
  String get offlineBannerStatusPending => 'Pending sync';

  @override
  String get offlineBannerStatusFailed => 'Failed';

  @override
  String get offlineBannerRetryHint =>
      'Changes will be retried automatically when connectivity is restored.';

  @override
  String get offlineBannerOfflineHint =>
      'You can keep making changes offline. Everything will sync when you reconnect.';

  @override
  String get offlineBannerBarOffline =>
      'Offline — changes will sync when you reconnect';

  @override
  String offlineBannerSyncingCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Syncing $count changes…',
      one: 'Syncing $count change…',
    );
    return '$_temp0';
  }

  @override
  String get initialSyncFailed => 'Couldn\'t refresh — tap to retry';

  @override
  String syncLastUpdated(String when) {
    return 'Last updated: $when';
  }

  @override
  String initialSyncSavedCopy(String when) {
    return 'Saved copy · last updated: $when';
  }

  @override
  String offlineBannerFailedCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Couldn\'t sync $count changes',
      one: 'Couldn\'t sync $count change',
    );
    return '$_temp0';
  }

  @override
  String get offlineBannerFailedOne => 'Couldn\'t sync a change';

  @override
  String offlineBannerConflictCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count things were changed twice. Choose what stays.',
      one: '$count thing was changed twice. Choose what stays.',
    );
    return '$_temp0';
  }

  @override
  String get offlineBannerConflictOne =>
      'Changed in two places. Choose what stays.';

  @override
  String get offlineBannerRetry => 'Retry';

  @override
  String get composerScanList => 'Scan list';

  @override
  String get composerAddItem => 'Add item';

  @override
  String get listItemViewPhoto => 'View photo';

  @override
  String get listItemAddPhoto => 'Add photo';

  @override
  String get listItemRemovePhoto => 'Remove photo';

  @override
  String get listItemQuantityAmount => 'Amount';

  @override
  String get listItemNoteLabel => 'Note';

  @override
  String listDetailProgress(int done, int total) {
    return '$done of $total done';
  }

  @override
  String listOpenCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count left',
      one: '$count left',
      zero: 'All done',
    );
    return '$_temp0';
  }

  @override
  String get listSortListView => 'List view';

  @override
  String listItemAddedBy(String name) {
    return '$name added this';
  }

  @override
  String listItemMarkUnchecked(String name) {
    return 'Mark $name as unchecked';
  }

  @override
  String listItemMarkChecked(String name) {
    return 'Mark $name as checked';
  }

  @override
  String listItemViewPhotoFor(String name) {
    return 'View photo for $name';
  }

  @override
  String listItemRetryPhotoFor(String name) {
    return 'Photo for $name not sent. Try again';
  }

  @override
  String get listItemFailedSave => 'Failed to save — tap the sync bar to retry';

  @override
  String get listItemUnit => 'Unit';

  @override
  String get listItemMoveUp => 'Move up';

  @override
  String get listItemMoveDown => 'Move down';

  @override
  String get pinwallMoveLeft => 'Move left';

  @override
  String get pinwallMoveRight => 'Move right';

  @override
  String listEditDetailsFor(String name) {
    return 'Details for $name';
  }

  @override
  String get listEditUnitAdd => 'Add a unit';

  @override
  String listEditUnitValue(String unit) {
    return 'Unit: $unit';
  }

  @override
  String get listEditPriceAdd => 'Add a price';

  @override
  String listEditPriceValue(String price) {
    return 'Price: $price';
  }

  @override
  String get listEditNoteAdd => 'Add a note';

  @override
  String listEditNoteValue(String note) {
    return 'Note: $note';
  }

  @override
  String get listEditClearUnit => 'Clear unit';

  @override
  String get listEditClearPrice => 'Clear price';

  @override
  String get listEditBack => 'Back to details';

  @override
  String listEditDeleteItem(String name) {
    return 'Delete $name';
  }

  @override
  String get listEditUnitPieces => 'pcs';

  @override
  String get listEditUnitPack => 'pack';

  @override
  String get listEditUnitCan => 'can';

  @override
  String get listEditUnitBottle => 'bottle';

  @override
  String get listItemOneLess => 'One less';

  @override
  String get listItemOneMore => 'One more';

  @override
  String get scanReadingList => 'Reading your list…';

  @override
  String get scanCouldNotProcess =>
      'Couldn\'t process the image. Please try again.';

  @override
  String get scanSnapYourList => 'Snap your list';

  @override
  String get scanTakePhoto => 'Take a photo';

  @override
  String get scanChooseFromGallery => 'Choose from gallery';

  @override
  String get appDialogClose => 'Close';

  @override
  String get shellNotifications => 'Notifications';

  @override
  String get shellAccount => 'Account';

  @override
  String get currencyDropdownLabel => 'Currency';

  @override
  String get passwordStrengthWeak => 'Weak';

  @override
  String get passwordStrengthFair => 'Fair';

  @override
  String get passwordStrengthGood => 'Good';

  @override
  String get passwordStrengthStrong => 'Strong';

  @override
  String get checkToggleChecked => 'Checked';

  @override
  String get checkToggleNotChecked => 'Not checked';

  @override
  String get calendarTomorrow => 'Tomorrow';

  @override
  String get authLoginEmail => 'Email';

  @override
  String get authLoginYouExample => 'you@example.com';

  @override
  String get authLoginPassword => 'Password';

  @override
  String get authLoginForgotPassword => 'Forgot password?';

  @override
  String get authLoginFillAllFields => 'Fill out all fields.';

  @override
  String get authLoginEmailRequired => 'Email is required.';

  @override
  String get authLoginPasswordRequired => 'Password is required.';

  @override
  String get authLoginRememberMe => 'Remember me';

  @override
  String get authLoginGoogle => 'Continue with Google';

  @override
  String get authLoginApple => 'Continue with Apple';

  @override
  String get authLoginNoMethods =>
      'This server has no sign-in method turned on. Whoever runs it needs to enable email sign-in or connect Google or Apple.';

  @override
  String get authLoginWithEmailButton => 'Sign in with email';

  @override
  String get authSignupWithEmailButton => 'Sign up with email';

  @override
  String get authSignupGuestPrompt => 'Just looking?';

  @override
  String get authVerifyTitle => 'Verify your email';

  @override
  String authVerifyBody(String email) {
    return 'Enter the code we emailed to $email.';
  }

  @override
  String get authVerifyCodeLabel => 'Verification code';

  @override
  String get authVerifyCodeHint => '8-character code from the email';

  @override
  String get authVerifyButton => 'Verify';

  @override
  String get authVerifyResend => 'Send a new code';

  @override
  String get authVerifySent =>
      'A new code is on its way. Check your inbox and spam folder.';

  @override
  String get authVerifyInvalid => 'That code is invalid or expired.';

  @override
  String get authVerifyCodeRequired => 'Enter the code from your email.';

  @override
  String get authLoginUnverified =>
      'Your email isn’t verified yet. Verify it to sign in.';

  @override
  String get accountVerifyPendingTitle => 'Finish setting up your account';

  @override
  String accountVerifyPendingBody(String email) {
    return 'We emailed a code to $email. Enter it to finish creating your account.';
  }

  @override
  String get accountVerifyEnterCode => 'Enter code';

  @override
  String get accountVerifyUseDifferentAddress => 'Use a different address';

  @override
  String get accountVerifyLater =>
      'You can enter the code any time from your account page.';

  @override
  String get accountUpgradeWithEmail => 'Use email and password';

  @override
  String get oauthBackToAccount => 'Back to account';

  @override
  String authLoginOAuthUnsupported(String provider) {
    return '$provider sign-in is only available on web, Android, and iOS right now.';
  }

  @override
  String get authLoginResetPasswordTitle => 'Reset password';

  @override
  String get authLoginSendResetCode => 'Send reset code';

  @override
  String get authLoginResetCodeLabel => 'Reset code';

  @override
  String get authLoginResetCodeHint => 'Paste the code from your email';

  @override
  String get authLoginResetPasswordButton => 'Reset password';

  @override
  String get authServerLink => 'Choose your server';

  @override
  String get authServerSheetTitle => 'Choose your server';

  @override
  String get authServerSheetBody =>
      'Enter the address you open mitlist at, or scan the code from its web app (mitlist on your phone). Leave it empty for the default server.';

  @override
  String get authServerUrlLabel => 'Server address';

  @override
  String get authServerUrlHint => 'mitlist.example.com';

  @override
  String get authServerUrlInvalid =>
      'Enter the address you open mitlist at, for example mitlist.example.com. The phone app needs https.';

  @override
  String get authServerUnreachable =>
      'No mitlist server answered at this address.';

  @override
  String get authServerSave => 'Use this server';

  @override
  String get authServerReset => 'Back to default server';

  @override
  String get authServerNoDefault =>
      'This build has no default server. Enter your server\'s address to continue.';

  @override
  String get authLoginResetCodeSent =>
      'If that email exists, a reset code has been sent.';

  @override
  String get authEmailDown =>
      'We can\'t send email right now. Please try again later.';

  @override
  String get authEmailDownOthers =>
      'We can\'t send email right now. Use one of the other ways, or try again later.';

  @override
  String get authEmailDelayed =>
      'Email isn\'t going out right now. Your code will come as soon as it does.';

  @override
  String get authLoginResetUnavailable =>
      'This server can\'t send email, so passwords can\'t be reset here. Ask whoever runs it for help.';

  @override
  String get authSignupEmailTaken =>
      'An account with this email already exists. Sign in instead.';

  @override
  String get authLoginResetFillAllFields =>
      'Fill out the reset code and both password fields.';

  @override
  String get authLoginResetSuccess => 'Password updated. You\'re signed in.';

  @override
  String get authLinkOpenInApp => 'Open in the mitlist app';

  @override
  String get authLinkContinueInBrowser => 'Continue in the browser';

  @override
  String get authLinkBackToLogin => 'Back to sign in';

  @override
  String get authVerifyLinkBody =>
      'You\'re one tap away. Verify in the app you installed, or right here in the browser.';

  @override
  String get authVerifyLinkMissing =>
      'This link is missing its code. Enter the code from your email instead.';

  @override
  String get authVerifyLinkVerifying => 'Verifying your email…';

  @override
  String get authVerifyLinkSuccess => 'Email verified. You\'re in.';

  @override
  String get authResetTitle => 'Choose a new password';

  @override
  String get authResetBody =>
      'Pick a new password for your account. You\'ll be signed in the moment it\'s saved.';

  @override
  String get authResetSubmit => 'Save password and sign in';

  @override
  String get authResetInvalidCode =>
      'That reset code is invalid or expired. Request a new one from the sign-in screen.';

  @override
  String get authSignupEmail => 'Email';

  @override
  String get authSignupEmailHint => 'you@example.com';

  @override
  String get authSignupPassword => 'Password';

  @override
  String get authSignupCreateAccount => 'Create account';

  @override
  String get authSignupHaveAccount => 'Have an account?';

  @override
  String get authSignupClosedTitle => 'This server isn\'t taking new accounts';

  @override
  String get authSignupClosedBody =>
      'Sign in if you already have an account, or ask whoever runs this server.';

  @override
  String get authSignupInviteTitle => 'New accounts here need an invite';

  @override
  String get authSignupInviteBody =>
      'Open the invite link someone in your household sent you, then sign up from there.';

  @override
  String get authSignupSignInLink => 'Sign in';

  @override
  String get authSignupFillAllFields => 'Fill out all fields.';

  @override
  String get authSignupPasswordMinLength =>
      'Password must be at least 10 characters.';

  @override
  String get authPasswordTooLong =>
      'Password is too long. Use at most 72 characters, fewer with accents or emoji.';

  @override
  String get authEmailInvalid => 'Enter a valid email address.';

  @override
  String get authSignupNameRequired => 'Name is required.';

  @override
  String get authSignupEmailRequired => 'Email is required.';

  @override
  String get authSignupPasswordRequired => 'Password is required.';

  @override
  String get passwordRequirementLength => 'At least 10 characters';

  @override
  String get authSignupNameHint => 'Your name';

  @override
  String get authSignupTermsPrefix =>
      'By creating an account, you agree to our ';

  @override
  String get authSignupAnd => ' and ';

  @override
  String get authSignupPeriod => '.';

  @override
  String get authSignupPrivacyPolicy => 'Privacy Policy';

  @override
  String get authSignupTermsP1 =>
      'Use mitlist responsibly. Shared household content is visible to the members of that household.';

  @override
  String get authSignupTermsP2 =>
      'Do not upload unlawful content, impersonate others, or abuse the service. Accounts and shared data may be removed for misuse.';

  @override
  String get authSignupTermsP3 =>
      'Households of up to four members use the hosted service for free. Larger households need a Premium subscription, which you can cancel at any time. Keep your own export of anything critical.';

  @override
  String get legalReadFullText => 'Read the full text';

  @override
  String get authSignupPrivacyP1 =>
      'mitlist stores the account details and household content needed to operate the app.';

  @override
  String get authSignupPrivacyP2 =>
      'Shared data such as lists, chores, expenses, and recipes is visible to other members of the same household.';

  @override
  String get authSignupPrivacyP3 =>
      'Only provide information you are comfortable keeping in a shared household workspace.';

  @override
  String get authJoinInvitedTo => 'You\'ve been invited to join';

  @override
  String authJoinMemberCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count members',
      one: '$count member',
    );
    return '$_temp0';
  }

  @override
  String get authJoinAccept => 'Accept invite';

  @override
  String get authJoinDecline => 'Decline';

  @override
  String get authJoinCheckingInvite => 'Checking your invite…';

  @override
  String get authJoinExpired => 'This invite has expired. Ask for a fresh one.';

  @override
  String get authJoinTitle => 'Join household';

  @override
  String get authJoinSignInToJoin => 'Sign in to join';

  @override
  String get authJoinCreateToJoin => 'Create account to join';

  @override
  String get authJoinCouldNotLoad => 'Couldn\'t load invite details.';

  @override
  String get authJoinJoining => 'Joining…';

  @override
  String get authJoinYoureIn => 'You\'re in.';

  @override
  String authJoinInviteCodeSemantic(String code) {
    return 'Invite code: $code';
  }

  @override
  String authJoinErrorWithHint(String error) {
    return '$error\n\nYou can also enter a code from the household switcher.';
  }

  @override
  String get authOnboardingHaveCode => 'Have an invite code?';

  @override
  String get authOnboardingNameTitle => 'Name your household';

  @override
  String get authOnboardingNameBody => 'You can change it later.';

  @override
  String get authOnboardingPinIt => 'Create household';

  @override
  String get authOnboardingInviteTitle => 'Bring in your flatmates';

  @override
  String get authOnboardingInviteBody =>
      'Share this code. Anyone who enters it joins your household.';

  @override
  String get authOnboardingGoToBoard => 'Continue';

  @override
  String get authOnboardingResolving => 'Opening your household…';

  @override
  String get hubStatsChores => 'Chores';

  @override
  String get hubStatsDue => 'due';

  @override
  String get hubStatsBalance => 'Balance';

  @override
  String get hubStatsLists => 'Lists';

  @override
  String get hubStatsReminders => 'Reminders';

  @override
  String get hubStatsPinwallReminder => 'pinwall reminder';

  @override
  String get hubStatsPinwallReminders => 'pinwall reminders';

  @override
  String get hubQuickAddTitle => 'Quick add';

  @override
  String get hubQuickAddChore => 'Add chore';

  @override
  String get hubQuickAddExpense => 'Add expense';

  @override
  String get hubQuickAddNote => 'Pin a note';

  @override
  String get hubQuickAddList => 'New list';

  @override
  String get hubActivityTitle => 'Activity';

  @override
  String get hubActivityEmpty =>
      'Nothing happening yet.\nActivity from your household will appear here.';

  @override
  String get hubActivityError =>
      'Couldn\'t load activity. Pull down to try again.';

  @override
  String get storePickerTitle => 'Choose store';

  @override
  String get storePickerNoStore => 'No store';

  @override
  String get storePickerNoStoreDesc =>
      'Sort by category instead of a store layout';

  @override
  String get storePickerLoadError => 'Couldn’t load stores.';

  @override
  String get smartCaptureLaunchTitle => 'Check photo';

  @override
  String get hubQuickAddToList => 'Add to a list';

  @override
  String get hubQuickAddShoppingTrip => 'Start shopping trip';

  @override
  String get appBottomSheetDiscardTitle => 'Discard changes?';

  @override
  String get appBottomSheetDiscardBody => 'You have unsaved changes.';

  @override
  String get appBottomSheetKeepEditing => 'Keep editing';

  @override
  String get sheetExpenseDetailTitle => 'Expense details';

  @override
  String get sheetExpenseDetailSplits => 'Splits';

  @override
  String get sheetSettlementTitle => 'Record settlement';

  @override
  String get sheetGroupSettingsTitle => 'Household settings';

  @override
  String get sheetGroupSettingsName => 'Household name';

  @override
  String get sheetGroupSettingsSaved => 'Settings saved';

  @override
  String get sheetGroupSettingsCurrencyLocked =>
      'The currency can\'t change once the household has recorded an expense, a payment or a repeating expense.';

  @override
  String get sheetGroupSettingsTimeZone => 'Time zone';

  @override
  String get sheetGroupSettingsTimeZoneDesc =>
      'Chores fall due, and repeating expenses land, on this time zone\'s days.';

  @override
  String sheetGroupSettingsUseDeviceTimeZone(String zone) {
    return 'Use this phone\'s time zone ($zone)';
  }

  @override
  String get notificationRecurringExpensePausedTitle =>
      'Repeating expense paused';

  @override
  String notificationRecurringExpensePausedMemberLeft(String expense) {
    return '$expense was paused: the person who pays it has left the household. Choose who pays now to resume it.';
  }

  @override
  String notificationRecurringExpensePausedCurrency(String expense) {
    return '$expense was paused: it is not in the household\'s currency. Change it to the household\'s currency to resume it.';
  }

  @override
  String get sheetGroupSettingsLeave => 'Leave household';

  @override
  String get sheetGroupSettingsLeaveConfirm =>
      'What you added stays here for the others. Money that is still open stays open: you find it under You.';

  @override
  String get sheetGroupSettingsLeaveAction => 'Leave';

  @override
  String sheetGroupSettingsLeftHousehold(String name) {
    return 'You left $name';
  }

  @override
  String householdGoneNotice(String name) {
    return 'You\'re no longer in $name';
  }

  @override
  String get sheetGroupSettingsDelete => 'Delete household';

  @override
  String get sheetGroupSettingsDeleteConfirm =>
      'This will permanently delete this household and all associated data. This cannot be undone.';

  @override
  String get sheetRecipeAddToListTitle => 'Add to list';

  @override
  String sheetRecipeAddToListAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items added',
      one: '$count item added',
    );
    return '$_temp0';
  }

  @override
  String get sheetJoinTitle => 'Join household';

  @override
  String get sheetJoinCodeLabel => 'Invite code';

  @override
  String get sheetJoinJoin => 'Join';

  @override
  String get joinPasteButton => 'Paste';

  @override
  String get joinScanButton => 'Scan';

  @override
  String get joinScanTitle => 'Scan invite code';

  @override
  String get joinScanHint =>
      'Point your camera at the household\'s invite QR code';

  @override
  String get joinScanCameraError =>
      'Couldn\'t open the camera. Check camera permissions and try again.';

  @override
  String get joinPasteFilled => 'Invite code pasted';

  @override
  String get joinPasteNoCode =>
      'No invite code or link found on your clipboard';

  @override
  String get sheetCreateHouseholdTitle => 'Create household';

  @override
  String get sheetCreateHouseholdName => 'Household name';

  @override
  String get sheetCreateHouseholdNameHint => 'e.g. Flat 4B';

  @override
  String get sheetInviteTitle => 'Invite to household';

  @override
  String get sheetInviteCopy => 'Copy link';

  @override
  String get sheetInviteCopied => 'Invite link copied';

  @override
  String get sheetInviteShare => 'Share link';

  @override
  String get sheetCreateListTitle => 'New list';

  @override
  String get sheetCreateListName => 'List name';

  @override
  String get sheetCreateListNameHint => 'e.g. Weekly groceries';

  @override
  String get sheetCreateListType => 'Type';

  @override
  String get sheetCreateListTypeShopping => 'Shopping';

  @override
  String get sheetCreateListTypeTodo => 'To-do';

  @override
  String get sheetCreateListTypeCustom => 'Custom';

  @override
  String get sheetCostSummaryTitle => 'Cost summary';

  @override
  String get sheetCostSummaryTotal => 'Total';

  @override
  String get sheetConflictTitle => 'Which one stays?';

  @override
  String get sheetConflictKeep => 'Keep';

  @override
  String get sheetConflictNone => 'Nothing to sort out.';

  @override
  String get sheetConflictItemChanged => 'An item changed';

  @override
  String get sheetConflictExpenseChanged => 'An expense changed';

  @override
  String sheetConflictField(String label, String value) {
    return '$label: $value';
  }

  @override
  String get sheetConflictNothingShown => 'No visible changes';

  @override
  String get sheetConflictBought => 'Bought';

  @override
  String get sheetConflictNotBought => 'Not bought';

  @override
  String get sheetConflictDescription =>
      'This was changed somewhere else while you were editing it.';

  @override
  String get sheetConflictLocal => 'Yours';

  @override
  String get sheetConflictServer => 'The other';

  @override
  String get sheetConflictKeepLocal => 'Keep yours';

  @override
  String get sheetConflictKeepServer => 'Keep the other';

  @override
  String get sheetFailedChangesTitle => 'Failed changes';

  @override
  String get sheetFailedChangesDescription =>
      'These changes couldn\'t be saved. You can retry or discard them.';

  @override
  String get sheetFailedChangesRetryAll => 'Retry all';

  @override
  String get sheetFailedChangesDiscard => 'Discard';

  @override
  String get sheetFailedChangesRetry => 'Retry';

  @override
  String get sheetFailedChangesEmpty =>
      'No failed changes. Everything is synced or waiting to retry.';

  @override
  String get sheetFailedChangesOpAddItem => 'Add item';

  @override
  String get sheetFailedChangesOpUpdateItem => 'Update item';

  @override
  String get sheetFailedChangesOpDeleteItem => 'Delete item';

  @override
  String get sheetFailedChangesOpReorderItems => 'Reorder list';

  @override
  String get sheetFailedChangesOpCreateExpense => 'Add expense';

  @override
  String get sheetFailedChangesOpUpdateExpense => 'Update expense';

  @override
  String get sheetFailedChangesOpDeleteExpense => 'Delete expense';

  @override
  String get sheetFailedChangesOpCreateRecipe => 'Add recipe';

  @override
  String get sheetFailedChangesOpUpdateRecipe => 'Update recipe';

  @override
  String get sheetFailedChangesOpDeleteRecipe => 'Delete recipe';

  @override
  String get sheetFailedChangesOpCompleteChore => 'Complete chore';

  @override
  String get sheetFailedChangesOpSkipChore => 'Skip chore';

  @override
  String get sheetFailedChangesOpRescheduleChore => 'Reschedule chore';

  @override
  String get sheetFailedChangesOpUndoChore => 'Undo chore';

  @override
  String get sheetFailedChangesOpCreatePinwallPost => 'Post to pinwall';

  @override
  String get sheetFailedChangesOpDeletePinwallPost => 'Delete pinwall post';

  @override
  String get sheetFailedChangesOpChange => 'Change';

  @override
  String get sheetGroupSettingsChoreZonesUpdated => 'Chore zones updated';

  @override
  String get sheetGroupSettingsRemoveMember => 'Remove member';

  @override
  String sheetGroupSettingsRemoveMemberConfirm(String name) {
    return 'Remove $name from this household?';
  }

  @override
  String sheetGroupSettingsMemberRemoved(String name) {
    return '$name removed';
  }

  @override
  String get sheetGroupSettingsHouseholdDeleted => 'Household deleted';

  @override
  String get sheetGroupSettingsDescriptionHint =>
      'A few words about this household';

  @override
  String get sheetGroupSettingsChoreZonesLabel => 'Chore zones';

  @override
  String get sheetGroupSettingsChoreZonesDesc =>
      'Areas of your home for grouping chores. They show up when adding a chore.';

  @override
  String get sheetGroupSettingsAddZone => 'Add zone';

  @override
  String get sheetGroupSettingsZoneHint => 'Kitchen, Bathroom…';

  @override
  String get sheetGroupSettingsSaveZones => 'Save zones';

  @override
  String get sheetGroupSettingsMembersLabel => 'Members';

  @override
  String get sheetGroupSettingsFormerMembersLabel => 'Former members';

  @override
  String get sheetGroupSettingsFormerMember => 'No longer in the household';

  @override
  String sheetGroupSettingsVeryBigNote(int count) {
    return '$count people live here. mitlist is built for households up to about 300, so some screens may take a moment longer.';
  }

  @override
  String get listSectionMenu => 'Section';

  @override
  String get listSectionPickTitle => 'Whose list is this?';

  @override
  String get listSectionWholeHousehold => 'The whole household';

  @override
  String get sectionsTitle => 'Sections';

  @override
  String get sectionsHint =>
      'Floors or kitchens of a big household. Lists and splits can be for one section.';

  @override
  String get sectionsAdd => 'Add a section';

  @override
  String get sectionsJoin => 'Join';

  @override
  String get sectionsLeave => 'Leave';

  @override
  String get sectionsChange => 'Change section';

  @override
  String get sectionsDelete => 'Delete section';

  @override
  String get sectionsNameHint => 'Kitchen 2';

  @override
  String sectionsPeople(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count people',
      one: '1 person',
      zero: 'No one yet',
    );
    return '$_temp0';
  }

  @override
  String get sheetGroupSettingsInvite => 'Invite';

  @override
  String sheetGroupSettingsRemoveMemberTooltip(String name) {
    return 'Remove $name';
  }

  @override
  String get tonightRecipe => 'Recipe';

  @override
  String get tonightHeader => 'Tonight';

  @override
  String get tonightCook => 'Cook';

  @override
  String get tonightNothingPlanned => 'Nothing planned for tonight';

  @override
  String get tonightPlanDinner => 'Plan dinner';

  @override
  String activityAddedToList(String name, String when) {
    return 'Added $name to a list · $when';
  }

  @override
  String activityAddedToNamedList(String name, String list, String when) {
    return 'Added $name to $list · $when';
  }

  @override
  String activityAddedItemToList(String when) {
    return 'Added an item to a list · $when';
  }

  @override
  String activityLoggedExpense(String name, String when) {
    return 'Logged $name · $when';
  }

  @override
  String activityChangedExpenseAmount(
      String name, String before, String after, String when) {
    return 'Changed $name from $before to $after · $when';
  }

  @override
  String activityEditedExpense(String name, String when) {
    return 'Edited $name · $when';
  }

  @override
  String activityEditedExpenseGeneric(String when) {
    return 'Edited an expense · $when';
  }

  @override
  String activityLoggedExpenseGeneric(String when) {
    return 'Logged an expense · $when';
  }

  @override
  String activityCompletedChore(String name, String when) {
    return 'Completed $name · $when';
  }

  @override
  String activityCompletedChoreGeneric(String when) {
    return 'Completed a chore · $when';
  }

  @override
  String activitySavedRecipe(String name, String when) {
    return 'Saved $name · $when';
  }

  @override
  String activitySavedRecipeGeneric(String when) {
    return 'Saved a recipe · $when';
  }

  @override
  String activityPlannedMeal(String name, String when) {
    return 'Planned $name · $when';
  }

  @override
  String activityUpdatedMealPlan(String when) {
    return 'Updated meal plan · $when';
  }

  @override
  String get activityYou => 'You';

  @override
  String get activityMember => 'Member';

  @override
  String inviteLinkShareText(String link, String code) {
    return 'Join my household on mitlist.\nTap: $link\nOr open mitlist and enter the code: $code';
  }

  @override
  String get recurringTomorrow => 'Tomorrow';

  @override
  String get recurringCouldNotUpdate => 'Couldn\'t update repeating expense.';

  @override
  String get recurringCouldNotDelete => 'Couldn\'t delete repeating expense.';

  @override
  String get recipeAddToListNoLists => 'No lists';

  @override
  String get recipeAddToListCreateListFirst =>
      'Create a list first to add ingredients';

  @override
  String get costSummaryNoPrices =>
      'No prices yet. Tap an item and add its price to see what the shop costs.';

  @override
  String get costSummaryNotAvailable => 'N/A';

  @override
  String get costSummaryEqualShare => 'Equal share per person';

  @override
  String get costSummaryItemsWithPrices => 'Items with prices';

  @override
  String get costSummaryNone => 'None';

  @override
  String get costSummaryGenerateExpense => 'Generate expense';

  @override
  String get createListShoppingDesc =>
      'Best for groceries and errands with quantities.';

  @override
  String get createListNameRequired => 'List name is required';

  @override
  String get createListCreated => 'List created';

  @override
  String get joinCodeFormatHint =>
      'Codes look like WORD-WORD-X7WM2K9PQ6R8S. Ask whoever invited you.';

  @override
  String get joinCodeFormatHintSpoken =>
      'The four letters, or the code from the invite message.';

  @override
  String inviteCodeLabel(String code) {
    return 'Invite code: $code';
  }

  @override
  String get inviteQrTitle => 'Household invite QR code';

  @override
  String get inviteQrSemantic => 'Household invite QR';

  @override
  String get inviteQrHint =>
      'Scan with a phone camera to join, or share the code below.';

  @override
  String get inviteGenerating => 'Generating…';

  @override
  String get inviteNewCode => 'New code';

  @override
  String get createHouseholdCreated => 'Household created';

  @override
  String get createHouseholdDescriptionOptional => 'Description (optional)';

  @override
  String get oauthMissingParams => 'Missing OAuth callback parameters.';

  @override
  String get oauthSigningYouIn => 'Signing you in';

  @override
  String get expenseCreationSharesNegative => 'Shares can\'t be negative.';

  @override
  String get expenseCreationSharesWhole =>
      'Shares are whole numbers, like 1 or 2.';

  @override
  String get expenseCreationAssignShare => 'Assign at least one share.';

  @override
  String get expenseCreationCouldNotLoadMembers =>
      'Couldn\'t load household members.';

  @override
  String get expenseCreationJoinHouseholdSplit =>
      'Join or create a household to split this expense.';

  @override
  String get expenseDetailFailedLoadReceipt => 'Failed to load receipt';

  @override
  String get expenseDetailReceipt => 'Receipt';

  @override
  String get expenseDetailView => 'View';

  @override
  String get expenseDetailNotSplitYet => 'This expense isn\'t split yet.';

  @override
  String get expenseDetailAddReceipt => 'Add a receipt photo';

  @override
  String pinwallLinkedTo(String entity) {
    return 'Linked to $entity';
  }

  @override
  String get commonView => 'View';

  @override
  String get notificationsOpenList => 'Open list';

  @override
  String get notificationsOpenChore => 'Open chore';

  @override
  String get notificationsOpenMoney => 'Open money';

  @override
  String get notificationsOpenRecipes => 'Open recipes';

  @override
  String get notificationsOpenHousehold => 'Open household';

  @override
  String get notificationChoreDueSoonTitle => 'Chore due soon';

  @override
  String notificationChoreDueSoonBody(String choreName) {
    return '$choreName is due soon';
  }

  @override
  String get notificationChoreDueTodayTitle => 'Your chore today';

  @override
  String notificationChoreDueTodayBody(String choreName) {
    return '$choreName';
  }

  @override
  String get notificationChoreOverdueTitle => 'Chore overdue';

  @override
  String notificationChoreOverdueBody(String choreName) {
    return '$choreName is overdue';
  }

  @override
  String notificationListUpdatedTitle(String listName) {
    return '$listName updated';
  }

  @override
  String notificationListUpdatedManyBody(
      String actorName, num count, String listName, String groupName) {
    return '$actorName added $count items to $listName in $groupName.';
  }

  @override
  String get notificationExpenseCreatedTitle => 'Expense added';

  @override
  String notificationExpenseCreatedBody(
      String actorName, String expenseName, String groupName) {
    return '$actorName added $expenseName in $groupName.';
  }

  @override
  String get notificationRecurringExpenseTitle => 'Repeating expense added';

  @override
  String notificationRecurringExpenseBody(String expenseName) {
    return '$expenseName was added.';
  }

  @override
  String get notificationSettlementRequestTitle => 'A payment to confirm';

  @override
  String notificationSettlementMemberLeftBody(
      String actorName, String otherName, String amount, String groupName) {
    return '$actorName says they paid $otherName $amount in $groupName. $otherName has left, so you can confirm it.';
  }

  @override
  String notificationSettlementConfirmedTitle(String actorName, String amount) {
    return '$actorName confirmed $amount';
  }

  @override
  String get notificationSettlementConfirmedBody =>
      'The payment counts now and your balances are up to date.';

  @override
  String notificationSettlementDeclinedTitle(String actorName, String amount) {
    return '$actorName did not confirm $amount';
  }

  @override
  String notificationSettlementDeclinedBody(String actorName) {
    return 'The payment does not count, so your balance is as it was. Ask $actorName, or record it again.';
  }

  @override
  String get notificationMealPlanTitle => 'Meal plan updated';

  @override
  String notificationMealPlanBody(String actorName, String groupName) {
    return '$actorName updated the meal plan in $groupName.';
  }

  @override
  String notificationMealPlanDigestBody(
      String actorName, num count, String groupName) {
    return '$actorName made $count changes to the meal plan in $groupName.';
  }

  @override
  String notificationMealPlanDigestNamesBody(
      String actorName, num count, String groupName, String itemNames) {
    return '$actorName made $count changes to the meal plan in $groupName: $itemNames';
  }

  @override
  String get notificationExpensesDigestTitle => 'Expenses added';

  @override
  String notificationExpensesDigestBody(
      String actorName, num count, String groupName) {
    return '$actorName added $count expenses in $groupName.';
  }

  @override
  String notificationListAddedTitle(String actorName, String listName) {
    return '$actorName added to $listName';
  }

  @override
  String notificationListAddedSeveralTitle(
      String actorName, int others, String listName) {
    String _temp0 = intl.Intl.pluralLogic(
      others,
      locale: localeName,
      other: '$others others',
      one: '1 other',
    );
    return '$actorName and $_temp0 added to $listName';
  }

  @override
  String notificationExpenseNewTitle(String actorName, String expenseName) {
    return '$actorName added $expenseName';
  }

  @override
  String notificationExpensePaidTitle(
      String payerName, String amount, String expenseName) {
    return '$payerName paid $amount for $expenseName';
  }

  @override
  String notificationExpenseShareBody(String share) {
    return 'Your share is $share.';
  }

  @override
  String notificationExpenseYouPaidBody(String amount, String owed) {
    return 'You paid $amount and are owed $owed.';
  }

  @override
  String notificationExpensesNewTitle(String actorName, int count) {
    return '$actorName added $count expenses';
  }

  @override
  String notificationExpensesShareBody(String share, String expenseNames) {
    return 'Your share is $share: $expenseNames';
  }

  @override
  String notificationBillTitle(String expenseName) {
    return '$expenseName is due today';
  }

  @override
  String notificationBillShareBody(
      String payerName, String amount, String share) {
    return '$payerName pays $amount. Your share of $share is in the balance.';
  }

  @override
  String notificationBillYouPayBody(String amount, String owed) {
    return 'You pay $amount. The $owed from the others is in the balance.';
  }

  @override
  String notificationSettlementPaidYouTitle(String actorName, String amount) {
    return 'Did $actorName pay you $amount?';
  }

  @override
  String notificationSettlementYouPaidTitle(String actorName, String amount) {
    return 'Did you pay $actorName $amount?';
  }

  @override
  String get notificationSettlementAskBody =>
      'Confirm it and your balances are up to date.';

  @override
  String notificationMealsTitle(String actorName) {
    return '$actorName changed the meal plan';
  }

  @override
  String notificationMemberJoinedTitle(String actorName, String groupName) {
    return '$actorName joined $groupName';
  }

  @override
  String get notificationMemberJoinedBody =>
      'You see what each of you adds from now on.';

  @override
  String get notificationWeeklyDigestTitle => 'Weekly summary';

  @override
  String notificationWeeklyDigestBody(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Your household had $count activities this week',
      one: 'Your household had $count activity this week',
      zero: 'No household activity this week',
    );
    return '$_temp0';
  }

  @override
  String notificationWeeklyDigestGroupBody(String groupName, num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$groupName had $count activities this week',
      one: '$groupName had 1 activity this week',
      zero: 'No activity in $groupName this week',
    );
    return '$_temp0';
  }

  @override
  String get notificationPinwallReminderTitle => 'Reminder';

  @override
  String get notificationListReminderTitle => 'List reminder';

  @override
  String notificationListReminderBody(String listName, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$listName · $count items left',
      one: '$listName · $count item left',
      zero: '$listName',
    );
    return '$_temp0';
  }

  @override
  String get listReminderMenuSet => 'Set reminder';

  @override
  String get listReminderMenuChange => 'Change reminder';

  @override
  String get listReminderMenuClear => 'Clear reminder';

  @override
  String listReminderSaved(String label) {
    return 'Reminder set for $label.';
  }

  @override
  String get listReminderCleared => 'Reminder cleared.';

  @override
  String get listReminderCouldNotSave =>
      'Couldn\'t save the reminder. Try again.';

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
    return '$hours h $minutes min';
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
    return 'Timer: $label. Tap to start';
  }

  @override
  String get errorServerHiccup => 'Server hiccup — try again in a moment.';

  @override
  String get errorWifiSignIn =>
      'This network may need you to sign in first. Open any web page to do it, then try again.';

  @override
  String get errorConflict =>
      'Someone else changed this. Refresh and try again.';

  @override
  String get errorNotFound => 'Not found. It may have been deleted.';

  @override
  String get errorNoPermission => 'You don\'t have permission for this.';

  @override
  String get errorInviteCodeInvalid =>
      'That invite code doesn\'t work. Check it and try again.';

  @override
  String get errorSignInAgain => 'Please sign in again.';

  @override
  String get errorGenericRetry => 'Something went wrong. Please try again.';

  @override
  String get syncErrorRejected => 'The server didn\'t accept this change.';

  @override
  String commonNamesAnd(String names, String last) {
    return '$names and $last';
  }

  @override
  String get errorCheckInput =>
      'Something in there isn\'t right. Check it and try again.';

  @override
  String get errorTooManyTries =>
      'Too many tries. Wait a moment, then try again.';

  @override
  String get errorManyFromHere =>
      'Very many people have started from this network. Try another one (mobile data or Wi-Fi), or try again later.';

  @override
  String get errorWrongEmailOrPassword =>
      'That email and password don\'t match.';

  @override
  String get errorEmailInvalid => 'That email address doesn\'t look right.';

  @override
  String get errorCurrentPasswordWrong => 'Your current password isn\'t right.';

  @override
  String get errorInviteInvalid =>
      'That invite code doesn\'t work. Check it or ask for a new one.';

  @override
  String get errorAlreadyMember => 'You\'re already in this household.';

  @override
  String get errorHouseholdFull =>
      'This household is full. Once someone in it has Premium, more people can join.';

  @override
  String get householdRoleAdmin => 'Admin';

  @override
  String get householdRoleMember => 'Member';

  @override
  String get errorLeaveLastMember =>
      'No one else is in this household. Delete it instead of leaving.';

  @override
  String get errorLastAdmin => 'A household needs at least one admin.';

  @override
  String get errorCurrencyLocked =>
      'The currency can only change before anything is spent or settled.';

  @override
  String get errorAccountInactive => 'This account is no longer active.';

  @override
  String get errorGuestsDisabled =>
      'This server doesn\'t allow guest accounts.';

  @override
  String get errorPasswordSignInDisabled =>
      'This server doesn\'t allow signing in with email and password.';

  @override
  String get createListTodoDesc =>
      'A simple checklist for tasks that need doing.';

  @override
  String get createListCustomDesc =>
      'A flexible list for anything that does not fit.';

  @override
  String get createListHouseholdLabel => 'Household';

  @override
  String get createListNoHousehold => 'No household available.';

  @override
  String get authOnboardingCodeHint => 'e.g. SUNNY-TACO-…';

  @override
  String get sheetJoinCodeExample => 'SUNNY-TACO-X7WM2K9PQ6R8S';

  @override
  String get inviteQrUnavailable => 'QR unavailable';

  @override
  String expenseCreationSplitAssignedOf(String assigned, String total) {
    return '$assigned of $total';
  }

  @override
  String expenseCreationSplitAmountsNegative(String assigned) {
    return '$assigned · amounts can\'t be negative';
  }

  @override
  String expenseCreationSplitLeftToAssign(String assigned, String remaining) {
    return '$assigned · $remaining left to assign';
  }

  @override
  String get expenseCreationSplitTooSmall =>
      'Too small to split between these people';

  @override
  String expenseCreationSplitOver(String assigned, String over) {
    return '$assigned · $over over';
  }

  @override
  String expenseCreationSplitPercentRange(String sum) {
    return '$sum% assigned · each share must be 0–100%';
  }

  @override
  String expenseCreationSplitPercentOf100(String sum) {
    return '$sum% of 100%';
  }

  @override
  String expenseCreationSplitSharesPerShare(num count, String perShare) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count shares · $perShare per share',
      one: '$count share · $perShare per share',
    );
    return '$_temp0';
  }

  @override
  String expenseCreationSplitEach(String amount) {
    return '$amount each';
  }

  @override
  String expenseCreationSplitApproxEach(String amount) {
    return '≈ $amount each';
  }

  @override
  String expenseCreationRemoveFromSplit(String name) {
    return 'Remove $name from split';
  }

  @override
  String expenseCreationAddToSplit(String name) {
    return 'Add $name to split';
  }

  @override
  String get expenseDetailCouldNotLoadSplits => 'Couldn\'t load splits.';

  @override
  String get expenseDetailCouldNotLoadReceipts => 'Couldn\'t load receipts.';

  @override
  String get expenseDetailCouldNotRemoveReceipt => 'Couldn\'t remove receipt.';

  @override
  String get expenseDetailRemoving => 'Removing…';

  @override
  String get recipeAddToListTargetList => 'List';

  @override
  String get recipeAddToListNoIngredients => 'No ingredients';

  @override
  String get recipeAddToListNoIngredientsDesc =>
      'This recipe has no parsed ingredients';

  @override
  String recipeAddToListNoteFrom(String title) {
    return 'From recipe: $title';
  }

  @override
  String recipeAddToListRemoveFromSelection(String name) {
    return 'Remove $name from selection';
  }

  @override
  String recipeAddToListAddToSelection(String name) {
    return 'Add $name to selection';
  }

  @override
  String get pinwallCouldNotLoad => 'Couldn\'t load the pinwall.';

  @override
  String get aisleOther => 'Other';

  @override
  String hubHouseholdsCurrent(String name) {
    return 'Households, current $name';
  }

  @override
  String recipeDetailStepCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count steps',
      one: '$count step',
    );
    return '$_temp0';
  }

  @override
  String get currencyUsd => 'USD - US Dollar';

  @override
  String get currencyEur => 'EUR - Euro';

  @override
  String get currencyGbp => 'GBP - British Pound';

  @override
  String get currencyJpy => 'JPY - Japanese Yen';

  @override
  String get currencyCad => 'CAD - Canadian Dollar';

  @override
  String get currencyAud => 'AUD - Australian Dollar';

  @override
  String get currencyChf => 'CHF - Swiss Franc';

  @override
  String get currencySek => 'SEK - Swedish Krona';

  @override
  String get currencyNok => 'NOK - Norwegian Krone';

  @override
  String get currencyDkk => 'DKK - Danish Krone';

  @override
  String get currencyPln => 'PLN - Polish Zloty';

  @override
  String get currencyCzk => 'CZK - Czech Koruna';

  @override
  String get currencyHuf => 'HUF - Hungarian Forint';

  @override
  String restockEveryDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Every $count days or so',
      one: 'Every day or so',
    );
    return '$_temp0';
  }

  @override
  String restockEveryWeeks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Every $count weeks or so',
      one: 'Every week or so',
    );
    return '$_temp0';
  }

  @override
  String restockEveryMonths(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Every $count months or so',
      one: 'Every month or so',
    );
    return '$_temp0';
  }

  @override
  String restockReasonRhythm(String rhythm, int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$rhythm, last bought $days days ago',
      one: '$rhythm, last bought yesterday',
      zero: '$rhythm, bought today',
    );
    return '$_temp0';
  }

  @override
  String get restockReasonLastYear =>
      'You bought it around this time last year';

  @override
  String get restockReasonGoesWith => 'Goes with this list';

  @override
  String get householdStorageTitle => 'Household storage';

  @override
  String householdStorageUsedOf(String used, String limit) {
    return '$used of $limit used';
  }

  @override
  String householdStorageUsedUnlimited(String used) {
    return '$used used · no limit';
  }

  @override
  String householdStoragePending(String pending) {
    return '$pending is reserved by uploads in progress.';
  }

  @override
  String get householdStorageProgressLabel => 'Household storage used';

  @override
  String get accountSendFeedback => 'Send feedback';

  @override
  String get feedbackSheetTitle => 'Send feedback';

  @override
  String get feedbackSheetIntro =>
      'Request a feature, report a bug, or tell us what could work better — we read every message.';

  @override
  String get feedbackFieldLabel => 'Your message';

  @override
  String get feedbackFieldHint => 'I wish mitlist could…';

  @override
  String get feedbackSend => 'Send';

  @override
  String get feedbackSending => 'Sending…';

  @override
  String get feedbackSent => 'Thanks, your request was sent.';

  @override
  String get feedbackEmpty => 'Please write a short message first.';

  @override
  String get feedbackFailed =>
      'Couldn\'t send your request right now. Please try again later.';

  @override
  String get accountTipsEmailsTitle => 'Tips by email';

  @override
  String get accountTipsEmailsDescription =>
      'A few emails in your first weeks on getting the most out of mitlist. Account emails still arrive either way.';

  @override
  String get accountOcrTrainingTitle => 'Improve offline handwriting OCR';

  @override
  String get accountOcrTrainingDescription =>
      'Manually reviewed line crops stay on this device until you export or delete them. Nothing is uploaded.';

  @override
  String get accountOcrTrainingExport => 'Export OCR training data';

  @override
  String accountOcrTrainingSamples(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count corrected lines',
      one: '$count corrected line',
      zero: 'No corrected lines',
    );
    return '$_temp0';
  }

  @override
  String get accountOcrTrainingClear => 'Delete OCR training data';

  @override
  String get accountOcrTrainingExportEmpty =>
      'There are no corrected OCR lines to export yet.';

  @override
  String get accountOcrTrainingClearTitle => 'Delete OCR training data?';

  @override
  String get accountOcrTrainingClearBody =>
      'This permanently removes every saved line crop from this device.';

  @override
  String get billingCoversOneHousehold =>
      'Premium applies to one household at a time. You choose which, and you can move it whenever you like.';

  @override
  String billingCoveredBy(String name) {
    return 'Premium on this household, paid by $name.';
  }

  @override
  String get billingPremiumActive => 'Premium is active here';

  @override
  String get billingMoveHereTitle => 'Move your premium here';

  @override
  String get billingMoveHereBody =>
      'You already have premium on another household. Move it here instead of paying twice — the other household keeps everyone it already has, it just can\'t add more.';

  @override
  String get billingMoveHereAction => 'Move premium here';

  @override
  String get billingMoved => 'Premium now covers this household.';

  @override
  String get billingMoveFailed =>
      'Could not move your premium. Please try again.';

  @override
  String get billingMonthly => 'Monthly';

  @override
  String get billingYearly => 'Yearly';

  @override
  String get billingYearlyBadge => 'Best value';

  @override
  String get billingSubscribe => 'Get premium';

  @override
  String get billingOpeningCheckout => 'Opening checkout...';

  @override
  String get premiumCannotBuyHere =>
      'Premium can\'t be bought in this app on this device. Get it from mitlist on the web, or ask whoever pays for premium to move it to this household.';

  @override
  String get iapNothingToRestore =>
      'No purchases to restore for this store account.';

  @override
  String get billingCheckoutFailed =>
      'Could not start checkout. Please try again.';

  @override
  String get billingManage => 'Manage subscription';

  @override
  String get billingPortalFailed => 'Could not open the billing portal.';

  @override
  String get billingReturnHint =>
      'Finish in your browser, then come back — premium activates automatically.';

  @override
  String get billingProcessing => 'Processing your purchase...';

  @override
  String get billingRestore => 'Restore purchases';

  @override
  String get billingAutoRenewDisclosure =>
      'Payment is charged to your store account. The subscription renews automatically unless canceled at least 24 hours before the current period ends. Manage or cancel it in your App Store or Google Play account.';

  @override
  String get billingPurchased => 'Premium is active. Thank you.';

  @override
  String get billingAccountCardTitle => 'Premium';

  @override
  String billingAccountCardFree(num limit) {
    return 'You\'re on the free plan. Households of up to $limit people are free.';
  }

  @override
  String billingAccountCardActive(String household) {
    return 'Premium is active on $household.';
  }

  @override
  String get billingAccountCardUnassigned =>
      'Premium is active but not assigned to a household yet.';

  @override
  String billingRenewsOn(String date) {
    return 'Renews $date';
  }

  @override
  String billingEndsOn(String date) {
    return 'Ends $date';
  }

  @override
  String billingMemberUsage(num count, num limit) {
    return '$count of $limit free places used';
  }

  @override
  String get billingUnlimitedMembers => 'Unlimited members';

  @override
  String get premiumSeatsEyebrow => 'Your household';

  @override
  String get premiumSeatsHeadline => 'Room for one more';

  @override
  String premiumSeatsBody(int limit) {
    return 'Households of up to $limit people are free. Premium opens the next place and every one after it, and it covers everyone here — not only whoever pays.';
  }

  @override
  String get premiumSeatsOpenPlace => 'Open place';

  @override
  String get premiumListsEyebrow => 'Lists';

  @override
  String get premiumListsHeadline => 'Nobody buys the milk twice';

  @override
  String get premiumListsBody =>
      'One list, everyone\'s hands. Tick something off and it is off for the whole household at once — including the person you are trying to add.';

  @override
  String get premiumMoneyEyebrow => 'Money';

  @override
  String get premiumMoneyHeadline => 'One more person, one smaller bill';

  @override
  String get premiumMoneyBody =>
      'Take a name out of the split and watch everyone else\'s share go up. That is what one more person is worth, every week.';

  @override
  String get premiumMoneyExpense => 'The big shop';

  @override
  String premiumMoneySplitLine(int ways, String each) {
    return '$ways ways · $each each';
  }

  @override
  String get premiumChoresEyebrow => 'Chores';

  @override
  String get premiumChoresHeadline => 'Your turn comes round slower';

  @override
  String premiumChoresBody(int count) {
    return 'A rota shares out over however many of you there are. Tick one off to hand it on: with $count people, your own name is $count turns away.';
  }

  @override
  String premiumChoresTurnEvery(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Back to you in $count turns',
      one: 'Back to you in $count turn',
    );
    return '$_temp0';
  }

  @override
  String get premiumPlanEyebrow => 'Premium';

  @override
  String get premiumPlanHeadline => 'Open the household';

  @override
  String get premiumSeeThePlan => 'See the plan';

  @override
  String listDetailItemRestored(String name) {
    return 'Moved $name back to the list';
  }

  @override
  String listDetailItemAlreadyOnList(String name) {
    return '$name is already on the list';
  }

  @override
  String scanAllAlreadyOnList(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'All $count items are already on the list',
      one: 'That item is already on the list',
    );
    return '$_temp0';
  }

  @override
  String get composerSuggestionCheckedOff => 'Checked off';

  @override
  String get composerSuggestionOnList => 'On the list';

  @override
  String get featureBoardTitle => 'Feature board';

  @override
  String get featureBoardBannerTitle => 'What should we build next?';

  @override
  String get featureBoardBannerBody =>
      'See what we\'re working on, suggest an idea, and upvote the features that matter to you.';

  @override
  String get featureBoardBannerAction => 'Open feature board';

  @override
  String get featureBoardAdd => 'Add a request';

  @override
  String get featureBoardIntroTitle => 'Built with your input';

  @override
  String get featureBoardIntroBody =>
      'Vote for ideas you want most, report what\'s broken, and follow along as we work on it.';

  @override
  String get featureBoardLoadFailed => 'Couldn\'t load the feature board';

  @override
  String get featureBoardTryAgain => 'Check your connection and try again.';

  @override
  String get featureBoardNoFeaturesTitle => 'No ideas here yet';

  @override
  String get featureBoardNoFeaturesBody =>
      'Be the first to suggest something that would make mitlist better.';

  @override
  String get featureBoardNewTitle => 'New request';

  @override
  String get featureBoardNewIntro =>
      'Describe one improvement other households could vote for too.';

  @override
  String get featureBoardTitleLabel => 'Feature title';

  @override
  String get featureBoardTitleHint => 'Shared grocery list templates';

  @override
  String get featureBoardDescriptionLabel => 'Why would this help? (optional)';

  @override
  String get featureBoardDescriptionHint => 'Tell us how you would use it…';

  @override
  String get featureBoardEmpty => 'Add a short title for your idea.';

  @override
  String get featureBoardSubmit => 'Add to board';

  @override
  String get featureBoardSubmitting => 'Adding…';

  @override
  String get featureBoardCreated => 'Your idea is on the board.';

  @override
  String get featureBoardFailed =>
      'Couldn\'t update the feature board. Please try again.';

  @override
  String get featureBoardInProgress => 'In progress';

  @override
  String get featureBoardShipped => 'Shipped';

  @override
  String get featureBoardUpvote => 'Upvote feature';

  @override
  String get featureBoardRemoveUpvote => 'Remove upvote';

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
  String get featureBoardUnderReview => 'Under review';

  @override
  String get featureBoardFilterAll => 'All';

  @override
  String get featureBoardFilterFeatures => 'Features';

  @override
  String get featureBoardFilterBugs => 'Bugs';

  @override
  String get featureBoardSortTop => 'Top';

  @override
  String get featureBoardSortNew => 'New';

  @override
  String get featureBoardAllShippedTitle => 'Everything here has shipped';

  @override
  String get featureBoardAllShippedBody =>
      'Nothing is open right now. Show what\'s already live, or suggest something new.';

  @override
  String get featureBoardShowShipped => 'Show shipped';

  @override
  String get featureBoardKindLabel => 'What is it?';

  @override
  String get featureBoardKindFeature => 'Feature request';

  @override
  String get featureBoardKindBug => 'Bug report';

  @override
  String get featureBoardBugChip => 'Bug';

  @override
  String get featureBoardNewBugIntro =>
      'Tell us what broke. Others who hit the same thing can upvote it.';

  @override
  String get featureBoardBugTitleLabel => 'What went wrong?';

  @override
  String get featureBoardBugTitleHint =>
      'Totals don\'t add up after splitting an expense';

  @override
  String get featureBoardBugDescriptionLabel => 'Steps to reproduce (optional)';

  @override
  String get featureBoardBugDescriptionHint =>
      'What did you do, and what happened instead?';

  @override
  String get featureBoardBugEmpty => 'Add a short summary of the bug.';

  @override
  String get featureBoardBugCreated => 'Thanks, your report is on the board.';

  @override
  String featureBoardComments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count comments',
      one: '$count comment',
      zero: 'No comments',
    );
    return '$_temp0';
  }

  @override
  String get featureBoardCommentsHeading => 'Conversation';

  @override
  String get featureBoardTeamBadge => 'mitlist team';

  @override
  String get featureBoardYou => 'You';

  @override
  String get featureBoardAnonymous => 'A mitlist user';

  @override
  String get featureBoardCommentHint => 'Add a comment…';

  @override
  String get featureBoardCommentSend => 'Post comment';

  @override
  String get featureBoardCommentFailed =>
      'Couldn\'t post your comment. Please try again.';

  @override
  String get featureBoardNoComments =>
      'No comments yet. Have a question or a use case? Start the conversation.';

  @override
  String get featureBoardDetailLoadFailed => 'Couldn\'t load this request';

  @override
  String get featureBoardTimeJustNow => 'Just now';

  @override
  String featureBoardTimeMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count min ago',
      one: '$count min ago',
    );
    return '$_temp0';
  }

  @override
  String featureBoardTimeHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours ago',
      one: '$count hour ago',
    );
    return '$_temp0';
  }

  @override
  String featureBoardTimeDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
      one: 'Yesterday',
    );
    return '$_temp0';
  }

  @override
  String get featureBoardStatusInProgressHint =>
      'We\'re building this right now.';

  @override
  String get featureBoardStatusUnderReviewHint =>
      'We\'ve seen this and are weighing it up. Votes and comments help.';

  @override
  String get featureBoardStatusShippedHint =>
      'This is live. Update the app if you don\'t see it yet.';

  @override
  String get weeklySummaryTitle => 'Week in review';

  @override
  String get weeklySummaryOpenHousehold => 'Open household';

  @override
  String get weeklySummaryEmptyTitle => 'A quiet week';

  @override
  String get weeklySummaryEmptyBody =>
      'Nothing was logged in the last seven days. Add something and it will show up here next week.';

  @override
  String get weeklySummaryLoadFailed => 'Couldn\'t load your week';

  @override
  String get weeklySummaryTryAgain => 'Check your connection and try again.';

  @override
  String recipeCreationSharedWithHousehold(String name) {
    return 'Everyone in $name can find and use this recipe.';
  }

  @override
  String get recipeCreationNoHousehold =>
      'Join a household to share recipes with the people you cook with.';

  @override
  String get recipeDetailShareTooltip => 'Share recipe';

  @override
  String recipeShareText(String title, String url) {
    return '$title — cook it with me on mitlist: $url';
  }

  @override
  String get sharedRecipeTitle => 'Shared recipe';

  @override
  String sharedRecipeBy(String author) {
    return 'by $author';
  }

  @override
  String get sharedRecipeSavePersonal => 'Add to my kitchen';

  @override
  String sharedRecipeSaveHousehold(String name) {
    return 'Add to $name\'s kitchen';
  }

  @override
  String get sharedRecipeSaved => 'Recipe saved';

  @override
  String get sharedRecipeSignInToSave => 'Sign in to save this recipe';

  @override
  String get sharedRecipeNotFoundTitle => 'This link no longer works';

  @override
  String get sharedRecipeNotFoundBody =>
      'The person who shared it may have turned the link off. Ask them for a new one.';

  @override
  String get sharedRecipeGetAppTitle => 'Cook this in mitlist';

  @override
  String get sharedRecipeGetAppBody =>
      'Get the app to save recipes, plan meals and build a shopping list with your household.';

  @override
  String get recipeQuickCookbooks => 'Cookbooks';

  @override
  String recipeQuickCookbooksDesc(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cookbooks',
      one: '$count cookbook',
      zero: 'Group your recipes',
    );
    return '$_temp0';
  }

  @override
  String get recipeQuickMealPlan => 'Meal plan';

  @override
  String recipeQuickMealPlanDesc(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count meals this week',
      one: '$count meal this week',
      zero: 'Plan the week',
    );
    return '$_temp0';
  }

  @override
  String recipeSortChip(String label) {
    return 'Sort: $label';
  }

  @override
  String get recipeFiltersClear => 'Clear filters';

  @override
  String get cookbooksShareWithHousehold => 'Share with household';

  @override
  String cookbooksShareWithHouseholdDesc(String name) {
    return 'Everyone in $name can see and add to this cookbook.';
  }

  @override
  String get cookbooksPersonalDesc => 'Only you can see this cookbook.';

  @override
  String get cookbooksEditSheetTitle => 'Edit cookbook';

  @override
  String get cookbooksEdit => 'Edit';

  @override
  String get cookbookAddRecipesSearchHint => 'Search recipes';

  @override
  String cookbookAddRecipesSubmit(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Add $count recipes',
      one: 'Add $count recipe',
      zero: 'Select recipes',
    );
    return '$_temp0';
  }

  @override
  String get cookbookAddRecipesNoMatch => 'No recipes match';

  @override
  String get cookbookAddRecipesAlreadyIn => 'Already in this cookbook';

  @override
  String get cookbookDetailPersonal => 'Personal cookbook';

  @override
  String get recipeDetailAddToCookbook => 'Add to cookbook';

  @override
  String get recipeAddToCookbookEmptyTitle => 'No cookbooks yet';

  @override
  String get recipeAddToCookbookEmptyDesc =>
      'Create a cookbook to start grouping recipes.';

  @override
  String get recipeAddToCookbookNewName => 'New cookbook name';

  @override
  String recipeAddedToCookbook(String name) {
    return 'Added to $name';
  }

  @override
  String get recipeAddToCookbookFailed => 'Couldn’t add to cookbook';

  @override
  String get sharedRecipeOpenInApp => 'Open in mitlist';

  @override
  String get openInAppButton => 'Open in mitlist';

  @override
  String get recipeShareCopied => 'Link copied';

  @override
  String recipeShareSubject(String title) {
    return '$title on mitlist';
  }

  @override
  String get welcomeGetStarted => 'Get started';

  @override
  String get welcomeHaveAccount => 'I have an account';

  @override
  String get tourSkip => 'Skip';

  @override
  String get tourNext => 'Next';

  @override
  String get tourBack => 'Back';

  @override
  String tourStepOf(int step, int total) {
    return 'Step $step of $total';
  }

  @override
  String get tourSampleTag => 'Sample';

  @override
  String tourListsAddedBy(String name) {
    return '$name added this';
  }

  @override
  String get tourMoneyPaidByYou => 'paid by you';

  @override
  String get tourMoneySplitBetween => 'Split between';

  @override
  String get tourChoresYourTurn => 'Your turn';

  @override
  String tourChoresTurnOf(String name) {
    return '$name\'s turn';
  }

  @override
  String get tourSampleYou => 'You';

  @override
  String get tourSampleListName => 'Weekend groceries';

  @override
  String get tourSampleItemOatMilk => 'Oat milk';

  @override
  String get tourSampleItemCoffeeBeans => 'Coffee beans';

  @override
  String get tourSampleItemDishSoap => 'Dish soap';

  @override
  String get tourSampleChoreBins => 'Take out bins';

  @override
  String get tourSampleChoreBathroom => 'Clean bathroom';

  @override
  String get premiumSampleItemBinBags => 'Bin bags';

  @override
  String get premiumSampleItemWashingPowder => 'Washing powder';

  @override
  String get premiumSampleChoreShop => 'Do the big shop';

  @override
  String get supporterTitle => 'Supporter pack';

  @override
  String get supporterCardTitle => 'Support mitlist';

  @override
  String get supporterCardBody =>
      'mitlist is free and stays free. A one-time contribution helps pay for the servers, and you get a couple of small thank-yous.';

  @override
  String get supporterCardActiveBody =>
      'You\'re a supporter. Thank you for keeping mitlist running.';

  @override
  String get supporterBuy => 'Become a supporter';

  @override
  String supporterBuyWithPrice(String price) {
    return 'Become a supporter · $price';
  }

  @override
  String get supporterOnce =>
      'One-time purchase. No subscription, nothing to cancel.';

  @override
  String get supporterPerkBadge =>
      'A supporter badge next to your name, visible to your household';

  @override
  String get supporterPerkAccent => 'Accent colours to make the app yours';

  @override
  String get supporterPerkHosting =>
      'Pays for the servers the hosted service runs on';

  @override
  String get supporterBadgeLabel => 'Supporter';

  @override
  String get supporterPurchased => 'You\'re a supporter now. Thank you.';

  @override
  String get supporterSheetHeadline => 'Keep mitlist running';

  @override
  String get accountAccent => 'Accent colour';

  @override
  String get accentClementine => 'Clementine';

  @override
  String get accentMoss => 'Moss';

  @override
  String get accentSky => 'Sky';

  @override
  String get accentBerry => 'Berry';

  @override
  String get accentViolet => 'Violet';

  @override
  String get accentLockedHint =>
      'Colours other than Clementine are part of the supporter pack.';

  @override
  String get accentUnlock => 'Unlock with the supporter pack';

  @override
  String get pushPromptDeniedHint =>
      'Notifications are off for mitlist. You can turn them on in your phone\'s settings.';

  @override
  String get pushPromptDeniedHintBrowser =>
      'Notifications are blocked for mitlist. You can allow them in your browser\'s settings.';

  @override
  String get notifPrefBrowserCannot =>
      'This browser can\'t show notifications. On an iPhone or iPad, add mitlist to your Home Screen (Share, then Add to Home Screen) and open it from there.';

  @override
  String get notifPrefDeviceOffTitle => 'Notifications are off on this device';

  @override
  String get notifPrefDeviceOffBody =>
      'The household settings below only take effect once this device is allowed to show notifications.';

  @override
  String get notifPrefDeviceOffAction => 'Turn on';

  @override
  String get choreZoneAll => 'All zones';

  @override
  String get outboxOpAddItemAmount => 'Add more';

  @override
  String get outboxOpClearItems => 'Clear list';

  @override
  String get outboxOpClearCheckedItems => 'Clear checked items';

  @override
  String get outboxOpLearn => 'Remember a correction';

  @override
  String get outboxOpRecordPurchase => 'Record purchase';

  @override
  String get outboxOpCreateChore => 'Add chore';

  @override
  String get outboxOpCreateSettlement => 'Record settlement';

  @override
  String get outboxOpMovePinwallPost => 'Move pinwall post';

  @override
  String get outboxOpSetLanguage => 'Update email language';

  @override
  String get outboxOpCheckItem => 'Check off';

  @override
  String get outboxOpUncheckItem => 'Uncheck';

  @override
  String get outboxOpCreateList => 'Create list';

  @override
  String get outboxOpUpdateList => 'Edit list';

  @override
  String get outboxOpArchiveList => 'Archive list';

  @override
  String get outboxOpDeleteList => 'Delete list';

  @override
  String get outboxOpSetListReminder => 'Set list reminder';

  @override
  String get outboxOpAddProduct => 'Add product';

  @override
  String get outboxOpAddShoppingLocation => 'Add store';

  @override
  String get outboxOpUpdateChore => 'Edit chore';

  @override
  String get outboxOpDeleteChore => 'Delete chore';

  @override
  String get outboxOpAddSubtask => 'Add subtask';

  @override
  String get outboxOpUpdateSubtask => 'Update subtask';

  @override
  String get outboxOpDeleteSubtask => 'Delete subtask';

  @override
  String get outboxOpCreateRecurringExpense => 'Add repeating expense';

  @override
  String get outboxOpUpdateRecurringExpense => 'Update repeating expense';

  @override
  String get outboxOpDeleteRecurringExpense => 'Delete repeating expense';

  @override
  String get outboxOpCancelSettlement => 'Cancel settlement';

  @override
  String get outboxOpConfirmSettlement => 'Confirm payment';

  @override
  String get outboxOpDeclineSettlement => 'Decline payment';

  @override
  String get outboxOpAddMeal => 'Plan meal';

  @override
  String get outboxOpUpdateMeal => 'Update meal';

  @override
  String get outboxOpRemoveMeal => 'Remove meal';

  @override
  String get outboxOpRecordCook => 'Mark as cooked';

  @override
  String get outboxOpUndoCook => 'Mark as not cooked';

  @override
  String get outboxOpCreateCookbook => 'Create cookbook';

  @override
  String get outboxOpUpdateCookbook => 'Edit cookbook';

  @override
  String get outboxOpDeleteCookbook => 'Delete cookbook';

  @override
  String get outboxOpAddToCookbook => 'Add to cookbook';

  @override
  String get outboxOpRemoveFromCookbook => 'Remove from cookbook';

  @override
  String get outboxOpUpdateHousehold => 'Update household';

  @override
  String get outboxOpUpdateProfile => 'Update profile';

  @override
  String get outboxOpMarkNotificationRead => 'Mark notification read';

  @override
  String get outboxOpMarkAllNotificationsRead => 'Mark all notifications read';

  @override
  String get outboxOpDeleteNotification => 'Delete notification';

  @override
  String get outboxOpUpdateNotificationPreference =>
      'Update notification setting';

  @override
  String get offlineBannerQueueHeading => 'Waiting to sync';

  @override
  String get offlineBannerQueueEmpty => 'Nothing waiting';

  @override
  String offlineBannerQueueMore(int count) {
    return 'and $count more';
  }

  @override
  String offlineBannerQueueAttempt(int count) {
    return 'attempt $count';
  }

  @override
  String get shortcutAddItem => 'Add item';

  @override
  String get shortcutScan => 'Scan';

  @override
  String get shortcutLogExpense => 'Log expense';

  @override
  String get shortcutChoresToday => 'Chores today';

  @override
  String get hubStatsNothingOnYou => 'Nothing on you';

  @override
  String hubBalanceYouOwe(String amount) {
    return 'You owe $amount';
  }

  @override
  String get hubBalanceSettledUp => 'Settled up';

  @override
  String get hubBalanceNoExpenses => 'No expenses yet';

  @override
  String get hubBalanceYouOweLabel => 'You owe';

  @override
  String get hubBalanceOwedToYouLabel => 'Owed to you';

  @override
  String hubStatsItemsLeft(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items left',
      one: '$count item left',
    );
    return '$_temp0';
  }

  @override
  String hubStatsItemsLeftLabel(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'items left',
      one: 'item left',
    );
    return '$_temp0';
  }

  @override
  String get hubStatsListsEmpty => 'Lists are empty';

  @override
  String settlementAlreadySettled(String name) {
    return '$name already settled';
  }

  @override
  String get settlementConfirming => 'Confirming…';

  @override
  String get listItemClaimed => 'claimed';

  @override
  String get hubQuickAddScan => 'Scan a receipt or list';

  @override
  String get shoppingTripCreateList => 'Create a shopping list';

  @override
  String get mealPlanAddRecipe => 'Add a recipe';

  @override
  String get mealPlanImportRecipe => 'Import from a link';

  @override
  String get calendarLongPressHint =>
      'In Month view, long-press a day to add something on it.';

  @override
  String get emptyStateSuggestionsTitle => 'Or start with one of these';

  @override
  String choreGuessedFromName(String what) {
    return 'From the name: $what';
  }

  @override
  String get choreEffortLabel => 'Effort';

  @override
  String get choreEffortQuick => 'Quick';

  @override
  String get choreEffortMedium => 'Medium';

  @override
  String get choreEffortBig => 'Big';

  @override
  String choreMorePeople(int count) {
    return '$count more';
  }

  @override
  String get choreAwayMenu => 'I’m away…';

  @override
  String get choreAwayPickerTitle => 'When are you away?';

  @override
  String get choreAwaySaved => 'Your turns while you’re away go to housemates';

  @override
  String get choreAwayOffline => 'Connect to the internet to set time away';

  @override
  String choreAwayYouUntil(String date) {
    return 'You’re away until $date';
  }

  @override
  String choreAwayYouFrom(String start, String end) {
    return 'You’re away $start – $end';
  }

  @override
  String get choreAwayBack => 'I’m back';

  @override
  String choreAwayOne(String name, String date) {
    return '$name is away until $date';
  }

  @override
  String choreAwayMany(String names) {
    return 'Away: $names';
  }

  @override
  String get listSuggestionGroceries => 'Groceries';

  @override
  String get listSuggestionSupplies => 'Household supplies';

  @override
  String get listSuggestionTodo => 'To do';

  @override
  String get needsYouTitle => 'Needs you';

  @override
  String get needsYouKindChore => 'Chore';

  @override
  String get needsYouKindMoney => 'Money';

  @override
  String get needsYouKindList => 'List';

  @override
  String get needsYouKindReminder => 'Reminder';

  @override
  String get needsYouDueToday => 'Due today';

  @override
  String needsYouReminderAt(String time) {
    return 'Today at $time';
  }

  @override
  String get needsYouSettle => 'Settle';

  @override
  String get needsYouOpen => 'Open';

  @override
  String get needsYouAllCaughtUp => 'All caught up';

  @override
  String get needsYouAllCaughtUpDesc => 'Nothing is on you right now.';

  @override
  String get needsYouLoadError => 'Couldn\'t load what needs you.';

  @override
  String authOnboardingCurrency(String code) {
    return 'Currency: $code';
  }

  @override
  String authOnboardingNameSuggestion(String name) {
    return '$name\'s home';
  }

  @override
  String get authOnboardingCurrencyChange => 'Change';

  @override
  String get authOnboardingInviteLater => 'Later';

  @override
  String get authShowPassword => 'Show password';

  @override
  String get authHidePassword => 'Hide password';

  @override
  String get needsYouNothingYet => 'Nothing on you yet';

  @override
  String get needsYouNothingYetDesc => 'Here\'s what the house is working on.';

  @override
  String joinLandingOpen(String name) {
    return 'Open $name';
  }

  @override
  String welcomeInviteFrom(String name) {
    return '$name invited you';
  }

  @override
  String welcomeInviteTo(String household, num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'to $household · $count people',
      one: 'to $household · $count person',
    );
    return '$_temp0';
  }

  @override
  String welcomeInviteJoin(String household) {
    return 'Join $household to share lists, chores and money.';
  }

  @override
  String get welcomeInviteExpiredTitle => 'This invite has expired';

  @override
  String get welcomeInviteExpiredBody => 'Ask whoever sent it for a new link.';

  @override
  String welcomeInviteExpiredAsk(String name) {
    return 'Ask $name for a new link.';
  }

  @override
  String inviteLinkTitle(String name, String household) {
    return '$name invited you to $household';
  }

  @override
  String inviteLinkTitlePlain(String household) {
    return 'You’re invited to $household';
  }

  @override
  String get inviteJoinNameLabel => 'Your name';

  @override
  String get inviteJoinNameHint => 'What the house calls you';

  @override
  String inviteJoinHousehold(String household) {
    return 'Join $household';
  }

  @override
  String get inviteJoinGuestNote =>
      'No email or password needed. You can add them later.';

  @override
  String activityMemberJoined(String when) {
    return 'Joined the household · $when';
  }

  @override
  String activityMemberRejoined(String when) {
    return 'Back in the household · $when';
  }

  @override
  String activityMemberLeft(String when) {
    return 'Left the household · $when';
  }

  @override
  String get appAreasTitle => 'What you use';

  @override
  String get appAreasBody =>
      'Hiding a part keeps everything in it. If someone adds an expense with you or it\'s your turn for a chore, that part shows up for you anyway.';

  @override
  String get appAreasAll => 'Everything';

  @override
  String get widgetsPageTitle => 'Home screen widgets';

  @override
  String get widgetsPageAccountRowValue => 'The list and chores at a glance';

  @override
  String get widgetsPageIntro =>
      'See the shopping list and today\'s chores without opening the app, and tick things off right from your home screen.';

  @override
  String get widgetsPageStepsTitle => 'How to add a widget';

  @override
  String get widgetsPageIosStep1 =>
      'Touch and hold an empty spot on your Home Screen, then tap Edit and Add Widget.';

  @override
  String get widgetsPageIosStep2 => 'Search for “mitlist”.';

  @override
  String get widgetsPageIosStep3 =>
      'Pick a widget, swipe to the size you want and tap Add Widget.';

  @override
  String get widgetsPageIosStep4 =>
      'To choose the household or list, touch and hold the widget and tap Edit Widget.';

  @override
  String get widgetsPageAndroidStep1 =>
      'Touch and hold an empty spot on your home screen.';

  @override
  String get widgetsPageAndroidStep2 => 'Tap Widgets and find mitlist.';

  @override
  String get widgetsPageAndroidStep3 =>
      'Touch and hold a widget and drag it where you want it.';

  @override
  String get widgetsPageAdd => 'Add to home screen';

  @override
  String get widgetsPageAdded => 'Added';

  @override
  String get widgetsPagePinFailed =>
      'Your home screen couldn\'t add it directly. Follow the steps below.';

  @override
  String get widgetsPageShoppingListName => 'Shopping list';

  @override
  String get widgetsPageShoppingListDesc =>
      'Tick items off in the shop and add new ones with +.';

  @override
  String get widgetsPageChoresName => 'Chores today';

  @override
  String get widgetsPageChoresDesc =>
      'What\'s due today and whose turn it is. Mark a chore done in one tap.';

  @override
  String get widgetsPageQuickAddName => 'Quick add';

  @override
  String get widgetsPageQuickAddDesc => 'One tap to put something on the list.';

  @override
  String get widgetsPageHouseholdName => 'Household today';

  @override
  String get widgetsPageHouseholdDesc =>
      'Today\'s chores, the shopping list and tonight\'s meal in one place.';

  @override
  String widgetsPagePreviewLabel(String name) {
    return 'Preview of the $name widget';
  }

  @override
  String get widgetsPageSampleHousehold => 'Our home';

  @override
  String get widgetsPageSampleListName => 'Groceries';

  @override
  String get widgetsPageSampleItem1 => 'Oat milk';

  @override
  String get widgetsPageSampleItem2 => 'Bananas';

  @override
  String get widgetsPageSampleItem3 => 'Coffee beans';

  @override
  String get widgetsPageSampleItem4 => 'Rice';

  @override
  String get widgetsPageSampleChore1 => 'Take out the bins';

  @override
  String get widgetsPageSampleChore2 => 'Water the plants';

  @override
  String get widgetsPageSampleMeal => 'Tonight: pasta bake';

  @override
  String get widgetsPageSampleAddHint => 'Add to the list';

  @override
  String get widgetsPageSampleAddTo => 'Add to';

  @override
  String widgetsPageSampleLeft(int count) {
    return '$count left';
  }

  @override
  String widgetsPageSampleDue(int count) {
    return '$count due';
  }

  @override
  String get widgetPromoHeadline => 'Your shopping list, on your home screen';

  @override
  String get widgetPromoBody =>
      'Tick things off in the shop without opening the app. Everyone at home sees it straight away.';

  @override
  String get widgetPromoAdd => 'Add to home screen';

  @override
  String get widgetPromoShowMe => 'Show me how';

  @override
  String get widgetPromoNotNow => 'Not now';

  @override
  String get listUndoUndoTooltip => 'Undo';

  @override
  String get listUndoChangedElsewhere =>
      'Someone else changed this, so it wasn\'t undone';

  @override
  String get listUndoRedoChangedElsewhere =>
      'Someone else changed this, so it wasn\'t redone';

  @override
  String listUndoRestoredItems(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Restored $count items',
      one: 'Restored $count item',
    );
    return '$_temp0';
  }

  @override
  String get listUndoCouldNotUndo => 'Couldn\'t undo that. Try again.';

  @override
  String get listUndoCouldNotRedo => 'Couldn\'t redo that. Try again.';

  @override
  String get listUndoOutboxRestoreItem => 'Restore item';

  @override
  String get calendarExternalBusy => 'Busy';

  @override
  String get calendarExternalAllDay => 'All day';

  @override
  String calendarExternalTimeRange(String start, String end) {
    return '$start – $end';
  }

  @override
  String calendarExternalFrom(String time) {
    return 'from $time';
  }

  @override
  String calendarExternalUntil(String time) {
    return 'until $time';
  }

  @override
  String get calendarExternalFree => 'free';

  @override
  String get calendarExternalYou => 'You';

  @override
  String get calendarExternalSomeone => 'A housemate';

  @override
  String calendarExternalSemantics(String person, String what, String when) {
    return '$person: $what, $when';
  }

  @override
  String calendarExternalSemanticsFree(
      String person, String what, String when) {
    return '$person: $what, $when, marked free';
  }

  @override
  String calendarWhosAroundTitle(String day) {
    return 'Who\'s around · $day';
  }

  @override
  String get calendarWhosAroundAway => 'Away all day';

  @override
  String calendarWhosAroundBusy(String times) {
    return 'Busy $times';
  }

  @override
  String get calendarWhosAroundSelectDay => 'Show who\'s around this day';

  @override
  String get calendarShareHintAction => 'Share my calendar';

  @override
  String get sharedCalendarsTitle => 'Shared calendars';

  @override
  String get sharedCalendarsAccountRowValue =>
      'Show the household when you\'re busy';

  @override
  String get sharedCalendarsIntro =>
      'Connect your calendars so your household can see when you\'re busy or away. Nothing is shared until you choose it for a household below.';

  @override
  String get sharedCalendarsNoHouseholds =>
      'Join or create a household to share a calendar with it.';

  @override
  String get sharedCalendarsEmpty => 'No calendars connected yet.';

  @override
  String get sharedCalendarsKindThisPhone => 'On this phone';

  @override
  String get sharedCalendarsKindOtherPhone => 'On another phone';

  @override
  String get sharedCalendarsKindLink => 'Calendar link';

  @override
  String get sharedCalendarsSyncing => 'Syncing…';

  @override
  String get sharedCalendarsNeverSynced => 'Not synced yet';

  @override
  String sharedCalendarsSyncedAt(String time) {
    return 'Synced $time';
  }

  @override
  String get sharedCalendarsSyncNow => 'Sync now';

  @override
  String get sharedCalendarsSyncTooSoon =>
      'Already up to date. Try again in a minute.';

  @override
  String get sharedCalendarsSyncFailed =>
      'Couldn\'t update this phone\'s calendars. We\'ll try again later.';

  @override
  String get sharedCalendarsOtherPhoneNote =>
      'Read on another phone. Your choices here apply right away; its events update when that phone opens mitlist.';

  @override
  String get sharedCalendarsNoCalendars => 'No calendars found yet.';

  @override
  String get sharedCalendarsUnnamed => 'Calendar';

  @override
  String get sharedCalendarsShareBusy => 'Busy only';

  @override
  String get sharedCalendarsShareDetails => 'With titles';

  @override
  String get sharedCalendarsShareNone => 'Not shared';

  @override
  String sharedCalendarsExplainBusy(String household) {
    return '$household sees when you\'re busy, never what it is.';
  }

  @override
  String sharedCalendarsExplainDetails(String household) {
    return '$household sees your events\' titles and times. Events marked private still show as busy.';
  }

  @override
  String sharedCalendarsExplainNone(String household) {
    return '$household sees nothing from this calendar.';
  }

  @override
  String get sharedCalendarsAdd => 'Add a calendar';

  @override
  String get sharedCalendarsAddPhone => 'Calendars on this phone';

  @override
  String get sharedCalendarsAddPhoneDesc =>
      'Every account on this phone: Google, iCloud, Outlook and more. Read on the phone; only what you share leaves it.';

  @override
  String get sharedCalendarsAddLinkDesc =>
      'Paste a private iCal link from Google, iCloud or Outlook. Works on every device.';

  @override
  String get sharedCalendarsAddedNotShared =>
      'Calendar added. Choose below what each household sees.';

  @override
  String get sharedCalendarsPhoneDefaultName => 'This phone';

  @override
  String get sharedCalendarsPermissionDeniedTitle => 'Calendar access is off';

  @override
  String get sharedCalendarsPermissionDeniedBody =>
      'To share calendars from this phone, allow mitlist to read your calendars in Settings. Or add a calendar link instead.';

  @override
  String get sharedCalendarsPermissionRestricted =>
      'Calendar access is blocked on this phone (for example by Screen Time or device management). You can add a calendar link instead.';

  @override
  String get sharedCalendarsOpenSettings => 'Open settings';

  @override
  String get sharedCalendarsRenameTitle => 'Rename calendar';

  @override
  String sharedCalendarsRemoveTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String get sharedCalendarsRemoveBody =>
      'Its events disappear from every household calendar. Your calendar itself is not changed.';

  @override
  String get sharedCalendarsUpcomingTitle => 'Upcoming events';

  @override
  String get sharedCalendarsUpcomingIntro =>
      'What housemates see of your next two weeks. Tap an event to hide it or show more or less of it. A repeating event counts as one.';

  @override
  String get sharedCalendarsUpcomingFailed => 'Couldn\'t load upcoming events.';

  @override
  String get sharedCalendarsUpcomingEmpty =>
      'No upcoming events in your shared calendars.';

  @override
  String sharedCalendarsSeesDetails(String households) {
    return '$households: title and time';
  }

  @override
  String sharedCalendarsSeesBusy(String households) {
    return '$households: busy only';
  }

  @override
  String get sharedCalendarsSeesNothing => 'Housemates don\'t see this';

  @override
  String get sharedCalendarsOverrideCalendar => 'Calendar\'s setting';

  @override
  String get sharedCalendarsOverrideHidden => 'Hidden';

  @override
  String get sharedCalendarsOverrideBusy => 'Busy';

  @override
  String get sharedCalendarsOverrideDetails => 'With title';

  @override
  String get sharedCalendarsOverrideCalendarDesc =>
      'Shown as this calendar is shared with each household.';

  @override
  String get sharedCalendarsOverrideHiddenDesc =>
      'No household sees it at all.';

  @override
  String get sharedCalendarsOverrideBusyDesc =>
      'Households that see this calendar see a busy block, no title.';

  @override
  String get sharedCalendarsOverrideDetailsDesc =>
      'Households that see this calendar see the title, even if it\'s private in your calendar.';

  @override
  String get sharedCalendarsEventNoTitle => '(No title)';

  @override
  String sharedCalendarsEventChoice(String choice) {
    return 'Setting: $choice';
  }

  @override
  String get calendarConnectionErrorFetchFailed =>
      'Couldn\'t load this calendar on the last try. We\'ll keep trying.';

  @override
  String get calendarConnectionErrorNotCalendar =>
      'This link no longer returns a calendar. Remove it and add the current link.';

  @override
  String get calendarConnectionErrorTooLarge =>
      'This calendar is too big to sync. Try a link to a smaller calendar.';

  @override
  String get calendarConnectionErrorUnauthorized =>
      'This link no longer works. It may have been reset or removed; add the new link.';

  @override
  String get calendarConnectionErrorOther => 'This calendar couldn\'t sync.';

  @override
  String get calendarLinkSheetTitle => 'Add a calendar link';

  @override
  String get calendarLinkAddAction => 'Calendar link';

  @override
  String get calendarLinkNameHint => 'Optional, e.g. Work';

  @override
  String get calendarLinkUrlLabel => 'Private iCal link';

  @override
  String get calendarLinkUrlHint => 'https:// or webcal://';

  @override
  String get calendarLinkPrivacyNote =>
      'Treat this link like a password: anyone with it can read the calendar. mitlist keeps it encrypted and never shows it again.';

  @override
  String get calendarLinkErrorUrl =>
      'Enter a link that starts with https:// or webcal://.';

  @override
  String get calendarLinkErrorNotCalendar =>
      'That link isn\'t a calendar. Copy the iCal (.ics) address, not the link to the calendar\'s web page.';

  @override
  String get calendarLinkErrorFetch =>
      'We couldn\'t load that calendar. Check the link and that the calendar is still shared or published.';

  @override
  String get calendarLinkStepsTitle => 'Where to find the link';

  @override
  String get calendarLinkStepsGoogleTitle => 'Google Calendar';

  @override
  String get calendarLinkStepsGoogle =>
      'On a computer, open Settings, pick your calendar under \"Settings for my calendars\", then copy \"Secret address in iCal format\" under Integrate calendar.';

  @override
  String get calendarLinkStepsAppleTitle => 'Apple iCloud Calendar';

  @override
  String get calendarLinkStepsApple =>
      'In the Calendar app, tap Calendars, then the info button next to the calendar. Turn on Public Calendar and copy the link. Anyone with the link can see it; on this phone, \"Calendars on this phone\" is more private.';

  @override
  String get calendarLinkStepsOutlookTitle => 'Outlook';

  @override
  String get calendarLinkStepsOutlook =>
      'In Outlook on the web, open Settings > Calendar > Shared calendars, publish the calendar (\"Can view all details\" or \"Can view when I\'m busy\") and copy the ICS link.';

  @override
  String get sharedCalendarsLimitReached =>
      'You\'ve connected 10 calendars, the most there can be. Remove one to add another.';

  @override
  String get calendarWhosAroundFreeAllDay => 'Free all day';

  @override
  String calendarWhosAroundFreeFrom(String time) {
    return 'Free from $time';
  }

  @override
  String calendarWhosAroundBusyUntil(String time) {
    return 'Busy until $time';
  }

  @override
  String calendarWhosAroundBusyFrom(String time) {
    return 'Busy from $time';
  }

  @override
  String get calendarWhosAroundNotSharing => 'Doesn\'t share a calendar';

  @override
  String get calendarWhosAroundEveningAll => 'Everyone\'s free all evening';

  @override
  String get calendarWhosAroundSharersEveningAll =>
      'Everyone who shares is free all evening';

  @override
  String calendarWhosAroundEveningFrom(String time) {
    return 'Everyone\'s free from $time';
  }

  @override
  String calendarWhosAroundSharersEveningFrom(String time) {
    return 'Everyone who shares is free from $time';
  }

  @override
  String calendarWhosAroundEveningBetween(String start, String end) {
    return 'Everyone\'s free $start – $end';
  }

  @override
  String calendarWhosAroundSharersEveningBetween(String start, String end) {
    return 'Everyone who shares is free $start – $end';
  }

  @override
  String get calendarWhosAroundEveningNone =>
      'Not everyone\'s free in the evening';

  @override
  String get calendarWhosAroundSharersEveningNone =>
      'Not everyone who shares is free in the evening';

  @override
  String get calendarWhosAroundTapHint => 'Tap a day to check another one.';

  @override
  String get calendarTourHome =>
      'New: see when everyone\'s around. Open the calendar.';

  @override
  String get calendarTourShare =>
      'Share your calendar here, so the household knows when you\'re busy.';

  @override
  String get calendarTourAdd =>
      'Add your phone\'s calendars or a calendar link. Nothing is shared until you choose.';

  @override
  String get calendarTourChoices =>
      'Choose what each household sees: busy only, or with titles.';

  @override
  String get calendarTourUpcoming =>
      'Hide anything private, one event at a time.';

  @override
  String get coachMarkNext => 'Next';

  @override
  String get coachMarkSkip => 'Skip';

  @override
  String get coachMarkDone => 'Got it';

  @override
  String get sharedCalendarsShowMeHow => 'Show me how';

  @override
  String get sharedCalendarsIosPrivateNote =>
      'iPhone can\'t tell which events are private, so events can show with titles. Hide any event below.';

  @override
  String get sharedCalendarsHideEvent => 'Hide from housemates';

  @override
  String get sharedCalendarsShowAgain => 'Show again';

  @override
  String get sharedCalendarsEventPrivateNote => 'Private in your calendar';

  @override
  String get sharedCalendarsEventFreeNote => 'Marked free in your calendar';

  @override
  String get sharedCalendarsNotSharedAnywhere =>
      'No household sees this calendar.';

  @override
  String get sharedCalendarsSyncedJustNow => 'Synced just now';

  @override
  String get sharedCalendarsSyncedYesterday => 'Synced yesterday';

  @override
  String coachMarkStepLabel(int step, int total) {
    return 'Tip $step of $total';
  }

  @override
  String sharedCalendarsSyncedMinutes(int minutes) {
    return 'Synced $minutes min ago';
  }

  @override
  String sharedCalendarsSyncedHours(int hours) {
    return 'Synced $hours h ago';
  }

  @override
  String sharedCalendarsExplainDetailsNoPrivate(String household) {
    return '$household sees your events\' titles and times.';
  }

  @override
  String get calendarWhosAroundExpand => 'Show everyone\'s times';

  @override
  String get calendarWhosAroundCollapse => 'Show less';

  @override
  String sharedCalendarsSummaryBusy(String household) {
    return '$household: busy only';
  }

  @override
  String sharedCalendarsSummaryDetails(String household) {
    return '$household: with titles';
  }

  @override
  String sharedCalendarsSummaryNone(String household) {
    return '$household: not shared';
  }

  @override
  String get sharedCalendarsSummaryNotShared => 'Not shared';

  @override
  String get sharedCalendarsShowChoices => 'Show sharing choices';

  @override
  String get sharedCalendarsHideChoices => 'Hide sharing choices';

  @override
  String get pinwallPhotoUploading => 'Uploading photo…';

  @override
  String get pinwallPhotoUploadFailed => 'Photo didn\'t upload. Tap to retry.';

  @override
  String get expenseReceiptUploading => 'Uploading receipt…';

  @override
  String get expenseReceiptUploadFailed => 'Receipt didn\'t upload';

  @override
  String needsYouPaidYou(String name, String amount) {
    return '$name paid you $amount';
  }

  @override
  String get needsYouPaidYouDetail => 'Confirm once it has arrived';

  @override
  String needsYouPaidYouConfirmed(String name, String amount) {
    return 'Confirmed: $name paid you $amount';
  }

  @override
  String shoppingTripItemsDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Trip done, $count items',
      one: 'Trip done, $count item',
    );
    return '$_temp0';
  }

  @override
  String scanReviewAddItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Add $count items',
      one: 'Add $count item',
    );
    return '$_temp0';
  }

  @override
  String scanReviewAddItemsToList(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Add $count items to a list',
      one: 'Add $count item to a list',
    );
    return '$_temp0';
  }

  @override
  String get accountDeleteNeedsSync =>
      'Some changes haven’t synced yet. Go online, let them sync, then delete your account.';

  @override
  String get accountLogoutNeedsSync =>
      'Some changes haven’t synced yet. Go online, let them sync, then log out.';

  @override
  String accountFailedChangesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count changes couldn’t be saved',
      one: '1 change couldn’t be saved',
    );
    return '$_temp0';
  }

  @override
  String get accountLogoutFailedChangesBody =>
      'Logging out now loses what couldn’t be saved. Review it to try again or discard it.';

  @override
  String get accountDeleteFailedChangesBody =>
      'Deleting your account now loses what couldn’t be saved. Review it to try again or discard it.';

  @override
  String get accountReviewFailedChanges => 'Review changes';

  @override
  String get accountLogOutAnyway => 'Log out anyway';

  @override
  String get accountGuestLogoutTitle => 'Log out of a guest account?';

  @override
  String get accountGuestLogoutBody =>
      'You can\'t sign back into a guest account. Create an account first to keep your households and everything in them.';

  @override
  String get accountDeleteAnyway => 'Delete anyway';

  @override
  String get pinwallCouldNotMoveNote => 'Couldn\'t move the note.';

  @override
  String get pinwallDeleteNote => 'Delete note';

  @override
  String pinwallPhotosAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos added',
      one: '$count photo added',
    );
    return '$_temp0';
  }

  @override
  String get relativeToday => 'today';

  @override
  String get relativeYesterday => 'yesterday';

  @override
  String relativeDaysAgo(int count) {
    return '$count days ago';
  }

  @override
  String get notifPrefSectionHow => 'How to reach you';

  @override
  String get notifPrefSectionWhat => 'What to tell you about';

  @override
  String get authLoginHeading => 'Welcome back';

  @override
  String get authSignupHeading => 'Create your account';

  @override
  String get mealPlanChangeRecipe => 'Change recipe';

  @override
  String scanReviewAddItemsTo(int count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Add $count items to $list',
      one: 'Add $count item to $list',
    );
    return '$_temp0';
  }

  @override
  String get expenseRowYouPaid => 'You paid';

  @override
  String expenseRowYouOwe(String amount) {
    return 'You owe $amount';
  }

  @override
  String expenseRowYouLent(String amount) {
    return 'You lent $amount';
  }

  @override
  String expenseSettlementPaidYou(String name) {
    return '$name paid you';
  }

  @override
  String expenseSettlementYouPaid(String name) {
    return 'You paid $name';
  }

  @override
  String expenseSuggestYouPay(String name) {
    return 'You pay $name';
  }

  @override
  String expenseSuggestPaysYou(String name) {
    return '$name pays you';
  }

  @override
  String expenseSuggestPays(String payer, String payee) {
    return '$payer pays $payee';
  }

  @override
  String recipeDetailIngredientCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ingredients',
      one: '$count ingredient',
    );
    return '$_temp0';
  }

  @override
  String get expenseRecordShort => 'Record';

  @override
  String get recurringPaused => 'Paused';

  @override
  String get loadErrorExpenses => 'Couldn\'t load expenses';

  @override
  String get loadErrorRecurring => 'Couldn\'t load repeating expenses';

  @override
  String get loadErrorChores => 'Couldn\'t load chores';

  @override
  String get loadErrorCalendar => 'Couldn\'t load the calendar';

  @override
  String get authLoginWrongCredentials => 'Wrong email or password.';

  @override
  String get authTooManyAttempts =>
      'Too many tries. Wait a few minutes, then try again.';

  @override
  String get oauthCancelled => 'Sign-in was cancelled.';

  @override
  String oauthFailed(String provider) {
    return 'Couldn\'t sign in with $provider. Try again, or sign in another way.';
  }

  @override
  String get oauthEmailUnconfirmed =>
      'An account with this email already exists, but its address was never confirmed. Sign in with its email and password instead.';

  @override
  String oauthAccountTaken(String provider) {
    return 'That $provider account already belongs to another mitlist account. Try a different $provider account.';
  }

  @override
  String get sharedCalendarsUnsupported =>
      'This server doesn\'t offer shared calendars yet.';

  @override
  String listItemCheckedToast(String name) {
    return '$name checked off';
  }

  @override
  String listItemRemovedToast(String name) {
    return '$name removed';
  }

  @override
  String runningLowCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count things running low',
      one: '$count thing running low',
    );
    return '$_temp0';
  }

  @override
  String listDetailProgressShort(int done, int total) {
    return '$done of $total';
  }

  @override
  String get pinwallLinkExpenses => 'Expenses';

  @override
  String get pinwallDeleteNoteBody =>
      'Everyone in the household stops seeing it.';

  @override
  String get notificationsRemoved => 'Notification removed';

  @override
  String get choreStarterOpen => 'Pick from common chores';

  @override
  String get choreStarterTitle => 'Set up your home\'s chores';

  @override
  String get choreStarterIntro =>
      'Tick what your home needs. Everyone takes turns, spread over the week, and you can change any of it later.';

  @override
  String choreStarterAdd(num count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Add $countString chores',
      one: 'Add 1 chore',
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
      other: 'Added $countString chores',
      one: 'Added 1 chore',
    );
    return '$_temp0';
  }

  @override
  String get choreAnyoneTitle => 'Whoever gets to it';

  @override
  String get choreDoneLatelyTitle => 'Done lately';

  @override
  String get choreComingTitle => 'Coming up';

  @override
  String get choreWhenNeeded => 'When it’s needed';

  @override
  String get chorePutAwayTitle => 'Put away';

  @override
  String get choreNothingToday => 'Nothing for you today';

  @override
  String choreNothingTodayNext(String chore, String day) {
    return 'Next for you: $chore, $day';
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
      other: '$name did it $daysString days ago',
      one: '$name did it yesterday',
      zero: '$name did it today',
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
      other: '$name did it $weeksString weeks ago',
      one: '$name did it a week ago',
    );
    return '$_temp0';
  }

  @override
  String choreLastDoneByLong(String name) {
    return '$name did it a while ago';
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
      other: 'You did it $daysString days ago',
      one: 'You did it yesterday',
      zero: 'You did it today',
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
      other: 'You did it $weeksString weeks ago',
      one: 'You did it a week ago',
    );
    return '$_temp0';
  }

  @override
  String get choreLastDoneYouLong => 'You did it a while ago';

  @override
  String get choreNotDoneYet => 'Not done yet';

  @override
  String get choreWhyAlwaysYou => 'This one is always yours.';

  @override
  String choreWhyAlways(String name) {
    return '$name always does this one.';
  }

  @override
  String choreWhyRound(String name) {
    return 'It goes round, and now it’s $name.';
  }

  @override
  String get choreWhyLeastYou =>
      'It goes to whoever had the least to do lately. This time that’s you.';

  @override
  String choreWhyLeast(String name) {
    return 'It goes to whoever had the least to do lately. This time that’s $name.';
  }

  @override
  String get choreWhyLotYou => 'It’s drawn by lot, and it fell to you.';

  @override
  String choreWhyLot(String name) {
    return 'It’s drawn by lot, and it fell to $name.';
  }

  @override
  String choreWhyGivenYou(String name) {
    return 'It was $name’s turn and was passed to you.';
  }

  @override
  String choreWhyGiven(String name, String from) {
    return 'It was $from’s turn, now it’s $name’s.';
  }

  @override
  String choreWhyTakenYou(String name) {
    return 'You took this turn over from $name.';
  }

  @override
  String get choreWhyNobody => 'Nobody’s in particular. Whoever has a moment.';

  @override
  String get choreWhyWaiting =>
      'It has waited a while, so it’s for whoever gets to it.';

  @override
  String get choreTurnNotToday => 'Not today?';

  @override
  String get choreTurnTomorrow => 'Tomorrow';

  @override
  String get choreTurnNextTime => 'Not this time';

  @override
  String choreTurnDidItBy(String name) {
    return '$name did it';
  }

  @override
  String choreTurnTakesBy(String name) {
    return '$name takes it';
  }

  @override
  String get choreTurnTake => 'I’ll take it';

  @override
  String get choreTurnPlanLabel => 'Plan';

  @override
  String get chorePutAwayAction => 'Put it away';

  @override
  String get choreTakeUpAction => 'Take it up again';

  @override
  String get chorePutAwayWhy =>
      'Put away for now. Nobody’s turn until you take it up again.';

  @override
  String choreToastGiven(String chore, String name) {
    return '$chore: $name takes it';
  }

  @override
  String choreToastTaken(String chore) {
    return '$chore: you take it';
  }

  @override
  String choreToastMoved(String chore, String day) {
    return '$chore: $day';
  }

  @override
  String choreToastPutAway(String chore) {
    return '$chore is put away';
  }

  @override
  String choreToastTakenUp(String chore) {
    return '$chore is back in the plan';
  }

  @override
  String choreToastDoneBy(String chore, String name) {
    return '$chore: done by $name';
  }

  @override
  String get choreSuppliesRunOut =>
      'Something run out? Tap it and it’s on the list.';

  @override
  String choreSupplyAdded(String supply, String list) {
    return '$supply is on $list';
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
      other: '$countString chores have waited a while.',
      one: '1 chore has waited a while.',
    );
    return '$_temp0';
  }

  @override
  String get choreStartAgain => 'Start again from today';

  @override
  String get choreStartedAgain => 'Spread over the next few days';

  @override
  String choreOfferRhythm(String chore, num days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$chore: done about every $daysString days lately.',
      one: '$chore: done about every day lately.',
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
      other: '$chore: done on a $day the last $timesString times.',
      one: '$chore: done on a $day last time.',
    );
    return '$_temp0';
  }

  @override
  String choreOfferWeekdayYes(String day) {
    return 'Move it to $day';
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
      other: '$chore: you did it the last $timesString times.',
      one: '$chore: you did it last time.',
    );
    return '$_temp0';
  }

  @override
  String get choreOfferMineYes => 'Always me';

  @override
  String choreOfferPutAway(String chore, num weeks) {
    final intl.NumberFormat weeksNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String weeksString = weeksNumberFormat.format(weeks);

    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: '$chore: nobody has needed it for $weeksString weeks.',
      one: '$chore: nobody has needed it for a week.',
    );
    return '$_temp0';
  }

  @override
  String get choreOfferNo => 'Keep it as it is';

  @override
  String choreOfferTaken(String chore) {
    return '$chore: plan changed';
  }

  @override
  String get choreWeeksTitle => 'The last four weeks';

  @override
  String get choreWeeksThis => 'This week';

  @override
  String get choreWeeksEmpty =>
      'Nothing here yet. What gets done shows up with who did it.';

  @override
  String get choreHowOften => 'How often';

  @override
  String get choreOtherRhythm => 'Another rhythm';

  @override
  String get choreWhichDay => 'Day';

  @override
  String get choreCollectionDay => 'Put out on';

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
    return 'It was your turn, now it’s $name’s.';
  }

  @override
  String choreAxisWeeks(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: '$weeks weeks ago',
      one: 'a week ago',
    );
    return '$_temp0';
  }

  @override
  String get choreAxisToday => 'today';

  @override
  String choreShowAll(int count) {
    return 'Show all $count';
  }

  @override
  String get choreTurnOtherDay => 'Another day?';

  @override
  String get choreAroundTitle => 'Around the house';

  @override
  String get choreGiveTo => 'Give it to';

  @override
  String get choreDoneByOther => 'Already done by';

  @override
  String get choreEveryHowMany => 'Every how many';

  @override
  String get expenseEditTitle => 'Edit expense';

  @override
  String get expenseEditAction => 'Edit';

  @override
  String get expenseEditSaved => 'Expense updated';

  @override
  String get expenseEditSplitNeedsServerUpdate =>
      'The split can be changed once this server is updated.';

  @override
  String get balanceExplainTitle => 'How your balance adds up';

  @override
  String get balanceExplainLink => 'See how it adds up';

  @override
  String get balanceExplainEarlier => 'Earlier expenses and payments';

  @override
  String get balanceExplainWaiting => 'Not counted until it syncs';

  @override
  String balanceExplainYouPaidOn(String date) {
    return 'You paid · $date';
  }

  @override
  String balanceExplainPaidOn(String name, String date) {
    return '$name paid · $date';
  }

  @override
  String get balanceExplainEmpty => 'Nothing has moved your balance yet.';

  @override
  String get balanceExplainPooled =>
      'Balances are pooled in the household, so the fewest payments can send your money to someone you never shared a cost with. Everyone still ends up even.';

  @override
  String get expenseCreationSplitLikeLastTime => 'Split like last time';

  @override
  String get splitByItemTitle => 'Split by item';

  @override
  String splitByItemLine(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
    );
    return 'Split by item · $_temp0';
  }

  @override
  String splitByItemLineParts(String parts) {
    return 'Split by item · $parts';
  }

  @override
  String get splitByItemHint =>
      'Tap names to say who each line is for. A line is shared by everyone unless you change it.';

  @override
  String get monthSpendingTitle => 'Spending';

  @override
  String monthSpendingLink(String amount) {
    return 'Spent this month · $amount';
  }

  @override
  String get monthSpendingLinkPlain => 'Spending this month';

  @override
  String monthSpendingLastMonth(String amount) {
    return '$amount the month before';
  }

  @override
  String monthSpendingNothing(String month) {
    return 'Nothing spent in $month';
  }

  @override
  String get monthSpendingPrevious => 'Previous month';

  @override
  String get monthSpendingNext => 'Next month';

  @override
  String repeatingRow(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Repeating · $count bills',
      one: 'Repeating · 1 bill',
    );
    return '$_temp0';
  }

  @override
  String get splitByItemEveryone => 'Everyone';

  @override
  String splitByItemSomeMore(String names, int more) {
    return '$names +$more';
  }

  @override
  String get repeatOfferMonthly => 'Added every month lately';

  @override
  String get repeatOfferWeekly => 'Added every week lately';

  @override
  String get repeatOfferAction => 'Make it repeat';

  @override
  String get repeatOfferDismiss => 'Don\'t suggest for this';

  @override
  String repeatOfferDoneMonthly(String date) {
    return 'Repeats every month from $date';
  }

  @override
  String repeatOfferDoneWeekly(String date) {
    return 'Repeats every week from $date';
  }

  @override
  String get splitByItemHintMany =>
      'Tap a line to choose who it is for. A line is shared by everyone unless you change it.';

  @override
  String get listDetailStartShopping => 'Start shopping';

  @override
  String listShoppingNow(String name) {
    return '$name is shopping now';
  }

  @override
  String listShoppingNowMore(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count others',
      one: '1 other',
    );
    return '$name and $_temp0 are shopping now';
  }

  @override
  String get groceryCategoryPantry => 'Pantry';

  @override
  String get groceryCategoryMeat => 'Meat';

  @override
  String get groceryCategoryDairy => 'Dairy';

  @override
  String get groceryCategoryBeverages => 'Drinks';

  @override
  String get groceryCategoryInternational => 'International';

  @override
  String get groceryCategoryBakery => 'Bakery';

  @override
  String get groceryCategoryProduce => 'Fruit and veg';

  @override
  String get groceryCategorySpreads => 'Spreads';

  @override
  String get groceryCategoryHealth => 'Health';

  @override
  String get groceryCategoryFlowers => 'Flowers';

  @override
  String get groceryCategoryPersonalCare => 'Personal care';

  @override
  String get groceryCategoryFrozen => 'Frozen';

  @override
  String get groceryCategoryBaby => 'Baby';

  @override
  String get groceryCategoryHousehold => 'Household';

  @override
  String get groceryCategoryFish => 'Fish';

  @override
  String get groceryCategorySnacks => 'Snacks';

  @override
  String get groceryCategoryPet => 'Pet';

  @override
  String get mealPlanShopForWeek => 'Shop for this week';

  @override
  String get mealPlanNewListName => 'Groceries';

  @override
  String listPlanItemsInto(int count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items into $list',
      one: '1 item into $list',
    );
    return '$_temp0';
  }

  @override
  String listPlanAlreadyOn(int count) {
    return '$count already on it';
  }

  @override
  String get listPlanProbablyHave => 'Probably have';

  @override
  String get listPlanBoughtToday => 'Bought today';

  @override
  String get listPlanBoughtYesterday => 'Bought yesterday';

  @override
  String listPlanBoughtOn(String weekday) {
    return 'Bought $weekday';
  }

  @override
  String get listPlanStaple => 'Usually in the cupboard';

  @override
  String listPlanSkipped(String recipes) {
    return 'Not read on this device, so left out: $recipes';
  }

  @override
  String listPlanAddButton(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Add $count items',
      one: 'Add 1 item',
      zero: 'Nothing to add',
    );
    return '$_temp0';
  }

  @override
  String listPlanAdded(int count, String list) {
    return '$count added to $list';
  }

  @override
  String listPlanAddedAlready(int count, String list, int already) {
    return '$count added to $list, $already already there';
  }

  @override
  String listPlanAllThere(String list) {
    return 'Everything is already on $list';
  }

  @override
  String get commonOpen => 'Open';

  @override
  String get recipePlanForDinner => 'Plan for dinner';

  @override
  String recipePlanOn(String day) {
    return 'Plan for $day';
  }

  @override
  String get recipePlanDinnerPlanned => 'Dinner planned';

  @override
  String recipePlannedFor(String day) {
    return 'Planned for $day';
  }

  @override
  String get cookModeTimerAlarmChannel => 'Cook mode timers';

  @override
  String cookModeTimerDoneStep(int step, String time) {
    return 'Step $step: $time timer done';
  }

  @override
  String recipeSuggestedTagsFrom(String words) {
    return 'Suggested from $words';
  }

  @override
  String recipeSuggestedTagSemantics(String tag, String words) {
    return 'Suggested tag $tag, from $words';
  }

  @override
  String get recipeSuggestedTagRemove => 'Remove';

  @override
  String recipeDuplicateFound(String title) {
    return '“$title” is already in your recipes.';
  }

  @override
  String get recipeDuplicateOpen => 'Open it';

  @override
  String get needsYouDueTomorrow => 'Due tomorrow';

  @override
  String get needsYouTomorrow => 'Tomorrow';

  @override
  String get needsYouKindBill => 'Bill';

  @override
  String needsYouBillDueToday(String amount) {
    return '$amount · due today';
  }

  @override
  String needsYouBillDueTomorrow(String amount) {
    return '$amount · due tomorrow';
  }

  @override
  String needsYouBillDueOn(String amount, String weekday) {
    return '$amount · due $weekday';
  }

  @override
  String get notificationChoresTodayTitle => 'Your chores today';

  @override
  String notificationChoresTodayBody(String chores) {
    return '$chores';
  }

  @override
  String get aisleVegetables => 'Vegetables';

  @override
  String get aisleFruit => 'Fruit';

  @override
  String get aisleHerbs => 'Herbs';

  @override
  String get aisleMeatAndFish => 'Meat and fish';

  @override
  String get memberSearchHint => 'Find a person';

  @override
  String get memberSearchNoMatch => 'No one by that name';

  @override
  String memberListShowAll(int count) {
    return 'Show all $count';
  }

  @override
  String get memberListShowFewer => 'Show fewer';

  @override
  String sheetGroupSettingsFormerMembersCount(int count) {
    return 'Former members ($count)';
  }

  @override
  String get expenseCreationSplitEveryone => 'Everyone';

  @override
  String get expenseCreationSplitNoOne => 'No one';

  @override
  String calendarWhosAroundOthersNotSharing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more don\'t share a calendar',
      one: '1 more doesn\'t share a calendar',
    );
    return '$_temp0';
  }

  @override
  String get weekStoryTitle => 'Your week at home';

  @override
  String weekStoryLastWeek(String parts) {
    return 'Last week: $parts.';
  }

  @override
  String weekStoryThisWeek(String parts) {
    return 'This week: $parts.';
  }

  @override
  String weekStoryChoresDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chores done',
      one: '1 chore done',
    );
    return '$_temp0';
  }

  @override
  String weekStoryItemsBought(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count things bought',
      one: '1 thing bought',
    );
    return '$_temp0';
  }

  @override
  String weekStoryMealsHad(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count meals on the plan',
      one: '1 meal on the plan',
    );
    return '$_temp0';
  }

  @override
  String weekStoryBillToday(String name) {
    return '$name due today';
  }

  @override
  String weekStoryBillTomorrow(String name) {
    return '$name due tomorrow';
  }

  @override
  String weekStoryBillOn(String name, String day) {
    return '$name due $day';
  }

  @override
  String weekStoryChoresAhead(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chores due',
      one: '1 chore due',
    );
    return '$_temp0';
  }

  @override
  String weekStoryMealsAhead(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count meals planned',
      one: '1 meal planned',
    );
    return '$_temp0';
  }

  @override
  String get weekStoryLastWeekHeader => 'Last week';

  @override
  String get weekStoryThisWeekHeader => 'This week';

  @override
  String get weekStoryQuietWeek => 'A quiet week.';

  @override
  String get weekStoryNothingAhead => 'Nothing planned yet.';

  @override
  String get listNotifyMe => 'Notify me';

  @override
  String listNotifyMeOn(String listName) {
    return 'You\'ll hear when someone adds to $listName';
  }

  @override
  String listNotifyMeOff(String listName) {
    return 'No more notifications from $listName';
  }

  @override
  String get listNotifyMeFailed => 'Couldn\'t change that. Try again.';

  @override
  String notificationListUpdatedSeveralBody(String actorName, int others,
      int count, String listName, String groupName) {
    String _temp0 = intl.Intl.pluralLogic(
      others,
      locale: localeName,
      other: '$others others',
      one: '1 other',
    );
    return '$actorName and $_temp0 added $count items to $listName in $groupName.';
  }

  @override
  String weekStoryGroupTitle(String groupName) {
    return 'Your week in $groupName';
  }

  @override
  String memberStayTooltip(String name) {
    return 'When $name leaves';
  }

  @override
  String get memberStayTitle => 'Staying until';

  @override
  String get memberStayExplain =>
      'For a guest or someone subletting. After their last day they leave the household like anyone who leaves: what they owe or are owed stays and can be settled, and their chores pass on.';

  @override
  String get memberStayPick => 'Pick a day';

  @override
  String get memberStayChange => 'Change day';

  @override
  String get memberStayKeep => 'Not leaving';

  @override
  String memberLeavesOn(String date) {
    return 'Leaves on $date';
  }

  @override
  String memberStaySet(String name, String date) {
    return '$name leaves on $date';
  }

  @override
  String memberStaySetYou(String date) {
    return 'You leave on $date';
  }

  @override
  String memberStayCleared(String name) {
    return '$name is staying';
  }

  @override
  String get memberStayClearedYou => 'You’re staying';

  @override
  String memberStayMany(String names) {
    return 'Leaving soon: $names';
  }

  @override
  String moneyStaySettleYou(String date) {
    return 'You leave on $date. Settle up before you go.';
  }

  @override
  String moneyStaySettleOne(String name, String date) {
    return '$name leaves on $date. Settle up before they go.';
  }

  @override
  String get notificationStayEndingYouTitle => 'Settle up before you go';

  @override
  String notificationStayEndingYouBody(String groupName) {
    return 'Your stay in $groupName ends soon. Check your balance and settle up.';
  }

  @override
  String notificationStayEndingHousemateTitle(String actorName) {
    return 'Settle up with $actorName';
  }

  @override
  String notificationStayEndingHousemateBody(
      String actorName, String groupName) {
    return '$actorName leaves $groupName soon. Settle up before they go.';
  }

  @override
  String notificationMovedOutTitle(String groupName) {
    return 'Moved out of $groupName?';
  }

  @override
  String notificationMovedOutBody(
      String actorName, String groupName, String date) {
    return '$actorName says you moved out of $groupName. You leave on $date unless you still live here.';
  }

  @override
  String notificationMemberClaimTitle(String actorName) {
    return 'Is $actorName here twice?';
  }

  @override
  String notificationMemberClaimBody(
      String actorName, String guestName, String groupName) {
    return '$actorName says the guest account $guestName in $groupName was theirs, on another phone. Say whether that\'s right in the household settings.';
  }

  @override
  String get notificationMemberClaimYouTitle => 'Is this still you?';

  @override
  String notificationMemberClaimYouBody(String actorName, String groupName) {
    return '$actorName says this guest account in $groupName was theirs. If it\'s yours, open mitlist and it stays yours.';
  }

  @override
  String get recurringSplitEveryone => 'Split among everyone living here';

  @override
  String activityAddedManyToList(int count, String list, String when) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count things',
      one: '1 thing',
    );
    return 'Added $_temp0 to $list · $when';
  }

  @override
  String activityTickedOff(String name, String list, String when) {
    return 'Ticked off $name on $list · $when';
  }

  @override
  String activityTickedOffMany(int count, String list, String when) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count things',
      one: '1 thing',
    );
    return 'Ticked off $_temp0 on $list · $when';
  }

  @override
  String activityDeletedExpense(String name, String amount, String when) {
    return 'Deleted $name ($amount) · $when';
  }

  @override
  String activityDeletedExpenseGeneric(String when) {
    return 'Deleted an expense · $when';
  }

  @override
  String activityPaid(String name, String amount, String when) {
    return 'Paid $name $amount · $when';
  }

  @override
  String activityConfirmedPaymentFrom(String amount, String name, String when) {
    return 'Confirmed $amount from $name · $when';
  }

  @override
  String activityConfirmedPaymentTo(String name, String amount, String when) {
    return 'Confirmed paying $name $amount · $when';
  }

  @override
  String activityDeclinedPaymentFrom(String amount, String name, String when) {
    return 'Declined $amount from $name · $when';
  }

  @override
  String activityDeclinedPaymentTo(String name, String amount, String when) {
    return 'Declined paying $name $amount · $when';
  }

  @override
  String get activityYouObject => 'you';

  @override
  String activitySkippedChore(String name, String when) {
    return 'Skipped $name · $when';
  }

  @override
  String activityMovedChore(String name, String day, String when) {
    return 'Moved $name to $day · $when';
  }

  @override
  String activityHandedOnChore(String name, String person, String when) {
    return 'Handed $name to $person · $when';
  }

  @override
  String activityHandedOnChoreToYou(String name, String when) {
    return 'Handed $name to you · $when';
  }

  @override
  String activityPinnedNote(String text, String when) {
    return 'Pinned a note: $text · $when';
  }

  @override
  String activityPinnedNoteGeneric(String when) {
    return 'Pinned a note · $when';
  }

  @override
  String get hubActivitySeeAll => 'See all';

  @override
  String get activityFeedLoadMoreError => 'Couldn\'t load more.';

  @override
  String get tabIntroChoresTurns =>
      'Turns rotate. Whose turn is it to take out the bins?';

  @override
  String get tabIntroChoresSolo =>
      'Chores come round on their own. Start with the bins?';

  @override
  String get tabIntroChoresSoloAction => 'Bins every week';

  @override
  String tabIntroChoresAdded(String chore, String name) {
    return 'Chore added: $chore. $name goes first.';
  }

  @override
  String tabIntroChoresAddedYou(String chore) {
    return 'Chore added: $chore. You go first.';
  }

  @override
  String get tabIntroMoney =>
      'Paid for something for the house? Add it and it splits itself.';

  @override
  String get tabIntroKitchen =>
      'Start with a dinner you often cook: the week\'s plan and the shopping list follow from it.';

  @override
  String get tabIntroCalendar =>
      'Share your calendar to see when everyone\'s around. You choose what they see.';

  @override
  String get coldStartHouseholdName => 'Home';

  @override
  String get coldStartListName => 'Groceries';

  @override
  String get coldStartComposerHint => 'What do you need?';

  @override
  String get coldStartHaveInvite => 'Invite code';

  @override
  String get coldStartSignIn => 'Sign in';

  @override
  String get coldStartOffline =>
      'Saved on this phone. It reaches your household once you\'re online.';

  @override
  String get coldStartRefused =>
      'This list is only on this phone. With an account you keep it and can share it.';

  @override
  String get stapleMilk => 'Milk';

  @override
  String get stapleBread => 'Bread';

  @override
  String get stapleEggs => 'Eggs';

  @override
  String get stapleButter => 'Butter';

  @override
  String get stapleBananas => 'Bananas';

  @override
  String get stapleCoffee => 'Coffee';

  @override
  String listStapleAdd(String item) {
    return 'Add $item';
  }

  @override
  String get haveInviteTitle => 'I have an invite';

  @override
  String get haveInviteContinue => 'Continue';

  @override
  String joinPreviewHousehold(String household, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count people',
      one: '1 person',
    );
    return 'You\'re about to join $household · $_temp0';
  }

  @override
  String joinPreviewInviter(String inviter, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count people',
      one: '1 person',
    );
    return 'You\'re about to join $inviter\'s household · $_temp0';
  }

  @override
  String get shareCopied => 'Copied. Paste it into a message.';

  @override
  String get shareCopyByHand => 'Copy this and send it';

  @override
  String listShareHeader(String list) {
    return 'On our $list list:';
  }

  @override
  String listShareMore(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '…and $count more',
      one: '…and 1 more',
    );
    return '$_temp0';
  }

  @override
  String listShareJoin(String link) {
    return 'Add to it with me on mitlist: $link';
  }

  @override
  String listShareSpokenCode(String code) {
    return 'Or open mitlist and type the code $code.';
  }

  @override
  String get yourNameTitle => 'What should they call you?';

  @override
  String get yourNameBody =>
      'Your housemates see this name next to what you add.';

  @override
  String get yourNameSave => 'Continue';

  @override
  String inviteCodeScreenTitle(String household) {
    return 'Join $household';
  }

  @override
  String get inviteCodeScreenSay =>
      'Scan this, or type these letters in mitlist:';

  @override
  String get inviteCodeScreenType => 'Scan this, or type this code in mitlist:';

  @override
  String get inviteCodeScreenValid => 'Good for 48 hours.';

  @override
  String saveAccountTitle(String household) {
    return 'Keep $household safe';
  }

  @override
  String get saveAccountBody =>
      'Save your account so you can get back in on a new phone. Your lists stay as they are.';

  @override
  String get handoverTitle => 'mitlist on another device';

  @override
  String get handoverPageTitle => 'Another device';

  @override
  String handoverRowValue(String name) {
    return 'Your phone or computer, and you stay $name';
  }

  @override
  String handoverIntroPhoneBrowser(String name) {
    return 'Get the app, then come back here and open it. You go on as $name, with everything you have here.';
  }

  @override
  String handoverIntroScan(String name) {
    return 'Scan this with your phone’s camera. You go on there as $name, with everything you have here.';
  }

  @override
  String handoverIntroApp(String address, String signIn, String device) {
    return 'On a computer, open $address, choose “$signIn” and then “$device”, and type this code.';
  }

  @override
  String get handoverOtherPhone => 'On another phone, scan it with the camera.';

  @override
  String get handoverGetApp => 'Get the app';

  @override
  String handoverOpenApp(String name) {
    return 'Open the app as $name';
  }

  @override
  String handoverTypeCode(String signIn, String device) {
    return 'Or open the app, choose “$signIn” and then “$device”, and type this code:';
  }

  @override
  String handoverOnce(String time) {
    return 'It works once, until $time. Show it to nobody else: whoever uses it is you.';
  }

  @override
  String get handoverRanOut => 'This code has run out.';

  @override
  String get handoverNewCode => 'New code';

  @override
  String handoverTaken(String name) {
    return 'You are $name on your other device too.';
  }

  @override
  String handoverNotYou(String button) {
    return 'Was that not you? Choose “$button”.';
  }

  @override
  String get signOutOthers => 'Sign out everywhere else';

  @override
  String get signOutOthersBody =>
      'Every other phone and browser you use mitlist in is signed out at once. This one stays signed in.';

  @override
  String get signOutOthersGuest =>
      'To come back there, you need a new code from here.';

  @override
  String get signOutOthersDone => 'Signed out everywhere else';

  @override
  String handoverAskTitle(String name) {
    return 'Go on as $name?';
  }

  @override
  String get handoverAskTitlePlain => 'Go on here?';

  @override
  String handoverAskWith(String households) {
    return 'With $households, just as on your other device.';
  }

  @override
  String handoverAskButton(String name) {
    return 'Go on as $name';
  }

  @override
  String get handoverAskButtonPlain => 'Go on here';

  @override
  String handoverNotYours(String name) {
    return 'Not $name? Then don’t go on: ask $name for an invite.';
  }

  @override
  String get handoverLeavesList =>
      'The list you started on this device goes. It was never saved to an account.';

  @override
  String handoverLeavesAccount(String other) {
    return '$other is signed in here now and will be signed out.';
  }

  @override
  String handoverAlready(String name) {
    return 'You are $name here already.';
  }

  @override
  String get handoverOpen => 'Open mitlist';

  @override
  String get handoverGoneTitle => 'This code no longer works';

  @override
  String handoverGoneBody(String page) {
    return 'A code works once, for ten minutes. Get a new one on the other device: open You there, then “$page”.';
  }

  @override
  String get handoverUseCode => 'Code from your other device';

  @override
  String handoverUseCodeHint(String page) {
    return 'On the device where you use mitlist, open You, then “$page”.';
  }

  @override
  String get saveAccountInApp => 'Go on in the app';

  @override
  String saveAccountLine(String household) {
    return 'Keep $household safe: save your account';
  }

  @override
  String get saveAccountAction => 'Save account';

  @override
  String get inviteExpiredNewCode => 'I have a newer code';

  @override
  String get inviteExpiredOwnList => 'Start a list of my own';

  @override
  String guestBackTitle(String name) {
    return 'Welcome back, $name';
  }

  @override
  String get guestBackBody =>
      'You were here without an account, so this device can’t sign you in again. Open an invite from your household, or type a code from another device where you use mitlist.';

  @override
  String get guestBackEnterCode => 'Enter a code';

  @override
  String sameNameAsk(String name) {
    return 'There’s already a $name here. Was that you, on another device?';
  }

  @override
  String get sameNameNo => 'No, someone else';

  @override
  String saveAccountLineBrowser(String name) {
    return 'Only this browser knows you’re $name. Save your account so you can always get back in.';
  }

  @override
  String get saveAccountBodyBrowser =>
      'A browser can forget you, for example when its data is cleared. With a saved account you always get back in. Your lists stay as they are.';

  @override
  String listShareWaiting(String day) {
    return 'Nobody has joined yet. The link you sent works until $day.';
  }

  @override
  String get listShareRanOut =>
      'Nobody joined, and the link you sent has run out. Send a new one?';

  @override
  String get listShareAgain => 'Share again';

  @override
  String listPeopleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count people share this list',
      one: 'Just you here',
    );
    return '$_temp0';
  }

  @override
  String get listStartedJustNow => 'just now';

  @override
  String listStartedMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count min ago',
      one: '1 min ago',
    );
    return '$_temp0';
  }

  @override
  String listStartedHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours ago',
      one: '1 hour ago',
    );
    return '$_temp0';
  }

  @override
  String listStartedDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
      one: 'yesterday',
    );
    return '$_temp0';
  }

  @override
  String listStartedWhen(String when) {
    return 'Started $when';
  }

  @override
  String listStartedBy(String name, String when) {
    return '$name started this list · $when';
  }

  @override
  String listStartedByYou(String when) {
    return 'You started this list · $when';
  }

  @override
  String get listSomeone => 'Someone';

  @override
  String listMemberJoined(String name) {
    return '$name joined';
  }

  @override
  String listMemberJoinedAdded(String name, String item) {
    return '$name joined · added $item';
  }

  @override
  String listNotifyAsk(String name, String item) {
    return '$name added $item. Hear about changes like this?';
  }

  @override
  String listNotifyAskSomeone(String item) {
    return 'Someone added $item. Hear about changes like this?';
  }

  @override
  String get listNotifyAskYes => 'Turn on notifications';

  @override
  String get listShareLine =>
      'Who do you live with? Share this list with them.';

  @override
  String get listShareAction => 'Share this list';

  @override
  String get listShowCodeAction => 'Show a code';

  @override
  String get listShareJustMe => 'Just me';

  @override
  String get listShareJustMeDone =>
      'Got it. To share it later, open the list menu.';

  @override
  String get listSignInInsteadTitle => 'Sign in to another account?';

  @override
  String get listSignInInsteadBody =>
      'This list belongs to the guest account you\'re using now. Signing in leaves it behind.';

  @override
  String get listSplitShopLine => 'Split this shop with the household?';

  @override
  String get listSplitShopAction => 'Split it';

  @override
  String listNameAsk(String name) {
    return 'Your housemates see you as $name.';
  }

  @override
  String get listNameAskAction => 'Add your name';

  @override
  String movedOutAskLine(String name, String date) {
    return '$name says you moved out. You leave on $date';
  }

  @override
  String get movedOutAskStillHere => 'I still live here';

  @override
  String get movedOutAskConfirm => 'That\'s right';

  @override
  String get movedOutStillHereDone => 'Got it: you still live here';

  @override
  String movedOutSheetTitle(String name) {
    return 'Did $name move out?';
  }

  @override
  String movedOutSheetBody(String name, String date) {
    return '$name is told and has 7 days to answer “I still live here”. Without an answer, $date is their last day.';
  }

  @override
  String get movedOutSheetMoney =>
      'What they owe or are owed stays with them, and they can still settle up.';

  @override
  String get movedOutSheetConfirm => 'Yes, moved out';

  @override
  String movedOutAskedToast(String name, String date) {
    return '$name has until $date to answer';
  }

  @override
  String get movedOutWithdraw => 'Take back';

  @override
  String movedOutWithdrawnToast(String name) {
    return '$name stays';
  }

  @override
  String get memberRestoreAction => 'Put back';

  @override
  String memberRestoredToast(String name) {
    return '$name is back';
  }

  @override
  String memberLastHere(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Last here $count days ago',
      one: 'Last here yesterday',
    );
    return '$_temp0';
  }

  @override
  String memberMovedIn(String month) {
    return 'Moved in $month';
  }

  @override
  String memberAskedMovedOut(String date) {
    return 'Moved out? Leaves on $date';
  }

  @override
  String get memberMovedOutAction => 'Moved out';

  @override
  String formerMoneyTitle(String name) {
    return 'Your money with $name';
  }

  @override
  String get formerMoneyIntro =>
      'You no longer live here. You still see what you owe and are owed, and can settle up.';

  @override
  String get formerMoneyPayments => 'Payments';

  @override
  String get formerMoneyExpenses => 'Expenses you\'re in';

  @override
  String get formerHouseholdsSection => 'Households you left';

  @override
  String activityRemovedMember(String person, String when) {
    return 'Removed $person · $when';
  }

  @override
  String activityRestoredMember(String person, String when) {
    return 'Put $person back · $when';
  }

  @override
  String activityAskedMovedOut(String person, String when) {
    return 'Said $person moved out · $when';
  }

  @override
  String activityAskedMovedOutYou(String when) {
    return 'Said you moved out · $when';
  }

  @override
  String activityStillLivesHere(String when) {
    return 'Still living here · $when';
  }

  @override
  String activityMovedOutWithdrawn(String person, String when) {
    return '$person stays after all · $when';
  }

  @override
  String activityHouseholdRenamed(String name, String when) {
    return 'Renamed the household to $name · $when';
  }

  @override
  String activityHouseholdEdited(String when) {
    return 'Changed the household\'s settings · $when';
  }

  @override
  String activitySectionEdited(String name, String when) {
    return 'Changed the section $name · $when';
  }

  @override
  String get memberClaimAction => 'That was me';

  @override
  String get memberClaimTakeBack => 'Take back';

  @override
  String get memberClaimReview => 'Review';

  @override
  String get memberClaimMineWaiting =>
      'You said this was you, a housemate confirms it';

  @override
  String memberClaimMineOn(String date) {
    return 'You said this was you, yours on $date';
  }

  @override
  String memberClaimTheirs(String person) {
    return '$person says this was them';
  }

  @override
  String memberClaimLine(String person, String guest) {
    return '$person says the guest account $guest was theirs, on another phone.';
  }

  @override
  String thatWasMeTitle(String guest) {
    return 'Was $guest you?';
  }

  @override
  String thatWasMeConfirmTitle(String person) {
    return 'Is $person here twice?';
  }

  @override
  String thatWasMeIntro(String guest) {
    return 'If you used mitlist as $guest on another phone, everything $guest did here becomes yours.';
  }

  @override
  String thatWasMeConfirmIntro(String person, String guest) {
    return '$person says the guest account $guest was theirs, on another phone. If that’s right, everything done with it here becomes $person’s.';
  }

  @override
  String get thatWasMeMovesLabel => 'What moves';

  @override
  String thatWasMeItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count things on lists',
      one: '1 thing on a list',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeExpenses(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count expenses',
      one: '1 expense',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeChores(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chores to do',
      one: '1 chore to do',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeRecipes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recipes',
      one: '1 recipe',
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
  String get thatWasMeNothing => 'Nothing yet besides their place here';

  @override
  String thatWasMeBalanceOwed(String guest, String amount) {
    return '$guest is owed $amount';
  }

  @override
  String thatWasMeBalanceOwes(String guest, String amount) {
    return '$guest owes $amount';
  }

  @override
  String thatWasMeBalanceEven(String guest) {
    return '$guest is settled up';
  }

  @override
  String get thatWasMeBalanceNoteYou =>
      'That is added to your balance. Payments between you two are dropped.';

  @override
  String thatWasMeBalanceNoteThem(String person) {
    return 'That is added to $person’s balance. Payments between the two are dropped.';
  }

  @override
  String thatWasMeMovedInYou(String date) {
    return 'You count as moved in since $date.';
  }

  @override
  String thatWasMeMovedInThem(String person, String date) {
    return '$person counts as moved in since $date.';
  }

  @override
  String thatWasMeWaits(String guest) {
    return 'A housemate confirms it. If $guest uses mitlist again, it is cancelled.';
  }

  @override
  String thatWasMeCompletesOn(String date, String guest) {
    return 'It happens on $date unless $guest uses mitlist again.';
  }

  @override
  String thatWasMeEarlier(String name) {
    return '$name (before)';
  }

  @override
  String get thatWasMeNoUndo => 'This can’t be undone.';

  @override
  String get thatWasMeYes => 'Yes, that was me';

  @override
  String thatWasMeConfirmYes(String person) {
    return 'Yes, it was $person';
  }

  @override
  String get thatWasMeConfirmNo => 'No';

  @override
  String get thatWasMeAskedToast => 'Your housemates are asked';

  @override
  String thatWasMePairToast(String date) {
    return 'It happens on $date';
  }

  @override
  String thatWasMeMergedToast(String person) {
    return 'Now one account: $person';
  }

  @override
  String get thatWasMeRefusedToast => 'Nothing changes';

  @override
  String get thatWasMeTakenBackToast => 'Taken back';

  @override
  String thatWasMeSeenRecently(String guest) {
    return '$guest used mitlist in the last hour, so it is still in use.';
  }

  @override
  String thatWasMeReturned(String guest) {
    return '$guest used mitlist since, so it is someone else.';
  }

  @override
  String thatWasMeRefusedRecently(String guest) {
    return 'A housemate said no about $guest recently. You can ask again in a month.';
  }

  @override
  String activityClaimedMember(String person, String when) {
    return '“That was me”: $person · $when';
  }

  @override
  String activityMergedMember(String person, String when) {
    return 'The same person as $person · $when';
  }

  @override
  String get accountGuestSaveRow => 'Save your account';

  @override
  String get accountSwitchHousehold => 'Switch household';

  @override
  String get accountNotificationsRow => 'Notifications';

  @override
  String get accountConnectionsRow => 'Connections';

  @override
  String get accountAccountSection => 'Account';

  @override
  String get accountYourDataRow => 'Your data';

  @override
  String get accountYourDataRowValue => 'Export, privacy, delete account';

  @override
  String get accountYourDataTitle => 'Your data';

  @override
  String get accountAboutSupportRow => 'About and support';

  @override
  String householdChoreZonesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count zones',
      one: '1 zone',
      zero: 'None yet',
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
      zero: 'None yet',
    );
    return '$_temp0';
  }

  @override
  String momentListFinished(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'All $count done.',
      two: 'Both done.',
      one: 'That was the last one.',
    );
    return '$_temp0';
  }

  @override
  String momentListFinishedWith(num count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'All $count done, between you and $name.',
      two: 'Both done, between you and $name.',
      one: 'Done, between you and $name.',
    );
    return '$_temp0';
  }

  @override
  String momentListFinishedTogether(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'All $count done, between you all.',
      two: 'Both done, between you all.',
      one: 'Done, between you all.',
    );
    return '$_temp0';
  }

  @override
  String momentTripFinished(num count, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count things',
      one: 'one thing',
    );
    return 'That\'s the shop: $_temp0, $total.';
  }

  @override
  String momentTripFinishedNoTotal(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count things',
      one: 'one thing',
    );
    return 'That\'s the shop: $_temp0.';
  }

  @override
  String momentScanAdded(num count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count things went on $list.',
      one: 'One thing went on $list.',
    );
    return '$_temp0';
  }

  @override
  String momentTickedBy(String item, String name) {
    return '$item, ticked by $name';
  }

  @override
  String get momentDayToday => 'today';

  @override
  String get momentDayTomorrow => 'tomorrow';

  @override
  String get momentChoresWeekDone => 'Everything done this week.';

  @override
  String momentChoreDoneBy(String chore, String name) {
    return '$chore, done by $name';
  }

  @override
  String momentBalanceEven(String name) {
    return 'You and $name are even.';
  }

  @override
  String get momentBalanceEvenAll => 'You’re even with everyone.';

  @override
  String momentPaidYou(String name, String amount) {
    return '$name paid you $amount';
  }

  @override
  String get momentCookFirst => 'First time anyone made this here.';

  @override
  String momentCookTimes(String nth) {
    return 'Cooked here for the $nth time.';
  }

  @override
  String momentCookedOn(String date) {
    return 'Cooked $date';
  }

  @override
  String momentDinnersPlanned(String day) {
    return 'Dinners planned to $day.';
  }

  @override
  String get momentKeepsakeMonth => 'One month here.';

  @override
  String momentKeepsakeYears(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count years here.',
      one: 'A year here.',
    );
    return '$_temp0';
  }

  @override
  String momentKeepsakeCooks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cooked here $count times.',
      one: 'Cooked here once.',
    );
    return '$_temp0';
  }

  @override
  String get momentKeepsakeTakeDown => 'Take it down';

  @override
  String get momentPinned => 'Pinned.';

  @override
  String momentPinnedBy(String name) {
    return '$name pinned this.';
  }

  @override
  String momentMovedBy(String name) {
    return '$name moved this.';
  }

  @override
  String momentLineForMeal(String day, String recipe) {
    return 'for $day’s $recipe';
  }

  @override
  String momentLineForMealToday(String recipe) {
    return 'for today’s $recipe';
  }

  @override
  String momentMealAllIn(String day, String recipe) {
    return 'Everything for $day’s $recipe is in.';
  }

  @override
  String momentMealAllInToday(String recipe) {
    return 'Everything for today’s $recipe is in.';
  }

  @override
  String get momentMealAllInLabel => 'Everything for it is in';

  @override
  String momentLeftoversOffer(String recipe) {
    return '$recipe leftovers for lunch?';
  }

  @override
  String get momentLeftoversPlan => 'Plan for lunch';

  @override
  String momentShopInBalance(String list, String day) {
    return '+ $list, $day';
  }

  @override
  String momentReceiptTicked(num count, String list, String amount) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'The receipt ticked $count things on $list and split $amount.',
      one: 'The receipt ticked one thing on $list and split $amount.',
    );
    return '$_temp0';
  }

  @override
  String momentReceiptTickedLists(num count, String amount) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'The receipt ticked $count things off the lists and split $amount.',
      one: 'The receipt ticked one thing off the lists and split $amount.',
    );
    return '$_temp0';
  }

  @override
  String get momentSuppliesIn => 'Supplies are in';

  @override
  String momentRippleRotaFrom(String name, String day) {
    return '$name’s on the rota from $day.';
  }

  @override
  String momentRippleRotaNow(String name) {
    return '$name’s on the rota now.';
  }

  @override
  String momentRippleTurnsPassed(String name) {
    return '$name’s turns go to the rest of you now.';
  }

  @override
  String momentRippleAwayLater(String name, String start, String end) {
    return '$name’s away $start – $end. Their turns go to the rest of you.';
  }

  @override
  String momentRippleAway(String name, String date) {
    return '$name’s away till $date. Their turns go to the rest of you.';
  }

  @override
  String momentRippleBillsJoin(String name) {
    return 'Repeating bills include $name from the next one.';
  }

  @override
  String momentRippleBillsLeave(String name) {
    return 'Repeating bills go on without $name from the next one.';
  }

  @override
  String get listItemTickedByReceipt => 'Ticked by the receipt';

  @override
  String get listItemReceiptOpen => 'Open the expense';

  @override
  String momentAwayHandedDay(String name, String day) {
    return '$name’s away, this one’s yours till $day.';
  }

  @override
  String momentAwayHandedDate(String name, String date) {
    return '$name’s away, this one’s yours till $date.';
  }

  @override
  String get momentAwayBack => 'Your turns are yours again.';

  @override
  String get errorServerOlder =>
      'This server runs an older mitlist than the app. Ask whoever runs it to update it.';

  @override
  String get errorAppOlder =>
      'This server runs a newer mitlist than the app. Update the app.';

  @override
  String get serverOlderNote =>
      'Older than this app, so some things are missing until it is updated';

  @override
  String get serverAppOlderNote => 'Newer than this app: update the app';

  @override
  String connectTitle(String host) {
    return 'Use $host?';
  }

  @override
  String get connectInvite => 'You’re invited to a household there.';

  @override
  String connectBody(String current) {
    return 'This is a mitlist server. The app will use it instead of $current.';
  }

  @override
  String get connectBodyFirst =>
      'This is a mitlist server. The app will use it.';

  @override
  String connectSignedIn(String current) {
    return 'You are signed out of $current on this phone. What you have there stays there.';
  }

  @override
  String connectGuest(String current) {
    return 'You use $current without an account, so you can’t get back to your lists there afterwards.';
  }

  @override
  String connectNeedsHttps(String url) {
    return 'The phone app only uses addresses that start with https://. Open $url in your phone’s browser instead.';
  }

  @override
  String get connectButton => 'Connect';

  @override
  String get connectPhoneTitle => 'mitlist on your phone';

  @override
  String get connectPhoneScan =>
      'Get the mitlist app from the App Store or Google Play. Then scan this with your phone’s camera.';

  @override
  String get connectPhoneScanHttp =>
      'Scan this with your phone’s camera to open mitlist in its browser. The phone app needs an address that starts with https://.';

  @override
  String get connectPhoneHere =>
      'Get the mitlist app from the App Store or Google Play, then come back here and open it. It will use this server.';

  @override
  String get connectStayInBrowser => 'Continue in the browser';

  @override
  String get serverScanButton => 'Scan a code';

  @override
  String get serverStatusTitle => 'Your server';

  @override
  String get serverStatusAllWell => 'All is well.';

  @override
  String serverStatusToLookAt(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count things need you.',
      one: 'One thing needs you.',
    );
    return '$_temp0';
  }

  @override
  String get serverStatusOnlyYou => 'Only you see this page.';

  @override
  String get serverStatusFailed => 'Could not ask the server.';

  @override
  String get serverBackupNow => 'Back up now';

  @override
  String get serverBackupStarted => 'Backup started.';

  @override
  String get serverBackupRefused =>
      'The backup could not start. Run ./mitlist backup on the server: it says why.';

  @override
  String get serverCheckAddress => 'Address';

  @override
  String serverAddressOk(String url) {
    return 'People open mitlist at $url.';
  }

  @override
  String serverAddressUnreachable(String url) {
    return 'The server cannot open $url itself. If it opens on a phone without Wi-Fi, all is well. If not, check MITLIST_URL.';
  }

  @override
  String serverAddressOther(String url) {
    return 'Something else answers at $url. Check MITLIST_URL and where the address points.';
  }

  @override
  String get serverCheckHttps => 'HTTPS';

  @override
  String get serverHttpsNone =>
      'Off. The phone app, the camera and notifications need it. Tailscale is the quickest way.';

  @override
  String get serverHttpsBad =>
      'The certificate is not valid. Look at the proxy or tunnel that makes it.';

  @override
  String serverHttpsSoon(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other:
          'The certificate ends in $days days and was not renewed. Look at what makes it.',
      one:
          'The certificate ends tomorrow and was not renewed. Look at what makes it.',
    );
    return '$_temp0';
  }

  @override
  String get serverCheckLive => 'Live updates';

  @override
  String get serverLiveOk => 'Changes reach other phones at once.';

  @override
  String get serverLiveBuffered =>
      'The proxy in front holds changes back. Turn its response buffering off.';

  @override
  String get serverCheckDatabase => 'Database';

  @override
  String serverDatabaseOk(String size) {
    return 'Working, $size.';
  }

  @override
  String get serverDatabaseDown =>
      'Not working. Run ./mitlist doctor on the server.';

  @override
  String get serverCheckStorage => 'Photos and disk';

  @override
  String serverStorageOk(String size) {
    return '$size free.';
  }

  @override
  String serverStorageLow(String size) {
    return 'Only $size free. Make some room on the server.';
  }

  @override
  String get serverStorageS3 => 'In your S3 storage.';

  @override
  String get serverStorageOff =>
      'Photos cannot be saved. Run ./mitlist doctor on the server.';

  @override
  String get serverCheckBackup => 'Backups';

  @override
  String serverBackupOk(String when, String size) {
    return 'Last one $when, $size. Copy the backups folder to another machine now and then.';
  }

  @override
  String get serverBackupRunning => 'Being made now.';

  @override
  String get serverBackupNone => 'None yet. The first is made tonight.';

  @override
  String serverBackupOld(String when) {
    return 'The last one is from $when. Make one now to see what is wrong.';
  }

  @override
  String get serverBackupFailed =>
      'The last one failed. Run ./mitlist backup on the server: it says why.';

  @override
  String get serverBackupOff => 'Off. Nothing would be left if the disk broke.';

  @override
  String get serverCheckVersion => 'Version';

  @override
  String serverVersionCurrent(String version) {
    return '$version, the newest.';
  }

  @override
  String serverVersionNewer(String version, String latest) {
    return '$version. $latest is out: run ./mitlist update on the server.';
  }

  @override
  String get serverCheckClock => 'Clock';

  @override
  String serverClockWrong(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other:
          '$minutes minutes off, so sign-ins and reminders go wrong. Turn on automatic time on the server.',
      one:
          'One minute off, so sign-ins and reminders go wrong. Turn on automatic time on the server.',
    );
    return '$_temp0';
  }

  @override
  String get serverCheckMail => 'Email';

  @override
  String get serverMailOff =>
      'Off. A forgotten password can only be reset on the server.';

  @override
  String get serverMailFailed =>
      'The mail server refuses. Check the SMTP lines in .env.';

  @override
  String get serverCheckPhonePush => 'Phone notifications';

  @override
  String get serverPhonePushOff =>
      'Off. PUSH_RELAY_URL in .env turns them on, the guide says how.';

  @override
  String get serverPhonePushDown =>
      'The relay does not answer right now. Nothing to do unless it lasts.';

  @override
  String get serverCheckWebPush => 'Browser notifications';

  @override
  String get serverNeedsHttps => 'Off until there is HTTPS.';

  @override
  String serverMailDown(String when, String why) {
    return 'No email has gone out since $when. $why';
  }

  @override
  String serverPushDown(String when, String why) {
    return 'Notifications have not gone out since $when. $why';
  }

  @override
  String serverStorageDown(String when, String why) {
    return 'Photos have not been saved since $when. $why';
  }

  @override
  String get serverCheckSignin => 'Google and Apple';

  @override
  String serverSigninDown(String provider, String when, String why) {
    return 'Nobody can sign in with $provider since $when. $why';
  }

  @override
  String get serverCheckPeople => 'Getting in';

  @override
  String serverPeopleGuests(String when) {
    return 'Since $when hardly anyone gets in as a guest. Try it on a phone.';
  }

  @override
  String serverPeopleSignin(String when) {
    return 'Since $when hardly anyone gets signed in. Try it yourself.';
  }

  @override
  String serverPeopleCodes(String when) {
    return 'Since $when hardly anyone gets through with an emailed code. Check that email arrives, also under spam.';
  }

  @override
  String serverPeoplePhotos(String when) {
    return 'Since $when hardly any photo arrives. Try adding one.';
  }

  @override
  String serverPeoplePushes(String when) {
    return 'Since $when hardly any notification reaches a phone. Run ./mitlist doctor on the server.';
  }

  @override
  String get serverCheckJobs => 'Work it does by itself';

  @override
  String serverJobFailing(String job, String when) {
    return '$job has not worked since $when. The server\'s log says why.';
  }

  @override
  String get serverCheckHelpers => 'Other services';

  @override
  String serverHelperGuestCheck(String when, String why) {
    return 'New guests cannot be checked since $when, so none can start. $why';
  }

  @override
  String serverHelperRecipes(String when, String why) {
    return 'Some recipe links cannot be read since $when. $why';
  }

  @override
  String serverHelperRates(String when, String why) {
    return 'No exchange rates since $when. $why';
  }

  @override
  String serverHelperReports(String when, String why) {
    return 'Error reports have not arrived since $when. $why';
  }

  @override
  String serverHelperWidgets(String when, String why) {
    return 'iPhone widgets are not refreshed since $when. $why';
  }

  @override
  String get serverWhyKey =>
      'Its key or password is not accepted: put a new one in .env.';

  @override
  String get serverWhyAccount =>
      'The account there is paused or not allowed to do this: look at it.';

  @override
  String get serverWhyLimit => 'Its limit is used up, or the disk is full.';

  @override
  String get serverWhySilent =>
      'It does not answer. Nothing to do unless it lasts.';

  @override
  String get serverWhyDoctor => 'Run ./mitlist doctor on the server.';

  @override
  String get serverCheckSignup => 'New accounts';

  @override
  String get serverSignupOpen =>
      'Anyone who can open the address can make one.';

  @override
  String get serverSignupInvite => 'Only for people someone invited.';

  @override
  String get serverSignupClosed => 'Nobody new can make one.';

  @override
  String get serverCheckOn => 'On.';

  @override
  String get serverCheckOff => 'Off.';

  @override
  String get serverCheckUnknown => 'Could not be checked right now.';

  @override
  String get outboxOpThankForChore => 'Say thanks';

  @override
  String get choreNoteEmpty => 'What needs doing at your place?';

  @override
  String choreNoteMine(String chores) {
    return 'You’ve got $chores today.';
  }

  @override
  String choreNoteStill(String chores) {
    return 'You’ve still got $chores.';
  }

  @override
  String choreNoteJust(String chores) {
    return 'Just $chores left.';
  }

  @override
  String get choreNoteFinished => 'That’s you done for today.';

  @override
  String get choreNoteNothing => 'Nothing for you today.';

  @override
  String get choreNoteCalm => 'Nothing to do today.';

  @override
  String choreNoteHas(String name, String chores) {
    return '$name’s got $chores.';
  }

  @override
  String choreNoteOn(String name, String chores) {
    return '$name’s on $chores now.';
  }

  @override
  String choreNoteDid(String name, String chores) {
    return '$name did $chores.';
  }

  @override
  String choreNoteFree(String name) {
    return '$name’s got nothing today.';
  }

  @override
  String choreNoteAnyone(String chores) {
    return 'Anyone can take $chores.';
  }

  @override
  String choreNoteAwayDay(int count, String name, String day, String chores) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$name’s away till $day, so $chores are with you.',
      one: '$name’s away till $day, so $chores is with you.',
    );
    return '$_temp0';
  }

  @override
  String choreNoteAwayDate(int count, String name, String date, String chores) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$name’s away till $date, so $chores are with you.',
      one: '$name’s away till $date, so $chores is with you.',
    );
    return '$_temp0';
  }

  @override
  String choreNoteOthers(int open, int done) {
    return 'Everyone else: $open to do, $done done.';
  }

  @override
  String choreNoteOthersOpen(int open) {
    return 'Everyone else: $open to do.';
  }

  @override
  String get choreNoteOthersDone => 'Everyone else is done.';

  @override
  String get choreNoteOthersFree => 'Everyone else has nothing today.';

  @override
  String choreNoteThanks(String name, String chores) {
    return '$name says thanks for $chores';
  }

  @override
  String choreNoteAnd(String first, String last, String sound) {
    return '$first and $last';
  }

  @override
  String choreNoteMore(int count) {
    return '$count more';
  }

  @override
  String get choreNoteHint =>
      'Tap to cross off. Drag to hand over. Hold for more.';

  @override
  String get choreNoteHintAlone => 'Tap to cross off. Hold for more.';

  @override
  String get choreThanks => 'Thanks';

  @override
  String choreThanksFor(String name, String chore) {
    return 'Thank $name for $chore';
  }

  @override
  String choreNoteParts(int done, int total) {
    return '$done of $total subtasks done';
  }

  @override
  String choreNoteGive(String name) {
    return 'Give it to $name';
  }

  @override
  String get choreNoteOpen => 'More';

  @override
  String get chorePiled => 'It’s piled up a bit.';

  @override
  String choreDidFor(String name, String other) {
    return '$name, for $other';
  }

  @override
  String choreDidForYou(String name) {
    return '$name, for you';
  }

  @override
  String choreYouDidFor(String other) {
    return 'You, for $other';
  }

  @override
  String choreThanksFrom(String names) {
    return 'Thanks from $names';
  }

  @override
  String get choreLatelyEmpty => 'Nothing here yet.';

  @override
  String get choreWhyRoundYou => 'It goes round, and now it’s you.';

  @override
  String get choreComingEmpty => 'Nothing else coming up.';

  @override
  String get choreWhoAlwaysYou => 'Always you';

  @override
  String chorePutOutOn(String day) {
    return 'Put out on $day';
  }

  @override
  String get choreSuppliesLead => 'Supplies:';

  @override
  String get choreAddSupply => 'Add a supply';
}
