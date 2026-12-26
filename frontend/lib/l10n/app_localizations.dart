import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_de.dart';
import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_fr.dart';
import 'app_localizations_nl.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('de'),
    Locale('en'),
    Locale('es'),
    Locale('fr'),
    Locale('nl')
  ];

  /// Generic cancel button
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// Generic delete button
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get commonDelete;

  /// Generic retry button
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get commonRetry;

  /// Generic save button
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get commonSave;

  /// Generic back button tooltip
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get commonBack;

  /// Generic close button tooltip
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get commonClose;

  /// Generic dismiss label for optional prompts such as paywalls
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get commonNotNow;

  /// Generic done/ready label
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get commonDone;

  /// Generic undo action label
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get commonUndo;

  /// Generic add button
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get commonAdd;

  /// Generic confirm button
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get commonConfirm;

  /// Generic search tooltip/label
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get commonSearch;

  /// Generic remove button
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get commonRemove;

  /// Generic dismiss button
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get commonDismiss;

  /// Generic clear/reset button
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get commonClear;

  /// Generic change/switch action
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get commonChange;

  /// Generic create button
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get commonCreate;

  /// Generic rename action
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get commonRename;

  /// Generic archive action
  ///
  /// In en, this message translates to:
  /// **'Archive'**
  String get commonArchive;

  /// Generic options menu tooltip
  ///
  /// In en, this message translates to:
  /// **'Options'**
  String get commonOptions;

  /// Generic name field label
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get commonName;

  /// Generic description field label
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get commonDescription;

  /// Generic copy action
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get commonCopy;

  /// Generic list name input label
  ///
  /// In en, this message translates to:
  /// **'List name'**
  String get commonListName;

  /// Generic saving-in-progress button text
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get commonSaving;

  /// Generic adding-in-progress button text
  ///
  /// In en, this message translates to:
  /// **'Adding…'**
  String get commonAdding;

  /// Generic deleting-in-progress button text
  ///
  /// In en, this message translates to:
  /// **'Deleting…'**
  String get commonDeleting;

  /// Empty state when user has no household
  ///
  /// In en, this message translates to:
  /// **'No household yet'**
  String get commonNoHousehold;

  /// Description shown when no household exists
  ///
  /// In en, this message translates to:
  /// **'Create or join a household before adding items.'**
  String get commonCreateJoinHousehold;

  /// Button to navigate to household management
  ///
  /// In en, this message translates to:
  /// **'Go to households'**
  String get commonGoToHouseholds;

  /// Generic error title
  ///
  /// In en, this message translates to:
  /// **'Something went wrong'**
  String get commonSomethingWentWrong;

  /// Generic load failure message
  ///
  /// In en, this message translates to:
  /// **'Failed to load. Please try again.'**
  String get commonFailedToLoad;

  /// Hint to check network connectivity
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again.'**
  String get commonCheckConnection;

  /// Button to clear active search filter
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get commonClearSearch;

  /// Member count with plural forms
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} member} other{{count} members}}'**
  String commonMember(num count);

  /// Item count with plural forms
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} item} other{{count} items}}'**
  String commonItemCount(num count);

  /// Account integrations page title
  ///
  /// In en, this message translates to:
  /// **'Integrations'**
  String get integrationsTitle;

  /// Home Assistant integration name
  ///
  /// In en, this message translates to:
  /// **'Home Assistant'**
  String get homeAssistantTitle;

  /// Home Assistant integration summary
  ///
  /// In en, this message translates to:
  /// **'Connect your household to dashboards, voice control, and automations.'**
  String get homeAssistantDescription;

  /// Home Assistant connection list heading
  ///
  /// In en, this message translates to:
  /// **'Connections'**
  String get homeAssistantConnections;

  /// Empty state for Home Assistant connections
  ///
  /// In en, this message translates to:
  /// **'No Home Assistant connections yet.'**
  String get homeAssistantNoConnections;

  /// Create a Home Assistant credential button
  ///
  /// In en, this message translates to:
  /// **'Create connection'**
  String get homeAssistantCreateConnection;

  /// Home Assistant connection name field
  ///
  /// In en, this message translates to:
  /// **'Connection name'**
  String get homeAssistantConnectionName;

  /// Home Assistant connection name hint
  ///
  /// In en, this message translates to:
  /// **'Home Assistant'**
  String get homeAssistantConnectionNameHint;

  /// Household permission selection heading
  ///
  /// In en, this message translates to:
  /// **'Households'**
  String get homeAssistantHouseholds;

  /// Integration permissions heading
  ///
  /// In en, this message translates to:
  /// **'Permissions'**
  String get homeAssistantPermissions;

  /// Integration write permission toggle
  ///
  /// In en, this message translates to:
  /// **'Allow Home Assistant to make changes'**
  String get homeAssistantWriteAccess;

  /// Integration finance permission toggle
  ///
  /// In en, this message translates to:
  /// **'Include financial data'**
  String get homeAssistantFinanceAccess;

  /// One-time integration token dialog title
  ///
  /// In en, this message translates to:
  /// **'Connection token'**
  String get homeAssistantTokenTitle;

  /// One-time integration token warning
  ///
  /// In en, this message translates to:
  /// **'Copy this token into Home Assistant now. For security, mitlist cannot show it again.'**
  String get homeAssistantTokenBody;

  /// Confirmation after copying integration token
  ///
  /// In en, this message translates to:
  /// **'Connection token copied'**
  String get homeAssistantTokenCopied;

  /// Revoke Home Assistant connection action
  ///
  /// In en, this message translates to:
  /// **'Revoke connection'**
  String get homeAssistantRevoke;

  /// Revoke Home Assistant connection confirmation
  ///
  /// In en, this message translates to:
  /// **'This immediately disconnects Home Assistant. You can create a new connection later.'**
  String get homeAssistantRevokeConfirm;

  /// Revoked integration credential status
  ///
  /// In en, this message translates to:
  /// **'Revoked'**
  String get homeAssistantRevoked;

  /// Integration credential has not been used
  ///
  /// In en, this message translates to:
  /// **'Never used'**
  String get homeAssistantNeverUsed;

  /// Integration credential last-use time
  ///
  /// In en, this message translates to:
  /// **'Last used {date}'**
  String homeAssistantLastUsed(String date);

  /// Validation for Home Assistant household scopes
  ///
  /// In en, this message translates to:
  /// **'Select at least one household.'**
  String get homeAssistantSelectHousehold;

  /// Successful Home Assistant credential revocation
  ///
  /// In en, this message translates to:
  /// **'Home Assistant connection revoked'**
  String get homeAssistantRevokedSuccess;

  /// Home Assistant connection loading failure
  ///
  /// In en, this message translates to:
  /// **'Could not load Home Assistant connections.'**
  String get homeAssistantLoadFailed;

  /// Integration credential access summary
  ///
  /// In en, this message translates to:
  /// **'Read only'**
  String get homeAssistantReadOnly;

  /// Integration credential access summary
  ///
  /// In en, this message translates to:
  /// **'Read and write'**
  String get homeAssistantReadWrite;

  /// The brand's line (D-118), under the name on the welcome screen and in About. Keep the full stop
  ///
  /// In en, this message translates to:
  /// **'The trick to living together.'**
  String get welcomeTagline;

  /// Secondary sign-in button on the welcome screen
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get welcomeSignIn;

  /// Loading label shown while guest account is being created
  ///
  /// In en, this message translates to:
  /// **'Setting up...'**
  String get welcomeGuestLoading;

  /// Ghost button to continue without an account
  ///
  /// In en, this message translates to:
  /// **'Continue as guest'**
  String get welcomeContinueAsGuest;

  /// Headline on the invite-accept welcome card
  ///
  /// In en, this message translates to:
  /// **'You\'re invited'**
  String get welcomeInviteHeadline;

  /// Subtitle on the invite-accept welcome card
  ///
  /// In en, this message translates to:
  /// **'Join the household to share lists, chores, and money.'**
  String get welcomeInviteSubtitle;

  /// Footnote below the guest button: guest mode is the full app, an account is only needed to keep data long-term
  ///
  /// In en, this message translates to:
  /// **'No sign-up needed. Add an account later to keep your data.'**
  String get welcomeGuestFootnote;

  /// AppBar title for the household hub screen
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get hubAppBarTitle;

  /// Bottom sheet title for household switcher
  ///
  /// In en, this message translates to:
  /// **'Households'**
  String get hubHouseholdsSheetTitle;

  /// Semantics label for switching households
  ///
  /// In en, this message translates to:
  /// **'Switch to {name}'**
  String hubSwitchToHousehold(String name);

  /// Button to create a new household
  ///
  /// In en, this message translates to:
  /// **'Create household'**
  String get hubCreateHousehold;

  /// Button to join an existing household
  ///
  /// In en, this message translates to:
  /// **'Join household'**
  String get hubJoinHousehold;

  /// Button to invite someone to the household
  ///
  /// In en, this message translates to:
  /// **'Invite to household'**
  String get hubInviteToHousehold;

  /// Button to open household settings
  ///
  /// In en, this message translates to:
  /// **'Household settings'**
  String get hubHouseholdSettings;

  /// FAB text and tooltip for quick-add action
  ///
  /// In en, this message translates to:
  /// **'Quick add'**
  String get hubQuickAdd;

  /// Home could not load the household: the title over Check your connection and Retry
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your household'**
  String get hubLoadErrorTitle;

  /// Tooltip for the calendar icon button
  ///
  /// In en, this message translates to:
  /// **'Calendar'**
  String get hubCalendarTooltip;

  /// AppBar title for the groups/landing screen
  ///
  /// In en, this message translates to:
  /// **'My households'**
  String get myHouseholdsTitle;

  /// Button tooltip to join via invite code
  ///
  /// In en, this message translates to:
  /// **'Join with code'**
  String get groupsJoinWithCode;

  /// Error message when household list fails
  ///
  /// In en, this message translates to:
  /// **'Failed to load households'**
  String get groupsFailedLoad;

  /// Error when pagination fails
  ///
  /// In en, this message translates to:
  /// **'Failed to load more households'**
  String get groupsFailedMore;

  /// Empty state when no households exist
  ///
  /// In en, this message translates to:
  /// **'No households yet'**
  String get groupsEmptyTitle;

  /// Empty state description for no households
  ///
  /// In en, this message translates to:
  /// **'Create one to start organizing your home.'**
  String get groupsEmptyDesc;

  /// Button to create first household
  ///
  /// In en, this message translates to:
  /// **'Create household'**
  String get groupsCreateHousehold;

  /// AppBar title for chores screen
  ///
  /// In en, this message translates to:
  /// **'Chores'**
  String get choreAppBarTitle;

  /// Menu item / button that opens the chore zones editor
  ///
  /// In en, this message translates to:
  /// **'Manage zones'**
  String get choreManageZones;

  /// FAB text and tooltip to add a chore
  ///
  /// In en, this message translates to:
  /// **'Add chore'**
  String get choreAddChore;

  /// FAB text when no household exists
  ///
  /// In en, this message translates to:
  /// **'Households'**
  String get choreAddHouseholds;

  /// Empty state when no household
  ///
  /// In en, this message translates to:
  /// **'No household yet'**
  String get choreNoHouseholdTitle;

  /// Empty description when no household
  ///
  /// In en, this message translates to:
  /// **'Create or join a household before adding chores.'**
  String get choreNoHouseholdDesc;

  /// Navigate to household management
  ///
  /// In en, this message translates to:
  /// **'Go to households'**
  String get choreGoToHouseholds;

  /// Empty state when household has no chores
  ///
  /// In en, this message translates to:
  /// **'No chores yet'**
  String get choreNoChoresTitle;

  /// Description for no chores empty state
  ///
  /// In en, this message translates to:
  /// **'Track repeating household tasks. Assign them to anyone in your group.'**
  String get choreNoChoresDesc;

  /// CTA button to add first chore
  ///
  /// In en, this message translates to:
  /// **'Add a chore'**
  String get choreAddAChore;

  /// Section header for this week's chores
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get choreSectionThisWeek;

  /// Section header for future chores
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get choreSectionLater;

  /// Snackbar when a chore is marked done
  ///
  /// In en, this message translates to:
  /// **'{choreTitle} done'**
  String choreDoneSnackbar(String choreTitle);

  /// Ledger: unknown member did it
  ///
  /// In en, this message translates to:
  /// **'Someone'**
  String get choreLedgerSomeone;

  /// Toast: chore rescheduled to tomorrow
  ///
  /// In en, this message translates to:
  /// **'{choreTitle} moved to tomorrow'**
  String choreMovedToTomorrowSnackbar(String choreTitle);

  /// Toast: the last completion or skip of a chore was undone
  ///
  /// In en, this message translates to:
  /// **'{choreTitle} is open again'**
  String choreUndoneSnackbar(String choreTitle);

  /// Who-picker: whole household rotates
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get choreWhoEveryone;

  /// Who-picker hint: single fixed owner
  ///
  /// In en, this message translates to:
  /// **'Always {name}'**
  String choreWhoAlways(String name);

  /// Who-picker hint: rotation over a subset
  ///
  /// In en, this message translates to:
  /// **'Rotates between the {count} people you picked.'**
  String choreWhoAmongSelected(int count);

  /// Label for the rotation-policy chips
  ///
  /// In en, this message translates to:
  /// **'Order'**
  String get choreWhoOrderLabel;

  /// Error snackbar when chore completion fails
  ///
  /// In en, this message translates to:
  /// **'Failed to complete chore. Please try again.'**
  String get choreFailedComplete;

  /// Error snackbar when undoing chore fails
  ///
  /// In en, this message translates to:
  /// **'Failed to undo chore execution. Please try again.'**
  String get choreFailedUndo;

  /// Error snackbar when subtask update fails
  ///
  /// In en, this message translates to:
  /// **'Failed to update subtask. Please try again.'**
  String get choreFailedUpdateSubtask;

  /// Error snackbar when subtask creation fails
  ///
  /// In en, this message translates to:
  /// **'Failed to add subtask. Please try again.'**
  String get choreFailedAddSubtask;

  /// Snackbar when trying to add supplies without a list
  ///
  /// In en, this message translates to:
  /// **'Create a shopping list first.'**
  String get choreCreateListFirst;

  /// Error when adding supplies fails
  ///
  /// In en, this message translates to:
  /// **'Failed to add supplies. Please try again.'**
  String get choreFailedAddSupplies;

  /// Error when rescheduling chore fails
  ///
  /// In en, this message translates to:
  /// **'Failed to reschedule chore. Please try again.'**
  String get choreFailedReschedule;

  /// Chore status label: completed
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get choreStatusDone;

  /// Label when it's the current user's turn
  ///
  /// In en, this message translates to:
  /// **'Your turn'**
  String get choreYourTurn;

  /// Label when it's another member's turn
  ///
  /// In en, this message translates to:
  /// **'{name}\'s turn'**
  String choreSomeonesTurn(String name);

  /// Inline notice when a background refresh fails but cached chores are shown
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh. Showing saved chores.'**
  String get choreRefreshFailed;

  /// Supply count label (1)
  ///
  /// In en, this message translates to:
  /// **'{count} supply'**
  String choreSupplySingular(num count);

  /// Supply count label (2+)
  ///
  /// In en, this message translates to:
  /// **'{count} supplies'**
  String choreSupplyPlural(num count);

  /// Hourly recurrence label
  ///
  /// In en, this message translates to:
  /// **'Hourly'**
  String get choreFrequencyHourly;

  /// Daily recurrence label
  ///
  /// In en, this message translates to:
  /// **'Daily'**
  String get choreFrequencyDaily;

  /// Weekly recurrence label
  ///
  /// In en, this message translates to:
  /// **'Weekly'**
  String get choreFrequencyWeekly;

  /// Monthly recurrence label
  ///
  /// In en, this message translates to:
  /// **'Monthly'**
  String get choreFrequencyMonthly;

  /// Yearly recurrence label
  ///
  /// In en, this message translates to:
  /// **'Yearly'**
  String get choreFrequencyYearly;

  /// As-needed frequency label
  ///
  /// In en, this message translates to:
  /// **'As needed'**
  String get choreFrequencyAsNeeded;

  /// One-off frequency label
  ///
  /// In en, this message translates to:
  /// **'One-off'**
  String get choreFrequencyOneOff;

  /// How often a chore comes back, in hours (may have one decimal when it is an average)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Every hour} other{Every {count} hours}}'**
  String choreEveryHours(num count);

  /// How often a chore comes back, in days
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Every day} other{Every {count} days}}'**
  String choreEveryDays(num count);

  /// How often a chore comes back, in weeks
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Every week} other{Every {count} weeks}}'**
  String choreEveryWeeks(num count);

  /// How often a chore comes back, in months
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Every month} other{Every {count} months}}'**
  String choreEveryMonths(num count);

  /// How often a chore comes back, in years
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Every year} other{Every {count} years}}'**
  String choreEveryYears(num count);

  /// Semantics: toggle chore done
  ///
  /// In en, this message translates to:
  /// **'Mark {title} as done'**
  String choreMarkDone(String title);

  /// Bottom sheet title for chore creation
  ///
  /// In en, this message translates to:
  /// **'Add chore'**
  String get choreCreationTitle;

  /// Bottom sheet title and detail-sheet button when editing an existing chore
  ///
  /// In en, this message translates to:
  /// **'Edit chore'**
  String get choreEditTitle;

  /// Toast shown after a chore edit is saved
  ///
  /// In en, this message translates to:
  /// **'Chore updated'**
  String get choreEditSaved;

  /// Input hint for chore name
  ///
  /// In en, this message translates to:
  /// **'Chore name'**
  String get choreCreationNameHint;

  /// Label for zone selector
  ///
  /// In en, this message translates to:
  /// **'Zone'**
  String get choreCreationZoneLabel;

  /// Hint under the zone chips in the chore creation sheet
  ///
  /// In en, this message translates to:
  /// **'Long-press a zone to remove it'**
  String get choreCreationZoneManageHint;

  /// Confirm dialog title for removing a household chore zone
  ///
  /// In en, this message translates to:
  /// **'Remove zone?'**
  String get choreCreationRemoveZoneTitle;

  /// Confirm dialog body for removing a household chore zone
  ///
  /// In en, this message translates to:
  /// **'{zone} will no longer be offered when adding a chore. Chores already in it keep it.'**
  String choreCreationRemoveZoneBody(String zone);

  /// Toggle to show more chore options
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get choreCreationMoreOptions;

  /// Label for assignee selector
  ///
  /// In en, this message translates to:
  /// **'Who'**
  String get choreCreationAssignLabel;

  /// Rotation assignment mode
  ///
  /// In en, this message translates to:
  /// **'Take turns'**
  String get choreCreationAssignTakeTurns;

  /// Least-done assignment mode
  ///
  /// In en, this message translates to:
  /// **'Least done'**
  String get choreCreationAssignLeastDone;

  /// Alphabetical assignment mode
  ///
  /// In en, this message translates to:
  /// **'Alphabetical'**
  String get choreCreationAssignAlphabetical;

  /// Random assignment mode
  ///
  /// In en, this message translates to:
  /// **'Random'**
  String get choreCreationAssignRandom;

  /// Description of rotation assignment
  ///
  /// In en, this message translates to:
  /// **'Rotates to the next person each time.'**
  String get choreCreationAssignHintTurns;

  /// Description of alphabetical assignment
  ///
  /// In en, this message translates to:
  /// **'Goes in alphabetical order of names.'**
  String get choreCreationAssignHintAlpha;

  /// Description of least-done assignment
  ///
  /// In en, this message translates to:
  /// **'Goes to whoever has done it least.'**
  String get choreCreationAssignHintLeast;

  /// Description of random assignment
  ///
  /// In en, this message translates to:
  /// **'Picks someone at random each time.'**
  String get choreCreationAssignHintRandom;

  /// Toggle to log without marking complete
  ///
  /// In en, this message translates to:
  /// **'Log when done, don\'t tick off'**
  String get choreCreationLogWhenDone;

  /// Helper text for log-only toggle
  ///
  /// In en, this message translates to:
  /// **'Records the date without marking it complete. Good for tasks you want a history of.'**
  String get choreCreationLogWhenDoneHelper;

  /// Toggle for roll-over behavior
  ///
  /// In en, this message translates to:
  /// **'Roll over if missed'**
  String get choreCreationRollOver;

  /// Helper text for roll-over toggle
  ///
  /// In en, this message translates to:
  /// **'If nobody gets to it, it moves on to its next day instead of waiting.'**
  String get choreCreationRollOverHelper;

  /// Placeholder for chore notes field
  ///
  /// In en, this message translates to:
  /// **'Notes (optional): steps, reminders, anything useful'**
  String get choreCreationNotesHint;

  /// Snackbar when chore is created
  ///
  /// In en, this message translates to:
  /// **'Chore added'**
  String get choreCreationChoreAdded;

  /// Snackbar when creating chore without household
  ///
  /// In en, this message translates to:
  /// **'Create or join a household first.'**
  String get choreCreationJoinFirst;

  /// Monday abbreviation
  ///
  /// In en, this message translates to:
  /// **'Mon'**
  String get choreDayMon;

  /// Tuesday abbreviation
  ///
  /// In en, this message translates to:
  /// **'Tue'**
  String get choreDayTue;

  /// Wednesday abbreviation
  ///
  /// In en, this message translates to:
  /// **'Wed'**
  String get choreDayWed;

  /// Thursday abbreviation
  ///
  /// In en, this message translates to:
  /// **'Thu'**
  String get choreDayThu;

  /// Friday abbreviation
  ///
  /// In en, this message translates to:
  /// **'Fri'**
  String get choreDayFri;

  /// Saturday abbreviation
  ///
  /// In en, this message translates to:
  /// **'Sat'**
  String get choreDaySat;

  /// Sunday abbreviation
  ///
  /// In en, this message translates to:
  /// **'Sun'**
  String get choreDaySun;

  /// Section header for subtasks
  ///
  /// In en, this message translates to:
  /// **'Subtasks'**
  String get choreDetailSubtasks;

  /// Placeholder for new subtask input
  ///
  /// In en, this message translates to:
  /// **'New subtask'**
  String get choreDetailNewSubtask;

  /// Section header for supplies
  ///
  /// In en, this message translates to:
  /// **'Supplies'**
  String get choreDetailSupplies;

  /// Button to mark chore as done
  ///
  /// In en, this message translates to:
  /// **'Mark done'**
  String get choreDetailMarkDone;

  /// Button to undo most recent completion
  ///
  /// In en, this message translates to:
  /// **'Undo the last turn'**
  String get choreDetailUndoLast;

  /// Dialog title for deleting chore
  ///
  /// In en, this message translates to:
  /// **'Delete chore'**
  String get choreDetailDeleteTitleDialog;

  /// Dialog body for chore deletion
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete this chore and its history.'**
  String get choreDetailDeleteBody;

  /// Tooltip for deleting a subtask
  ///
  /// In en, this message translates to:
  /// **'Delete subtask'**
  String get choreDetailDeleteSubtask;

  /// Toggle subtask to undone
  ///
  /// In en, this message translates to:
  /// **'Mark subtask as not done'**
  String get choreDetailSubtaskMarkNotDone;

  /// Toggle subtask to done
  ///
  /// In en, this message translates to:
  /// **'Mark subtask as done'**
  String get choreDetailSubtaskMarkDone;

  /// AppBar title for recipes/kitchen screen
  ///
  /// In en, this message translates to:
  /// **'Kitchen'**
  String get recipeAppBarTitle;

  /// TextField hint for recipe search
  ///
  /// In en, this message translates to:
  /// **'Recipe, tag, ingredient'**
  String get recipeSearchHint;

  /// Disabled menu item for sort label
  ///
  /// In en, this message translates to:
  /// **'Sort recipes'**
  String get recipeSortLabel;

  /// Sort by newest
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get recipeSortNewest;

  /// Sort by oldest
  ///
  /// In en, this message translates to:
  /// **'Oldest'**
  String get recipeSortOldest;

  /// Sort alphabetically
  ///
  /// In en, this message translates to:
  /// **'A-Z'**
  String get recipeSortAZ;

  /// Sort option: recipes the household cooked most first
  ///
  /// In en, this message translates to:
  /// **'Most cooked'**
  String get recipeSortMostCooked;

  /// Library row: the household cooked this at least three times in twelve weeks
  ///
  /// In en, this message translates to:
  /// **'Favourite'**
  String get recipeFavourite;

  /// How often the household cooked a recipe
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Cooked once} other{Cooked {count} times}}'**
  String recipeCookedCount(int count);

  /// After the cook count: when it was last cooked; when is recipeCookedDaysAgo or similar
  ///
  /// In en, this message translates to:
  /// **'last {when}'**
  String recipeCookedLast(String when);

  /// When a recipe was last cooked, in days
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =0{today} =1{yesterday} other{{days} days ago}}'**
  String recipeCookedDaysAgo(int days);

  /// When a recipe was last cooked, in weeks
  ///
  /// In en, this message translates to:
  /// **'{weeks, plural, =1{a week ago} other{{weeks} weeks ago}}'**
  String recipeCookedWeeksAgo(int weeks);

  /// When a recipe was last cooked, in months
  ///
  /// In en, this message translates to:
  /// **'{months, plural, =1{a month ago} other{{months} months ago}}'**
  String recipeCookedMonthsAgo(int months);

  /// FAB text and tooltip to add recipe
  ///
  /// In en, this message translates to:
  /// **'Add recipe'**
  String get recipeAddRecipe;

  /// Error when recipes fail to load
  ///
  /// In en, this message translates to:
  /// **'Your kitchen didn\'t load'**
  String get recipeFailedLoad;

  /// Error when recipe pagination fails
  ///
  /// In en, this message translates to:
  /// **'The rest of your recipes didn\'t load'**
  String get recipeFailedMore;

  /// Empty state title for no recipes
  ///
  /// In en, this message translates to:
  /// **'Build your kitchen'**
  String get recipeBuildKitchen;

  /// Empty state description for no recipes
  ///
  /// In en, this message translates to:
  /// **'Import recipes, group cookbooks, plan meals, and turn the week into a shopping list.'**
  String get recipeBuildKitchenDesc;

  /// Empty state title when a search or filter excludes every recipe
  ///
  /// In en, this message translates to:
  /// **'No recipes match'**
  String get recipeNoMatchTitle;

  /// Empty state description when a search or filter excludes every recipe
  ///
  /// In en, this message translates to:
  /// **'Try a different search or filter.'**
  String get recipeNoMatchDesc;

  /// Button that clears the active search and filter to show every recipe
  ///
  /// In en, this message translates to:
  /// **'Show all recipes'**
  String get recipeShowAllRecipes;

  /// Header count label when filtered
  ///
  /// In en, this message translates to:
  /// **'{visible} of {total, plural, =1{{total} recipe} other{{total} recipes}}'**
  String recipeCountLabel(num visible, num total);

  /// Filter chip: all recipes
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get recipeFilterAll;

  /// Filter chip: shared recipes
  ///
  /// In en, this message translates to:
  /// **'Shared'**
  String get recipeFilterShared;

  /// Filter chip: private recipes
  ///
  /// In en, this message translates to:
  /// **'Private'**
  String get recipeFilterPrivate;

  /// Semantics label for recipe image
  ///
  /// In en, this message translates to:
  /// **'Image of {title}'**
  String recipeImageSemantics(String title);

  /// Cooking time display
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String recipeMinLabel(num minutes);

  /// Servings display
  ///
  /// In en, this message translates to:
  /// **'Serves {servings}'**
  String recipeServesLabel(num servings);

  /// Icon button tooltip: add ingredients to list
  ///
  /// In en, this message translates to:
  /// **'Add to list'**
  String get recipeAddToList;

  /// Secondary button: add only the recipe ingredients not already on the list
  ///
  /// In en, this message translates to:
  /// **'Add only what\'s missing'**
  String get recipeAddOnlyMissing;

  /// Snackbar after adding only missing ingredients
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Nothing missing — you\'re all set} =1{{count} missing item added} other{{count} missing items added}}'**
  String recipeAddMissingAdded(num count);

  /// Cookbooks screen title
  ///
  /// In en, this message translates to:
  /// **'Cookbooks'**
  String get cookbooksTitle;

  /// Cookbooks empty state title
  ///
  /// In en, this message translates to:
  /// **'No cookbooks yet'**
  String get cookbooksEmptyTitle;

  /// Cookbooks empty state description
  ///
  /// In en, this message translates to:
  /// **'Group your recipes into cookbooks to find them faster.'**
  String get cookbooksEmptyDesc;

  /// Create cookbook button
  ///
  /// In en, this message translates to:
  /// **'New cookbook'**
  String get cookbooksAdd;

  /// New cookbook sheet title
  ///
  /// In en, this message translates to:
  /// **'New cookbook'**
  String get cookbooksSheetTitle;

  /// Cookbook name field label
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get cookbooksFieldName;

  /// Cookbook name validation message
  ///
  /// In en, this message translates to:
  /// **'Enter a cookbook name'**
  String get cookbooksValidationName;

  /// Cookbook create error snackbar
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t create cookbook'**
  String get cookbooksCouldNotCreate;

  /// Cookbook rename error snackbar
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t rename cookbook'**
  String get cookbooksCouldNotRename;

  /// Cookbook delete error snackbar
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete cookbook'**
  String get cookbooksCouldNotDelete;

  /// Delete cookbook confirm title
  ///
  /// In en, this message translates to:
  /// **'Delete cookbook?'**
  String get cookbooksDeleteTitle;

  /// Delete cookbook confirm body
  ///
  /// In en, this message translates to:
  /// **'This removes the cookbook. Your recipes stay in your kitchen.'**
  String get cookbooksDeleteBody;

  /// Recipe count on a cookbook row
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No recipes} =1{{count} recipe} other{{count} recipes}}'**
  String cookbooksRecipeCount(num count);

  /// Cookbooks no-household description
  ///
  /// In en, this message translates to:
  /// **'Join or create a household to build cookbooks.'**
  String get cookbooksNoHouseholdDesc;

  /// Cookbook detail empty state title
  ///
  /// In en, this message translates to:
  /// **'No recipes here yet'**
  String get cookbookDetailEmptyTitle;

  /// Cookbook detail empty state description
  ///
  /// In en, this message translates to:
  /// **'Add recipes to this cookbook to see them here.'**
  String get cookbookDetailEmptyDesc;

  /// Add recipes to cookbook button
  ///
  /// In en, this message translates to:
  /// **'Add recipes'**
  String get cookbookDetailAddRecipes;

  /// Add recipes to cookbook sheet title
  ///
  /// In en, this message translates to:
  /// **'Add recipes'**
  String get cookbookAddRecipesSheetTitle;

  /// Remove recipe from cookbook action
  ///
  /// In en, this message translates to:
  /// **'Remove from cookbook'**
  String get cookbookRemoveRecipe;

  /// Snackbar after removing a recipe from a cookbook
  ///
  /// In en, this message translates to:
  /// **'Removed from cookbook'**
  String get cookbookRecipeRemoved;

  /// Snackbar after adding recipes to a cookbook
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} recipe added} other{{count} recipes added}}'**
  String cookbookRecipesAdded(num count);

  /// Rating value and count
  ///
  /// In en, this message translates to:
  /// **'{rating} ({count})'**
  String recipeRatingLabel(String rating, num count);

  /// AppBar title for recipe creation
  ///
  /// In en, this message translates to:
  /// **'New recipe'**
  String get recipeCreationTitle;

  /// Headline for recipe creation start
  ///
  /// In en, this message translates to:
  /// **'Start your recipe'**
  String get recipeCreationStartHeadline;

  /// Recipe form: folds notes, times, servings, tags and nutrition away
  ///
  /// In en, this message translates to:
  /// **'More details'**
  String get recipeCreationMoreDetails;

  /// Card title: import from URL
  ///
  /// In en, this message translates to:
  /// **'Paste a link or recipe'**
  String get recipeCreationImportURL;

  /// Card subtitle: import from URL
  ///
  /// In en, this message translates to:
  /// **'Paste a link, a video\'s caption or a recipe someone sent you'**
  String get recipeCreationImportURLDesc;

  /// Card title: type recipe manually
  ///
  /// In en, this message translates to:
  /// **'Type it in'**
  String get recipeCreationTypeItIn;

  /// Card subtitle: type manually
  ///
  /// In en, this message translates to:
  /// **'Start with a title and add ingredients later'**
  String get recipeCreationTypeItInDesc;

  /// Recipe creation entry card: read a recipe from a photo
  ///
  /// In en, this message translates to:
  /// **'Read a photo'**
  String get recipeCreationFromPhoto;

  /// Card subtitle: photo of a recipe card or cookbook page, read on-device
  ///
  /// In en, this message translates to:
  /// **'Take a photo of a recipe card or cookbook page. The text is read on this device, not sent anywhere'**
  String get recipeCreationFromPhotoDesc;

  /// Capture screen title when photographing a recipe
  ///
  /// In en, this message translates to:
  /// **'Photograph the recipe'**
  String get recipePhotoTitle;

  /// Progress message while a recipe photo is read
  ///
  /// In en, this message translates to:
  /// **'Reading the recipe…'**
  String get recipePhotoReading;

  /// Error toast: no recipe text found in the photo
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t find a recipe in that photo. Try a closer, straighter shot.'**
  String get recipePhotoNothingFound;

  /// Toast after a recipe photo filled the form
  ///
  /// In en, this message translates to:
  /// **'Read {ingredients, plural, =1{{ingredients} ingredient} other{{ingredients} ingredients}} and {steps, plural, =1{{steps} step} other{{steps} steps}}. Check them before saving.'**
  String recipePhotoRead(int ingredients, int steps);

  /// Capture screen title when photographing a receipt
  ///
  /// In en, this message translates to:
  /// **'Photograph the receipt'**
  String get receiptScanTitle;

  /// Progress message while a receipt photo is read
  ///
  /// In en, this message translates to:
  /// **'Reading the receipt…'**
  String get receiptScanReading;

  /// Toast: no total found on a scanned receipt
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t find a total on the receipt. Enter the amount yourself.'**
  String get receiptScanNoTotal;

  /// Toast: a scanned receipt's lines don't sum to its total
  ///
  /// In en, this message translates to:
  /// **'The receipt lines don\'t add up to its total. Check the amount and notes.'**
  String get receiptScanCheckTotal;

  /// Expense sheet switch after a receipt scan: record its household items as purchases
  ///
  /// In en, this message translates to:
  /// **'Remember what was bought'**
  String get receiptRememberPurchases;

  /// Subtitle of the remember-purchases switch
  ///
  /// In en, this message translates to:
  /// **'Count {count, plural, =1{{count} item} other{{count} items}} you usually buy as bought, for restock and suggestions'**
  String receiptRememberPurchasesDesc(int count);

  /// Expense sheet switch after a receipt scan: tick off the open shopping-list items the receipt shows were bought
  ///
  /// In en, this message translates to:
  /// **'Tick off {count, plural, =1{{count} item} other{{count} items}} on your lists'**
  String receiptTickListItems(int count);

  /// Input label for recipe URL
  ///
  /// In en, this message translates to:
  /// **'Link or recipe text'**
  String get recipeCreationURLInput;

  /// Placeholder for recipe URL
  ///
  /// In en, this message translates to:
  /// **'Paste a link, a video\'s caption or a whole recipe'**
  String get recipeCreationURLHint;

  /// Button text while fetching
  ///
  /// In en, this message translates to:
  /// **'Fetching…'**
  String get recipeCreationFetching;

  /// Button to fetch recipe from URL
  ///
  /// In en, this message translates to:
  /// **'Fetch details'**
  String get recipeCreationFetchDetails;

  /// CTA to pick an image for scanning
  ///
  /// In en, this message translates to:
  /// **'Choose an image'**
  String get recipeCreationChooseImage;

  /// Semantics: select image
  ///
  /// In en, this message translates to:
  /// **'Select image {index}'**
  String recipeCreationSelectImage(num index);

  /// Input label for recipe title
  ///
  /// In en, this message translates to:
  /// **'Recipe title'**
  String get recipeCreationTitleInput;

  /// Placeholder for recipe title
  ///
  /// In en, this message translates to:
  /// **'Sunday pancakes'**
  String get recipeCreationTitleHint;

  /// Dialog title when discarding recipe
  ///
  /// In en, this message translates to:
  /// **'Discard recipe?'**
  String get recipeCreationDiscardTitle;

  /// Dialog body when discarding recipe
  ///
  /// In en, this message translates to:
  /// **'You have unsaved content in this recipe.'**
  String get recipeCreationDiscardBody;

  /// Button to continue editing
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get recipeCreationKeepEditing;

  /// Button to discard recipe
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get recipeCreationDiscard;

  /// Note on a shopping list item added from a recipe, naming the recipe
  ///
  /// In en, this message translates to:
  /// **'From recipe: {title}'**
  String recipeListItemNote(String title);

  /// Toast after a recipe link filled the form: how many ingredients and steps it brought
  ///
  /// In en, this message translates to:
  /// **'Imported {ingredients, plural, =0{no ingredients} =1{{ingredients} ingredient} other{{ingredients} ingredients}} and {steps, plural, =0{no steps} =1{{steps} step} other{{steps} steps}}'**
  String recipeCreationImportedCounts(int ingredients, int steps);

  /// Toast action when a recipe link could not be imported offline: import it once the connection is back
  ///
  /// In en, this message translates to:
  /// **'Import when online'**
  String get recipeImportWhenOnline;

  /// Toast after recipe links were saved to import once the server can be reached
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Link saved. The recipe imports when you\'re online.} other{{count} links saved. The recipes import when you\'re online.}}'**
  String recipeImportQueued(int count);

  /// Toast after saved recipe links were imported in the background
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Imported {count} recipe from a saved link.} other{Imported {count} recipes from saved links.}}'**
  String recipeImportQueueImported(int count);

  /// Toast when saved recipe links pointed at pages the server could not read; each is kept as a recipe with just the link
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} page couldn\'t be read, so it\'s saved as a link.} other{{count} pages couldn\'t be read, so they\'re saved as links.}}'**
  String recipeImportQueueSavedAsLinks(int count);

  /// Snackbar when URL fetch fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t fetch details from that link.'**
  String get recipeCreationCouldNotFetch;

  /// Inline note on the recipe import screen when a TikTok or YouTube link has no recipe text; the title, picture and link are filled
  ///
  /// In en, this message translates to:
  /// **'This video has no written recipe. Copy its caption, then paste it here.'**
  String get recipeImportVideoNoRecipe;

  /// Button under the video-without-recipe note: imports the copied caption
  ///
  /// In en, this message translates to:
  /// **'Paste caption'**
  String get recipeImportPasteCaption;

  /// Toast when Paste caption finds no text on the clipboard
  ///
  /// In en, this message translates to:
  /// **'Nothing to paste yet. Copy the video\'s caption first.'**
  String get recipeImportCopyCaptionFirst;

  /// Toast when the server read pasted text and found no recipe
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t find a recipe in that text.'**
  String get recipeImportTextNoRecipe;

  /// Toast when an older server cannot read pasted recipe text and the app found nothing in it either
  ///
  /// In en, this message translates to:
  /// **'This server can\'t read pasted recipes yet. Paste a link, or type the recipe in.'**
  String get recipeImportTextUnsupported;

  /// Toast when an older server cannot read pasted recipe text, so the app read it on the device and filled the form
  ///
  /// In en, this message translates to:
  /// **'This server can\'t read pasted recipes yet, so the app read it. Check what it found.'**
  String get recipeImportTextReadOnDevice;

  /// Toast when pasted recipe text was read on the device because the server is out of reach
  ///
  /// In en, this message translates to:
  /// **'You\'re offline, so the app read it. Check what it found.'**
  String get recipeImportTextReadOffline;

  /// Toast when saved recipe links were videos with no recipe text; each is kept with its title, picture and link
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} video has no written recipe, so it\'s saved with its link.} other{{count} videos have no written recipe, so they\'re saved with their links.}}'**
  String recipeImportQueueVideos(int count);

  /// Snackbar when recipe is created
  ///
  /// In en, this message translates to:
  /// **'Recipe created'**
  String get recipeCreationCreated;

  /// Snackbar when recipe creation fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t create recipe.'**
  String get recipeCreationCouldNotCreate;

  /// Fallback recipe title from import
  ///
  /// In en, this message translates to:
  /// **'Imported recipe'**
  String get recipeCreationImportedTitle;

  /// Recipe title derived from URL host
  ///
  /// In en, this message translates to:
  /// **'Recipe from {host}'**
  String recipeCreationFromHost(String host);

  /// Input label for recipe notes
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get recipeCreationNotesInput;

  /// Placeholder for recipe notes
  ///
  /// In en, this message translates to:
  /// **'What makes this recipe worth saving'**
  String get recipeCreationNotesHint;

  /// Input label for prep time
  ///
  /// In en, this message translates to:
  /// **'Prep (min)'**
  String get recipeCreationPrepLabel;

  /// Input label for cook time
  ///
  /// In en, this message translates to:
  /// **'Cook (min)'**
  String get recipeCreationCookLabel;

  /// Input label for servings
  ///
  /// In en, this message translates to:
  /// **'Servings'**
  String get recipeCreationServingsLabel;

  /// Input label for tags
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get recipeCreationTagsInput;

  /// Placeholder for tags
  ///
  /// In en, this message translates to:
  /// **'quick, vegetarian'**
  String get recipeCreationTagsHint;

  /// Switch label for sharing with household
  ///
  /// In en, this message translates to:
  /// **'Save for household'**
  String get recipeCreationSaveForHousehold;

  /// Switch subtitle when private
  ///
  /// In en, this message translates to:
  /// **'Keep it private for now. You can share it later.'**
  String get recipeCreationSaveForHouseholdPrivate;

  /// Section header for ingredients
  ///
  /// In en, this message translates to:
  /// **'Ingredients'**
  String get recipeCreationIngredients;

  /// Helper text for ingredients
  ///
  /// In en, this message translates to:
  /// **'Add one ingredient per row.'**
  String get recipeCreationIngredientsHelper;

  /// Button to add an ingredient
  ///
  /// In en, this message translates to:
  /// **'Add ingredient'**
  String get recipeCreationAddIngredient;

  /// Placeholder for ingredient input
  ///
  /// In en, this message translates to:
  /// **'2 cups flour'**
  String get recipeCreationIngredientHint;

  /// Section header for steps
  ///
  /// In en, this message translates to:
  /// **'Steps'**
  String get recipeCreationSteps;

  /// Helper text for steps
  ///
  /// In en, this message translates to:
  /// **'Keep each step short enough to follow while cooking.'**
  String get recipeCreationStepsHelper;

  /// Button to add a step
  ///
  /// In en, this message translates to:
  /// **'Add step'**
  String get recipeCreationAddStep;

  /// Placeholder for step input
  ///
  /// In en, this message translates to:
  /// **'Mix batter'**
  String get recipeCreationStepHint;

  /// Input label for nutrition info
  ///
  /// In en, this message translates to:
  /// **'Nutrition'**
  String get recipeCreationNutritionInput;

  /// Placeholder for nutrition info
  ///
  /// In en, this message translates to:
  /// **'520 kcal, 24g protein, high fiber'**
  String get recipeCreationNutritionHint;

  /// Button text while creating recipe
  ///
  /// In en, this message translates to:
  /// **'Creating…'**
  String get recipeCreationCreating;

  /// Submit button for recipe creation
  ///
  /// In en, this message translates to:
  /// **'Create recipe'**
  String get recipeCreationCreateRecipe;

  /// Recipe detail menu item that opens the recipe in the form for editing
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get recipeDetailEdit;

  /// Title of the recipe form when editing a saved recipe
  ///
  /// In en, this message translates to:
  /// **'Edit recipe'**
  String get recipeEditTitle;

  /// Toast after an edited recipe is saved
  ///
  /// In en, this message translates to:
  /// **'Recipe saved'**
  String get recipeEditSaved;

  /// Toast when an edited recipe could not be saved
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the recipe.'**
  String get recipeEditCouldNotSave;

  /// In the recipe edit form, under Ingredients, when the server is too old to take changed ingredients and steps (they are shown read-only)
  ///
  /// In en, this message translates to:
  /// **'Ingredients and steps can be changed once this server is updated.'**
  String get recipeEditContentNeedsServerUpdate;

  /// Tooltip of the button that removes an ingredient line
  ///
  /// In en, this message translates to:
  /// **'Remove ingredient {index}'**
  String recipeCreationRemoveIngredient(int index);

  /// Tooltip of the button that removes a step line
  ///
  /// In en, this message translates to:
  /// **'Remove step {index}'**
  String recipeCreationRemoveStep(int index);

  /// AppBar title for recipe detail
  ///
  /// In en, this message translates to:
  /// **'Recipe'**
  String get recipeDetailTitle;

  /// Tooltip for delete recipe button
  ///
  /// In en, this message translates to:
  /// **'Delete recipe'**
  String get recipeDetailDeleteTooltip;

  /// Button to add ingredients to shopping list
  ///
  /// In en, this message translates to:
  /// **'Add to list'**
  String get recipeDetailAddToList;

  /// Detail row: cook time
  ///
  /// In en, this message translates to:
  /// **'Cook'**
  String get recipeDetailCook;

  /// Recipe page: the recipe was deleted
  ///
  /// In en, this message translates to:
  /// **'This recipe is gone'**
  String get recipeDetailGone;

  /// Recipe page: under 'This recipe is gone'
  ///
  /// In en, this message translates to:
  /// **'It was deleted, or it isn’t shared with you.'**
  String get recipeDetailGoneDesc;

  /// An address the app has no page for
  ///
  /// In en, this message translates to:
  /// **'This page doesn’t exist'**
  String get pageNotFoundTitle;

  /// Under 'This page doesn’t exist'
  ///
  /// In en, this message translates to:
  /// **'The link may be old or mistyped.'**
  String get pageNotFoundDesc;

  /// Empty state when recipe fails to load
  ///
  /// In en, this message translates to:
  /// **'This recipe didn\'t load'**
  String get recipeDetailCouldNotLoad;

  /// Dialog title for deleting recipe
  ///
  /// In en, this message translates to:
  /// **'Delete recipe'**
  String get recipeDetailDeleteTitle;

  /// Dialog body for recipe deletion
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete this recipe. This cannot be undone.'**
  String get recipeDetailDeleteBody;

  /// Chip label for shared recipe
  ///
  /// In en, this message translates to:
  /// **'Shared'**
  String get recipeDetailSharedLabel;

  /// Chip label for private recipe
  ///
  /// In en, this message translates to:
  /// **'Only you'**
  String get recipeDetailPrivateLabel;

  /// Author attribution
  ///
  /// In en, this message translates to:
  /// **'By {author}'**
  String recipeDetailBy(String author);

  /// Detail row: the recipe's total time as its source gave it (not prep plus cook)
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get recipeDetailTotal;

  /// Detail row: prep time
  ///
  /// In en, this message translates to:
  /// **'Prep'**
  String get recipeDetailPrep;

  /// Detail row: servings
  ///
  /// In en, this message translates to:
  /// **'Servings'**
  String get recipeDetailServings;

  /// Detail row: last updated
  ///
  /// In en, this message translates to:
  /// **'Updated'**
  String get recipeDetailUpdated;

  /// Section header: nutrition
  ///
  /// In en, this message translates to:
  /// **'Nutrition'**
  String get recipeDetailNutrition;

  /// Section header over a recipe’s nutrition
  ///
  /// In en, this message translates to:
  /// **'Nutrition per serving'**
  String get recipeNutritionPerServing;

  /// Same, with what the page calls a serving: “2 pancakes”
  ///
  /// In en, this message translates to:
  /// **'Nutrition per serving ({size})'**
  String recipeNutritionPerServingSize(String size);

  /// Same, for a page that gives values per “100 g”
  ///
  /// In en, this message translates to:
  /// **'Nutrition per {size}'**
  String recipeNutritionPer(String size);

  /// One nutrition value; amount is “33 g” or “143 mg”
  ///
  /// In en, this message translates to:
  /// **'{amount} protein'**
  String recipeNutritionProtein(String amount);

  /// One nutrition value; amount is “33 g” or “143 mg”
  ///
  /// In en, this message translates to:
  /// **'{amount} carbs'**
  String recipeNutritionCarbs(String amount);

  /// One nutrition value; amount is “33 g” or “143 mg”
  ///
  /// In en, this message translates to:
  /// **'{amount} fat'**
  String recipeNutritionFat(String amount);

  /// One nutrition value; amount is “33 g” or “143 mg”
  ///
  /// In en, this message translates to:
  /// **'{amount} saturated fat'**
  String recipeNutritionSaturated(String amount);

  /// One nutrition value; amount is “33 g” or “143 mg”
  ///
  /// In en, this message translates to:
  /// **'{amount} sugar'**
  String recipeNutritionSugar(String amount);

  /// One nutrition value; amount is “33 g” or “143 mg”
  ///
  /// In en, this message translates to:
  /// **'{amount} fiber'**
  String recipeNutritionFiber(String amount);

  /// One nutrition value; amount is “33 g” or “143 mg”
  ///
  /// In en, this message translates to:
  /// **'{amount} sodium'**
  String recipeNutritionSodium(String amount);

  /// One nutrition value; amount is “33 g” or “143 mg”
  ///
  /// In en, this message translates to:
  /// **'{amount} cholesterol'**
  String recipeNutritionCholesterol(String amount);

  /// Section header: equipment
  ///
  /// In en, this message translates to:
  /// **'Equipment'**
  String get recipeDetailEquipment;

  /// Section header: ingredients
  ///
  /// In en, this message translates to:
  /// **'Ingredients'**
  String get recipeDetailIngredients;

  /// Section header: steps
  ///
  /// In en, this message translates to:
  /// **'Steps'**
  String get recipeDetailSteps;

  /// Link label to watch recipe video
  ///
  /// In en, this message translates to:
  /// **'Watch video'**
  String get recipeDetailWatchVideo;

  /// Semantics label for video link
  ///
  /// In en, this message translates to:
  /// **'Watch recipe video'**
  String get recipeDetailWatchVideoSemantics;

  /// Link label to original source
  ///
  /// In en, this message translates to:
  /// **'View original recipe'**
  String get recipeDetailViewOriginal;

  /// Semantics label for original link
  ///
  /// In en, this message translates to:
  /// **'View original recipe in browser'**
  String get recipeDetailViewOriginalSemantics;

  /// Empty state when recipe fails in cook mode
  ///
  /// In en, this message translates to:
  /// **'This recipe didn\'t load'**
  String get cookModeCouldNotLoad;

  /// Icon button tooltip to exit cook mode
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get cookModeClose;

  /// Semantics: decrease servings
  ///
  /// In en, this message translates to:
  /// **'Decrease servings'**
  String get cookModeDecreaseServings;

  /// Semantics: increase servings
  ///
  /// In en, this message translates to:
  /// **'Increase servings'**
  String get cookModeIncreaseServings;

  /// Button to begin cooking
  ///
  /// In en, this message translates to:
  /// **'Start cooking'**
  String get cookModeStartCooking;

  /// Semantics: ingredient gathered
  ///
  /// In en, this message translates to:
  /// **'gathered'**
  String get cookModeGathered;

  /// Semantics: ingredient not gathered
  ///
  /// In en, this message translates to:
  /// **'not gathered'**
  String get cookModeNotGathered;

  /// Glance bar current step
  ///
  /// In en, this message translates to:
  /// **'Step {step} of {total}'**
  String cookModeStepOf(num step, num total);

  /// Tooltip to exit cook mode
  ///
  /// In en, this message translates to:
  /// **'Exit cook mode'**
  String get cookModeExitTooltip;

  /// Dialog title when leaving cook mode with timers running
  ///
  /// In en, this message translates to:
  /// **'Stop cooking?'**
  String get cookModeLeaveTitle;

  /// Dialog body when leaving cook mode with timers running
  ///
  /// In en, this message translates to:
  /// **'Your running timers will stop.'**
  String get cookModeLeaveBody;

  /// Button: leave cook mode and stop timers
  ///
  /// In en, this message translates to:
  /// **'Stop cooking'**
  String get cookModeLeaveConfirm;

  /// Button: stay in cook mode
  ///
  /// In en, this message translates to:
  /// **'Keep cooking'**
  String get cookModeKeepCooking;

  /// Snackbar when a timer finishes
  ///
  /// In en, this message translates to:
  /// **'Timer done'**
  String get cookModeTimerDone;

  /// Button to advance to next step
  ///
  /// In en, this message translates to:
  /// **'Next step'**
  String get cookModeDoneArrow;

  /// Finish button on last step
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get cookModeFinish;

  /// Step number label
  ///
  /// In en, this message translates to:
  /// **'Step {number}'**
  String cookModeStepLabel(num number);

  /// Semantics: completed step
  ///
  /// In en, this message translates to:
  /// **'Step {number} done. Tap to revisit'**
  String cookModeStepDone(num number);

  /// Semantics: current step
  ///
  /// In en, this message translates to:
  /// **'Current step {number}'**
  String cookModeCurrentStep(num number);

  /// Semantics: jump to step
  ///
  /// In en, this message translates to:
  /// **'Step {number}: {description}. Tap to jump to this step'**
  String cookModeStepJump(num number, String description);

  /// Button to return to current step
  ///
  /// In en, this message translates to:
  /// **'Back to step {step}'**
  String cookModeBackToStep(num step);

  /// Semantics: show ingredients sheet
  ///
  /// In en, this message translates to:
  /// **'Show ingredients'**
  String get cookModeShowIngredients;

  /// Ingredients bottom sheet title
  ///
  /// In en, this message translates to:
  /// **'Ingredients'**
  String get cookModeIngredients;

  /// Text shown when all steps complete
  ///
  /// In en, this message translates to:
  /// **'Finished. Enjoy your meal.'**
  String get cookModeFinished;

  /// Toast when finishing cook mode recorded the cook in the household history; has Undo
  ///
  /// In en, this message translates to:
  /// **'Recorded as cooked'**
  String get cookModeRecordedCooked;

  /// No description provided for @cookModeCouldNotRecord.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t record that you cooked this.'**
  String get cookModeCouldNotRecord;

  /// Semantics: finish cooking
  ///
  /// In en, this message translates to:
  /// **'Finish cooking'**
  String get cookModeFinishCooking;

  /// Semantics: advance to next step
  ///
  /// In en, this message translates to:
  /// **'Done, advance to next step'**
  String get cookModeAdvanceStep;

  /// AppBar title for expenses screen
  ///
  /// In en, this message translates to:
  /// **'Money'**
  String get expenseAppBarTitle;

  /// Tooltip for scan receipt action
  ///
  /// In en, this message translates to:
  /// **'Scan receipt'**
  String get expenseScanReceiptTooltip;

  /// FAB text and tooltip to add expense
  ///
  /// In en, this message translates to:
  /// **'Add expense'**
  String get expenseAddExpense;

  /// Balance header button that records the suggested payment between you and a housemate
  ///
  /// In en, this message translates to:
  /// **'Settle up'**
  String get expenseSettleUp;

  /// Balance headline when user is owed money
  ///
  /// In en, this message translates to:
  /// **'You are owed'**
  String get expenseYouAreOwed;

  /// Balance headline when user owes money
  ///
  /// In en, this message translates to:
  /// **'You owe'**
  String get expenseYouOwe;

  /// Balance headline when net zero
  ///
  /// In en, this message translates to:
  /// **'All square'**
  String get expenseAllSquare;

  /// Balance description with suggestion count
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} suggested payment} other{{count} suggested payments}} to settle up'**
  String expenseSuggestedPayments(num count);

  /// Balance description with open balance count
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} open balance} other{{count} open balances}} in the household'**
  String expenseOpenBalances(num count);

  /// Money's balance card, in place of 'All square', while changes made offline are not in the figure yet
  ///
  /// In en, this message translates to:
  /// **'Your balance'**
  String get expenseBalanceUncountedTitle;

  /// Under Money's balance while expenses added, edited or deleted offline are not in the figure yet
  ///
  /// In en, this message translates to:
  /// **'Your latest changes are counted once they sync'**
  String get expenseBalanceUncounted;

  /// Balance description when all settled
  ///
  /// In en, this message translates to:
  /// **'No one needs to pay anyone right now'**
  String get expenseNoOneOwes;

  /// Tab label for expense timeline
  ///
  /// In en, this message translates to:
  /// **'Timeline'**
  String get expenseTabTimeline;

  /// Tab label for settlements
  ///
  /// In en, this message translates to:
  /// **'Settlements'**
  String get expenseTabSettlements;

  /// Today date section label
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get expenseToday;

  /// Yesterday date section label
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get expenseYesterday;

  /// Empty state when no expenses exist
  ///
  /// In en, this message translates to:
  /// **'No expenses yet'**
  String get expenseNoExpensesTitle;

  /// Description for no expenses empty state
  ///
  /// In en, this message translates to:
  /// **'Track shared costs with your household.'**
  String get expenseNoExpensesDesc;

  /// CTA to add the first expense
  ///
  /// In en, this message translates to:
  /// **'Add first expense'**
  String get expenseAddFirstExpense;

  /// Error when expenses fail to load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load expenses. Check your connection.'**
  String get expenseLoadError;

  /// Error when expense pagination fails
  ///
  /// In en, this message translates to:
  /// **'Failed to load more expenses.'**
  String get expenseLoadMoreError;

  /// Card subtitle showing who paid
  ///
  /// In en, this message translates to:
  /// **'Paid by {payer}'**
  String expensePaidBy(String payer);

  /// Converted currency amount display
  ///
  /// In en, this message translates to:
  /// **'≈ {amount}'**
  String expenseConvertedAmount(String amount);

  /// Dialog title for deleting expense
  ///
  /// In en, this message translates to:
  /// **'Delete expense'**
  String get expenseDeleteTitle;

  /// Dialog body for expense deletion
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete this expense and all associated receipts. This cannot be undone.'**
  String get expenseDeleteBody;

  /// Snackbar when settlement is saved and pending counterparty approval
  ///
  /// In en, this message translates to:
  /// **'Settlement recorded — awaiting confirmation'**
  String get expenseSettlementRecorded;

  /// Snackbar when settlement fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t record settlement.'**
  String get expenseSettlementFailed;

  /// Section title for settlements awaiting the current user's response
  ///
  /// In en, this message translates to:
  /// **'Needs your confirmation'**
  String get expenseSettlementNeedsYou;

  /// Section title for the user's own pending settlements
  ///
  /// In en, this message translates to:
  /// **'Waiting for confirmation'**
  String get expenseSettlementWaiting;

  /// Section title for resolved settlements
  ///
  /// In en, this message translates to:
  /// **'Recent settlements'**
  String get expenseSettlementHistory;

  /// Settlement row label
  ///
  /// In en, this message translates to:
  /// **'{from} paid {to}'**
  String expenseSettlementRow(String from, String to);

  /// Button to confirm a settlement
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get expenseSettlementConfirmAction;

  /// Button to decline a settlement
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get expenseSettlementDeclineAction;

  /// Button to cancel own pending settlement
  ///
  /// In en, this message translates to:
  /// **'Cancel request'**
  String get expenseSettlementCancelAction;

  /// Status label: confirmed settlement
  ///
  /// In en, this message translates to:
  /// **'Confirmed'**
  String get expenseSettlementStatusConfirmed;

  /// Status label: declined settlement
  ///
  /// In en, this message translates to:
  /// **'Declined'**
  String get expenseSettlementStatusDeclined;

  /// Snackbar when confirm/decline fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update the settlement.'**
  String get expenseSettlementResponseFailed;

  /// Snackbar when cancelling a settlement fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t cancel the settlement.'**
  String get expenseSettlementCancelFailed;

  /// Section title for suggested settlements
  ///
  /// In en, this message translates to:
  /// **'Suggested payments'**
  String get expenseSuggestedPaymentsTitle;

  /// Description of how suggestions are computed
  ///
  /// In en, this message translates to:
  /// **'The fewest payments that settle every balance. Record one once it is paid.'**
  String get expenseSuggestedPaymentsDesc;

  /// Empty state when no settlements needed
  ///
  /// In en, this message translates to:
  /// **'All settled up'**
  String get expenseAllSettled;

  /// Description when all settled
  ///
  /// In en, this message translates to:
  /// **'No one owes anyone right now.'**
  String get expenseNoOneOwesRight;

  /// Helper text for recording settlement
  ///
  /// In en, this message translates to:
  /// **'Record this settlement after the payment is made.'**
  String get expenseRecordHelper;

  /// Button to confirm settlement
  ///
  /// In en, this message translates to:
  /// **'Record settlement'**
  String get expenseRecordSettlement;

  /// Section header for balance list
  ///
  /// In en, this message translates to:
  /// **'Balances'**
  String get expenseBalances;

  /// Open balance count label
  ///
  /// In en, this message translates to:
  /// **'{count} open'**
  String expenseBalancesOpen(num count);

  /// Empty state when no balances exist
  ///
  /// In en, this message translates to:
  /// **'No balances yet. Add an expense with splits to start the ledger.'**
  String get expenseNoBalances;

  /// Balance status: person is owed
  ///
  /// In en, this message translates to:
  /// **'is owed'**
  String get expenseIsOwed;

  /// Balance status: person owes
  ///
  /// In en, this message translates to:
  /// **'owes'**
  String get expenseOwes;

  /// Balance status: settled
  ///
  /// In en, this message translates to:
  /// **'settled'**
  String get expenseSettled;

  /// AppBar title for recurring expenses
  ///
  /// In en, this message translates to:
  /// **'Repeating'**
  String get recurringAppBarTitle;

  /// Button to add recurring expense
  ///
  /// In en, this message translates to:
  /// **'Add repeating expense'**
  String get recurringAddRecurring;

  /// Tooltip for add recurring button
  ///
  /// In en, this message translates to:
  /// **'Add repeating expense'**
  String get recurringAddRecurringTooltip;

  /// Empty state when no recurring expenses
  ///
  /// In en, this message translates to:
  /// **'No repeating expenses'**
  String get recurringNoRecurringTitle;

  /// Description for no recurring expenses
  ///
  /// In en, this message translates to:
  /// **'Rent, subscriptions, the internet bill: add each once and it lands on the timeline when it is due.'**
  String get recurringNoRecurringDesc;

  /// Tooltip to pause a recurring expense
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get recurringPauseTooltip;

  /// Tooltip to resume a recurring expense
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get recurringResumeTooltip;

  /// Tooltip to delete a recurring expense
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get recurringDeleteTooltip;

  /// Label showing next due date
  ///
  /// In en, this message translates to:
  /// **'Next: {date}'**
  String recurringNextDate(String date);

  /// Dialog title for deleting recurring expense
  ///
  /// In en, this message translates to:
  /// **'Delete repeating expense'**
  String get recurringDeleteTitle;

  /// Dialog body for deleting recurring expense
  ///
  /// In en, this message translates to:
  /// **'This will stop future expenses from being created.'**
  String get recurringDeleteBody;

  /// Daily frequency format
  ///
  /// In en, this message translates to:
  /// **'Daily'**
  String get recurringFrequencyDaily;

  /// Weekly frequency format
  ///
  /// In en, this message translates to:
  /// **'Weekly'**
  String get recurringFrequencyWeekly;

  /// Biweekly frequency format
  ///
  /// In en, this message translates to:
  /// **'Every 2 weeks'**
  String get recurringFrequencyBiweekly;

  /// Monthly frequency format
  ///
  /// In en, this message translates to:
  /// **'Monthly'**
  String get recurringFrequencyMonthly;

  /// Quarterly frequency format
  ///
  /// In en, this message translates to:
  /// **'Quarterly'**
  String get recurringFrequencyQuarterly;

  /// Yearly frequency format
  ///
  /// In en, this message translates to:
  /// **'Yearly'**
  String get recurringFrequencyYearly;

  /// No-household description for recurring
  ///
  /// In en, this message translates to:
  /// **'Join or create a household to manage repeating expenses'**
  String get recurringNoHouseholdDesc;

  /// AppBar title for lists screen
  ///
  /// In en, this message translates to:
  /// **'Lists'**
  String get listAppBarTitle;

  /// Tooltip for shopping trip navigation
  ///
  /// In en, this message translates to:
  /// **'Shopping trip'**
  String get listShoppingTripTooltip;

  /// TextField label for list search
  ///
  /// In en, this message translates to:
  /// **'Search lists'**
  String get listSearchLabel;

  /// TextField hint for list search
  ///
  /// In en, this message translates to:
  /// **'Name, e.g. groceries'**
  String get listSearchHint;

  /// Menu item to scan a list
  ///
  /// In en, this message translates to:
  /// **'Scan receipt or list'**
  String get listScanTooltip;

  /// Disabled menu item for sort
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get listSortLabel;

  /// Sort by newest
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get listSortNewest;

  /// Sort by oldest
  ///
  /// In en, this message translates to:
  /// **'Oldest'**
  String get listSortOldest;

  /// Sort alphabetically
  ///
  /// In en, this message translates to:
  /// **'A–Z'**
  String get listSortAZ;

  /// Sort by item count
  ///
  /// In en, this message translates to:
  /// **'Most items'**
  String get listSortMostItems;

  /// Toggle grid view
  ///
  /// In en, this message translates to:
  /// **'Grid view'**
  String get listSortGridView;

  /// FAB text and tooltip to create list
  ///
  /// In en, this message translates to:
  /// **'New list'**
  String get listNewList;

  /// Filter chip: all lists
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get listFilterAll;

  /// Filter chip: shopping lists
  ///
  /// In en, this message translates to:
  /// **'Shopping'**
  String get listFilterShopping;

  /// Filter chip: to-do lists
  ///
  /// In en, this message translates to:
  /// **'To-do'**
  String get listFilterTodo;

  /// Filter chip: custom lists
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get listFilterCustom;

  /// Empty state for shopping filter
  ///
  /// In en, this message translates to:
  /// **'No shopping lists'**
  String get listEmptyShopping;

  /// Empty state for to-do filter
  ///
  /// In en, this message translates to:
  /// **'No to-do lists'**
  String get listEmptyTodo;

  /// Empty state for custom filter
  ///
  /// In en, this message translates to:
  /// **'No custom lists'**
  String get listEmptyCustom;

  /// Empty state when no lists exist
  ///
  /// In en, this message translates to:
  /// **'No lists yet'**
  String get listEmptyAll;

  /// Description for shopping empty state
  ///
  /// In en, this message translates to:
  /// **'Great for groceries, meal prep, weekend errands.'**
  String get listEmptyShoppingDesc;

  /// Description for to-do empty state
  ///
  /// In en, this message translates to:
  /// **'Tasks, chores, anything with a checkbox.'**
  String get listEmptyTodoDesc;

  /// Description for custom empty state
  ///
  /// In en, this message translates to:
  /// **'Free-form — your list, your rules.'**
  String get listEmptyCustomDesc;

  /// Description for general empty state
  ///
  /// In en, this message translates to:
  /// **'Shopping and to-dos in one place that everyone in the house can add to and tick off.'**
  String get listEmptyAllDesc;

  /// CTA to create first shopping list
  ///
  /// In en, this message translates to:
  /// **'Create a shopping list'**
  String get listCreateShopping;

  /// CTA to create first to-do list
  ///
  /// In en, this message translates to:
  /// **'Create a to-do list'**
  String get listCreateTodo;

  /// CTA to create first custom list
  ///
  /// In en, this message translates to:
  /// **'Create a custom list'**
  String get listCreateCustom;

  /// CTA to create first list (all filter)
  ///
  /// In en, this message translates to:
  /// **'Create your first list'**
  String get listCreateFirst;

  /// Lists tab with no lists yet: the main button; makes a shopping list in one tap and opens it
  ///
  /// In en, this message translates to:
  /// **'Start a shopping list'**
  String get listStartShopping;

  /// Name of the list made by 'Start a shopping list': the words of the button the person tapped (D-51: the app does not guess a list's name)
  ///
  /// In en, this message translates to:
  /// **'Shopping list'**
  String get listNewShoppingName;

  /// Search empty result
  ///
  /// In en, this message translates to:
  /// **'No lists match \"{query}\"'**
  String listNoMatch(String query);

  /// Description for search no-results
  ///
  /// In en, this message translates to:
  /// **'Names and list items are searched.'**
  String get listSearchDesc;

  /// Dialog title for renaming a list
  ///
  /// In en, this message translates to:
  /// **'Rename list'**
  String get listRenameTitle;

  /// Snackbar when rename fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t rename list.'**
  String get listCouldNotRename;

  /// Dialog title for deleting a list
  ///
  /// In en, this message translates to:
  /// **'Delete list'**
  String get listDeleteTitle;

  /// Dialog body for list deletion
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete this list and all its items.'**
  String get listDeleteBody;

  /// Snackbar when delete fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete list.'**
  String get listCouldNotDelete;

  /// Tooltip for quick-add button
  ///
  /// In en, this message translates to:
  /// **'Quick add item'**
  String get listQuickAddItemTooltip;

  /// Semantics for quick-add
  ///
  /// In en, this message translates to:
  /// **'Quick add item to {name}'**
  String listQuickAddItemSemantics(String name);

  /// Tooltip for list options menu
  ///
  /// In en, this message translates to:
  /// **'List options'**
  String get listOptionsTooltip;

  /// Label showing which household a list is shared with
  ///
  /// In en, this message translates to:
  /// **'Shared with {name}'**
  String listSharedWith(String name);

  /// Semantics for editing list name
  ///
  /// In en, this message translates to:
  /// **'Edit list name, {name}'**
  String listDetailEditName(String name);

  /// Panel shown when all items are checked
  ///
  /// In en, this message translates to:
  /// **'All done'**
  String get listDetailAllCheckedOff;

  /// Button to clear checked items
  ///
  /// In en, this message translates to:
  /// **'Clear checked'**
  String get listDetailClearChecked;

  /// Section header for completed items
  ///
  /// In en, this message translates to:
  /// **'Checked off'**
  String get listDetailCheckedOff;

  /// List page: the list was deleted
  ///
  /// In en, this message translates to:
  /// **'This list is gone'**
  String get listDetailGone;

  /// List page: under 'This list is gone'
  ///
  /// In en, this message translates to:
  /// **'It was deleted, or it isn’t shared with you.'**
  String get listDetailGoneDesc;

  /// Error when list fails to load
  ///
  /// In en, this message translates to:
  /// **'This list didn\'t load'**
  String get listDetailCouldNotLoad;

  /// Snackbar when update fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update. Please try again.'**
  String get listDetailCouldNotUpdate;

  /// Snackbar when adding item fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t add item. Please try again.'**
  String get listDetailCouldNotAddItem;

  /// Snackbar when clearing items fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t clear items. Please try again.'**
  String get listDetailCouldNotClear;

  /// Snackbar when reorder fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reorder items. Please try again.'**
  String get listDetailCouldNotReorder;

  /// Snackbar when items are scanned
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} item added to list} other{{count} items added to list}}'**
  String listDetailItemsAdded(num count);

  /// Snackbar when scan fails to start
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t start scan. Try again.'**
  String get listDetailCouldNotStartScan;

  /// Input label for price
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get listDetailPriceInput;

  /// Placeholder for price input
  ///
  /// In en, this message translates to:
  /// **'0.00'**
  String get listDetailPriceHint;

  /// Snackbar when price set fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t set price.'**
  String get listDetailCouldNotSetPrice;

  /// Dialog title for clearing list
  ///
  /// In en, this message translates to:
  /// **'Clear list'**
  String get listDetailClearTitle;

  /// Dialog body for clearing list
  ///
  /// In en, this message translates to:
  /// **'This will remove {count, plural, =1{the item} other{all {count} items}}. You can take it back with the undo arrow until you leave the list.'**
  String listDetailClearBody(num count);

  /// Confirmation button to clear list
  ///
  /// In en, this message translates to:
  /// **'Clear list'**
  String get listDetailClearConfirm;

  /// Dialog title for archiving list
  ///
  /// In en, this message translates to:
  /// **'Archive list'**
  String get listDetailArchiveTitle;

  /// Dialog body for archiving list
  ///
  /// In en, this message translates to:
  /// **'This list will be hidden from your household.'**
  String get listDetailArchiveBody;

  /// Snackbar when archive fails
  ///
  /// In en, this message translates to:
  /// **'Failed to archive list.'**
  String get listDetailFailedArchive;

  /// Dialog title for deleting list
  ///
  /// In en, this message translates to:
  /// **'Delete list'**
  String get listDetailDeleteTitle;

  /// Dialog body for deleting list
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete this list and all its items. This cannot be undone.'**
  String get listDetailDeleteBody;

  /// Snackbar when delete fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete list.'**
  String get listDetailCouldNotDelete;

  /// Snackbar when expense is created from list
  ///
  /// In en, this message translates to:
  /// **'Expense generated'**
  String get listDetailExpenseGenerated;

  /// Toast when Generate expense finds the same shopping already recorded (another phone generated it)
  ///
  /// In en, this message translates to:
  /// **'Already recorded: {description}'**
  String listDetailExpenseAlreadyRecorded(String description);

  /// Toast after Generate expense when part of the list was already in an earlier expense: only the rest was charged. amount is the new expense's amount, formatted
  ///
  /// In en, this message translates to:
  /// **'Added {amount}: the rest is already in an expense'**
  String listDetailExpenseGeneratedNewOnly(String amount);

  /// Snackbar when cost summary fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load cost summary.'**
  String get listDetailCouldNotLoadCostSummary;

  /// Snackbar when photo add fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t add photo.'**
  String get listDetailCouldNotAddPhoto;

  /// Snackbar when photo remove fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t remove photo.'**
  String get listDetailCouldNotRemovePhoto;

  /// Semantics label for list image
  ///
  /// In en, this message translates to:
  /// **'List image'**
  String get listDetailListImage;

  /// Menu item to check all items
  ///
  /// In en, this message translates to:
  /// **'Check all'**
  String get listDetailCheckAll;

  /// Menu item for cost summary
  ///
  /// In en, this message translates to:
  /// **'Cost summary'**
  String get listDetailCostSummary;

  /// AppBar title for calendar screen
  ///
  /// In en, this message translates to:
  /// **'Calendar'**
  String get calendarAppBarTitle;

  /// Toggle label for week view
  ///
  /// In en, this message translates to:
  /// **'Week'**
  String get calendarViewWeek;

  /// Toggle label for month view
  ///
  /// In en, this message translates to:
  /// **'Month'**
  String get calendarViewMonth;

  /// Toggle label for agenda view
  ///
  /// In en, this message translates to:
  /// **'Agenda'**
  String get calendarViewAgenda;

  /// Semantics: week view
  ///
  /// In en, this message translates to:
  /// **'Week view'**
  String get calendarWeekView;

  /// Semantics: month view
  ///
  /// In en, this message translates to:
  /// **'Month view'**
  String get calendarMonthView;

  /// Semantics: agenda view
  ///
  /// In en, this message translates to:
  /// **'Agenda view'**
  String get calendarAgendaView;

  /// Tooltip for previous week
  ///
  /// In en, this message translates to:
  /// **'Previous week'**
  String get calendarPreviousWeek;

  /// Tooltip for next week
  ///
  /// In en, this message translates to:
  /// **'Next week'**
  String get calendarNextWeek;

  /// Tooltip for previous month
  ///
  /// In en, this message translates to:
  /// **'Previous month'**
  String get calendarPreviousMonth;

  /// Tooltip for next month
  ///
  /// In en, this message translates to:
  /// **'Next month'**
  String get calendarNextMonth;

  /// Month name
  ///
  /// In en, this message translates to:
  /// **'January'**
  String get calendarMonthJanuary;

  /// Month name
  ///
  /// In en, this message translates to:
  /// **'February'**
  String get calendarMonthFebruary;

  /// Month name
  ///
  /// In en, this message translates to:
  /// **'March'**
  String get calendarMonthMarch;

  /// Month name
  ///
  /// In en, this message translates to:
  /// **'April'**
  String get calendarMonthApril;

  /// Month name
  ///
  /// In en, this message translates to:
  /// **'May'**
  String get calendarMonthMay;

  /// Month name
  ///
  /// In en, this message translates to:
  /// **'June'**
  String get calendarMonthJune;

  /// Month name
  ///
  /// In en, this message translates to:
  /// **'July'**
  String get calendarMonthJuly;

  /// Month name
  ///
  /// In en, this message translates to:
  /// **'August'**
  String get calendarMonthAugust;

  /// Month name
  ///
  /// In en, this message translates to:
  /// **'September'**
  String get calendarMonthSeptember;

  /// Month name
  ///
  /// In en, this message translates to:
  /// **'October'**
  String get calendarMonthOctober;

  /// Month name
  ///
  /// In en, this message translates to:
  /// **'November'**
  String get calendarMonthNovember;

  /// Month name
  ///
  /// In en, this message translates to:
  /// **'December'**
  String get calendarMonthDecember;

  /// Monday header
  ///
  /// In en, this message translates to:
  /// **'Mon'**
  String get calendarShortMon;

  /// Tuesday header
  ///
  /// In en, this message translates to:
  /// **'Tue'**
  String get calendarShortTue;

  /// Wednesday header
  ///
  /// In en, this message translates to:
  /// **'Wed'**
  String get calendarShortWed;

  /// Thursday header
  ///
  /// In en, this message translates to:
  /// **'Thu'**
  String get calendarShortThu;

  /// Friday header
  ///
  /// In en, this message translates to:
  /// **'Fri'**
  String get calendarShortFri;

  /// Saturday header
  ///
  /// In en, this message translates to:
  /// **'Sat'**
  String get calendarShortSat;

  /// Sunday header
  ///
  /// In en, this message translates to:
  /// **'Sun'**
  String get calendarShortSun;

  /// Today label
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get calendarToday;

  /// Semantics: specific day
  ///
  /// In en, this message translates to:
  /// **'Day {day}'**
  String calendarDayLabel(num day);

  /// Semantics: event count for a day
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} event} other{{count} events}}'**
  String calendarDayEvents(num count);

  /// Semantics hint: long-press opens the day options menu
  ///
  /// In en, this message translates to:
  /// **'Opens day options'**
  String get calendarDayMenuHint;

  /// Empty day text
  ///
  /// In en, this message translates to:
  /// **'Nothing planned'**
  String get calendarNothingPlanned;

  /// Empty state when no events ahead
  ///
  /// In en, this message translates to:
  /// **'Nothing ahead'**
  String get calendarNothingAhead;

  /// Description when no events ahead
  ///
  /// In en, this message translates to:
  /// **'Upcoming chores, meal plans, and repeating expenses will appear here.'**
  String get calendarNothingAheadDesc;

  /// Menu item to add chore from calendar
  ///
  /// In en, this message translates to:
  /// **'Add chore'**
  String get calendarAddChore;

  /// Menu item to add expense from calendar
  ///
  /// In en, this message translates to:
  /// **'Add expense'**
  String get calendarAddExpense;

  /// Menu item to navigate to week view
  ///
  /// In en, this message translates to:
  /// **'View in week'**
  String get calendarViewInWeek;

  /// Default event label: meal
  ///
  /// In en, this message translates to:
  /// **'Meal'**
  String get calendarEventMeal;

  /// Picker heading above the recipes ranked for this meal
  ///
  /// In en, this message translates to:
  /// **'Suggested'**
  String get mealPlanSuggested;

  /// Picker heading above every recipe, below the suggestions
  ///
  /// In en, this message translates to:
  /// **'All recipes'**
  String get mealPlanAllRecipes;

  /// Why a recipe is suggested: the household plans it about this often and it is due
  ///
  /// In en, this message translates to:
  /// **'{weeks, plural, =1{Usually every week} other{Usually every {weeks} weeks}}'**
  String mealSuggestionUsuallyEvery(int weeks);

  /// Why a recipe is suggested: weeks since it was last planned
  ///
  /// In en, this message translates to:
  /// **'{weeks, plural, =1{Not had in a week} other{Not had in {weeks} weeks}}'**
  String mealSuggestionNotHadInWeeks(int weeks);

  /// Why a recipe is suggested: saved recently and never planned
  ///
  /// In en, this message translates to:
  /// **'New, not planned yet'**
  String get mealSuggestionNew;

  /// Why a recipe is suggested: planned this often in the last twelve weeks
  ///
  /// In en, this message translates to:
  /// **'A favourite, planned {count} times'**
  String mealSuggestionFavourite(int count);

  /// Why a recipe is suggested: cooked this often in the last twelve weeks
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{A favourite, cooked once} other{A favourite, cooked {count} times}}'**
  String mealSuggestionFavouriteCooked(int count);

  /// Button: plans every empty dinner from today to the end of the shown week from the suggestions
  ///
  /// In en, this message translates to:
  /// **'Fill empty dinners'**
  String get mealPlanFillDinners;

  /// Day line on the meal plan: how many of the household are home for dinner, from shared calendars
  ///
  /// In en, this message translates to:
  /// **'{home} of {total} home'**
  String mealPlanHomeCount(int home, int total);

  /// Day line on the meal plan, after the count: who is away for dinner (one or two first names)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{names} away}}'**
  String mealPlanHomeAway(num count, String names);

  /// Two first names joined, as in "Jonas and Lea away"
  ///
  /// In en, this message translates to:
  /// **'{first} and {second}'**
  String mealPlanHomeNamesPair(String first, String second);

  /// Day line on the meal plan when one person is home for dinner (first name)
  ///
  /// In en, this message translates to:
  /// **'Only {name} home'**
  String mealPlanOnlyHome(String name);

  /// Day line on the meal plan when everyone is away for dinner
  ///
  /// In en, this message translates to:
  /// **'Nobody home'**
  String get mealPlanNobodyHome;

  /// Button next to a planned meal: set its servings to the number of people home
  ///
  /// In en, this message translates to:
  /// **'Make it {count}'**
  String mealPlanMakeServings(int count);

  /// Tooltip of the Make it button
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Plan for the one person home} other{Plan for the {count} people home}}'**
  String mealPlanMakeServingsHint(num count);

  /// Toast after filling empty dinners; it carries Undo
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Planned 1 dinner} other{Planned {count} dinners}}'**
  String mealPlanFilledDinners(int count);

  /// Toast when every recipe is already planned this week or in the last six days
  ///
  /// In en, this message translates to:
  /// **'No recipe left to suggest this week'**
  String get mealPlanNothingToFill;

  /// A planned meal of leftovers (no recipe cooked)
  ///
  /// In en, this message translates to:
  /// **'Leftovers'**
  String get mealEntryLeftovers;

  /// Leftovers of a recipe cooked earlier; title is the recipe
  ///
  /// In en, this message translates to:
  /// **'Leftovers: {title}'**
  String mealEntryLeftoversOf(String title);

  /// A planned meal eaten out (no recipe, nothing to shop for)
  ///
  /// In en, this message translates to:
  /// **'Eating out'**
  String get mealEntryEatingOut;

  /// Under a leftovers suggestion in the meal picker: when its recipe was planned; day is a weekday name
  ///
  /// In en, this message translates to:
  /// **'Cooked {day}'**
  String mealEntryCookedOn(String day);

  /// Menu item on leftovers or eating out: pick something else
  ///
  /// In en, this message translates to:
  /// **'Change meal'**
  String get mealPlanChangeMeal;

  /// Menu item: add a short note to a planned meal
  ///
  /// In en, this message translates to:
  /// **'Add a note'**
  String get mealPlanAddNote;

  /// Menu item and sheet title: change a planned meal's note
  ///
  /// In en, this message translates to:
  /// **'Edit note'**
  String get mealPlanEditNote;

  /// Hint in the note field of a planned meal
  ///
  /// In en, this message translates to:
  /// **'Like “at Mira\'s” or “pizza night”'**
  String get mealPlanNoteHint;

  /// Failed change: a leftovers or eating-out night the household's server is too old to save
  ///
  /// In en, this message translates to:
  /// **'This server can\'t save leftovers or eating out yet. It stays on this device until the server is updated.'**
  String get mealPlanEntriesUnsupported;

  /// Calendar day action: opens the meal plan on that day to add a meal
  ///
  /// In en, this message translates to:
  /// **'Plan a meal'**
  String get calendarPlanMeal;

  /// Default event label: chore
  ///
  /// In en, this message translates to:
  /// **'Chore'**
  String get calendarEventChore;

  /// Default event label: recurring
  ///
  /// In en, this message translates to:
  /// **'Repeating'**
  String get calendarEventRecurring;

  /// Default event label: expense
  ///
  /// In en, this message translates to:
  /// **'Expense'**
  String get calendarEventExpense;

  /// Default event label: a household reminder scheduled on a list
  ///
  /// In en, this message translates to:
  /// **'List reminder'**
  String get calendarEventListReminder;

  /// Default event label: reminder
  ///
  /// In en, this message translates to:
  /// **'Reminder'**
  String get calendarEventReminder;

  /// Meal servings in calendar
  ///
  /// In en, this message translates to:
  /// **'{servings, plural, =1{{servings} serving} other{{servings} servings}}'**
  String calendarServingsPpl(num servings);

  /// No-household description for calendar
  ///
  /// In en, this message translates to:
  /// **'Join or create a household to view the calendar'**
  String get calendarNoHouseholdDesc;

  /// CTA to create household
  ///
  /// In en, this message translates to:
  /// **'Create household'**
  String get calendarCreateHousehold;

  /// Week range header
  ///
  /// In en, this message translates to:
  /// **'{weekStart} – {weekEnd}'**
  String calendarWeekHeader(String weekStart, String weekEnd);

  /// Month header label
  ///
  /// In en, this message translates to:
  /// **'{month} {year}'**
  String calendarMonthHeader(String month, num year);

  /// AppBar title for meal plan screen
  ///
  /// In en, this message translates to:
  /// **'Meal plan'**
  String get mealPlanAppBarTitle;

  /// Tooltip for previous week
  ///
  /// In en, this message translates to:
  /// **'Previous week'**
  String get mealPlanPreviousWeek;

  /// Tooltip for next week
  ///
  /// In en, this message translates to:
  /// **'Next week'**
  String get mealPlanNextWeek;

  /// Meal slot: breakfast
  ///
  /// In en, this message translates to:
  /// **'Breakfast'**
  String get mealPlanBreakfast;

  /// Meal slot: lunch
  ///
  /// In en, this message translates to:
  /// **'Lunch'**
  String get mealPlanLunch;

  /// Meal slot: dinner
  ///
  /// In en, this message translates to:
  /// **'Dinner'**
  String get mealPlanDinner;

  /// CTA for empty meal slot
  ///
  /// In en, this message translates to:
  /// **'Add meal'**
  String get mealPlanAddMeal;

  /// Fallback title when recipe name missing
  ///
  /// In en, this message translates to:
  /// **'Recipe'**
  String get mealPlanRecipeFallback;

  /// Compact servings display
  ///
  /// In en, this message translates to:
  /// **'{servings, plural, =1{{servings} serving} other{{servings} servings}}'**
  String mealPlanServings(num servings);

  /// After a planned meal: it was cooked
  ///
  /// In en, this message translates to:
  /// **'Cooked'**
  String get mealPlanCooked;

  /// Tooltip: mark a planned meal from today or before as cooked
  ///
  /// In en, this message translates to:
  /// **'Mark as cooked'**
  String get mealPlanMarkCooked;

  /// Tooltip: take back that a planned meal was cooked
  ///
  /// In en, this message translates to:
  /// **'Mark as not cooked'**
  String get mealPlanUnmarkCooked;

  /// Snackbar when shopping list is created
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Shopping list created with {count} item} other{Shopping list created with {count} items}}'**
  String mealPlanShoppingListCreated(num count);

  /// Snackbar when adding meal fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t add meal.'**
  String get mealPlanCouldNotAdd;

  /// Snackbar when removing meal fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t remove meal.'**
  String get mealPlanCouldNotRemove;

  /// Toast: a planned meal was removed, with Undo
  ///
  /// In en, this message translates to:
  /// **'{title} removed'**
  String mealPlanRemovedSnackbar(String title);

  /// Snackbar when updating meal fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update meal.'**
  String get mealPlanCouldNotUpdate;

  /// Bottom sheet title for recipe picker
  ///
  /// In en, this message translates to:
  /// **'Pick a recipe'**
  String get mealPlanPickRecipe;

  /// Error when recipes fail to load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load recipes'**
  String get mealPlanCouldNotLoadRecipes;

  /// Empty state when no recipes exist
  ///
  /// In en, this message translates to:
  /// **'No recipes yet'**
  String get mealPlanNoRecipes;

  /// Description when no recipes
  ///
  /// In en, this message translates to:
  /// **'Add recipes to plan meals'**
  String get mealPlanAddRecipesDesc;

  /// Search field hint in recipe picker
  ///
  /// In en, this message translates to:
  /// **'Search recipes...'**
  String get mealPlanSearchRecipes;

  /// No search results in recipe picker
  ///
  /// In en, this message translates to:
  /// **'No recipes match \"{query}\"'**
  String mealPlanNoMatch(String query);

  /// Bottom sheet title for servings adjustment
  ///
  /// In en, this message translates to:
  /// **'Servings'**
  String get mealPlanServingsSheet;

  /// Tooltip to reduce servings
  ///
  /// In en, this message translates to:
  /// **'Fewer servings'**
  String get mealPlanFewerServings;

  /// Tooltip to increase servings
  ///
  /// In en, this message translates to:
  /// **'More servings'**
  String get mealPlanMoreServings;

  /// AppBar title for account/profile screen
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get accountAppBarTitle;

  /// Error when profile fails to load
  ///
  /// In en, this message translates to:
  /// **'Failed to load profile. Please try again.'**
  String get accountFailedLoadProfile;

  /// Error when name save fails
  ///
  /// In en, this message translates to:
  /// **'Failed to save name'**
  String get accountFailedSaveName;

  /// Semantics: edit name field
  ///
  /// In en, this message translates to:
  /// **'Edit your name'**
  String get accountEditYourName;

  /// Bottom sheet title for password change
  ///
  /// In en, this message translates to:
  /// **'Change password'**
  String get accountChangePassword;

  /// Validation: all password fields required
  ///
  /// In en, this message translates to:
  /// **'Fill out all password fields.'**
  String get accountFillPasswordFields;

  /// Validation: password too short
  ///
  /// In en, this message translates to:
  /// **'New password must be at least 10 characters.'**
  String get accountPasswordMinLength;

  /// Validation: passwords don't match
  ///
  /// In en, this message translates to:
  /// **'New passwords do not match.'**
  String get accountPasswordsMismatch;

  /// Snackbar when password is changed
  ///
  /// In en, this message translates to:
  /// **'Password changed'**
  String get accountPasswordChanged;

  /// Input label for current password
  ///
  /// In en, this message translates to:
  /// **'Current password'**
  String get accountCurrentPassword;

  /// Input label for new password
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get accountNewPassword;

  /// Input label for confirm password
  ///
  /// In en, this message translates to:
  /// **'Confirm new password'**
  String get accountConfirmPassword;

  /// Button text to change password
  ///
  /// In en, this message translates to:
  /// **'Change password'**
  String get accountChangePasswordButton;

  /// Bottom sheet title for terms
  ///
  /// In en, this message translates to:
  /// **'Terms of Service'**
  String get accountTermsTitle;

  /// Terms of service body text
  ///
  /// In en, this message translates to:
  /// **'mitlist is provided by tropicalthink under the Terms of Service published at mitlist.me/terms. Households of up to four members use the hosted service for free; larger households need a Premium subscription. Use the service responsibly and respect the privacy of the people you share a household with.'**
  String get accountTermsBody;

  /// Dialog title for account deletion
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get accountDeleteAccount;

  /// Dialog body for account deletion
  ///
  /// In en, this message translates to:
  /// **'This permanently removes your account, revokes all sessions, deletes credentials, and anonymizes your shared household history. This cannot be undone.'**
  String get accountDeleteAccountBody;

  /// Button to log out
  ///
  /// In en, this message translates to:
  /// **'Log out'**
  String get accountLogOut;

  /// Delete-account confirmation, shown when the person pays through the App Store, which the server cannot cancel.
  ///
  /// In en, this message translates to:
  /// **'You subscribe through the App Store. Deleting your account does not cancel it: cancel it in the App Store first, or it keeps renewing.'**
  String get accountDeleteAppStoreWarning;

  /// Delete-account confirmation, shown when the person pays through Google Play, which the server cannot cancel.
  ///
  /// In en, this message translates to:
  /// **'You subscribe through Google Play. Deleting your account does not cancel it: cancel it in Google Play first, or it keeps renewing.'**
  String get accountDeletePlayWarning;

  /// Button to delete your account
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get accountDeleteAccountButton;

  /// No description provided for @accountPreferencesSection.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get accountPreferencesSection;

  /// You > Data: the switch that turns first-party product events on (off by default)
  ///
  /// In en, this message translates to:
  /// **'Share how you use mitlist'**
  String get accountProductEventsTitle;

  /// You > Data: one sentence saying what the product events switch sends
  ///
  /// In en, this message translates to:
  /// **'Sends which setup steps and Home actions you use to mitlist\'s own server, with your account. Never names, lists or anything you write.'**
  String get accountProductEventsBody;

  /// No description provided for @accountAboutSection.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get accountAboutSection;

  /// No description provided for @accountExportRow.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get accountExportRow;

  /// No description provided for @accountAdvancedRow.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get accountAdvancedRow;

  /// Section title for household info
  ///
  /// In en, this message translates to:
  /// **'Household'**
  String get accountHouseholdSection;

  /// Semantics for household switch
  ///
  /// In en, this message translates to:
  /// **'Switch to {name}'**
  String accountSwitchToHousehold(String name);

  /// Menu row: appearance settings
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get accountAppearance;

  /// Theme option: follow system
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get accountAppearanceSystem;

  /// Theme option: light mode
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get accountAppearanceLight;

  /// Theme option: dark mode
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get accountAppearanceDark;

  /// Menu row: text size setting
  ///
  /// In en, this message translates to:
  /// **'Text size'**
  String get accountTextSize;

  /// Text size option: small
  ///
  /// In en, this message translates to:
  /// **'Small'**
  String get accountTextSizeSmall;

  /// Text size option: default
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get accountTextSizeDefault;

  /// Text size option: large
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get accountTextSizeLarge;

  /// Text size option: extra large
  ///
  /// In en, this message translates to:
  /// **'Extra large'**
  String get accountTextSizeExtraLarge;

  /// Menu row: bold text toggle
  ///
  /// In en, this message translates to:
  /// **'Bold text'**
  String get accountBoldText;

  /// Subtitle explaining the bold text toggle
  ///
  /// In en, this message translates to:
  /// **'Heavier type across the app for easier reading'**
  String get accountBoldTextHint;

  /// Menu row: change password
  ///
  /// In en, this message translates to:
  /// **'Change password'**
  String get accountChangePasswordRow;

  /// Menu row: app version
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get accountVersion;

  /// You row (and sheet title) holding appearance, text size, bold text, accent colour and language
  ///
  /// In en, this message translates to:
  /// **'Display and language'**
  String get accountDisplayRow;

  /// Menu row: terms of service
  ///
  /// In en, this message translates to:
  /// **'Terms of Service'**
  String get accountTermsRow;

  /// Menu row: open data attribution
  ///
  /// In en, this message translates to:
  /// **'Open data'**
  String get accountOpenDataRow;

  /// Menu row: opens the support/donate page
  ///
  /// In en, this message translates to:
  /// **'Support mitlist'**
  String get accountSupportRow;

  /// Menu row: shows which server the app talks to
  ///
  /// In en, this message translates to:
  /// **'Server'**
  String get accountServerRow;

  /// Bottom sheet title for open data attribution
  ///
  /// In en, this message translates to:
  /// **'Open data attribution'**
  String get accountOpenDataTitle;

  /// Open data attribution body text (what the word model learned from)
  ///
  /// In en, this message translates to:
  /// **'mitlist reads grocery words on your device. It learned them from Wikidata (wikidata.org), which is free for everyone to use (CC0), and from the food list of the US Department of Agriculture (USDA FoodData Central), which is in the public domain.'**
  String get accountOpenDataBody;

  /// Card title for guest account status
  ///
  /// In en, this message translates to:
  /// **'You\'re on a guest account'**
  String get accountGuestTitle;

  /// Button to upgrade from guest
  ///
  /// In en, this message translates to:
  /// **'Create full account'**
  String get accountCreateFullAccount;

  /// Menu row in You > Data > Export: download everything the person may take with them (their account and their households' content) as one JSON file
  ///
  /// In en, this message translates to:
  /// **'All my data (JSON)'**
  String get accountExportEverything;

  /// Toast after 'All my data' on a server from before the full data export (v1.0.5 and older)
  ///
  /// In en, this message translates to:
  /// **'This server doesn\'t offer exporting all your data yet.'**
  String get accountExportUnsupported;

  /// Menu row: export expenses as CSV
  ///
  /// In en, this message translates to:
  /// **'Export expenses (CSV)'**
  String get accountExportCSV;

  /// Menu row: share expenses as JSON
  ///
  /// In en, this message translates to:
  /// **'Share expenses (JSON)'**
  String get accountShareJSON;

  /// Menu row: copy expenses JSON
  ///
  /// In en, this message translates to:
  /// **'Copy expenses (JSON)'**
  String get accountCopyJSON;

  /// Menu row: export the household calendar as an iCalendar file
  ///
  /// In en, this message translates to:
  /// **'Export calendar (.ics)'**
  String get accountExportCalendar;

  /// Snackbar when JSON is copied
  ///
  /// In en, this message translates to:
  /// **'Expenses JSON copied to clipboard'**
  String get accountJSONCopied;

  /// Bottom sheet title for account creation
  ///
  /// In en, this message translates to:
  /// **'Create your account'**
  String get accountCreateAccountTitle;

  /// Validation: all fields required
  ///
  /// In en, this message translates to:
  /// **'Please fill in all fields.'**
  String get accountFillAllFields;

  /// Input label for name
  ///
  /// In en, this message translates to:
  /// **'Your name'**
  String get accountYourName;

  /// Placeholder for name input
  ///
  /// In en, this message translates to:
  /// **'e.g. Alex Smith'**
  String get accountYourNameHint;

  /// Input label for email
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get accountEmail;

  /// Placeholder for email input
  ///
  /// In en, this message translates to:
  /// **'you@example.com'**
  String get accountEmailHint;

  /// Input label for password
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get accountPassword;

  /// Button text while creating account
  ///
  /// In en, this message translates to:
  /// **'Creating account…'**
  String get accountCreatingAccount;

  /// Button to submit account creation
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get accountCreateAccount;

  /// Snackbar after account creation
  ///
  /// In en, this message translates to:
  /// **'Account created. Welcome.'**
  String get accountCreatedWelcome;

  /// AppBar title for notifications screen
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notificationsAppBarTitle;

  /// Button to mark all notifications read
  ///
  /// In en, this message translates to:
  /// **'Mark all read'**
  String get notificationsMarkAllRead;

  /// Error when notifications fail to load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your notifications. Check your connection and try again.'**
  String get notificationsFailedLoad;

  /// Error when notification pagination fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load older notifications. Try again in a moment.'**
  String get notificationsFailedLoadMore;

  /// Error when mark-all-read fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t mark them as read. Try again in a moment.'**
  String get notificationsFailedMarkAllRead;

  /// Error when marking single notification fails
  ///
  /// In en, this message translates to:
  /// **'Failed to mark as read.'**
  String get notificationsFailedMarkRead;

  /// No-household description for notifications
  ///
  /// In en, this message translates to:
  /// **'Create or join a household to receive notifications.'**
  String get notificationsNoHouseholdDesc;

  /// Empty state when no notifications
  ///
  /// In en, this message translates to:
  /// **'No notifications yet'**
  String get notificationsNoNotifications;

  /// Description for empty notifications
  ///
  /// In en, this message translates to:
  /// **'When someone adds a chore, splits a bill, or mentions you, it will show up here.'**
  String get notificationsNoNotificationsDesc;

  /// Semantics label for unread notification
  ///
  /// In en, this message translates to:
  /// **'Unread, {title}'**
  String notificationsUnreadLabel(String title);

  /// Feed section header: notifications from today
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get notificationsSectionToday;

  /// Feed section header: notifications from yesterday
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get notificationsSectionYesterday;

  /// Feed section header: older notifications
  ///
  /// In en, this message translates to:
  /// **'Earlier'**
  String get notificationsSectionEarlier;

  /// Relative time: under a minute ago
  ///
  /// In en, this message translates to:
  /// **'now'**
  String get notificationsTimeNow;

  /// Compact relative time in minutes
  ///
  /// In en, this message translates to:
  /// **'{minutes}m'**
  String notificationsTimeMinutes(int minutes);

  /// Compact relative time in hours
  ///
  /// In en, this message translates to:
  /// **'{hours}h'**
  String notificationsTimeHours(int hours);

  /// Compact relative time in days
  ///
  /// In en, this message translates to:
  /// **'{days}d'**
  String notificationsTimeDays(int days);

  /// AppBar title for notification preferences
  ///
  /// In en, this message translates to:
  /// **'Notification preferences'**
  String get notifPrefAppBarTitle;

  /// Error when preferences fail to load
  ///
  /// In en, this message translates to:
  /// **'Failed to load notification preferences.'**
  String get notifPrefFailedLoad;

  /// Error when a notification preference save fails
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save that preference. Check your connection and try again.'**
  String get notifPrefFailedSave;

  /// No-household description for preferences
  ///
  /// In en, this message translates to:
  /// **'Join or create a household to configure notification preferences.'**
  String get notifPrefNoHouseholdDesc;

  /// Empty state when no preferences
  ///
  /// In en, this message translates to:
  /// **'No preferences yet'**
  String get notifPrefNoPreferences;

  /// Description for empty preferences
  ///
  /// In en, this message translates to:
  /// **'Preferences are created when you join a household. If you just joined, they should appear shortly.'**
  String get notifPrefNoPreferencesDesc;

  /// Fallback group name for preferences
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifPrefGroupName;

  /// Toggle label for day-of chore reminders
  ///
  /// In en, this message translates to:
  /// **'My chores, on the morning they\'re due'**
  String get notifPrefChoreDueDayOf;

  /// Toggle label for list item notifications
  ///
  /// In en, this message translates to:
  /// **'List item added'**
  String get notifPrefListItemAdded;

  /// Toggle label for money notifications
  ///
  /// In en, this message translates to:
  /// **'Money activity'**
  String get notifPrefExpenseCreated;

  /// Toggle subtitle for money notifications
  ///
  /// In en, this message translates to:
  /// **'Expenses, repeating charges, and settlements'**
  String get notifPrefExpenseCreatedDesc;

  /// Toggle label for meal plan notifications
  ///
  /// In en, this message translates to:
  /// **'Meal plan changed'**
  String get notifPrefMealPlanChanged;

  /// Toggle label for weekly digest
  ///
  /// In en, this message translates to:
  /// **'Weekly digest'**
  String get notifPrefWeeklyDigest;

  /// Toggle label for pinwall reminders
  ///
  /// In en, this message translates to:
  /// **'Reminders'**
  String get notifPrefPinwallReminders;

  /// Toggle subtitle for pinwall reminders
  ///
  /// In en, this message translates to:
  /// **'When a pinwall note or a list reminder comes due'**
  String get notifPrefPinwallRemindersDesc;

  /// Toggle label for push notifications
  ///
  /// In en, this message translates to:
  /// **'Push notifications'**
  String get notifPrefPushNotifications;

  /// Toggle label for email notifications
  ///
  /// In en, this message translates to:
  /// **'Email notifications'**
  String get notifPrefEmailNotifications;

  /// Toggle subtitle for email notifications
  ///
  /// In en, this message translates to:
  /// **'Receive important reminders by email'**
  String get notifPrefEmailNotificationsDesc;

  /// AppBar title for shopping trip
  ///
  /// In en, this message translates to:
  /// **'Shopping trip'**
  String get shoppingTripAppBarTitle;

  /// Tooltip to pick a store
  ///
  /// In en, this message translates to:
  /// **'Choose store'**
  String get shoppingTripChooseStore;

  /// Empty state when no lists
  ///
  /// In en, this message translates to:
  /// **'No lists yet'**
  String get shoppingTripNoLists;

  /// Description when no lists
  ///
  /// In en, this message translates to:
  /// **'Create a shopping list to start a trip'**
  String get shoppingTripNoListsDesc;

  /// Empty state when no open items
  ///
  /// In en, this message translates to:
  /// **'All caught up'**
  String get shoppingTripAllCaughtUp;

  /// Description when all caught up
  ///
  /// In en, this message translates to:
  /// **'No open items across your lists. Add items to a list to see them here.'**
  String get shoppingTripAllCaughtUpDesc;

  /// Default aisle sorting label
  ///
  /// In en, this message translates to:
  /// **'Sorted by store aisles'**
  String get shoppingTripSortedByAisles;

  /// Store-specific aisle sorting label
  ///
  /// In en, this message translates to:
  /// **'Sorted by {store} aisles'**
  String shoppingTripSortedByStoreAisles(String store);

  /// Button that ends a shopping trip; each tick was already saved
  ///
  /// In en, this message translates to:
  /// **'Finish trip'**
  String get shoppingTripFinish;

  /// Basket bar: collected count and price
  ///
  /// In en, this message translates to:
  /// **'/ {collected} collected{price}'**
  String shoppingTripBasketBar(num collected, String price);

  /// Snackbar when items are checked off with prices
  ///
  /// In en, this message translates to:
  /// **'Trip done, {amount} in the basket'**
  String shoppingTripItemsWorthDone(String amount);

  /// Snackbar action to create expense
  ///
  /// In en, this message translates to:
  /// **'Add expense'**
  String get shoppingTripAddExpense;

  /// Fallback list name
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get shoppingTripFallbackList;

  /// AppBar title for scanner screen
  ///
  /// In en, this message translates to:
  /// **'Scanner'**
  String get scannerAppBarTitle;

  /// Scanner screen: what it reads and that it stays on the device
  ///
  /// In en, this message translates to:
  /// **'Take a photo of a shopping list, handwritten or printed. It is read on this device.'**
  String get scannerListHint;

  /// Option to take a photo
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get scannerTakePhoto;

  /// Option to pick from gallery
  ///
  /// In en, this message translates to:
  /// **'Choose from gallery'**
  String get scannerChooseFromGallery;

  /// Back button tooltip
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get smartCaptureBack;

  /// Toggle to show enhanced image
  ///
  /// In en, this message translates to:
  /// **'Show enhanced'**
  String get smartCaptureShowEnhanced;

  /// Toggle to show original image
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get smartCaptureOriginal;

  /// Button to accept imperfect capture
  ///
  /// In en, this message translates to:
  /// **'Use anyway'**
  String get smartCaptureUseAnyway;

  /// Button to use the capture
  ///
  /// In en, this message translates to:
  /// **'Use scan'**
  String get smartCaptureUseScan;

  /// Button to retake the photo
  ///
  /// In en, this message translates to:
  /// **'Retake'**
  String get smartCaptureRetake;

  /// Quality label: ready
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get smartCaptureReady;

  /// Quality label: usable
  ///
  /// In en, this message translates to:
  /// **'Usable'**
  String get smartCaptureUsable;

  /// Quality label: retake suggested
  ///
  /// In en, this message translates to:
  /// **'Retake suggested'**
  String get smartCaptureRetakeSuggested;

  /// Error when camera is unavailable
  ///
  /// In en, this message translates to:
  /// **'No camera available.'**
  String get liveSmartCaptureNoCamera;

  /// Error when camera fails to open
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the camera.'**
  String get liveSmartCaptureCouldNotOpen;

  /// Hint text for camera framing
  ///
  /// In en, this message translates to:
  /// **'Frame the list'**
  String get liveSmartCaptureFrameList;

  /// Camera hint: the list's edges are not visible yet
  ///
  /// In en, this message translates to:
  /// **'Find the list edges'**
  String get captureHintFindEdges;

  /// Camera hint: the list is too small in the picture
  ///
  /// In en, this message translates to:
  /// **'Move closer'**
  String get captureHintMoveCloser;

  /// Camera hint: the list's edges are found
  ///
  /// In en, this message translates to:
  /// **'Edges found'**
  String get captureHintEdgesFound;

  /// Camera hint: the list touches the edge of the picture
  ///
  /// In en, this message translates to:
  /// **'Leave room around the edges'**
  String get captureHintLeaveRoom;

  /// Continue as guest: this build has no device or browser check set up
  ///
  /// In en, this message translates to:
  /// **'Guest sign-up isn\'t available in this version of the app. Create an account instead.'**
  String get guestCheckNotConfigured;

  /// Continue as guest on the web: the browser check script was blocked
  ///
  /// In en, this message translates to:
  /// **'The sign-up check couldn\'t load. Check for a blocker and try again.'**
  String get guestCheckBlocked;

  /// Continue as guest: the device or browser check did not pass
  ///
  /// In en, this message translates to:
  /// **'Guest sign-up couldn\'t be verified. Try again.'**
  String get guestCheckFailed;

  /// Invite QR scanner: the button that toggles the phone light
  ///
  /// In en, this message translates to:
  /// **'Turn the light on or off'**
  String get inviteScanTorchTooltip;

  /// Camera hint: the picture is blurred
  ///
  /// In en, this message translates to:
  /// **'Hold steady'**
  String get captureHintHoldSteady;

  /// Camera hint: the photo could not be read
  ///
  /// In en, this message translates to:
  /// **'Try a clearer photo'**
  String get captureHintClearerPhoto;

  /// Camera hint: the picture is too dark
  ///
  /// In en, this message translates to:
  /// **'Find more light'**
  String get captureHintMoreLight;

  /// Camera hint: too bright or reflections
  ///
  /// In en, this message translates to:
  /// **'Avoid the glare'**
  String get captureHintReduceGlare;

  /// Camera hint: the picture is good
  ///
  /// In en, this message translates to:
  /// **'Ready to scan'**
  String get captureHintReadyToScan;

  /// Camera hint: the picture is acceptable
  ///
  /// In en, this message translates to:
  /// **'Looks usable'**
  String get captureHintLooksUsable;

  /// Fallback error when camera is missing
  ///
  /// In en, this message translates to:
  /// **'Camera unavailable'**
  String get liveSmartCaptureCameraUnavailable;

  /// Button to pick from gallery
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get liveSmartCaptureGallery;

  /// Button to scan/capture
  ///
  /// In en, this message translates to:
  /// **'Scan'**
  String get liveSmartCaptureScan;

  /// Error when photo capture fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t capture that photo.'**
  String get liveSmartCaptureCouldNotCapture;

  /// Under the heading of the unsure lines of a scan, where some stand open
  ///
  /// In en, this message translates to:
  /// **'Tap what each one says. A line you leave open stays off the list.'**
  String get scanCheckPick;

  /// Heading over the lines of a scan that were read without doubt
  ///
  /// In en, this message translates to:
  /// **'Read clearly'**
  String get scanCheckRest;

  /// Heading over the photo of a scanned list
  ///
  /// In en, this message translates to:
  /// **'Something missing? Tap it on the photo.'**
  String get scanCheckMissing;

  /// Button: add a line to the scan by hand
  ///
  /// In en, this message translates to:
  /// **'Add a line'**
  String get scanCheckAddLine;

  /// Button: another photo of the same list
  ///
  /// In en, this message translates to:
  /// **'Add another photo'**
  String get scanCheckAddPhoto;

  /// Button: take the photo again
  ///
  /// In en, this message translates to:
  /// **'Take a new photo'**
  String get scanCheckRetake;

  /// Shown when much of a photographed list could not be read
  ///
  /// In en, this message translates to:
  /// **'This photo is hard to read. One taken closer, in good light, may read better.'**
  String get scanCheckHard;

  /// Shown when a photo has no list on it
  ///
  /// In en, this message translates to:
  /// **'No list found on this photo.'**
  String get scanCheckNothing;

  /// How far the reading of a photo is
  ///
  /// In en, this message translates to:
  /// **'Line {n} of {count}'**
  String scanCheckProgress(int n, int count);

  /// Over the add button: lines of the scan nobody has said what they are
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} open line stays off} other{{count} open lines stay off}}'**
  String scanCheckOpenLines(int count);

  /// Under a scanned line that is on the list already
  ///
  /// In en, this message translates to:
  /// **'Already on the list'**
  String get scanCheckOnList;

  /// Under a scanned line whose amount goes onto a line of the list
  ///
  /// In en, this message translates to:
  /// **'Goes onto {item} on the list'**
  String scanCheckTopsUp(String item);

  /// Under a scanned line that names the same thing as one before it
  ///
  /// In en, this message translates to:
  /// **'Stands there twice, added once'**
  String get scanCheckTwice;

  /// Screen reader: the ways to read one line of the photo
  ///
  /// In en, this message translates to:
  /// **'Line {n}: what does it say?'**
  String scanCheckWhat(int n);

  /// Screen reader: the field for what a line of the photo says
  ///
  /// In en, this message translates to:
  /// **'What it says'**
  String get scanCheckWhatField;

  /// Chip: type what the line says
  ///
  /// In en, this message translates to:
  /// **'Type it'**
  String get scanCheckType;

  /// Screen reader: the piece of the photo with one line
  ///
  /// In en, this message translates to:
  /// **'Photo of line {n}'**
  String scanCheckPiece(int n);

  /// Screen reader: the photo of the list
  ///
  /// In en, this message translates to:
  /// **'Photo of the list'**
  String get scanCheckPhoto;

  /// Heading over the lines of one of several photos
  ///
  /// In en, this message translates to:
  /// **'Photo {n}'**
  String scanCheckPhotoNumber(int n);

  /// Button: put a scanned line that was left out on the list after all
  ///
  /// In en, this message translates to:
  /// **'Put {item} back'**
  String scanCheckPutBack(String item);

  /// The camera may not be used
  ///
  /// In en, this message translates to:
  /// **'The camera isn’t allowed. Allow it in the phone’s settings, or pick a photo from the gallery.'**
  String get liveSmartCaptureRefused;

  /// AppBar title when reviewing items
  ///
  /// In en, this message translates to:
  /// **'Check your list'**
  String get scanReviewReviewItems;

  /// Heading over the scanned lines the reader is unsure of
  ///
  /// In en, this message translates to:
  /// **'Not sure about these'**
  String get scanReviewNotSure;

  /// Dialog title when leaving the scan review with unsure lines not added
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} line is not on the list yet} other{{count} lines are not on the list yet}}'**
  String scanReviewNotAddedYet(int count);

  /// Dialog button: leaves the unsure scanned lines off the list
  ///
  /// In en, this message translates to:
  /// **'Leave out'**
  String get scanReviewLeaveOut;

  /// Section label for ignored items
  ///
  /// In en, this message translates to:
  /// **'Left out'**
  String get scanReviewIgnored;

  /// Bottom sheet title for new list creation
  ///
  /// In en, this message translates to:
  /// **'New list'**
  String get scanReviewNewList;

  /// Bottom sheet title for list picker
  ///
  /// In en, this message translates to:
  /// **'Add to which list?'**
  String get scanReviewAddToWhichList;

  /// Option to create a new list
  ///
  /// In en, this message translates to:
  /// **'New list…'**
  String get scanReviewNewListOption;

  /// Default name for a scanned list
  ///
  /// In en, this message translates to:
  /// **'Scanned list'**
  String get scanReviewScannedList;

  /// Button to create the new list
  ///
  /// In en, this message translates to:
  /// **'Create list'**
  String get scanReviewCreateList;

  /// Semantics: remove scanned item
  ///
  /// In en, this message translates to:
  /// **'Remove {item}'**
  String scanReviewRemoveItem(String item);

  /// Bottom sheet title for editing item
  ///
  /// In en, this message translates to:
  /// **'Edit item'**
  String get scanReviewEditItem;

  /// AppBar title for share target screen
  ///
  /// In en, this message translates to:
  /// **'Save to mitlist'**
  String get shareTargetAppBarTitle;

  /// TextField label for shared content
  ///
  /// In en, this message translates to:
  /// **'Shared text'**
  String get shareTargetSharedText;

  /// Name of a list or recipe made from a shared link that has no title of its own
  ///
  /// In en, this message translates to:
  /// **'Shared link'**
  String get shareTargetSharedLinkTitle;

  /// Name of a list made from shared text that has no title line
  ///
  /// In en, this message translates to:
  /// **'Shared items'**
  String get shareTargetSharedItemsTitle;

  /// TextField hint for shared content
  ///
  /// In en, this message translates to:
  /// **'Paste or type the shared text here…'**
  String get shareTargetPasteHint;

  /// Button to add photos
  ///
  /// In en, this message translates to:
  /// **'Add photos'**
  String get shareTargetAddPhotos;

  /// Button text showing photo count
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} photo added} other{{count} photos added}}'**
  String shareTargetPhotosAdded(num count);

  /// Destination option: lists
  ///
  /// In en, this message translates to:
  /// **'Lists'**
  String get shareTargetDestLists;

  /// Description for lists destination
  ///
  /// In en, this message translates to:
  /// **'Save to a shopping or to-do list'**
  String get shareTargetDestListsDesc;

  /// Destination option: pinwall
  ///
  /// In en, this message translates to:
  /// **'Pinwall'**
  String get shareTargetDestPinwall;

  /// Description for pinwall destination
  ///
  /// In en, this message translates to:
  /// **'Post a note (and optional photos) to your household'**
  String get shareTargetDestPinwallDesc;

  /// Destination option: recipes
  ///
  /// In en, this message translates to:
  /// **'Recipes'**
  String get shareTargetDestRecipes;

  /// Description for recipes destination
  ///
  /// In en, this message translates to:
  /// **'Add to saved recipes'**
  String get shareTargetDestRecipesDesc;

  /// Bottom sheet title for household picker
  ///
  /// In en, this message translates to:
  /// **'Select household'**
  String get shareTargetSelectHousehold;

  /// Snackbar when content is saved
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get shareTargetSaved;

  /// Error when save fails
  ///
  /// In en, this message translates to:
  /// **'Failed to save. Please try again.'**
  String get shareTargetFailedSave;

  /// Validation: content required
  ///
  /// In en, this message translates to:
  /// **'Paste or type something to save.'**
  String get shareTargetValidationText;

  /// Validation: note or photo required
  ///
  /// In en, this message translates to:
  /// **'Add a note or at least one photo.'**
  String get shareTargetValidationNote;

  /// Validation: household required
  ///
  /// In en, this message translates to:
  /// **'Create or join a household first.'**
  String get shareTargetValidationHousehold;

  /// Bottom sheet title for expense creation
  ///
  /// In en, this message translates to:
  /// **'Add expense'**
  String get expenseCreationTitle;

  /// Placeholder for amount input
  ///
  /// In en, this message translates to:
  /// **'0.00'**
  String get expenseCreationAmountHint;

  /// Placeholder for FX rate input
  ///
  /// In en, this message translates to:
  /// **'Rate: 1 {currency} = ? {groupCurrency}'**
  String expenseCreationRateHint(String currency, String groupCurrency);

  /// Placeholder for expense description
  ///
  /// In en, this message translates to:
  /// **'What\'s this for?'**
  String get expenseCreationWhatsItFor;

  /// Label for the expense category picker
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get expenseCreationCategoryLabel;

  /// Prefix on the expense sheet date row, e.g. Date · 3 Aug 2026
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get expenseCreationDatePrefix;

  /// Expense category
  ///
  /// In en, this message translates to:
  /// **'Groceries'**
  String get expenseCategoryGroceries;

  /// Expense category
  ///
  /// In en, this message translates to:
  /// **'Dining'**
  String get expenseCategoryDining;

  /// Expense category
  ///
  /// In en, this message translates to:
  /// **'Transport'**
  String get expenseCategoryTransport;

  /// Expense category
  ///
  /// In en, this message translates to:
  /// **'Utilities'**
  String get expenseCategoryUtilities;

  /// Expense category
  ///
  /// In en, this message translates to:
  /// **'Household'**
  String get expenseCategoryHousehold;

  /// Expense category
  ///
  /// In en, this message translates to:
  /// **'Entertainment'**
  String get expenseCategoryEntertainment;

  /// Expense category
  ///
  /// In en, this message translates to:
  /// **'Health'**
  String get expenseCategoryHealth;

  /// Expense category (default/fallback)
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get expenseCategoryOther;

  /// Placeholder for optional notes
  ///
  /// In en, this message translates to:
  /// **'Notes (optional)'**
  String get expenseCreationNotesHint;

  /// Date button label for a recurring expense's first occurrence
  ///
  /// In en, this message translates to:
  /// **'Starts {date}'**
  String expenseCreationStartsOn(String date);

  /// Repeat summary line for a one-off expense
  ///
  /// In en, this message translates to:
  /// **'Doesn\'t repeat'**
  String get expenseCreationRepeatNever;

  /// Repeat frequency chip meaning no repeat
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get expenseCreationRepeatNeverOption;

  /// Repeat summary line
  ///
  /// In en, this message translates to:
  /// **'Repeats daily'**
  String get expenseCreationRepeatDaily;

  /// Repeat summary line
  ///
  /// In en, this message translates to:
  /// **'Repeats weekly'**
  String get expenseCreationRepeatWeekly;

  /// Repeat summary line
  ///
  /// In en, this message translates to:
  /// **'Repeats every 2 weeks'**
  String get expenseCreationRepeatBiweekly;

  /// Repeat summary line
  ///
  /// In en, this message translates to:
  /// **'Repeats monthly'**
  String get expenseCreationRepeatMonthly;

  /// Repeat summary line
  ///
  /// In en, this message translates to:
  /// **'Repeats quarterly'**
  String get expenseCreationRepeatQuarterly;

  /// Repeat summary line
  ///
  /// In en, this message translates to:
  /// **'Repeats yearly'**
  String get expenseCreationRepeatYearly;

  /// Explains why the currency selector is hidden for recurring expenses
  ///
  /// In en, this message translates to:
  /// **'Repeating expenses are recorded in {currency}.'**
  String expenseCreationRepeatCurrencyHint(String currency);

  /// Sheet title when creating a recurring expense
  ///
  /// In en, this message translates to:
  /// **'New repeating expense'**
  String get expenseCreationRecurringTitle;

  /// Sheet title when editing a recurring expense
  ///
  /// In en, this message translates to:
  /// **'Edit repeating expense'**
  String get expenseCreationRecurringEditTitle;

  /// Toast after creating a recurring expense
  ///
  /// In en, this message translates to:
  /// **'Repeating expense added'**
  String get expenseCreationRecurringAdded;

  /// Toast after updating a recurring expense
  ///
  /// In en, this message translates to:
  /// **'Repeating expense updated'**
  String get expenseCreationRecurringSaved;

  /// Tooltip for editing a recurring expense
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get recurringEditTooltip;

  /// Section label for split mode
  ///
  /// In en, this message translates to:
  /// **'Split mode'**
  String get expenseCreationSplitMode;

  /// Running total shown beside the split mode label, e.g. 'Total $42.00'
  ///
  /// In en, this message translates to:
  /// **'Total {amount}'**
  String expenseCreationSplitTotal(String amount);

  /// Equal split mode
  ///
  /// In en, this message translates to:
  /// **'Equal'**
  String get expenseCreationSplitEqual;

  /// Exact amounts split mode
  ///
  /// In en, this message translates to:
  /// **'Exact'**
  String get expenseCreationSplitExact;

  /// Shares split mode
  ///
  /// In en, this message translates to:
  /// **'Shares'**
  String get expenseCreationSplitShares;

  /// Percentage split mode
  ///
  /// In en, this message translates to:
  /// **'Percent'**
  String get expenseCreationSplitPercent;

  /// Hint for exact split mode
  ///
  /// In en, this message translates to:
  /// **'Enter the exact amount each person owes.'**
  String get expenseCreationSplitHintExact;

  /// Hint for percent split mode
  ///
  /// In en, this message translates to:
  /// **'Enter each person\'s share; must total 100%.'**
  String get expenseCreationSplitHintPercent;

  /// Hint for shares split mode
  ///
  /// In en, this message translates to:
  /// **'Split by shares, e.g. 2 shares pays double.'**
  String get expenseCreationSplitHintShares;

  /// Hint for equal split mode
  ///
  /// In en, this message translates to:
  /// **'Split the total evenly among selected members.'**
  String get expenseCreationSplitHintEqual;

  /// Shares column label
  ///
  /// In en, this message translates to:
  /// **'Shares'**
  String get expenseCreationSplitSharesLabel;

  /// Amount column label
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get expenseCreationSplitValuesAmount;

  /// Percent column label
  ///
  /// In en, this message translates to:
  /// **'%'**
  String get expenseCreationSplitValuesPercent;

  /// Section label for payer selection
  ///
  /// In en, this message translates to:
  /// **'Paid by'**
  String get expenseCreationPaidBy;

  /// Section label for split participants
  ///
  /// In en, this message translates to:
  /// **'Split with'**
  String get expenseCreationSplitWith;

  /// Prompt when no splitters selected
  ///
  /// In en, this message translates to:
  /// **'Select at least one person to split with.'**
  String get expenseCreationSelectSplitter;

  /// Prompt when amount is empty
  ///
  /// In en, this message translates to:
  /// **'Enter an amount above to preview each share.'**
  String get expenseCreationEnterAmount;

  /// Validation: invalid amount
  ///
  /// In en, this message translates to:
  /// **'Enter a valid amount greater than zero.'**
  String get expenseCreationValidationAmount;

  /// Validation: an amount that reads both as thousands and as a decimal
  ///
  /// In en, this message translates to:
  /// **'Did you mean {whole}? Leave out the thousands separator.'**
  String expenseCreationAmountAmbiguous(String whole);

  /// Validation: invalid FX rate
  ///
  /// In en, this message translates to:
  /// **'Enter a conversion rate greater than zero.'**
  String get expenseCreationValidationRate;

  /// Subtle hint shown when FX rate was prefilled from the live-rate endpoint
  ///
  /// In en, this message translates to:
  /// **'Rate auto-filled — you can edit it.'**
  String get expenseCreationRateAutoFilled;

  /// Snackbar when expense is created
  ///
  /// In en, this message translates to:
  /// **'Expense added'**
  String get expenseCreationExpenseAdded;

  /// Collapsed one-line summary of payer + split mode
  ///
  /// In en, this message translates to:
  /// **'Paid by {payer} · split {how}'**
  String expenseCreationSummaryPaidBySplit(String payer, String how);

  /// Payer name shown when the current user paid
  ///
  /// In en, this message translates to:
  /// **'you'**
  String get expenseCreationSummaryYou;

  /// Split descriptor in the summary line, equal mode
  ///
  /// In en, this message translates to:
  /// **'equally'**
  String get expenseCreationSplitHowEqual;

  /// Split descriptor in the summary line, exact-amount mode
  ///
  /// In en, this message translates to:
  /// **'by exact amounts'**
  String get expenseCreationSplitHowExact;

  /// Split descriptor in the summary line, shares mode
  ///
  /// In en, this message translates to:
  /// **'by shares'**
  String get expenseCreationSplitHowShares;

  /// Split descriptor in the summary line, percentage mode
  ///
  /// In en, this message translates to:
  /// **'by percentages'**
  String get expenseCreationSplitHowPercent;

  /// Semantic label for the tappable summary line that expands the split editor
  ///
  /// In en, this message translates to:
  /// **'Edit who paid and how it\'s split'**
  String get expenseCreationEditSplitSemantic;

  /// Board chip label for pinwall
  ///
  /// In en, this message translates to:
  /// **'Pinwall'**
  String get pinwallBoardLabel;

  /// Hint text for pinwall interactions
  ///
  /// In en, this message translates to:
  /// **'Drag notes to move  ·  Pinch to zoom'**
  String get pinwallDragHint;

  /// Board button that opens the note composer
  ///
  /// In en, this message translates to:
  /// **'Add a note'**
  String get pinwallAddNote;

  /// Accessibility label listing the household members currently viewing the board
  ///
  /// In en, this message translates to:
  /// **'{names} here now'**
  String pinwallPresenceHere(String names);

  /// Button/semantics to close pinwall
  ///
  /// In en, this message translates to:
  /// **'Close board'**
  String get pinwallCloseBoard;

  /// Empty state for pinwall board
  ///
  /// In en, this message translates to:
  /// **'Nothing pinned yet.\nAdd a note for the house: the WiFi code, a reminder, a thank-you.'**
  String get pinwallEmptyBoard;

  /// Semantics label for a pinwall note
  ///
  /// In en, this message translates to:
  /// **'{user} · {content}'**
  String pinwallNoteSemantics(String user, String content);

  /// Label for active pinwall reminder
  ///
  /// In en, this message translates to:
  /// **'Reminder · {text}'**
  String pinwallReminderLabel(String text);

  /// Label for past pinwall reminder
  ///
  /// In en, this message translates to:
  /// **'Reminded · {text}'**
  String pinwallRemindedLabel(String text);

  /// DatePicker help text for pinwall reminder
  ///
  /// In en, this message translates to:
  /// **'Choose reminder date'**
  String get pinwallChooseReminderDate;

  /// TimePicker help text for pinwall reminder
  ///
  /// In en, this message translates to:
  /// **'Choose reminder time'**
  String get pinwallChooseReminderTime;

  /// Title of the link entity bottom sheet
  ///
  /// In en, this message translates to:
  /// **'Link to…'**
  String get pinwallLinkTo;

  /// Button to remove linked entity
  ///
  /// In en, this message translates to:
  /// **'Remove link'**
  String get pinwallRemoveLink;

  /// Semantics label to open the pinwall board
  ///
  /// In en, this message translates to:
  /// **'Open pinwall board'**
  String get pinwallOpenBoard;

  /// Button text to link a post to an entity
  ///
  /// In en, this message translates to:
  /// **'Link to a chore, list…'**
  String get pinwallLinkToChore;

  /// Snackbar: reminder must be in the future
  ///
  /// In en, this message translates to:
  /// **'Pick a time in the future.'**
  String get pinwallPickFutureTime;

  /// Home pinwall header action that opens the board with every note
  ///
  /// In en, this message translates to:
  /// **'All notes'**
  String get pinwallAllNotes;

  /// Placeholder for pinwall composer input
  ///
  /// In en, this message translates to:
  /// **'Post a note to the household…'**
  String get pinwallPostHint;

  /// Button to add a reminder to a post
  ///
  /// In en, this message translates to:
  /// **'Add reminder'**
  String get pinwallAddReminder;

  /// Button when a reminder is configured
  ///
  /// In en, this message translates to:
  /// **'Reminder set for {label}. Tap to change.'**
  String pinwallReminderSet(String label);

  /// Tooltip to clear the reminder
  ///
  /// In en, this message translates to:
  /// **'Clear reminder'**
  String get pinwallClearReminder;

  /// Button to attach a photo to a post
  ///
  /// In en, this message translates to:
  /// **'Attach photo'**
  String get pinwallAttachPhoto;

  /// Button to submit a pinwall post
  ///
  /// In en, this message translates to:
  /// **'Pin it'**
  String get pinwallPinIt;

  /// Snackbar when image fails to load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load image.'**
  String get pinwallCouldNotLoadImage;

  /// Button to remove media from a post
  ///
  /// In en, this message translates to:
  /// **'Remove from post'**
  String get pinwallRemoveFromPost;

  /// Snackbar when photo removal fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t remove photo.'**
  String get pinwallCouldNotRemovePhoto;

  /// Label for a post linked to a list
  ///
  /// In en, this message translates to:
  /// **'Linked list'**
  String get pinwallLinkedList;

  /// Label for a post linked to a chore
  ///
  /// In en, this message translates to:
  /// **'Linked chore'**
  String get pinwallLinkedChore;

  /// Label for a post linked to an expense
  ///
  /// In en, this message translates to:
  /// **'Linked expense'**
  String get pinwallLinkedExpense;

  /// Title of the pinwall note editor sheet and the edit menu item
  ///
  /// In en, this message translates to:
  /// **'Edit note'**
  String get pinwallEditNote;

  /// Label for the note color picker in the editor
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get pinwallNoteColor;

  /// Label for the note size picker in the editor
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get pinwallNoteSize;

  /// Small note size option
  ///
  /// In en, this message translates to:
  /// **'Small'**
  String get pinwallNoteSizeSmall;

  /// Medium (default) note size option
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get pinwallNoteSizeMedium;

  /// Large note size option
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get pinwallNoteSizeLarge;

  /// Note color swatch name
  ///
  /// In en, this message translates to:
  /// **'Yellow'**
  String get pinwallColorYellow;

  /// Note color swatch name
  ///
  /// In en, this message translates to:
  /// **'Peach'**
  String get pinwallColorPeach;

  /// Note color swatch name
  ///
  /// In en, this message translates to:
  /// **'Mint'**
  String get pinwallColorMint;

  /// Note color swatch name
  ///
  /// In en, this message translates to:
  /// **'Sky'**
  String get pinwallColorSky;

  /// Note color swatch name
  ///
  /// In en, this message translates to:
  /// **'Blush'**
  String get pinwallColorBlush;

  /// Note color swatch name
  ///
  /// In en, this message translates to:
  /// **'Lavender'**
  String get pinwallColorLavender;

  /// Error toast when saving a note edit fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the note.'**
  String get pinwallCouldNotSaveNote;

  /// Outbox op label: edit pinwall post
  ///
  /// In en, this message translates to:
  /// **'Edit pinwall post'**
  String get sheetFailedChangesOpUpdatePinwallPost;

  /// What a pinwall note with only a photo and no text is called, in its reminder and in Needs you
  ///
  /// In en, this message translates to:
  /// **'Photo note'**
  String get pinwallPhotoNote;

  /// Menu item to add photo to post
  ///
  /// In en, this message translates to:
  /// **'Add photo'**
  String get pinwallAddPhotoMenu;

  /// Tonight card header for breakfast
  ///
  /// In en, this message translates to:
  /// **'Today · Breakfast'**
  String get tonightBreakfast;

  /// Tonight card header for lunch
  ///
  /// In en, this message translates to:
  /// **'Today · Lunch'**
  String get tonightLunch;

  /// Menu row label for language selector
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get accountLanguage;

  /// Language option: follow device locale
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get accountLanguageSystem;

  /// Bottom navigation label for home/hub
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// Bottom navigation label for chores
  ///
  /// In en, this message translates to:
  /// **'Chores'**
  String get navChores;

  /// Bottom navigation label for money/expenses
  ///
  /// In en, this message translates to:
  /// **'Money'**
  String get navMoney;

  /// Bottom navigation label for shopping lists
  ///
  /// In en, this message translates to:
  /// **'Lists'**
  String get navLists;

  /// Bottom navigation label for recipes/kitchen
  ///
  /// In en, this message translates to:
  /// **'Kitchen'**
  String get navKitchen;

  /// Dialog title for sync status details
  ///
  /// In en, this message translates to:
  /// **'Sync status'**
  String get offlineBannerTitle;

  /// Sync status label: offline
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get offlineBannerStatusOffline;

  /// Sync status label: pending
  ///
  /// In en, this message translates to:
  /// **'Pending sync'**
  String get offlineBannerStatusPending;

  /// Sync status label: failed
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get offlineBannerStatusFailed;

  /// Hint when sync has failed items
  ///
  /// In en, this message translates to:
  /// **'Changes will be retried automatically when connectivity is restored.'**
  String get offlineBannerRetryHint;

  /// Hint when device is offline
  ///
  /// In en, this message translates to:
  /// **'You can keep making changes offline. Everything will sync when you reconnect.'**
  String get offlineBannerOfflineHint;

  /// Banner text when offline
  ///
  /// In en, this message translates to:
  /// **'Offline — changes will sync when you reconnect'**
  String get offlineBannerBarOffline;

  /// Banner text when syncing with count
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Syncing {count} change…} other{Syncing {count} changes…}}'**
  String offlineBannerSyncingCount(num count);

  /// Banner text when the cold-start refresh failed; tapping retries
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh — tap to retry'**
  String get initialSyncFailed;

  /// Sync-status sheet: when the app last got data from the server. {when} is a relative time such as "5 min ago" or "Just now".
  ///
  /// In en, this message translates to:
  /// **'Last updated: {when}'**
  String syncLastUpdated(String when);

  /// Quiet bar when the cold-start refresh did not land: the screen shows its saved copy, and {when} (a relative time such as "5 min ago") says how old it is. Tapping retries.
  ///
  /// In en, this message translates to:
  /// **'Saved copy · last updated: {when}'**
  String initialSyncSavedCopy(String when);

  /// Banner text when sync failed with count
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Couldn\'t sync {count} change} other{Couldn\'t sync {count} changes}}'**
  String offlineBannerFailedCount(num count);

  /// Banner text when sync failed (single)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t sync a change'**
  String get offlineBannerFailedOne;

  /// Sync banner: multiple conflicts to resolve
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} thing was changed twice. Choose what stays.} other{{count} things were changed twice. Choose what stays.}}'**
  String offlineBannerConflictCount(int count);

  /// Sync banner: one conflict to resolve
  ///
  /// In en, this message translates to:
  /// **'Changed in two places. Choose what stays.'**
  String get offlineBannerConflictOne;

  /// Retry button in offline banner
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get offlineBannerRetry;

  /// Tooltip for scanning a list from composer
  ///
  /// In en, this message translates to:
  /// **'Scan list'**
  String get composerScanList;

  /// Tooltip for adding item via composer
  ///
  /// In en, this message translates to:
  /// **'Add item'**
  String get composerAddItem;

  /// Action: view attached photo
  ///
  /// In en, this message translates to:
  /// **'View photo'**
  String get listItemViewPhoto;

  /// Action: add photo to item
  ///
  /// In en, this message translates to:
  /// **'Add photo'**
  String get listItemAddPhoto;

  /// Action: remove attached photo
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get listItemRemovePhoto;

  /// Input label for item quantity
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get listItemQuantityAmount;

  /// Input label for item note
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get listItemNoteLabel;

  /// Semantics label for the list progress stripe
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} done'**
  String listDetailProgress(int done, int total);

  /// Open (unchecked) item count on a hub list card
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{All done} =1{{count} left} other{{count} left}}'**
  String listOpenCount(num count);

  /// Toggle list view
  ///
  /// In en, this message translates to:
  /// **'List view'**
  String get listSortListView;

  /// Under a list item, which household member put it on the list
  ///
  /// In en, this message translates to:
  /// **'{name} added this'**
  String listItemAddedBy(String name);

  /// Semantics: mark item unchecked
  ///
  /// In en, this message translates to:
  /// **'Mark {name} as unchecked'**
  String listItemMarkUnchecked(String name);

  /// Semantics: mark item checked
  ///
  /// In en, this message translates to:
  /// **'Mark {name} as checked'**
  String listItemMarkChecked(String name);

  /// Semantics: view photo for item
  ///
  /// In en, this message translates to:
  /// **'View photo for {name}'**
  String listItemViewPhotoFor(String name);

  /// Semantics: a photo for an item could not be uploaded; tapping retries
  ///
  /// In en, this message translates to:
  /// **'Photo for {name} not sent. Try again'**
  String listItemRetryPhotoFor(String name);

  /// Error shown when item save fails locally
  ///
  /// In en, this message translates to:
  /// **'Failed to save — tap the sync bar to retry'**
  String get listItemFailedSave;

  /// Short label for the unit field (kg, l, pack) in the list item editor
  ///
  /// In en, this message translates to:
  /// **'Unit'**
  String get listItemUnit;

  /// Screen-reader action that moves a list item one place up
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get listItemMoveUp;

  /// Screen-reader action that moves a list item one place down
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get listItemMoveDown;

  /// Screen reader action: moves a note on the pinwall board a step to the left
  ///
  /// In en, this message translates to:
  /// **'Move left'**
  String get pinwallMoveLeft;

  /// Screen reader action: moves a note on the pinwall board a step to the right
  ///
  /// In en, this message translates to:
  /// **'Move right'**
  String get pinwallMoveRight;

  /// Screen-reader label of the row of controls pinned above the keyboard while a list line is edited
  ///
  /// In en, this message translates to:
  /// **'Details for {name}'**
  String listEditDetailsFor(String name);

  /// Chip that opens the unit choices while a list line is edited
  ///
  /// In en, this message translates to:
  /// **'Add a unit'**
  String get listEditUnitAdd;

  /// Tooltip of the unit chip when the item has a unit
  ///
  /// In en, this message translates to:
  /// **'Unit: {unit}'**
  String listEditUnitValue(String unit);

  /// Chip that opens the price field while a list line is edited
  ///
  /// In en, this message translates to:
  /// **'Add a price'**
  String get listEditPriceAdd;

  /// Tooltip of the price chip when the item has a price
  ///
  /// In en, this message translates to:
  /// **'Price: {price}'**
  String listEditPriceValue(String price);

  /// Chip that opens the note field under the item name
  ///
  /// In en, this message translates to:
  /// **'Add a note'**
  String get listEditNoteAdd;

  /// Tooltip of the note chip when the item has a note
  ///
  /// In en, this message translates to:
  /// **'Note: {note}'**
  String listEditNoteValue(String note);

  /// Button that removes the unit of a list item
  ///
  /// In en, this message translates to:
  /// **'Clear unit'**
  String get listEditClearUnit;

  /// Button that removes the price of a list item
  ///
  /// In en, this message translates to:
  /// **'Clear price'**
  String get listEditClearPrice;

  /// Button that closes the unit or price field and shows the other details again
  ///
  /// In en, this message translates to:
  /// **'Back to details'**
  String get listEditBack;

  /// Delete button in the edit controls of a list line
  ///
  /// In en, this message translates to:
  /// **'Delete {name}'**
  String listEditDeleteItem(String name);

  /// Short unit: pieces
  ///
  /// In en, this message translates to:
  /// **'pcs'**
  String get listEditUnitPieces;

  /// Short unit: pack
  ///
  /// In en, this message translates to:
  /// **'pack'**
  String get listEditUnitPack;

  /// Short unit: can
  ///
  /// In en, this message translates to:
  /// **'can'**
  String get listEditUnitCan;

  /// Short unit: bottle
  ///
  /// In en, this message translates to:
  /// **'bottle'**
  String get listEditUnitBottle;

  /// Tooltip on the minus button that lowers a list item's amount by one
  ///
  /// In en, this message translates to:
  /// **'One less'**
  String get listItemOneLess;

  /// Tooltip on the plus button that raises a list item's amount by one
  ///
  /// In en, this message translates to:
  /// **'One more'**
  String get listItemOneMore;

  /// Text shown while OCR processes a list photo
  ///
  /// In en, this message translates to:
  /// **'Reading your list…'**
  String get scanReadingList;

  /// Error when image OCR/processing fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t process the image. Please try again.'**
  String get scanCouldNotProcess;

  /// Bottom sheet title for list photo capture
  ///
  /// In en, this message translates to:
  /// **'Snap your list'**
  String get scanSnapYourList;

  /// Option label: take a photo
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get scanTakePhoto;

  /// Option label: choose from gallery
  ///
  /// In en, this message translates to:
  /// **'Choose from gallery'**
  String get scanChooseFromGallery;

  /// Tooltip for dialog close button
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get appDialogClose;

  /// Tooltip for notification bell in shell
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get shellNotifications;

  /// Tooltip for account avatar in shell
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get shellAccount;

  /// Label for currency selection dropdown
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get currencyDropdownLabel;

  /// Password strength: weak
  ///
  /// In en, this message translates to:
  /// **'Weak'**
  String get passwordStrengthWeak;

  /// Password strength: fair
  ///
  /// In en, this message translates to:
  /// **'Fair'**
  String get passwordStrengthFair;

  /// Password strength: good
  ///
  /// In en, this message translates to:
  /// **'Good'**
  String get passwordStrengthGood;

  /// Password strength: strong
  ///
  /// In en, this message translates to:
  /// **'Strong'**
  String get passwordStrengthStrong;

  /// Default semantic label for checked state
  ///
  /// In en, this message translates to:
  /// **'Checked'**
  String get checkToggleChecked;

  /// Default semantic label for unchecked state
  ///
  /// In en, this message translates to:
  /// **'Not checked'**
  String get checkToggleNotChecked;

  /// Label for tomorrow's date
  ///
  /// In en, this message translates to:
  /// **'Tomorrow'**
  String get calendarTomorrow;

  /// Email input label
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get authLoginEmail;

  /// Email placeholder
  ///
  /// In en, this message translates to:
  /// **'you@example.com'**
  String get authLoginYouExample;

  /// Password input label
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get authLoginPassword;

  /// Forgot password link
  ///
  /// In en, this message translates to:
  /// **'Forgot password?'**
  String get authLoginForgotPassword;

  /// Validation: all fields required
  ///
  /// In en, this message translates to:
  /// **'Fill out all fields.'**
  String get authLoginFillAllFields;

  /// Validation: email required
  ///
  /// In en, this message translates to:
  /// **'Email is required.'**
  String get authLoginEmailRequired;

  /// Validation: password required
  ///
  /// In en, this message translates to:
  /// **'Password is required.'**
  String get authLoginPasswordRequired;

  /// Remember me checkbox label
  ///
  /// In en, this message translates to:
  /// **'Remember me'**
  String get authLoginRememberMe;

  /// OAuth button: Google
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get authLoginGoogle;

  /// OAuth button: Apple
  ///
  /// In en, this message translates to:
  /// **'Continue with Apple'**
  String get authLoginApple;

  /// Shown on the login screen when the server offers neither OAuth nor password sign-in
  ///
  /// In en, this message translates to:
  /// **'This server has no sign-in method turned on. Whoever runs it needs to enable email sign-in or connect Google or Apple.'**
  String get authLoginNoMethods;

  /// Button at the bottom of the login screen that unfolds the email/password form
  ///
  /// In en, this message translates to:
  /// **'Sign in with email'**
  String get authLoginWithEmailButton;

  /// Button on the signup screen that unfolds the name/email/password form
  ///
  /// In en, this message translates to:
  /// **'Sign up with email'**
  String get authSignupWithEmailButton;

  /// Account step: quiet line before 'Continue as guest', for people who want to try the app without an account
  ///
  /// In en, this message translates to:
  /// **'Just looking?'**
  String get authSignupGuestPrompt;

  /// Title of the email verification sheet
  ///
  /// In en, this message translates to:
  /// **'Verify your email'**
  String get authVerifyTitle;

  /// Body of the email verification sheet
  ///
  /// In en, this message translates to:
  /// **'Enter the code we emailed to {email}.'**
  String authVerifyBody(String email);

  /// Label of the verification code field
  ///
  /// In en, this message translates to:
  /// **'Verification code'**
  String get authVerifyCodeLabel;

  /// Hint of the verification code field
  ///
  /// In en, this message translates to:
  /// **'8-character code from the email'**
  String get authVerifyCodeHint;

  /// Submits the verification code
  ///
  /// In en, this message translates to:
  /// **'Verify'**
  String get authVerifyButton;

  /// Requests a fresh verification code
  ///
  /// In en, this message translates to:
  /// **'Send a new code'**
  String get authVerifyResend;

  /// Shown after a verification code was resent
  ///
  /// In en, this message translates to:
  /// **'A new code is on its way. Check your inbox and spam folder.'**
  String get authVerifySent;

  /// Shown when the server rejected the verification code
  ///
  /// In en, this message translates to:
  /// **'That code is invalid or expired.'**
  String get authVerifyInvalid;

  /// Shown when the verification code field is empty
  ///
  /// In en, this message translates to:
  /// **'Enter the code from your email.'**
  String get authVerifyCodeRequired;

  /// Login error when the verification sheet was dismissed without a code
  ///
  /// In en, this message translates to:
  /// **'Your email isn’t verified yet. Verify it to sign in.'**
  String get authLoginUnverified;

  /// Title of the account card for a guest whose email is not verified yet
  ///
  /// In en, this message translates to:
  /// **'Finish setting up your account'**
  String get accountVerifyPendingTitle;

  /// Body of the account card for a guest whose email is not verified yet
  ///
  /// In en, this message translates to:
  /// **'We emailed a code to {email}. Enter it to finish creating your account.'**
  String accountVerifyPendingBody(String email);

  /// Opens the verification sheet from the account page
  ///
  /// In en, this message translates to:
  /// **'Enter code'**
  String get accountVerifyEnterCode;

  /// Account page, guest waiting on an email code: start the email upgrade again with another address (the old code may never arrive)
  ///
  /// In en, this message translates to:
  /// **'Use a different address'**
  String get accountVerifyUseDifferentAddress;

  /// Toast when the verification sheet is dismissed after guest conversion
  ///
  /// In en, this message translates to:
  /// **'You can enter the code any time from your account page.'**
  String get accountVerifyLater;

  /// Secondary guest-upgrade option below the Google and Apple buttons
  ///
  /// In en, this message translates to:
  /// **'Use email and password'**
  String get accountUpgradeWithEmail;

  /// Button on the OAuth callback screen after a failed guest upgrade
  ///
  /// In en, this message translates to:
  /// **'Back to account'**
  String get oauthBackToAccount;

  /// Error when OAuth is unsupported on platform
  ///
  /// In en, this message translates to:
  /// **'{provider} sign-in is only available on web, Android, and iOS right now.'**
  String authLoginOAuthUnsupported(String provider);

  /// Bottom sheet title for password reset
  ///
  /// In en, this message translates to:
  /// **'Reset password'**
  String get authLoginResetPasswordTitle;

  /// Button to send password reset code
  ///
  /// In en, this message translates to:
  /// **'Send reset code'**
  String get authLoginSendResetCode;

  /// Input label for reset code
  ///
  /// In en, this message translates to:
  /// **'Reset code'**
  String get authLoginResetCodeLabel;

  /// Placeholder for reset code input
  ///
  /// In en, this message translates to:
  /// **'Paste the code from your email'**
  String get authLoginResetCodeHint;

  /// Button to confirm password reset
  ///
  /// In en, this message translates to:
  /// **'Reset password'**
  String get authLoginResetPasswordButton;

  /// Login screen link opening the server picker sheet
  ///
  /// In en, this message translates to:
  /// **'Choose your server'**
  String get authServerLink;

  /// Bottom sheet title for the server picker
  ///
  /// In en, this message translates to:
  /// **'Choose your server'**
  String get authServerSheetTitle;

  /// Explainer text in the server picker sheet
  ///
  /// In en, this message translates to:
  /// **'Enter the address you open mitlist at, or scan the code from its web app (mitlist on your phone). Leave it empty for the default server.'**
  String get authServerSheetBody;

  /// Input label for the server URL
  ///
  /// In en, this message translates to:
  /// **'Server address'**
  String get authServerUrlLabel;

  /// Placeholder for the server URL input
  ///
  /// In en, this message translates to:
  /// **'mitlist.example.com'**
  String get authServerUrlHint;

  /// Validation: server URL malformed
  ///
  /// In en, this message translates to:
  /// **'Enter the address you open mitlist at, for example mitlist.example.com. The phone app needs https.'**
  String get authServerUrlInvalid;

  /// Error when the health check against the entered server fails
  ///
  /// In en, this message translates to:
  /// **'No mitlist server answered at this address.'**
  String get authServerUnreachable;

  /// Button saving the custom server URL
  ///
  /// In en, this message translates to:
  /// **'Use this server'**
  String get authServerSave;

  /// Button clearing the custom server URL
  ///
  /// In en, this message translates to:
  /// **'Back to default server'**
  String get authServerReset;

  /// Shown when a build ships without a baked-in server URL
  ///
  /// In en, this message translates to:
  /// **'This build has no default server. Enter your server\'s address to continue.'**
  String get authServerNoDefault;

  /// Success message after requesting reset code
  ///
  /// In en, this message translates to:
  /// **'If that email exists, a reset code has been sent.'**
  String get authLoginResetCodeSent;

  /// Sign-up, password reset, guest upgrade: the server cannot send email at the moment, for anyone. Never names the address.
  ///
  /// In en, this message translates to:
  /// **'We can\'t send email right now. Please try again later.'**
  String get authEmailDown;

  /// Same as authEmailDown, where other ways (Google, Apple, guest) are on the same screen.
  ///
  /// In en, this message translates to:
  /// **'We can\'t send email right now. Use one of the other ways, or try again later.'**
  String get authEmailDownOthers;

  /// Under "Enter the code we emailed": the code is late because the server cannot send email at the moment.
  ///
  /// In en, this message translates to:
  /// **'Email isn\'t going out right now. Your code will come as soon as it does.'**
  String get authEmailDelayed;

  /// Shown instead of sending a reset code when the server has no email provider configured
  ///
  /// In en, this message translates to:
  /// **'This server can\'t send email, so passwords can\'t be reset here. Ask whoever runs it for help.'**
  String get authLoginResetUnavailable;

  /// Sign-up error on a server without email when the address already has an account
  ///
  /// In en, this message translates to:
  /// **'An account with this email already exists. Sign in instead.'**
  String get authSignupEmailTaken;

  /// Validation: all reset fields required
  ///
  /// In en, this message translates to:
  /// **'Fill out the reset code and both password fields.'**
  String get authLoginResetFillAllFields;

  /// Success message after password reset
  ///
  /// In en, this message translates to:
  /// **'Password updated. You\'re signed in.'**
  String get authLoginResetSuccess;

  /// Button on the web landing page of an email link that hands over to the installed mobile app
  ///
  /// In en, this message translates to:
  /// **'Open in the mitlist app'**
  String get authLinkOpenInApp;

  /// Secondary button on the web landing page of an email link: finish the step in the browser instead of the app
  ///
  /// In en, this message translates to:
  /// **'Continue in the browser'**
  String get authLinkContinueInBrowser;

  /// Ghost button under the verify / reset link screens leading back to the sign-in screen
  ///
  /// In en, this message translates to:
  /// **'Back to sign in'**
  String get authLinkBackToLogin;

  /// Verify-email landing page in a phone browser, above the choice between the app and the browser
  ///
  /// In en, this message translates to:
  /// **'You\'re one tap away. Verify in the app you installed, or right here in the browser.'**
  String get authVerifyLinkBody;

  /// Verify-email landing page reached without a code in the link
  ///
  /// In en, this message translates to:
  /// **'This link is missing its code. Enter the code from your email instead.'**
  String get authVerifyLinkMissing;

  /// Verify-email landing page while the code is being checked
  ///
  /// In en, this message translates to:
  /// **'Verifying your email…'**
  String get authVerifyLinkVerifying;

  /// Verify-email landing page after the code was accepted, just before the app moves on
  ///
  /// In en, this message translates to:
  /// **'Email verified. You\'re in.'**
  String get authVerifyLinkSuccess;

  /// Heading of the reset-password screen opened from the email link
  ///
  /// In en, this message translates to:
  /// **'Choose a new password'**
  String get authResetTitle;

  /// Intro of the reset-password screen: saving the password also signs the person in
  ///
  /// In en, this message translates to:
  /// **'Pick a new password for your account. You\'ll be signed in the moment it\'s saved.'**
  String get authResetBody;

  /// Primary button of the reset-password screen
  ///
  /// In en, this message translates to:
  /// **'Save password and sign in'**
  String get authResetSubmit;

  /// Reset-password screen when the server rejects the code as invalid or expired
  ///
  /// In en, this message translates to:
  /// **'That reset code is invalid or expired. Request a new one from the sign-in screen.'**
  String get authResetInvalidCode;

  /// Email input label
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get authSignupEmail;

  /// Email placeholder
  ///
  /// In en, this message translates to:
  /// **'you@example.com'**
  String get authSignupEmailHint;

  /// Password input label
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get authSignupPassword;

  /// Submit button for signup
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get authSignupCreateAccount;

  /// Link to login
  ///
  /// In en, this message translates to:
  /// **'Have an account?'**
  String get authSignupHaveAccount;

  /// Sign-up on a server with SIGNUP_MODE=closed: heading
  ///
  /// In en, this message translates to:
  /// **'This server isn\'t taking new accounts'**
  String get authSignupClosedTitle;

  /// Sign-up on a closed server: what to do instead
  ///
  /// In en, this message translates to:
  /// **'Sign in if you already have an account, or ask whoever runs this server.'**
  String get authSignupClosedBody;

  /// Sign-up on an invite-only server reached without an invite: heading
  ///
  /// In en, this message translates to:
  /// **'New accounts here need an invite'**
  String get authSignupInviteTitle;

  /// Sign-up on an invite-only server without an invite: what to do
  ///
  /// In en, this message translates to:
  /// **'Open the invite link someone in your household sent you, then sign up from there.'**
  String get authSignupInviteBody;

  /// Link to sign in
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get authSignupSignInLink;

  /// Validation: all fields required
  ///
  /// In en, this message translates to:
  /// **'Fill out all fields.'**
  String get authSignupFillAllFields;

  /// Password too short validation
  ///
  /// In en, this message translates to:
  /// **'Password must be at least 10 characters.'**
  String get authSignupPasswordMinLength;

  /// A new password over 72 bytes (bcrypt's limit); accented letters and emoji take more than one
  ///
  /// In en, this message translates to:
  /// **'Password is too long. Use at most 72 characters, fewer with accents or emoji.'**
  String get authPasswordTooLong;

  /// An email field holds something that is no email address (account sign-up, guest upgrade)
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email address.'**
  String get authEmailInvalid;

  /// Validation: name required
  ///
  /// In en, this message translates to:
  /// **'Name is required.'**
  String get authSignupNameRequired;

  /// Validation: email required
  ///
  /// In en, this message translates to:
  /// **'Email is required.'**
  String get authSignupEmailRequired;

  /// Validation: password required
  ///
  /// In en, this message translates to:
  /// **'Password is required.'**
  String get authSignupPasswordRequired;

  /// Password requirement: minimum length
  ///
  /// In en, this message translates to:
  /// **'At least 10 characters'**
  String get passwordRequirementLength;

  /// Name input placeholder
  ///
  /// In en, this message translates to:
  /// **'Your name'**
  String get authSignupNameHint;

  /// Text before terms link
  ///
  /// In en, this message translates to:
  /// **'By creating an account, you agree to our '**
  String get authSignupTermsPrefix;

  /// Conjunction between legal links
  ///
  /// In en, this message translates to:
  /// **' and '**
  String get authSignupAnd;

  /// Period after legal links
  ///
  /// In en, this message translates to:
  /// **'.'**
  String get authSignupPeriod;

  /// Privacy policy link text
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get authSignupPrivacyPolicy;

  /// Terms paragraph 1
  ///
  /// In en, this message translates to:
  /// **'Use mitlist responsibly. Shared household content is visible to the members of that household.'**
  String get authSignupTermsP1;

  /// Terms paragraph 2
  ///
  /// In en, this message translates to:
  /// **'Do not upload unlawful content, impersonate others, or abuse the service. Accounts and shared data may be removed for misuse.'**
  String get authSignupTermsP2;

  /// Terms paragraph 3
  ///
  /// In en, this message translates to:
  /// **'Households of up to four members use the hosted service for free. Larger households need a Premium subscription, which you can cancel at any time. Keep your own export of anything critical.'**
  String get authSignupTermsP3;

  /// Link under an in-app legal summary that opens the full terms or privacy page in the browser
  ///
  /// In en, this message translates to:
  /// **'Read the full text'**
  String get legalReadFullText;

  /// Privacy paragraph 1
  ///
  /// In en, this message translates to:
  /// **'mitlist stores the account details and household content needed to operate the app.'**
  String get authSignupPrivacyP1;

  /// Privacy paragraph 2
  ///
  /// In en, this message translates to:
  /// **'Shared data such as lists, chores, expenses, and recipes is visible to other members of the same household.'**
  String get authSignupPrivacyP2;

  /// Privacy paragraph 3
  ///
  /// In en, this message translates to:
  /// **'Only provide information you are comfortable keeping in a shared household workspace.'**
  String get authSignupPrivacyP3;

  /// Eyebrow above the household name on the invite accept page
  ///
  /// In en, this message translates to:
  /// **'You\'ve been invited to join'**
  String get authJoinInvitedTo;

  /// Household size shown under its name on the invite accept page
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} member} other{{count} members}}'**
  String authJoinMemberCount(int count);

  /// Primary button that joins the household from an invite
  ///
  /// In en, this message translates to:
  /// **'Accept invite'**
  String get authJoinAccept;

  /// Secondary button that leaves the invite page without joining
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get authJoinDecline;

  /// Loading text while the invite is being looked up
  ///
  /// In en, this message translates to:
  /// **'Checking your invite…'**
  String get authJoinCheckingInvite;

  /// Shown when the invite code has expired
  ///
  /// In en, this message translates to:
  /// **'This invite has expired. Ask for a fresh one.'**
  String get authJoinExpired;

  /// Join landing screen title
  ///
  /// In en, this message translates to:
  /// **'Join household'**
  String get authJoinTitle;

  /// Sign in CTA with invite context
  ///
  /// In en, this message translates to:
  /// **'Sign in to join'**
  String get authJoinSignInToJoin;

  /// Create account CTA with invite context
  ///
  /// In en, this message translates to:
  /// **'Create account to join'**
  String get authJoinCreateToJoin;

  /// Error when invite fails to load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load invite details.'**
  String get authJoinCouldNotLoad;

  /// Button loading state for join
  ///
  /// In en, this message translates to:
  /// **'Joining…'**
  String get authJoinJoining;

  /// Success message after joining
  ///
  /// In en, this message translates to:
  /// **'You\'re in.'**
  String get authJoinYoureIn;

  /// Semantics label for invite code display
  ///
  /// In en, this message translates to:
  /// **'Invite code: {code}'**
  String authJoinInviteCodeSemantic(String code);

  /// Error with hint about household switcher
  ///
  /// In en, this message translates to:
  /// **'{error}\n\nYou can also enter a code from the household switcher.'**
  String authJoinErrorWithHint(String error);

  /// Invite code prompt
  ///
  /// In en, this message translates to:
  /// **'Have an invite code?'**
  String get authOnboardingHaveCode;

  /// Inline create stage title on the sticky note
  ///
  /// In en, this message translates to:
  /// **'Name your household'**
  String get authOnboardingNameTitle;

  /// Inline create stage helper text
  ///
  /// In en, this message translates to:
  /// **'You can change it later.'**
  String get authOnboardingNameBody;

  /// Create household submit button on the sticky note
  ///
  /// In en, this message translates to:
  /// **'Create household'**
  String get authOnboardingPinIt;

  /// Invite stage title on the torn slip
  ///
  /// In en, this message translates to:
  /// **'Bring in your flatmates'**
  String get authOnboardingInviteTitle;

  /// Invite stage body on the torn slip
  ///
  /// In en, this message translates to:
  /// **'Share this code. Anyone who enters it joins your household.'**
  String get authOnboardingInviteBody;

  /// CTA from the invite stage to the final orientation
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get authOnboardingGoToBoard;

  /// Hint shown while onboarding checks whether the account already belongs to a household
  ///
  /// In en, this message translates to:
  /// **'Opening your household…'**
  String get authOnboardingResolving;

  /// Stats grid: chores label
  ///
  /// In en, this message translates to:
  /// **'Chores'**
  String get hubStatsChores;

  /// Stats grid: due today label
  ///
  /// In en, this message translates to:
  /// **'due'**
  String get hubStatsDue;

  /// Stats grid: balance label
  ///
  /// In en, this message translates to:
  /// **'Balance'**
  String get hubStatsBalance;

  /// Stats grid: lists label
  ///
  /// In en, this message translates to:
  /// **'Lists'**
  String get hubStatsLists;

  /// Stats grid: reminders label
  ///
  /// In en, this message translates to:
  /// **'Reminders'**
  String get hubStatsReminders;

  /// Stats grid: singular pinwall reminder
  ///
  /// In en, this message translates to:
  /// **'pinwall reminder'**
  String get hubStatsPinwallReminder;

  /// Stats grid: plural pinwall reminders
  ///
  /// In en, this message translates to:
  /// **'pinwall reminders'**
  String get hubStatsPinwallReminders;

  /// Quick add bottom sheet title
  ///
  /// In en, this message translates to:
  /// **'Quick add'**
  String get hubQuickAddTitle;

  /// Quick add: chore option
  ///
  /// In en, this message translates to:
  /// **'Add chore'**
  String get hubQuickAddChore;

  /// Quick add: expense option
  ///
  /// In en, this message translates to:
  /// **'Add expense'**
  String get hubQuickAddExpense;

  /// Quick add: pinwall note option
  ///
  /// In en, this message translates to:
  /// **'Pin a note'**
  String get hubQuickAddNote;

  /// Quick add: new list option
  ///
  /// In en, this message translates to:
  /// **'New list'**
  String get hubQuickAddList;

  /// Activity wall section title
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get hubActivityTitle;

  /// Activity wall empty state
  ///
  /// In en, this message translates to:
  /// **'Nothing happening yet.\nActivity from your household will appear here.'**
  String get hubActivityEmpty;

  /// Activity wall load error
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load activity. Pull down to try again.'**
  String get hubActivityError;

  /// Store picker sheet title
  ///
  /// In en, this message translates to:
  /// **'Choose store'**
  String get storePickerTitle;

  /// No store option
  ///
  /// In en, this message translates to:
  /// **'No store'**
  String get storePickerNoStore;

  /// No store option description
  ///
  /// In en, this message translates to:
  /// **'Sort by category instead of a store layout'**
  String get storePickerNoStoreDesc;

  /// Store picker load error
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load stores.'**
  String get storePickerLoadError;

  /// Smart capture launcher review title
  ///
  /// In en, this message translates to:
  /// **'Check photo'**
  String get smartCaptureLaunchTitle;

  /// Quick add: add to list option
  ///
  /// In en, this message translates to:
  /// **'Add to a list'**
  String get hubQuickAddToList;

  /// Quick add: shopping trip option
  ///
  /// In en, this message translates to:
  /// **'Start shopping trip'**
  String get hubQuickAddShoppingTrip;

  /// Discard changes dialog title
  ///
  /// In en, this message translates to:
  /// **'Discard changes?'**
  String get appBottomSheetDiscardTitle;

  /// Discard changes dialog body
  ///
  /// In en, this message translates to:
  /// **'You have unsaved changes.'**
  String get appBottomSheetDiscardBody;

  /// Keep editing button
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get appBottomSheetKeepEditing;

  /// Sheet title for expense detail
  ///
  /// In en, this message translates to:
  /// **'Expense details'**
  String get sheetExpenseDetailTitle;

  /// Section header: split details
  ///
  /// In en, this message translates to:
  /// **'Splits'**
  String get sheetExpenseDetailSplits;

  /// Settlement confirmation dialog title
  ///
  /// In en, this message translates to:
  /// **'Record settlement'**
  String get sheetSettlementTitle;

  /// Sheet title for group settings
  ///
  /// In en, this message translates to:
  /// **'Household settings'**
  String get sheetGroupSettingsTitle;

  /// Name input label
  ///
  /// In en, this message translates to:
  /// **'Household name'**
  String get sheetGroupSettingsName;

  /// Snackbar when settings are saved
  ///
  /// In en, this message translates to:
  /// **'Settings saved'**
  String get sheetGroupSettingsSaved;

  /// Shown when the server refuses a household currency change because money is already recorded
  ///
  /// In en, this message translates to:
  /// **'The currency can\'t change once the household has recorded an expense, a payment or a repeating expense.'**
  String get sheetGroupSettingsCurrencyLocked;

  /// No description provided for @sheetGroupSettingsTimeZone.
  ///
  /// In en, this message translates to:
  /// **'Time zone'**
  String get sheetGroupSettingsTimeZone;

  /// No description provided for @sheetGroupSettingsTimeZoneDesc.
  ///
  /// In en, this message translates to:
  /// **'Chores fall due, and repeating expenses land, on this time zone\'s days.'**
  String get sheetGroupSettingsTimeZoneDesc;

  /// Button in household settings that sets the household's time zone to the device's
  ///
  /// In en, this message translates to:
  /// **'Use this phone\'s time zone ({zone})'**
  String sheetGroupSettingsUseDeviceTimeZone(String zone);

  /// No description provided for @notificationRecurringExpensePausedTitle.
  ///
  /// In en, this message translates to:
  /// **'Repeating expense paused'**
  String get notificationRecurringExpensePausedTitle;

  /// Notification body when the recurring expense job paused a rule because the member who pays it left (a split drops people who leave; only the payer leaving pauses a rule)
  ///
  /// In en, this message translates to:
  /// **'{expense} was paused: the person who pays it has left the household. Choose who pays now to resume it.'**
  String notificationRecurringExpensePausedMemberLeft(String expense);

  /// Notification body when the recurring expense job paused a rule not in the household's currency
  ///
  /// In en, this message translates to:
  /// **'{expense} was paused: it is not in the household\'s currency. Change it to the household\'s currency to resume it.'**
  String notificationRecurringExpensePausedCurrency(String expense);

  /// Button to leave household
  ///
  /// In en, this message translates to:
  /// **'Leave household'**
  String get sheetGroupSettingsLeave;

  /// Confirmation for leaving household
  ///
  /// In en, this message translates to:
  /// **'What you added stays here for the others. Money that is still open stays open: you find it under You.'**
  String get sheetGroupSettingsLeaveConfirm;

  /// Confirm leave action
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get sheetGroupSettingsLeaveAction;

  /// Toast after you leave a household
  ///
  /// In en, this message translates to:
  /// **'You left {name}'**
  String sheetGroupSettingsLeftHousehold(String name);

  /// Toast when the app moved off a household that was deleted, or that this person was removed from or left on another device
  ///
  /// In en, this message translates to:
  /// **'You\'re no longer in {name}'**
  String householdGoneNotice(String name);

  /// Button to delete household
  ///
  /// In en, this message translates to:
  /// **'Delete household'**
  String get sheetGroupSettingsDelete;

  /// Confirmation for deleting household
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete this household and all associated data. This cannot be undone.'**
  String get sheetGroupSettingsDeleteConfirm;

  /// Sheet title for adding recipe ingredients to list
  ///
  /// In en, this message translates to:
  /// **'Add to list'**
  String get sheetRecipeAddToListTitle;

  /// Snackbar when ingredients are added
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} item added} other{{count} items added}}'**
  String sheetRecipeAddToListAdded(num count);

  /// Sheet title for joining a household
  ///
  /// In en, this message translates to:
  /// **'Join household'**
  String get sheetJoinTitle;

  /// Invite code input label
  ///
  /// In en, this message translates to:
  /// **'Invite code'**
  String get sheetJoinCodeLabel;

  /// Join button
  ///
  /// In en, this message translates to:
  /// **'Join'**
  String get sheetJoinJoin;

  /// Button that fills the invite code from the clipboard
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get joinPasteButton;

  /// Button that opens the in-app camera to scan an invite QR code
  ///
  /// In en, this message translates to:
  /// **'Scan'**
  String get joinScanButton;

  /// Title of the invite QR scanner screen
  ///
  /// In en, this message translates to:
  /// **'Scan invite code'**
  String get joinScanTitle;

  /// Instruction shown on the invite QR scanner screen
  ///
  /// In en, this message translates to:
  /// **'Point your camera at the household\'s invite QR code'**
  String get joinScanHint;

  /// Shown when the invite QR scanner cannot access the camera
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the camera. Check camera permissions and try again.'**
  String get joinScanCameraError;

  /// Confirmation shown after pasting a valid invite code
  ///
  /// In en, this message translates to:
  /// **'Invite code pasted'**
  String get joinPasteFilled;

  /// Shown when the clipboard has no usable invite code
  ///
  /// In en, this message translates to:
  /// **'No invite code or link found on your clipboard'**
  String get joinPasteNoCode;

  /// Sheet title for creating a household
  ///
  /// In en, this message translates to:
  /// **'Create household'**
  String get sheetCreateHouseholdTitle;

  /// Name input label
  ///
  /// In en, this message translates to:
  /// **'Household name'**
  String get sheetCreateHouseholdName;

  /// Name placeholder
  ///
  /// In en, this message translates to:
  /// **'e.g. Flat 4B'**
  String get sheetCreateHouseholdNameHint;

  /// Sheet title for inviting to household
  ///
  /// In en, this message translates to:
  /// **'Invite to household'**
  String get sheetInviteTitle;

  /// Copy invite link button
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get sheetInviteCopy;

  /// Snackbar when link is copied
  ///
  /// In en, this message translates to:
  /// **'Invite link copied'**
  String get sheetInviteCopied;

  /// Share invite link button
  ///
  /// In en, this message translates to:
  /// **'Share link'**
  String get sheetInviteShare;

  /// Sheet title for creating a list
  ///
  /// In en, this message translates to:
  /// **'New list'**
  String get sheetCreateListTitle;

  /// Name input label
  ///
  /// In en, this message translates to:
  /// **'List name'**
  String get sheetCreateListName;

  /// Name placeholder
  ///
  /// In en, this message translates to:
  /// **'e.g. Weekly groceries'**
  String get sheetCreateListNameHint;

  /// List type selector label
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get sheetCreateListType;

  /// Type option: shopping list
  ///
  /// In en, this message translates to:
  /// **'Shopping'**
  String get sheetCreateListTypeShopping;

  /// Type option: to-do list
  ///
  /// In en, this message translates to:
  /// **'To-do'**
  String get sheetCreateListTypeTodo;

  /// Type option: custom list
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get sheetCreateListTypeCustom;

  /// Sheet title for list cost summary
  ///
  /// In en, this message translates to:
  /// **'Cost summary'**
  String get sheetCostSummaryTitle;

  /// Total cost label
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get sheetCostSummaryTotal;

  /// Conflict resolution sheet title
  ///
  /// In en, this message translates to:
  /// **'Which one stays?'**
  String get sheetConflictTitle;

  /// Button beside each of two versions of the same thing: keep this one. Its spoken label names the version (sheetConflictKeepLocal, sheetConflictKeepServer)
  ///
  /// In en, this message translates to:
  /// **'Keep'**
  String get sheetConflictKeep;

  /// Conflict sheet when there are no conflicts left
  ///
  /// In en, this message translates to:
  /// **'Nothing to sort out.'**
  String get sheetConflictNone;

  /// Conflict card title when the item has no name
  ///
  /// In en, this message translates to:
  /// **'An item changed'**
  String get sheetConflictItemChanged;

  /// Conflict card title when the expense has no description
  ///
  /// In en, this message translates to:
  /// **'An expense changed'**
  String get sheetConflictExpenseChanged;

  /// Conflict sheet: one field of a version, e.g. "Price: €2.50"
  ///
  /// In en, this message translates to:
  /// **'{label}: {value}'**
  String sheetConflictField(String label, String value);

  /// Conflict sheet: a version that changes no field the sheet shows
  ///
  /// In en, this message translates to:
  /// **'No visible changes'**
  String get sheetConflictNothingShown;

  /// Conflict sheet: the item is ticked off
  ///
  /// In en, this message translates to:
  /// **'Bought'**
  String get sheetConflictBought;

  /// Conflict sheet: the item is not ticked off
  ///
  /// In en, this message translates to:
  /// **'Not bought'**
  String get sheetConflictNotBought;

  /// Conflict resolution description
  ///
  /// In en, this message translates to:
  /// **'This was changed somewhere else while you were editing it.'**
  String get sheetConflictDescription;

  /// Local version label
  ///
  /// In en, this message translates to:
  /// **'Yours'**
  String get sheetConflictLocal;

  /// Server version label
  ///
  /// In en, this message translates to:
  /// **'The other'**
  String get sheetConflictServer;

  /// Button to keep local version
  ///
  /// In en, this message translates to:
  /// **'Keep yours'**
  String get sheetConflictKeepLocal;

  /// Button to keep server version
  ///
  /// In en, this message translates to:
  /// **'Keep the other'**
  String get sheetConflictKeepServer;

  /// Sheet title for failed outbox changes
  ///
  /// In en, this message translates to:
  /// **'Failed changes'**
  String get sheetFailedChangesTitle;

  /// Failed changes description
  ///
  /// In en, this message translates to:
  /// **'These changes couldn\'t be saved. You can retry or discard them.'**
  String get sheetFailedChangesDescription;

  /// Retry all failed changes
  ///
  /// In en, this message translates to:
  /// **'Retry all'**
  String get sheetFailedChangesRetryAll;

  /// Discard single failed change
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get sheetFailedChangesDiscard;

  /// Retry single failed change
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get sheetFailedChangesRetry;

  /// Empty state when no failed outbox changes
  ///
  /// In en, this message translates to:
  /// **'No failed changes. Everything is synced or waiting to retry.'**
  String get sheetFailedChangesEmpty;

  /// Outbox op label: create item
  ///
  /// In en, this message translates to:
  /// **'Add item'**
  String get sheetFailedChangesOpAddItem;

  /// Outbox op label: update item
  ///
  /// In en, this message translates to:
  /// **'Update item'**
  String get sheetFailedChangesOpUpdateItem;

  /// Outbox op label: delete item
  ///
  /// In en, this message translates to:
  /// **'Delete item'**
  String get sheetFailedChangesOpDeleteItem;

  /// Outbox op label: reorder items
  ///
  /// In en, this message translates to:
  /// **'Reorder list'**
  String get sheetFailedChangesOpReorderItems;

  /// Outbox op label: create expense
  ///
  /// In en, this message translates to:
  /// **'Add expense'**
  String get sheetFailedChangesOpCreateExpense;

  /// Outbox op label: update expense
  ///
  /// In en, this message translates to:
  /// **'Update expense'**
  String get sheetFailedChangesOpUpdateExpense;

  /// Outbox op label: delete expense
  ///
  /// In en, this message translates to:
  /// **'Delete expense'**
  String get sheetFailedChangesOpDeleteExpense;

  /// Outbox op label: create recipe
  ///
  /// In en, this message translates to:
  /// **'Add recipe'**
  String get sheetFailedChangesOpCreateRecipe;

  /// Outbox op label: update recipe
  ///
  /// In en, this message translates to:
  /// **'Update recipe'**
  String get sheetFailedChangesOpUpdateRecipe;

  /// Outbox op label: delete recipe
  ///
  /// In en, this message translates to:
  /// **'Delete recipe'**
  String get sheetFailedChangesOpDeleteRecipe;

  /// Outbox op label: complete chore
  ///
  /// In en, this message translates to:
  /// **'Complete chore'**
  String get sheetFailedChangesOpCompleteChore;

  /// Outbox op label: skip chore
  ///
  /// In en, this message translates to:
  /// **'Skip chore'**
  String get sheetFailedChangesOpSkipChore;

  /// Outbox op label: reschedule chore
  ///
  /// In en, this message translates to:
  /// **'Reschedule chore'**
  String get sheetFailedChangesOpRescheduleChore;

  /// Outbox op label: undo chore
  ///
  /// In en, this message translates to:
  /// **'Undo chore'**
  String get sheetFailedChangesOpUndoChore;

  /// Outbox op label: create pinwall post
  ///
  /// In en, this message translates to:
  /// **'Post to pinwall'**
  String get sheetFailedChangesOpCreatePinwallPost;

  /// Outbox op label: delete pinwall post
  ///
  /// In en, this message translates to:
  /// **'Delete pinwall post'**
  String get sheetFailedChangesOpDeletePinwallPost;

  /// Outbox op label: unknown change
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get sheetFailedChangesOpChange;

  /// Snackbar when chore zones are saved
  ///
  /// In en, this message translates to:
  /// **'Chore zones updated'**
  String get sheetGroupSettingsChoreZonesUpdated;

  /// Dialog title for removing a member
  ///
  /// In en, this message translates to:
  /// **'Remove member'**
  String get sheetGroupSettingsRemoveMember;

  /// Confirmation dialog body for removing a member
  ///
  /// In en, this message translates to:
  /// **'Remove {name} from this household?'**
  String sheetGroupSettingsRemoveMemberConfirm(String name);

  /// Snackbar when member is removed
  ///
  /// In en, this message translates to:
  /// **'{name} removed'**
  String sheetGroupSettingsMemberRemoved(String name);

  /// Snackbar when household is deleted
  ///
  /// In en, this message translates to:
  /// **'Household deleted'**
  String get sheetGroupSettingsHouseholdDeleted;

  /// Hint text for household description
  ///
  /// In en, this message translates to:
  /// **'A few words about this household'**
  String get sheetGroupSettingsDescriptionHint;

  /// Section label for chore zones
  ///
  /// In en, this message translates to:
  /// **'Chore zones'**
  String get sheetGroupSettingsChoreZonesLabel;

  /// Description of chore zones
  ///
  /// In en, this message translates to:
  /// **'Areas of your home for grouping chores. They show up when adding a chore.'**
  String get sheetGroupSettingsChoreZonesDesc;

  /// Input label for adding a zone
  ///
  /// In en, this message translates to:
  /// **'Add zone'**
  String get sheetGroupSettingsAddZone;

  /// Placeholder for zone input
  ///
  /// In en, this message translates to:
  /// **'Kitchen, Bathroom…'**
  String get sheetGroupSettingsZoneHint;

  /// Button to save chore zones
  ///
  /// In en, this message translates to:
  /// **'Save zones'**
  String get sheetGroupSettingsSaveZones;

  /// Section label for household members
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get sheetGroupSettingsMembersLabel;

  /// Section label for people who left or were removed; their history stays
  ///
  /// In en, this message translates to:
  /// **'Former members'**
  String get sheetGroupSettingsFormerMembersLabel;

  /// Subtitle on a former member's tile in place of their role
  ///
  /// In en, this message translates to:
  /// **'No longer in the household'**
  String get sheetGroupSettingsFormerMember;

  /// Household settings, members: a quiet note for a household past about 300 people (D-62, not a cap).
  ///
  /// In en, this message translates to:
  /// **'{count} people live here. mitlist is built for households up to about 300, so some screens may take a moment longer.'**
  String sheetGroupSettingsVeryBigNote(int count);

  /// List menu: put this list in a section of a big household (plans/064).
  ///
  /// In en, this message translates to:
  /// **'Section'**
  String get listSectionMenu;

  /// Dialog title: choose the section a list belongs to.
  ///
  /// In en, this message translates to:
  /// **'Whose list is this?'**
  String get listSectionPickTitle;

  /// Section choice: the list belongs to everyone in the household.
  ///
  /// In en, this message translates to:
  /// **'The whole household'**
  String get listSectionWholeHousehold;

  /// Household settings: title of the sections card (floors or kitchens of a big household, plans/064).
  ///
  /// In en, this message translates to:
  /// **'Sections'**
  String get sectionsTitle;

  /// Household settings: what sections are for.
  ///
  /// In en, this message translates to:
  /// **'Floors or kitchens of a big household. Lists and splits can be for one section.'**
  String get sectionsHint;

  /// Household settings: button and dialog title to add a section (admin).
  ///
  /// In en, this message translates to:
  /// **'Add a section'**
  String get sectionsAdd;

  /// Household settings: join this section.
  ///
  /// In en, this message translates to:
  /// **'Join'**
  String get sectionsJoin;

  /// Household settings: leave this section.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get sectionsLeave;

  /// Tooltip: rename or delete a section (admin).
  ///
  /// In en, this message translates to:
  /// **'Change section'**
  String get sectionsChange;

  /// Dialog button: delete a section; its lists become the whole household's.
  ///
  /// In en, this message translates to:
  /// **'Delete section'**
  String get sectionsDelete;

  /// Example name of a section in the name field.
  ///
  /// In en, this message translates to:
  /// **'Kitchen 2'**
  String get sectionsNameHint;

  /// How many people are in a section.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No one yet} =1{1 person} other{{count} people}}'**
  String sectionsPeople(int count);

  /// Button to invite a member
  ///
  /// In en, this message translates to:
  /// **'Invite'**
  String get sheetGroupSettingsInvite;

  /// Tooltip to remove a member
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String sheetGroupSettingsRemoveMemberTooltip(String name);

  /// Fallback recipe title for tonight card
  ///
  /// In en, this message translates to:
  /// **'Recipe'**
  String get tonightRecipe;

  /// Tonight card section header
  ///
  /// In en, this message translates to:
  /// **'Tonight'**
  String get tonightHeader;

  /// Button to start cooking tonight's meal
  ///
  /// In en, this message translates to:
  /// **'Cook'**
  String get tonightCook;

  /// Empty state when no meal planned for tonight
  ///
  /// In en, this message translates to:
  /// **'Nothing planned for tonight'**
  String get tonightNothingPlanned;

  /// CTA to plan tonight's dinner
  ///
  /// In en, this message translates to:
  /// **'Plan dinner'**
  String get tonightPlanDinner;

  /// Activity: item added to list
  ///
  /// In en, this message translates to:
  /// **'Added {name} to a list · {when}'**
  String activityAddedToList(String name, String when);

  /// Activity: item added to a named list
  ///
  /// In en, this message translates to:
  /// **'Added {name} to {list} · {when}'**
  String activityAddedToNamedList(String name, String list, String when);

  /// Activity: generic item added to list
  ///
  /// In en, this message translates to:
  /// **'Added an item to a list · {when}'**
  String activityAddedItemToList(String when);

  /// Activity: expense logged
  ///
  /// In en, this message translates to:
  /// **'Logged {name} · {when}'**
  String activityLoggedExpense(String name, String when);

  /// Activity feed on Home: someone changed an expense amount (D-22). before/after are formatted amounts
  ///
  /// In en, this message translates to:
  /// **'Changed {name} from {before} to {after} · {when}'**
  String activityChangedExpenseAmount(
      String name, String before, String after, String when);

  /// Activity feed on Home: someone edited an expense (not its amount)
  ///
  /// In en, this message translates to:
  /// **'Edited {name} · {when}'**
  String activityEditedExpense(String name, String when);

  /// Activity feed on Home: someone edited an expense with no name
  ///
  /// In en, this message translates to:
  /// **'Edited an expense · {when}'**
  String activityEditedExpenseGeneric(String when);

  /// Activity: generic expense logged
  ///
  /// In en, this message translates to:
  /// **'Logged an expense · {when}'**
  String activityLoggedExpenseGeneric(String when);

  /// Activity: chore completed
  ///
  /// In en, this message translates to:
  /// **'Completed {name} · {when}'**
  String activityCompletedChore(String name, String when);

  /// Activity: generic chore completed
  ///
  /// In en, this message translates to:
  /// **'Completed a chore · {when}'**
  String activityCompletedChoreGeneric(String when);

  /// Activity: recipe saved
  ///
  /// In en, this message translates to:
  /// **'Saved {name} · {when}'**
  String activitySavedRecipe(String name, String when);

  /// Activity: generic recipe saved
  ///
  /// In en, this message translates to:
  /// **'Saved a recipe · {when}'**
  String activitySavedRecipeGeneric(String when);

  /// Activity: meal planned
  ///
  /// In en, this message translates to:
  /// **'Planned {name} · {when}'**
  String activityPlannedMeal(String name, String when);

  /// Activity: meal plan updated
  ///
  /// In en, this message translates to:
  /// **'Updated meal plan · {when}'**
  String activityUpdatedMealPlan(String when);

  /// Display name for current user in activity feed
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get activityYou;

  /// Fallback display name for household member
  ///
  /// In en, this message translates to:
  /// **'Member'**
  String get activityMember;

  /// Shared invite link message
  ///
  /// In en, this message translates to:
  /// **'Join my household on mitlist.\nTap: {link}\nOr open mitlist and enter the code: {code}'**
  String inviteLinkShareText(String link, String code);

  /// Tomorrow label in recurring expenses date helper
  ///
  /// In en, this message translates to:
  /// **'Tomorrow'**
  String get recurringTomorrow;

  /// Error when updating recurring expense fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update repeating expense.'**
  String get recurringCouldNotUpdate;

  /// Error when deleting recurring expense fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete repeating expense.'**
  String get recurringCouldNotDelete;

  /// Empty state when no lists available to add ingredients to
  ///
  /// In en, this message translates to:
  /// **'No lists'**
  String get recipeAddToListNoLists;

  /// Prompt to create a list before adding ingredients
  ///
  /// In en, this message translates to:
  /// **'Create a list first to add ingredients'**
  String get recipeAddToListCreateListFirst;

  /// Empty state when no items in cost summary have prices
  ///
  /// In en, this message translates to:
  /// **'No prices yet. Tap an item and add its price to see what the shop costs.'**
  String get costSummaryNoPrices;

  /// Placeholder when equal share cannot be calculated
  ///
  /// In en, this message translates to:
  /// **'N/A'**
  String get costSummaryNotAvailable;

  /// Label for equal share amount in cost summary
  ///
  /// In en, this message translates to:
  /// **'Equal share per person'**
  String get costSummaryEqualShare;

  /// Label for items that have prices set
  ///
  /// In en, this message translates to:
  /// **'Items with prices'**
  String get costSummaryItemsWithPrices;

  /// Placeholder when no value is set
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get costSummaryNone;

  /// Button to generate an expense from cost summary
  ///
  /// In en, this message translates to:
  /// **'Generate expense'**
  String get costSummaryGenerateExpense;

  /// Description for shopping list type
  ///
  /// In en, this message translates to:
  /// **'Best for groceries and errands with quantities.'**
  String get createListShoppingDesc;

  /// Validation: list name required
  ///
  /// In en, this message translates to:
  /// **'List name is required'**
  String get createListNameRequired;

  /// Snackbar when list is created
  ///
  /// In en, this message translates to:
  /// **'List created'**
  String get createListCreated;

  /// Hint text describing invite code format
  ///
  /// In en, this message translates to:
  /// **'Codes look like WORD-WORD-X7WM2K9PQ6R8S. Ask whoever invited you.'**
  String get joinCodeFormatHint;

  /// Under the invite code field on a server with spoken (four-letter) codes.
  ///
  /// In en, this message translates to:
  /// **'The four letters, or the code from the invite message.'**
  String get joinCodeFormatHintSpoken;

  /// Label displaying the invite code
  ///
  /// In en, this message translates to:
  /// **'Invite code: {code}'**
  String inviteCodeLabel(String code);

  /// Title for invite QR code section
  ///
  /// In en, this message translates to:
  /// **'Household invite QR code'**
  String get inviteQrTitle;

  /// Semantics label for invite QR code
  ///
  /// In en, this message translates to:
  /// **'Household invite QR'**
  String get inviteQrSemantic;

  /// Hint for invite QR code
  ///
  /// In en, this message translates to:
  /// **'Scan with a phone camera to join, or share the code below.'**
  String get inviteQrHint;

  /// Text shown while generating invite code
  ///
  /// In en, this message translates to:
  /// **'Generating…'**
  String get inviteGenerating;

  /// Button to generate a new invite code
  ///
  /// In en, this message translates to:
  /// **'New code'**
  String get inviteNewCode;

  /// Snackbar when household is created
  ///
  /// In en, this message translates to:
  /// **'Household created'**
  String get createHouseholdCreated;

  /// Placeholder for optional household description
  ///
  /// In en, this message translates to:
  /// **'Description (optional)'**
  String get createHouseholdDescriptionOptional;

  /// Error when OAuth callback has missing params
  ///
  /// In en, this message translates to:
  /// **'Missing OAuth callback parameters.'**
  String get oauthMissingParams;

  /// Loading text while signing in via OAuth
  ///
  /// In en, this message translates to:
  /// **'Signing you in'**
  String get oauthSigningYouIn;

  /// Validation: shares must not be negative
  ///
  /// In en, this message translates to:
  /// **'Shares can\'t be negative.'**
  String get expenseCreationSharesNegative;

  /// Validation: a share in a shares split must be a whole number
  ///
  /// In en, this message translates to:
  /// **'Shares are whole numbers, like 1 or 2.'**
  String get expenseCreationSharesWhole;

  /// Validation: assign at least one share
  ///
  /// In en, this message translates to:
  /// **'Assign at least one share.'**
  String get expenseCreationAssignShare;

  /// Error when household members fail to load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load household members.'**
  String get expenseCreationCouldNotLoadMembers;

  /// Prompt when no household for expense split
  ///
  /// In en, this message translates to:
  /// **'Join or create a household to split this expense.'**
  String get expenseCreationJoinHouseholdSplit;

  /// Error when receipt image fails to load
  ///
  /// In en, this message translates to:
  /// **'Failed to load receipt'**
  String get expenseDetailFailedLoadReceipt;

  /// Label for receipt attachment
  ///
  /// In en, this message translates to:
  /// **'Receipt'**
  String get expenseDetailReceipt;

  /// View action label
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get expenseDetailView;

  /// Empty state when expense has no splits
  ///
  /// In en, this message translates to:
  /// **'This expense isn\'t split yet.'**
  String get expenseDetailNotSplitYet;

  /// Button on an expense that attaches a photo of its receipt
  ///
  /// In en, this message translates to:
  /// **'Add a receipt photo'**
  String get expenseDetailAddReceipt;

  /// Semantics label for linked entity
  ///
  /// In en, this message translates to:
  /// **'Linked to {entity}'**
  String pinwallLinkedTo(String entity);

  /// Generic view button
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get commonView;

  /// No description provided for @notificationsOpenList.
  ///
  /// In en, this message translates to:
  /// **'Open list'**
  String get notificationsOpenList;

  /// No description provided for @notificationsOpenChore.
  ///
  /// In en, this message translates to:
  /// **'Open chore'**
  String get notificationsOpenChore;

  /// No description provided for @notificationsOpenMoney.
  ///
  /// In en, this message translates to:
  /// **'Open money'**
  String get notificationsOpenMoney;

  /// No description provided for @notificationsOpenRecipes.
  ///
  /// In en, this message translates to:
  /// **'Open recipes'**
  String get notificationsOpenRecipes;

  /// No description provided for @notificationsOpenHousehold.
  ///
  /// In en, this message translates to:
  /// **'Open household'**
  String get notificationsOpenHousehold;

  /// No description provided for @notificationChoreDueSoonTitle.
  ///
  /// In en, this message translates to:
  /// **'Chore due soon'**
  String get notificationChoreDueSoonTitle;

  /// No description provided for @notificationChoreDueSoonBody.
  ///
  /// In en, this message translates to:
  /// **'{choreName} is due soon'**
  String notificationChoreDueSoonBody(String choreName);

  /// No description provided for @notificationChoreDueTodayTitle.
  ///
  /// In en, this message translates to:
  /// **'Your chore today'**
  String get notificationChoreDueTodayTitle;

  /// The chore that is the reader's today, under "Your chore today"
  ///
  /// In en, this message translates to:
  /// **'{choreName}'**
  String notificationChoreDueTodayBody(String choreName);

  /// No description provided for @notificationChoreOverdueTitle.
  ///
  /// In en, this message translates to:
  /// **'Chore overdue'**
  String get notificationChoreOverdueTitle;

  /// No description provided for @notificationChoreOverdueBody.
  ///
  /// In en, this message translates to:
  /// **'{choreName} is overdue'**
  String notificationChoreOverdueBody(String choreName);

  /// No description provided for @notificationListUpdatedTitle.
  ///
  /// In en, this message translates to:
  /// **'{listName} updated'**
  String notificationListUpdatedTitle(String listName);

  /// No description provided for @notificationListUpdatedManyBody.
  ///
  /// In en, this message translates to:
  /// **'{actorName} added {count} items to {listName} in {groupName}.'**
  String notificationListUpdatedManyBody(
      String actorName, num count, String listName, String groupName);

  /// No description provided for @notificationExpenseCreatedTitle.
  ///
  /// In en, this message translates to:
  /// **'Expense added'**
  String get notificationExpenseCreatedTitle;

  /// No description provided for @notificationExpenseCreatedBody.
  ///
  /// In en, this message translates to:
  /// **'{actorName} added {expenseName} in {groupName}.'**
  String notificationExpenseCreatedBody(
      String actorName, String expenseName, String groupName);

  /// No description provided for @notificationRecurringExpenseTitle.
  ///
  /// In en, this message translates to:
  /// **'Repeating expense added'**
  String get notificationRecurringExpenseTitle;

  /// No description provided for @notificationRecurringExpenseBody.
  ///
  /// In en, this message translates to:
  /// **'{expenseName} was added.'**
  String notificationRecurringExpenseBody(String expenseName);

  /// No description provided for @notificationSettlementRequestTitle.
  ///
  /// In en, this message translates to:
  /// **'A payment to confirm'**
  String get notificationSettlementRequestTitle;

  /// Notification to the household's longest-standing member: a member says they paid someone who has since left the household, so the reader can confirm it in their place
  ///
  /// In en, this message translates to:
  /// **'{actorName} says they paid {otherName} {amount} in {groupName}. {otherName} has left, so you can confirm it.'**
  String notificationSettlementMemberLeftBody(
      String actorName, String otherName, String amount, String groupName);

  /// Title: a housemate confirmed a payment the reader recorded
  ///
  /// In en, this message translates to:
  /// **'{actorName} confirmed {amount}'**
  String notificationSettlementConfirmedTitle(String actorName, String amount);

  /// Under a confirmed payment between two housemates
  ///
  /// In en, this message translates to:
  /// **'The payment counts now and your balances are up to date.'**
  String get notificationSettlementConfirmedBody;

  /// Title: a housemate says a payment the reader recorded was not made
  ///
  /// In en, this message translates to:
  /// **'{actorName} did not confirm {amount}'**
  String notificationSettlementDeclinedTitle(String actorName, String amount);

  /// Under a payment a housemate did not confirm: what it means and what to do
  ///
  /// In en, this message translates to:
  /// **'The payment does not count, so your balance is as it was. Ask {actorName}, or record it again.'**
  String notificationSettlementDeclinedBody(String actorName);

  /// No description provided for @notificationMealPlanTitle.
  ///
  /// In en, this message translates to:
  /// **'Meal plan updated'**
  String get notificationMealPlanTitle;

  /// No description provided for @notificationMealPlanBody.
  ///
  /// In en, this message translates to:
  /// **'{actorName} updated the meal plan in {groupName}.'**
  String notificationMealPlanBody(String actorName, String groupName);

  /// Digest body when one person made several meal plan changes in a row
  ///
  /// In en, this message translates to:
  /// **'{actorName} made {count} changes to the meal plan in {groupName}.'**
  String notificationMealPlanDigestBody(
      String actorName, num count, String groupName);

  /// Meal plan digest body listing the recipes involved
  ///
  /// In en, this message translates to:
  /// **'{actorName} made {count} changes to the meal plan in {groupName}: {itemNames}'**
  String notificationMealPlanDigestNamesBody(
      String actorName, num count, String groupName, String itemNames);

  /// Title when one person added several expenses in a row
  ///
  /// In en, this message translates to:
  /// **'Expenses added'**
  String get notificationExpensesDigestTitle;

  /// No description provided for @notificationExpensesDigestBody.
  ///
  /// In en, this message translates to:
  /// **'{actorName} added {count} expenses in {groupName}.'**
  String notificationExpensesDigestBody(
      String actorName, num count, String groupName);

  /// Title of the notification that a housemate added things to a shared list; the body is the things themselves
  ///
  /// In en, this message translates to:
  /// **'{actorName} added to {listName}'**
  String notificationListAddedTitle(String actorName, String listName);

  /// Title of the notification that several housemates added things to a shared list; the body is the things themselves
  ///
  /// In en, this message translates to:
  /// **'{actorName} and {others, plural, =1{1 other} other{{others} others}} added to {listName}'**
  String notificationListAddedSeveralTitle(
      String actorName, int others, String listName);

  /// Title of the notification that a housemate added an expense
  ///
  /// In en, this message translates to:
  /// **'{actorName} added {expenseName}'**
  String notificationExpenseNewTitle(String actorName, String expenseName);

  /// Title of a notification about an expense someone paid that the reader shares
  ///
  /// In en, this message translates to:
  /// **'{payerName} paid {amount} for {expenseName}'**
  String notificationExpensePaidTitle(
      String payerName, String amount, String expenseName);

  /// What an expense someone else paid means to the reader
  ///
  /// In en, this message translates to:
  /// **'Your share is {share}.'**
  String notificationExpenseShareBody(String share);

  /// A housemate added an expense the reader paid: how much, and what the others owe the reader of it
  ///
  /// In en, this message translates to:
  /// **'You paid {amount} and are owed {owed}.'**
  String notificationExpenseYouPaidBody(String amount, String owed);

  /// Title of the notification that a housemate added several expenses at once (two or more)
  ///
  /// In en, this message translates to:
  /// **'{actorName} added {count} expenses'**
  String notificationExpensesNewTitle(String actorName, int count);

  /// What the reader owes of several new expenses together, and their names
  ///
  /// In en, this message translates to:
  /// **'Your share is {share}: {expenseNames}'**
  String notificationExpensesShareBody(String share, String expenseNames);

  /// Title of the notification on the day a repeating bill is due and was added to the expenses
  ///
  /// In en, this message translates to:
  /// **'{expenseName} is due today'**
  String notificationBillTitle(String expenseName);

  /// A repeating bill a housemate pays: how much, and the reader's share, which is already counted in the balance
  ///
  /// In en, this message translates to:
  /// **'{payerName} pays {amount}. Your share of {share} is in the balance.'**
  String notificationBillShareBody(
      String payerName, String amount, String share);

  /// A repeating bill the reader pays: how much, and what the others owe of it, which is already counted in the balance
  ///
  /// In en, this message translates to:
  /// **'You pay {amount}. The {owed} from the others is in the balance.'**
  String notificationBillYouPayBody(String amount, String owed);

  /// Title: a housemate says they paid the reader back; the reader confirms or declines
  ///
  /// In en, this message translates to:
  /// **'Did {actorName} pay you {amount}?'**
  String notificationSettlementPaidYouTitle(String actorName, String amount);

  /// Title: a housemate says the reader paid them back; the reader confirms or declines
  ///
  /// In en, this message translates to:
  /// **'Did you pay {actorName} {amount}?'**
  String notificationSettlementYouPaidTitle(String actorName, String amount);

  /// Under the question whether a payment between two housemates was made
  ///
  /// In en, this message translates to:
  /// **'Confirm it and your balances are up to date.'**
  String get notificationSettlementAskBody;

  /// Title of the notification that a housemate changed what is planned for dinner; the body is the dinners
  ///
  /// In en, this message translates to:
  /// **'{actorName} changed the meal plan'**
  String notificationMealsTitle(String actorName);

  /// Title of the notification that someone joined the reader's household
  ///
  /// In en, this message translates to:
  /// **'{actorName} joined {groupName}'**
  String notificationMemberJoinedTitle(String actorName, String groupName);

  /// Under the news that someone joined the household
  ///
  /// In en, this message translates to:
  /// **'You see what each of you adds from now on.'**
  String get notificationMemberJoinedBody;

  /// No description provided for @notificationWeeklyDigestTitle.
  ///
  /// In en, this message translates to:
  /// **'Weekly summary'**
  String get notificationWeeklyDigestTitle;

  /// No description provided for @notificationWeeklyDigestBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No household activity this week} =1{Your household had {count} activity this week} other{Your household had {count} activities this week}}'**
  String notificationWeeklyDigestBody(num count);

  /// Weekly digest body naming the household it is about
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No activity in {groupName} this week} =1{{groupName} had 1 activity this week} other{{groupName} had {count} activities this week}}'**
  String notificationWeeklyDigestGroupBody(String groupName, num count);

  /// No description provided for @notificationPinwallReminderTitle.
  ///
  /// In en, this message translates to:
  /// **'Reminder'**
  String get notificationPinwallReminderTitle;

  /// Title for a scheduled list reminder notification
  ///
  /// In en, this message translates to:
  /// **'List reminder'**
  String get notificationListReminderTitle;

  /// Body for a list reminder: list name plus unchecked item count
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{{listName}} =1{{listName} · {count} item left} other{{listName} · {count} items left}}'**
  String notificationListReminderBody(String listName, int count);

  /// List menu item: schedule a household reminder
  ///
  /// In en, this message translates to:
  /// **'Set reminder'**
  String get listReminderMenuSet;

  /// List menu item: change the scheduled reminder
  ///
  /// In en, this message translates to:
  /// **'Change reminder'**
  String get listReminderMenuChange;

  /// List menu item: remove the scheduled reminder
  ///
  /// In en, this message translates to:
  /// **'Clear reminder'**
  String get listReminderMenuClear;

  /// Toast after scheduling a list reminder
  ///
  /// In en, this message translates to:
  /// **'Reminder set for {label}.'**
  String listReminderSaved(String label);

  /// Toast after clearing a list reminder
  ///
  /// In en, this message translates to:
  /// **'Reminder cleared.'**
  String get listReminderCleared;

  /// Error toast when saving a list reminder fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the reminder. Try again.'**
  String get listReminderCouldNotSave;

  /// Generic photo label
  ///
  /// In en, this message translates to:
  /// **'Photo'**
  String get commonPhoto;

  /// A step timer of seconds, or a range of them ("30–45")
  ///
  /// In en, this message translates to:
  /// **'{seconds} s'**
  String cookModeTimerSeconds(String seconds);

  /// A step timer of minutes, or a range of them ("10–12")
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String cookModeTimerMinutes(String minutes);

  /// A step timer of whole hours, or a range of them ("1–1½")
  ///
  /// In en, this message translates to:
  /// **'{hours} h'**
  String cookModeTimerHours(String hours);

  /// A step timer of hours and minutes
  ///
  /// In en, this message translates to:
  /// **'{hours} h {minutes} min'**
  String cookModeTimerHoursMinutes(String hours, String minutes);

  /// A step timer range whose ends need different units
  ///
  /// In en, this message translates to:
  /// **'{low}–{high}'**
  String cookModeTimerRange(String low, String high);

  /// A running timer in the top bar: its step number and time left; the letter abbreviates "Step"
  ///
  /// In en, this message translates to:
  /// **'S{step} · {time}'**
  String cookModeTimerGlance(int step, String time);

  /// Timer semantics label
  ///
  /// In en, this message translates to:
  /// **'Timer: {label}. Tap to start'**
  String cookModeTimerStart(String label);

  /// Friendly error for 5xx responses
  ///
  /// In en, this message translates to:
  /// **'Server hiccup — try again in a moment.'**
  String get errorServerHiccup;

  /// Friendly error when something other than the server answered, usually a hotel or shop wifi showing its sign-in page
  ///
  /// In en, this message translates to:
  /// **'This network may need you to sign in first. Open any web page to do it, then try again.'**
  String get errorWifiSignIn;

  /// Friendly error for 409 conflict
  ///
  /// In en, this message translates to:
  /// **'Someone else changed this. Refresh and try again.'**
  String get errorConflict;

  /// Friendly error for 404
  ///
  /// In en, this message translates to:
  /// **'Not found. It may have been deleted.'**
  String get errorNotFound;

  /// Friendly error for 403
  ///
  /// In en, this message translates to:
  /// **'You don\'t have permission for this.'**
  String get errorNoPermission;

  /// The server refused a join: no household has this invite code
  ///
  /// In en, this message translates to:
  /// **'That invite code doesn\'t work. Check it and try again.'**
  String get errorInviteCodeInvalid;

  /// Friendly error for 401
  ///
  /// In en, this message translates to:
  /// **'Please sign in again.'**
  String get errorSignInAgain;

  /// Generic fallback friendly error
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get errorGenericRetry;

  /// Under a change that did not sync, in the sync status and failed changes sheets: the server refused it (an HTTP 4xx with no wording of its own)
  ///
  /// In en, this message translates to:
  /// **'The server didn\'t accept this change.'**
  String get syncErrorRejected;

  /// Joins people: "Anna, Ben and Chris". names is everyone but the last, already joined with commas.
  ///
  /// In en, this message translates to:
  /// **'{names} and {last}'**
  String commonNamesAnd(String names, String last);

  /// The server refused what was sent (400/422) and its reason has no translation
  ///
  /// In en, this message translates to:
  /// **'Something in there isn\'t right. Check it and try again.'**
  String get errorCheckInput;

  /// The server asks to slow down (429)
  ///
  /// In en, this message translates to:
  /// **'Too many tries. Wait a moment, then try again.'**
  String get errorTooManyTries;

  /// A new person is refused because very many have started from the same network (one address), not because of anything they did; another network is another address
  ///
  /// In en, this message translates to:
  /// **'Very many people have started from this network. Try another one (mobile data or Wi-Fi), or try again later.'**
  String get errorManyFromHere;

  /// Sign-in refused: wrong email or password
  ///
  /// In en, this message translates to:
  /// **'That email and password don\'t match.'**
  String get errorWrongEmailOrPassword;

  /// The server says the email address is not valid
  ///
  /// In en, this message translates to:
  /// **'That email address doesn\'t look right.'**
  String get errorEmailInvalid;

  /// Changing the password: the current password is wrong
  ///
  /// In en, this message translates to:
  /// **'Your current password isn\'t right.'**
  String get errorCurrentPasswordWrong;

  /// Joining: the invite code is unknown
  ///
  /// In en, this message translates to:
  /// **'That invite code doesn\'t work. Check it or ask for a new one.'**
  String get errorInviteInvalid;

  /// Joining a household the person is already in
  ///
  /// In en, this message translates to:
  /// **'You\'re already in this household.'**
  String get errorAlreadyMember;

  /// The server refused a join (402): the household is at its free member limit and nobody in it has Premium
  ///
  /// In en, this message translates to:
  /// **'This household is full. Once someone in it has Premium, more people can join.'**
  String get errorHouseholdFull;

  /// A household member's role, under their name in household settings: may change and delete the household
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get householdRoleAdmin;

  /// A household member's role, under their name in household settings
  ///
  /// In en, this message translates to:
  /// **'Member'**
  String get householdRoleMember;

  /// Leaving refused: the person is the only member
  ///
  /// In en, this message translates to:
  /// **'No one else is in this household. Delete it instead of leaving.'**
  String get errorLeaveLastMember;

  /// Role change refused: it would leave the household without an admin
  ///
  /// In en, this message translates to:
  /// **'A household needs at least one admin.'**
  String get errorLastAdmin;

  /// Household currency change refused because money was already recorded
  ///
  /// In en, this message translates to:
  /// **'The currency can only change before anything is spent or settled.'**
  String get errorCurrencyLocked;

  /// The account was deleted or retired
  ///
  /// In en, this message translates to:
  /// **'This account is no longer active.'**
  String get errorAccountInactive;

  /// A self-hosted server turned guest accounts off
  ///
  /// In en, this message translates to:
  /// **'This server doesn\'t allow guest accounts.'**
  String get errorGuestsDisabled;

  /// A self-hosted server turned email sign-in off
  ///
  /// In en, this message translates to:
  /// **'This server doesn\'t allow signing in with email and password.'**
  String get errorPasswordSignInDisabled;

  /// Description for to-do list type
  ///
  /// In en, this message translates to:
  /// **'A simple checklist for tasks that need doing.'**
  String get createListTodoDesc;

  /// Description for custom list type
  ///
  /// In en, this message translates to:
  /// **'A flexible list for anything that does not fit.'**
  String get createListCustomDesc;

  /// Household selector label in create list sheet
  ///
  /// In en, this message translates to:
  /// **'Household'**
  String get createListHouseholdLabel;

  /// Empty state when no households exist
  ///
  /// In en, this message translates to:
  /// **'No household available.'**
  String get createListNoHousehold;

  /// No description provided for @authOnboardingCodeHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. SUNNY-TACO-…'**
  String get authOnboardingCodeHint;

  /// Example invite code placeholder
  ///
  /// In en, this message translates to:
  /// **'SUNNY-TACO-X7WM2K9PQ6R8S'**
  String get sheetJoinCodeExample;

  /// Error when QR code cannot be rendered
  ///
  /// In en, this message translates to:
  /// **'QR unavailable'**
  String get inviteQrUnavailable;

  /// Split summary: assigned amount of total
  ///
  /// In en, this message translates to:
  /// **'{assigned} of {total}'**
  String expenseCreationSplitAssignedOf(String assigned, String total);

  /// Split validation: negative amounts
  ///
  /// In en, this message translates to:
  /// **'{assigned} · amounts can\'t be negative'**
  String expenseCreationSplitAmountsNegative(String assigned);

  /// Split validation: remaining to assign
  ///
  /// In en, this message translates to:
  /// **'{assigned} · {remaining} left to assign'**
  String expenseCreationSplitLeftToAssign(String assigned, String remaining);

  /// Expense split: someone's share would be zero
  ///
  /// In en, this message translates to:
  /// **'Too small to split between these people'**
  String get expenseCreationSplitTooSmall;

  /// Split validation: over-assigned
  ///
  /// In en, this message translates to:
  /// **'{assigned} · {over} over'**
  String expenseCreationSplitOver(String assigned, String over);

  /// Split validation: percent out of range
  ///
  /// In en, this message translates to:
  /// **'{sum}% assigned · each share must be 0–100%'**
  String expenseCreationSplitPercentRange(String sum);

  /// Split summary: percent of 100
  ///
  /// In en, this message translates to:
  /// **'{sum}% of 100%'**
  String expenseCreationSplitPercentOf100(String sum);

  /// Split summary: shares mode
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} share · {perShare} per share} other{{count} shares · {perShare} per share}}'**
  String expenseCreationSplitSharesPerShare(num count, String perShare);

  /// Equal split per person
  ///
  /// In en, this message translates to:
  /// **'{amount} each'**
  String expenseCreationSplitEach(String amount);

  /// Approximate equal split per person
  ///
  /// In en, this message translates to:
  /// **'≈ {amount} each'**
  String expenseCreationSplitApproxEach(String amount);

  /// Semantics: remove member from split
  ///
  /// In en, this message translates to:
  /// **'Remove {name} from split'**
  String expenseCreationRemoveFromSplit(String name);

  /// Semantics: add member to split
  ///
  /// In en, this message translates to:
  /// **'Add {name} to split'**
  String expenseCreationAddToSplit(String name);

  /// Snackbar when expense splits fail to load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load splits.'**
  String get expenseDetailCouldNotLoadSplits;

  /// Snackbar when expense receipts fail to load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load receipts.'**
  String get expenseDetailCouldNotLoadReceipts;

  /// Snackbar when receipt removal fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t remove receipt.'**
  String get expenseDetailCouldNotRemoveReceipt;

  /// Label while removing receipt
  ///
  /// In en, this message translates to:
  /// **'Removing…'**
  String get expenseDetailRemoving;

  /// Dropdown label for target list
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get recipeAddToListTargetList;

  /// Empty state when recipe has no ingredients
  ///
  /// In en, this message translates to:
  /// **'No ingredients'**
  String get recipeAddToListNoIngredients;

  /// Description when recipe has no ingredients
  ///
  /// In en, this message translates to:
  /// **'This recipe has no parsed ingredients'**
  String get recipeAddToListNoIngredientsDesc;

  /// Note on a list item added from a recipe
  ///
  /// In en, this message translates to:
  /// **'From recipe: {title}'**
  String recipeAddToListNoteFrom(String title);

  /// Semantics: deselect ingredient
  ///
  /// In en, this message translates to:
  /// **'Remove {name} from selection'**
  String recipeAddToListRemoveFromSelection(String name);

  /// Semantics: select ingredient
  ///
  /// In en, this message translates to:
  /// **'Add {name} to selection'**
  String recipeAddToListAddToSelection(String name);

  /// Error when pinwall posts fail to load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the pinwall.'**
  String get pinwallCouldNotLoad;

  /// Fallback aisle name for uncategorized items
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get aisleOther;

  /// Semantics label for household switcher
  ///
  /// In en, this message translates to:
  /// **'Households, current {name}'**
  String hubHouseholdsCurrent(String name);

  /// Semantics label for recipe step count
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} step} other{{count} steps}}'**
  String recipeDetailStepCount(num count);

  /// US Dollar currency label
  ///
  /// In en, this message translates to:
  /// **'USD - US Dollar'**
  String get currencyUsd;

  /// Euro currency label
  ///
  /// In en, this message translates to:
  /// **'EUR - Euro'**
  String get currencyEur;

  /// British Pound currency label
  ///
  /// In en, this message translates to:
  /// **'GBP - British Pound'**
  String get currencyGbp;

  /// Japanese Yen currency label
  ///
  /// In en, this message translates to:
  /// **'JPY - Japanese Yen'**
  String get currencyJpy;

  /// Canadian Dollar currency label
  ///
  /// In en, this message translates to:
  /// **'CAD - Canadian Dollar'**
  String get currencyCad;

  /// Australian Dollar currency label
  ///
  /// In en, this message translates to:
  /// **'AUD - Australian Dollar'**
  String get currencyAud;

  /// Swiss Franc currency label
  ///
  /// In en, this message translates to:
  /// **'CHF - Swiss Franc'**
  String get currencyChf;

  /// Swedish Krona currency label
  ///
  /// In en, this message translates to:
  /// **'SEK - Swedish Krona'**
  String get currencySek;

  /// Norwegian Krone currency label
  ///
  /// In en, this message translates to:
  /// **'NOK - Norwegian Krone'**
  String get currencyNok;

  /// Danish Krone currency label
  ///
  /// In en, this message translates to:
  /// **'DKK - Danish Krone'**
  String get currencyDkk;

  /// Polish Zloty currency label
  ///
  /// In en, this message translates to:
  /// **'PLN - Polish Zloty'**
  String get currencyPln;

  /// Czech Koruna currency label
  ///
  /// In en, this message translates to:
  /// **'CZK - Czech Koruna'**
  String get currencyCzk;

  /// Hungarian Forint currency label
  ///
  /// In en, this message translates to:
  /// **'HUF - Hungarian Forint'**
  String get currencyHuf;

  /// How often a household buys an item, opening the reason under a running-low line
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Every day or so} other{Every {count} days or so}}'**
  String restockEveryDays(int count);

  /// As restockEveryDays, in weeks
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Every week or so} other{Every {count} weeks or so}}'**
  String restockEveryWeeks(int count);

  /// As restockEveryDays, in months
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Every month or so} other{Every {count} months or so}}'**
  String restockEveryMonths(int count);

  /// Why an item is offered as running low: how often it is bought (restockEveryDays and the like) and when it last was
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =0{{rhythm}, bought today} =1{{rhythm}, last bought yesterday} other{{rhythm}, last bought {days} days ago}}'**
  String restockReasonRhythm(String rhythm, int days);

  /// Why a seasonal item is offered: bought around this time last year
  ///
  /// In en, this message translates to:
  /// **'You bought it around this time last year'**
  String get restockReasonLastYear;

  /// Reason shown when a household suggestion commonly occurs with current list items
  ///
  /// In en, this message translates to:
  /// **'Goes with this list'**
  String get restockReasonGoesWith;

  /// Household settings storage section title
  ///
  /// In en, this message translates to:
  /// **'Household storage'**
  String get householdStorageTitle;

  /// Household attachment storage usage
  ///
  /// In en, this message translates to:
  /// **'{used} of {limit} used'**
  String householdStorageUsedOf(String used, String limit);

  /// Household attachment storage usage when quota is disabled
  ///
  /// In en, this message translates to:
  /// **'{used} used · no limit'**
  String householdStorageUsedUnlimited(String used);

  /// Pending household upload reservation
  ///
  /// In en, this message translates to:
  /// **'{pending} is reserved by uploads in progress.'**
  String householdStoragePending(String pending);

  /// Accessibility label for storage usage progress
  ///
  /// In en, this message translates to:
  /// **'Household storage used'**
  String get householdStorageProgressLabel;

  /// Account screen row that opens the feedback sheet
  ///
  /// In en, this message translates to:
  /// **'Send feedback'**
  String get accountSendFeedback;

  /// Title of the feedback bottom sheet
  ///
  /// In en, this message translates to:
  /// **'Send feedback'**
  String get feedbackSheetTitle;

  /// Intro text of the feedback bottom sheet
  ///
  /// In en, this message translates to:
  /// **'Request a feature, report a bug, or tell us what could work better — we read every message.'**
  String get feedbackSheetIntro;

  /// Label of the feedback message field
  ///
  /// In en, this message translates to:
  /// **'Your message'**
  String get feedbackFieldLabel;

  /// Hint of the feedback message field
  ///
  /// In en, this message translates to:
  /// **'I wish mitlist could…'**
  String get feedbackFieldHint;

  /// Feedback sheet submit button
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get feedbackSend;

  /// Feedback sheet submit button while sending
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get feedbackSending;

  /// Snackbar after a feedback submission succeeded
  ///
  /// In en, this message translates to:
  /// **'Thanks, your request was sent.'**
  String get feedbackSent;

  /// Validation error when the feedback field is empty
  ///
  /// In en, this message translates to:
  /// **'Please write a short message first.'**
  String get feedbackEmpty;

  /// Error when the feedback submission failed
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send your request right now. Please try again later.'**
  String get feedbackFailed;

  /// Account screen switch for the post-sign-up tips email series
  ///
  /// In en, this message translates to:
  /// **'Tips by email'**
  String get accountTipsEmailsTitle;

  /// Explains what the tips email switch controls
  ///
  /// In en, this message translates to:
  /// **'A few emails in your first weeks on getting the most out of mitlist. Account emails still arrive either way.'**
  String get accountTipsEmailsDescription;

  /// Opt-in local OCR training-data collection title
  ///
  /// In en, this message translates to:
  /// **'Improve offline handwriting OCR'**
  String get accountOcrTrainingTitle;

  /// Privacy explanation for OCR training-data collection
  ///
  /// In en, this message translates to:
  /// **'Manually reviewed line crops stay on this device until you export or delete them. Nothing is uploaded.'**
  String get accountOcrTrainingDescription;

  /// Exports local corrected OCR line crops
  ///
  /// In en, this message translates to:
  /// **'Export OCR training data'**
  String get accountOcrTrainingExport;

  /// Number of locally collected OCR training lines
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No corrected lines} =1{{count} corrected line} other{{count} corrected lines}}'**
  String accountOcrTrainingSamples(int count);

  /// Deletes locally collected OCR training data
  ///
  /// In en, this message translates to:
  /// **'Delete OCR training data'**
  String get accountOcrTrainingClear;

  /// Shown when OCR training export is empty
  ///
  /// In en, this message translates to:
  /// **'There are no corrected OCR lines to export yet.'**
  String get accountOcrTrainingExportEmpty;

  /// OCR training data deletion dialog title
  ///
  /// In en, this message translates to:
  /// **'Delete OCR training data?'**
  String get accountOcrTrainingClearTitle;

  /// OCR training data deletion dialog body
  ///
  /// In en, this message translates to:
  /// **'This permanently removes every saved line crop from this device.'**
  String get accountOcrTrainingClearBody;

  /// Explains the single-household (primary) model
  ///
  /// In en, this message translates to:
  /// **'Premium applies to one household at a time. You choose which, and you can move it whenever you like.'**
  String get billingCoversOneHousehold;

  /// Shown when another member's subscription covers this household
  ///
  /// In en, this message translates to:
  /// **'Premium on this household, paid by {name}.'**
  String billingCoveredBy(String name);

  /// Status line when the current household is premium
  ///
  /// In en, this message translates to:
  /// **'Premium is active here'**
  String get billingPremiumActive;

  /// Title of the move-premium action
  ///
  /// In en, this message translates to:
  /// **'Move your premium here'**
  String get billingMoveHereTitle;

  /// Explains moving premium between households
  ///
  /// In en, this message translates to:
  /// **'You already have premium on another household. Move it here instead of paying twice — the other household keeps everyone it already has, it just can\'t add more.'**
  String get billingMoveHereBody;

  /// Button that reassigns the subscription to this household
  ///
  /// In en, this message translates to:
  /// **'Move premium here'**
  String get billingMoveHereAction;

  /// Confirmation after moving premium
  ///
  /// In en, this message translates to:
  /// **'Premium now covers this household.'**
  String get billingMoved;

  /// Error after a failed premium move
  ///
  /// In en, this message translates to:
  /// **'Could not move your premium. Please try again.'**
  String get billingMoveFailed;

  /// Monthly billing interval option
  ///
  /// In en, this message translates to:
  /// **'Monthly'**
  String get billingMonthly;

  /// Yearly billing interval option
  ///
  /// In en, this message translates to:
  /// **'Yearly'**
  String get billingYearly;

  /// Badge highlighting the yearly plan
  ///
  /// In en, this message translates to:
  /// **'Best value'**
  String get billingYearlyBadge;

  /// Button that starts checkout
  ///
  /// In en, this message translates to:
  /// **'Get premium'**
  String get billingSubscribe;

  /// Loading label while the checkout URL is fetched
  ///
  /// In en, this message translates to:
  /// **'Opening checkout...'**
  String get billingOpeningCheckout;

  /// Premium flow on a device with no way to buy (store not configured for this platform)
  ///
  /// In en, this message translates to:
  /// **'Premium can\'t be bought in this app on this device. Get it from mitlist on the web, or ask whoever pays for premium to move it to this household.'**
  String get premiumCannotBuyHere;

  /// Restore purchases found nothing
  ///
  /// In en, this message translates to:
  /// **'No purchases to restore for this store account.'**
  String get iapNothingToRestore;

  /// Error when checkout cannot be started
  ///
  /// In en, this message translates to:
  /// **'Could not start checkout. Please try again.'**
  String get billingCheckoutFailed;

  /// Opens the provider's billing portal
  ///
  /// In en, this message translates to:
  /// **'Manage subscription'**
  String get billingManage;

  /// Error when the billing portal cannot be opened
  ///
  /// In en, this message translates to:
  /// **'Could not open the billing portal.'**
  String get billingPortalFailed;

  /// Tells the user checkout continues in a browser
  ///
  /// In en, this message translates to:
  /// **'Finish in your browser, then come back — premium activates automatically.'**
  String get billingReturnHint;

  /// Loading label while a native in-app purchase is being confirmed
  ///
  /// In en, this message translates to:
  /// **'Processing your purchase...'**
  String get billingProcessing;

  /// Button that restores a previous in-app purchase (iOS/Android)
  ///
  /// In en, this message translates to:
  /// **'Restore purchases'**
  String get billingRestore;

  /// Auto-renewal and cancellation disclosure on the native-store paywall
  ///
  /// In en, this message translates to:
  /// **'Payment is charged to your store account. The subscription renews automatically unless canceled at least 24 hours before the current period ends. Manage or cancel it in your App Store or Google Play account.'**
  String get billingAutoRenewDisclosure;

  /// Confirmation toast after a successful in-app purchase
  ///
  /// In en, this message translates to:
  /// **'Premium is active. Thank you.'**
  String get billingPurchased;

  /// Title of the billing card on the account screen
  ///
  /// In en, this message translates to:
  /// **'Premium'**
  String get billingAccountCardTitle;

  /// Account card body for a non-subscriber
  ///
  /// In en, this message translates to:
  /// **'You\'re on the free plan. Households of up to {limit} people are free.'**
  String billingAccountCardFree(num limit);

  /// Account card body naming the covered household
  ///
  /// In en, this message translates to:
  /// **'Premium is active on {household}.'**
  String billingAccountCardActive(String household);

  /// Account card body when no household is chosen
  ///
  /// In en, this message translates to:
  /// **'Premium is active but not assigned to a household yet.'**
  String get billingAccountCardUnassigned;

  /// Next renewal date
  ///
  /// In en, this message translates to:
  /// **'Renews {date}'**
  String billingRenewsOn(String date);

  /// End date for a subscription set to cancel
  ///
  /// In en, this message translates to:
  /// **'Ends {date}'**
  String billingEndsOn(String date);

  /// Member count against the free limit
  ///
  /// In en, this message translates to:
  /// **'{count} of {limit} free places used'**
  String billingMemberUsage(num count, num limit);

  /// Member allowance for a premium household
  ///
  /// In en, this message translates to:
  /// **'Unlimited members'**
  String get billingUnlimitedMembers;

  /// Eyebrow label on the premium page about member places
  ///
  /// In en, this message translates to:
  /// **'Your household'**
  String get premiumSeatsEyebrow;

  /// Headline on the premium page about member places
  ///
  /// In en, this message translates to:
  /// **'Room for one more'**
  String get premiumSeatsHeadline;

  /// Body copy explaining the free member limit and what premium adds
  ///
  /// In en, this message translates to:
  /// **'Households of up to {limit} people are free. Premium opens the next place and every one after it, and it covers everyone here — not only whoever pays.'**
  String premiumSeatsBody(int limit);

  /// Accessible label for the empty member place in the seat strip
  ///
  /// In en, this message translates to:
  /// **'Open place'**
  String get premiumSeatsOpenPlace;

  /// Eyebrow label on the premium page about shared lists
  ///
  /// In en, this message translates to:
  /// **'Lists'**
  String get premiumListsEyebrow;

  /// Headline on the premium page about shared lists
  ///
  /// In en, this message translates to:
  /// **'Nobody buys the milk twice'**
  String get premiumListsHeadline;

  /// Body copy on the premium page about shared lists
  ///
  /// In en, this message translates to:
  /// **'One list, everyone\'s hands. Tick something off and it is off for the whole household at once — including the person you are trying to add.'**
  String get premiumListsBody;

  /// Eyebrow label on the premium page about splitting expenses
  ///
  /// In en, this message translates to:
  /// **'Money'**
  String get premiumMoneyEyebrow;

  /// Headline on the premium page about splitting expenses
  ///
  /// In en, this message translates to:
  /// **'One more person, one smaller bill'**
  String get premiumMoneyHeadline;

  /// Body copy on the premium page about splitting expenses
  ///
  /// In en, this message translates to:
  /// **'Take a name out of the split and watch everyone else\'s share go up. That is what one more person is worth, every week.'**
  String get premiumMoneyBody;

  /// Title of the sample expense on the premium money page
  ///
  /// In en, this message translates to:
  /// **'The big shop'**
  String get premiumMoneyExpense;

  /// Live result of the sample split: how many ways, and the per-person share
  ///
  /// In en, this message translates to:
  /// **'{ways} ways · {each} each'**
  String premiumMoneySplitLine(int ways, String each);

  /// Eyebrow label on the premium page about chore rotas
  ///
  /// In en, this message translates to:
  /// **'Chores'**
  String get premiumChoresEyebrow;

  /// Headline on the premium page about chore rotas
  ///
  /// In en, this message translates to:
  /// **'Your turn comes round slower'**
  String get premiumChoresHeadline;

  /// Body copy on the premium page about chore rotas
  ///
  /// In en, this message translates to:
  /// **'A rota shares out over however many of you there are. Tick one off to hand it on: with {count} people, your own name is {count} turns away.'**
  String premiumChoresBody(int count);

  /// Caption after a sample chore is ticked off, naming how long until it returns
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Back to you in {count} turn} other{Back to you in {count} turns}}'**
  String premiumChoresTurnEvery(int count);

  /// Eyebrow label on the plan page of the premium flow
  ///
  /// In en, this message translates to:
  /// **'Premium'**
  String get premiumPlanEyebrow;

  /// Headline on the plan page of the premium flow
  ///
  /// In en, this message translates to:
  /// **'Open the household'**
  String get premiumPlanHeadline;

  /// Button on the last page before the plan, leading to it
  ///
  /// In en, this message translates to:
  /// **'See the plan'**
  String get premiumSeeThePlan;

  /// Snackbar when re-adding a checked-off item unchecks it
  ///
  /// In en, this message translates to:
  /// **'Moved {name} back to the list'**
  String listDetailItemRestored(String name);

  /// Snackbar when the added name is already on the list, unchecked
  ///
  /// In en, this message translates to:
  /// **'{name} is already on the list'**
  String listDetailItemAlreadyOnList(String name);

  /// Toast after adding a scanned list when every line the scan read was already open on the list, so nothing was added
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{That item is already on the list} other{All {count} items are already on the list}}'**
  String scanAllAlreadyOnList(int count);

  /// Composer suggestion detail: the row is on the list but checked off
  ///
  /// In en, this message translates to:
  /// **'Checked off'**
  String get composerSuggestionCheckedOff;

  /// Composer suggestion detail: the row is already on the list
  ///
  /// In en, this message translates to:
  /// **'On the list'**
  String get composerSuggestionOnList;

  /// Feature board screen title
  ///
  /// In en, this message translates to:
  /// **'Feature board'**
  String get featureBoardTitle;

  /// Account feature-board banner title
  ///
  /// In en, this message translates to:
  /// **'What should we build next?'**
  String get featureBoardBannerTitle;

  /// Account feature-board banner body
  ///
  /// In en, this message translates to:
  /// **'See what we\'re working on, suggest an idea, and upvote the features that matter to you.'**
  String get featureBoardBannerBody;

  /// Button opening the feature board
  ///
  /// In en, this message translates to:
  /// **'Open feature board'**
  String get featureBoardBannerAction;

  /// Action to create a feature-board request
  ///
  /// In en, this message translates to:
  /// **'Add a request'**
  String get featureBoardAdd;

  /// Feature-board introduction title
  ///
  /// In en, this message translates to:
  /// **'Built with your input'**
  String get featureBoardIntroTitle;

  /// Feature-board introduction body
  ///
  /// In en, this message translates to:
  /// **'Vote for ideas you want most, report what\'s broken, and follow along as we work on it.'**
  String get featureBoardIntroBody;

  /// Feature-board loading error
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the feature board'**
  String get featureBoardLoadFailed;

  /// Feature-board retry guidance
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again.'**
  String get featureBoardTryAgain;

  /// Feature-board empty-state title
  ///
  /// In en, this message translates to:
  /// **'No ideas here yet'**
  String get featureBoardNoFeaturesTitle;

  /// Feature-board empty-state body
  ///
  /// In en, this message translates to:
  /// **'Be the first to suggest something that would make mitlist better.'**
  String get featureBoardNoFeaturesBody;

  /// New feature sheet title
  ///
  /// In en, this message translates to:
  /// **'New request'**
  String get featureBoardNewTitle;

  /// New feature sheet introduction
  ///
  /// In en, this message translates to:
  /// **'Describe one improvement other households could vote for too.'**
  String get featureBoardNewIntro;

  /// New feature title field label
  ///
  /// In en, this message translates to:
  /// **'Feature title'**
  String get featureBoardTitleLabel;

  /// New feature title field hint
  ///
  /// In en, this message translates to:
  /// **'Shared grocery list templates'**
  String get featureBoardTitleHint;

  /// New feature description field label
  ///
  /// In en, this message translates to:
  /// **'Why would this help? (optional)'**
  String get featureBoardDescriptionLabel;

  /// New feature description field hint
  ///
  /// In en, this message translates to:
  /// **'Tell us how you would use it…'**
  String get featureBoardDescriptionHint;

  /// New feature validation error
  ///
  /// In en, this message translates to:
  /// **'Add a short title for your idea.'**
  String get featureBoardEmpty;

  /// New feature submit button
  ///
  /// In en, this message translates to:
  /// **'Add to board'**
  String get featureBoardSubmit;

  /// New feature submit button loading state
  ///
  /// In en, this message translates to:
  /// **'Adding…'**
  String get featureBoardSubmitting;

  /// New feature success toast
  ///
  /// In en, this message translates to:
  /// **'Your idea is on the board.'**
  String get featureBoardCreated;

  /// Feature-board write error
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update the feature board. Please try again.'**
  String get featureBoardFailed;

  /// Feature-board in-progress section
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get featureBoardInProgress;

  /// Feature-board shipped section
  ///
  /// In en, this message translates to:
  /// **'Shipped'**
  String get featureBoardShipped;

  /// Upvote button semantics
  ///
  /// In en, this message translates to:
  /// **'Upvote feature'**
  String get featureBoardUpvote;

  /// Vote button semantics once the user has upvoted; tapping takes the vote back
  ///
  /// In en, this message translates to:
  /// **'Remove upvote'**
  String get featureBoardRemoveUpvote;

  /// Feature vote count
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} vote} other{{count} votes}}'**
  String featureBoardVotes(num count);

  /// Board status: the team has seen the request but not started it
  ///
  /// In en, this message translates to:
  /// **'Under review'**
  String get featureBoardUnderReview;

  /// Board filter chip: every kind of request
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get featureBoardFilterAll;

  /// Board filter chip: feature requests only
  ///
  /// In en, this message translates to:
  /// **'Features'**
  String get featureBoardFilterFeatures;

  /// Board filter chip: bug reports only
  ///
  /// In en, this message translates to:
  /// **'Bugs'**
  String get featureBoardFilterBugs;

  /// Board sort chip: most votes first
  ///
  /// In en, this message translates to:
  /// **'Top'**
  String get featureBoardSortTop;

  /// Board sort chip: newest first
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get featureBoardSortNew;

  /// Board empty state title when every listed request has shipped and shipped ones are hidden
  ///
  /// In en, this message translates to:
  /// **'Everything here has shipped'**
  String get featureBoardAllShippedTitle;

  /// Board empty state body when only shipped requests exist and they are hidden
  ///
  /// In en, this message translates to:
  /// **'Nothing is open right now. Show what\'s already live, or suggest something new.'**
  String get featureBoardAllShippedBody;

  /// Board button that reveals shipped requests
  ///
  /// In en, this message translates to:
  /// **'Show shipped'**
  String get featureBoardShowShipped;

  /// Label above the feature/bug selector when creating a request
  ///
  /// In en, this message translates to:
  /// **'What is it?'**
  String get featureBoardKindLabel;

  /// Selector option: the request is a feature idea
  ///
  /// In en, this message translates to:
  /// **'Feature request'**
  String get featureBoardKindFeature;

  /// Selector option: the request is a bug report
  ///
  /// In en, this message translates to:
  /// **'Bug report'**
  String get featureBoardKindBug;

  /// Small chip marking a board item as a bug report
  ///
  /// In en, this message translates to:
  /// **'Bug'**
  String get featureBoardBugChip;

  /// Intro text on the create sheet when reporting a bug
  ///
  /// In en, this message translates to:
  /// **'Tell us what broke. Others who hit the same thing can upvote it.'**
  String get featureBoardNewBugIntro;

  /// Title field label when reporting a bug
  ///
  /// In en, this message translates to:
  /// **'What went wrong?'**
  String get featureBoardBugTitleLabel;

  /// Title field example when reporting a bug
  ///
  /// In en, this message translates to:
  /// **'Totals don\'t add up after splitting an expense'**
  String get featureBoardBugTitleHint;

  /// Description field label when reporting a bug
  ///
  /// In en, this message translates to:
  /// **'Steps to reproduce (optional)'**
  String get featureBoardBugDescriptionLabel;

  /// Description field example when reporting a bug
  ///
  /// In en, this message translates to:
  /// **'What did you do, and what happened instead?'**
  String get featureBoardBugDescriptionHint;

  /// Validation message when a bug report has no title
  ///
  /// In en, this message translates to:
  /// **'Add a short summary of the bug.'**
  String get featureBoardBugEmpty;

  /// Toast after a bug report was posted
  ///
  /// In en, this message translates to:
  /// **'Thanks, your report is on the board.'**
  String get featureBoardBugCreated;

  /// Comment count on a board item
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No comments} =1{{count} comment} other{{count} comments}}'**
  String featureBoardComments(int count);

  /// Heading above the comment thread
  ///
  /// In en, this message translates to:
  /// **'Conversation'**
  String get featureBoardCommentsHeading;

  /// Badge on comments written by the team
  ///
  /// In en, this message translates to:
  /// **'mitlist team'**
  String get featureBoardTeamBadge;

  /// Author label on the reader's own comments
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get featureBoardYou;

  /// Author label when a commenter shared no name
  ///
  /// In en, this message translates to:
  /// **'A mitlist user'**
  String get featureBoardAnonymous;

  /// Placeholder of the comment composer
  ///
  /// In en, this message translates to:
  /// **'Add a comment…'**
  String get featureBoardCommentHint;

  /// Accessibility label of the comment send button
  ///
  /// In en, this message translates to:
  /// **'Post comment'**
  String get featureBoardCommentSend;

  /// Error when posting a comment fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t post your comment. Please try again.'**
  String get featureBoardCommentFailed;

  /// Empty state of the comment thread
  ///
  /// In en, this message translates to:
  /// **'No comments yet. Have a question or a use case? Start the conversation.'**
  String get featureBoardNoComments;

  /// Error when a board item fails to load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this request'**
  String get featureBoardDetailLoadFailed;

  /// Relative time: under a minute ago
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get featureBoardTimeJustNow;

  /// Relative time in minutes
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} min ago} other{{count} min ago}}'**
  String featureBoardTimeMinutesAgo(int count);

  /// Relative time in hours
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} hour ago} other{{count} hours ago}}'**
  String featureBoardTimeHoursAgo(int count);

  /// Relative time in days
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Yesterday} other{{count} days ago}}'**
  String featureBoardTimeDaysAgo(int count);

  /// Explanation under the in-progress status on a board item
  ///
  /// In en, this message translates to:
  /// **'We\'re building this right now.'**
  String get featureBoardStatusInProgressHint;

  /// Explanation under the under-review status on a board item
  ///
  /// In en, this message translates to:
  /// **'We\'ve seen this and are weighing it up. Votes and comments help.'**
  String get featureBoardStatusUnderReviewHint;

  /// Explanation under the shipped status on a board item
  ///
  /// In en, this message translates to:
  /// **'This is live. Update the app if you don\'t see it yet.'**
  String get featureBoardStatusShippedHint;

  /// Weekly summary screen title
  ///
  /// In en, this message translates to:
  /// **'Week in review'**
  String get weeklySummaryTitle;

  /// Button leaving the summary for the household hub
  ///
  /// In en, this message translates to:
  /// **'Open household'**
  String get weeklySummaryOpenHousehold;

  /// Empty state title when the week had no activity
  ///
  /// In en, this message translates to:
  /// **'A quiet week'**
  String get weeklySummaryEmptyTitle;

  /// Empty state body when the week had no activity
  ///
  /// In en, this message translates to:
  /// **'Nothing was logged in the last seven days. Add something and it will show up here next week.'**
  String get weeklySummaryEmptyBody;

  /// Weekly summary load error title
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your week'**
  String get weeklySummaryLoadFailed;

  /// Weekly summary load error body
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again.'**
  String get weeklySummaryTryAgain;

  /// Switch subtitle naming the household a recipe is shared with
  ///
  /// In en, this message translates to:
  /// **'Everyone in {name} can find and use this recipe.'**
  String recipeCreationSharedWithHousehold(String name);

  /// Switch subtitle when the user has no household to share into
  ///
  /// In en, this message translates to:
  /// **'Join a household to share recipes with the people you cook with.'**
  String get recipeCreationNoHousehold;

  /// Tooltip for the share button on a recipe
  ///
  /// In en, this message translates to:
  /// **'Share recipe'**
  String get recipeDetailShareTooltip;

  /// Text handed to the OS share sheet for a recipe
  ///
  /// In en, this message translates to:
  /// **'{title} — cook it with me on mitlist: {url}'**
  String recipeShareText(String title, String url);

  /// App bar title on the shared-recipe landing screen
  ///
  /// In en, this message translates to:
  /// **'Shared recipe'**
  String get sharedRecipeTitle;

  /// Attribution line on a shared recipe
  ///
  /// In en, this message translates to:
  /// **'by {author}'**
  String sharedRecipeBy(String author);

  /// Button copying a shared recipe into the user's own kitchen (private)
  ///
  /// In en, this message translates to:
  /// **'Add to my kitchen'**
  String get sharedRecipeSavePersonal;

  /// Button copying a shared recipe into a household's shared kitchen; name is the household name
  ///
  /// In en, this message translates to:
  /// **'Add to {name}\'s kitchen'**
  String sharedRecipeSaveHousehold(String name);

  /// Toast after saving a shared recipe
  ///
  /// In en, this message translates to:
  /// **'Recipe saved'**
  String get sharedRecipeSaved;

  /// Button shown to a signed-out visitor on a shared recipe
  ///
  /// In en, this message translates to:
  /// **'Sign in to save this recipe'**
  String get sharedRecipeSignInToSave;

  /// Empty state title when a share token is revoked or wrong
  ///
  /// In en, this message translates to:
  /// **'This link no longer works'**
  String get sharedRecipeNotFoundTitle;

  /// Empty state body for a dead share link
  ///
  /// In en, this message translates to:
  /// **'The person who shared it may have turned the link off. Ask them for a new one.'**
  String get sharedRecipeNotFoundBody;

  /// Card title prompting a web visitor to install the app
  ///
  /// In en, this message translates to:
  /// **'Cook this in mitlist'**
  String get sharedRecipeGetAppTitle;

  /// Card body prompting a web visitor to install the app
  ///
  /// In en, this message translates to:
  /// **'Get the app to save recipes, plan meals and build a shopping list with your household.'**
  String get sharedRecipeGetAppBody;

  /// Kitchen quick-action tile title
  ///
  /// In en, this message translates to:
  /// **'Cookbooks'**
  String get recipeQuickCookbooks;

  /// Kitchen quick-action tile subtitle
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Group your recipes} =1{{count} cookbook} other{{count} cookbooks}}'**
  String recipeQuickCookbooksDesc(num count);

  /// Kitchen quick-action tile title
  ///
  /// In en, this message translates to:
  /// **'Meal plan'**
  String get recipeQuickMealPlan;

  /// Kitchen quick-action tile subtitle
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Plan the week} =1{{count} meal this week} other{{count} meals this week}}'**
  String recipeQuickMealPlanDesc(num count);

  /// Chip that opens the sort picker, showing the active sort
  ///
  /// In en, this message translates to:
  /// **'Sort: {label}'**
  String recipeSortChip(String label);

  /// Clears search, scope and tag filters
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get recipeFiltersClear;

  /// Toggle on the cookbook form
  ///
  /// In en, this message translates to:
  /// **'Share with household'**
  String get cookbooksShareWithHousehold;

  /// Toggle subtitle when sharing is on
  ///
  /// In en, this message translates to:
  /// **'Everyone in {name} can see and add to this cookbook.'**
  String cookbooksShareWithHouseholdDesc(String name);

  /// Toggle subtitle when the cookbook is personal
  ///
  /// In en, this message translates to:
  /// **'Only you can see this cookbook.'**
  String get cookbooksPersonalDesc;

  /// Sheet title for renaming / resharing a cookbook
  ///
  /// In en, this message translates to:
  /// **'Edit cookbook'**
  String get cookbooksEditSheetTitle;

  /// Menu item
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get cookbooksEdit;

  /// Search field hint in the add-recipes picker
  ///
  /// In en, this message translates to:
  /// **'Search recipes'**
  String get cookbookAddRecipesSearchHint;

  /// Submit button in the add-recipes picker
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Select recipes} =1{Add {count} recipe} other{Add {count} recipes}}'**
  String cookbookAddRecipesSubmit(num count);

  /// Picker empty state after a search
  ///
  /// In en, this message translates to:
  /// **'No recipes match'**
  String get cookbookAddRecipesNoMatch;

  /// Row subtitle in the picker
  ///
  /// In en, this message translates to:
  /// **'Already in this cookbook'**
  String get cookbookAddRecipesAlreadyIn;

  /// Cookbook detail header subtitle
  ///
  /// In en, this message translates to:
  /// **'Personal cookbook'**
  String get cookbookDetailPersonal;

  /// Recipe detail action
  ///
  /// In en, this message translates to:
  /// **'Add to cookbook'**
  String get recipeDetailAddToCookbook;

  /// Empty state in the add-to-cookbook sheet
  ///
  /// In en, this message translates to:
  /// **'No cookbooks yet'**
  String get recipeAddToCookbookEmptyTitle;

  /// Empty state body in the add-to-cookbook sheet
  ///
  /// In en, this message translates to:
  /// **'Create a cookbook to start grouping recipes.'**
  String get recipeAddToCookbookEmptyDesc;

  /// Inline create field label
  ///
  /// In en, this message translates to:
  /// **'New cookbook name'**
  String get recipeAddToCookbookNewName;

  /// Toast after filing a recipe
  ///
  /// In en, this message translates to:
  /// **'Added to {name}'**
  String recipeAddedToCookbook(String name);

  /// Error toast
  ///
  /// In en, this message translates to:
  /// **'Couldn’t add to cookbook'**
  String get recipeAddToCookbookFailed;

  /// Button on the web share page that deep-links into the installed app
  ///
  /// In en, this message translates to:
  /// **'Open in mitlist'**
  String get sharedRecipeOpenInApp;

  /// Button shown in a phone browser that hands the current invite or share link to the installed app
  ///
  /// In en, this message translates to:
  /// **'Open in mitlist'**
  String get openInAppButton;

  /// Toast after sharing a recipe in a browser that has no share sheet: the link is on the clipboard
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get recipeShareCopied;

  /// Share sheet subject line
  ///
  /// In en, this message translates to:
  /// **'{title} on mitlist'**
  String recipeShareSubject(String title);

  /// Primary button on the welcome screen; opens the feature tour
  ///
  /// In en, this message translates to:
  /// **'Get started'**
  String get welcomeGetStarted;

  /// Secondary button on the welcome screen; goes to sign in
  ///
  /// In en, this message translates to:
  /// **'I have an account'**
  String get welcomeHaveAccount;

  /// Top-right button on tour pages that jumps to the last page
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get tourSkip;

  /// Bottom button on tour pages that advances one page
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get tourNext;

  /// Semantic label of the back chevron on tour pages
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get tourBack;

  /// Semantic label of the tour progress bar
  ///
  /// In en, this message translates to:
  /// **'Step {step} of {total}'**
  String tourStepOf(int step, int total);

  /// Small tag on tour cards saying the content is a sample household
  ///
  /// In en, this message translates to:
  /// **'Sample'**
  String get tourSampleTag;

  /// Under a sample list item, who put it there
  ///
  /// In en, this message translates to:
  /// **'{name} added this'**
  String tourListsAddedBy(String name);

  /// Who paid, when it was the person
  ///
  /// In en, this message translates to:
  /// **'paid by you'**
  String get tourMoneyPaidByYou;

  /// Label above the member chips of the pizza expense
  ///
  /// In en, this message translates to:
  /// **'Split between'**
  String get tourMoneySplitBetween;

  /// Turn chip when the sample chore is the person's
  ///
  /// In en, this message translates to:
  /// **'Your turn'**
  String get tourChoresYourTurn;

  /// Turn chip when the sample chore is someone else's
  ///
  /// In en, this message translates to:
  /// **'{name}\'s turn'**
  String tourChoresTurnOf(String name);

  /// The reader, as a member of the tour sample household
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get tourSampleYou;

  /// Name of the tour sample shopping list
  ///
  /// In en, this message translates to:
  /// **'Weekend groceries'**
  String get tourSampleListName;

  /// Tour sample list item
  ///
  /// In en, this message translates to:
  /// **'Oat milk'**
  String get tourSampleItemOatMilk;

  /// Tour sample list item
  ///
  /// In en, this message translates to:
  /// **'Coffee beans'**
  String get tourSampleItemCoffeeBeans;

  /// Tour sample list item
  ///
  /// In en, this message translates to:
  /// **'Dish soap'**
  String get tourSampleItemDishSoap;

  /// Tour sample chore
  ///
  /// In en, this message translates to:
  /// **'Take out bins'**
  String get tourSampleChoreBins;

  /// Tour sample chore
  ///
  /// In en, this message translates to:
  /// **'Clean bathroom'**
  String get tourSampleChoreBathroom;

  /// Sample list item on the premium preview
  ///
  /// In en, this message translates to:
  /// **'Bin bags'**
  String get premiumSampleItemBinBags;

  /// Sample list item on the premium preview
  ///
  /// In en, this message translates to:
  /// **'Washing powder'**
  String get premiumSampleItemWashingPowder;

  /// Sample chore on the premium preview
  ///
  /// In en, this message translates to:
  /// **'Do the big shop'**
  String get premiumSampleChoreShop;

  /// Sheet title for the one-time supporter purchase
  ///
  /// In en, this message translates to:
  /// **'Supporter pack'**
  String get supporterTitle;

  /// Account card title for the supporter pack
  ///
  /// In en, this message translates to:
  /// **'Support mitlist'**
  String get supporterCardTitle;

  /// Pitch for the supporter pack
  ///
  /// In en, this message translates to:
  /// **'mitlist is free and stays free. A one-time contribution helps pay for the servers, and you get a couple of small thank-yous.'**
  String get supporterCardBody;

  /// Account card body once the pack is bought
  ///
  /// In en, this message translates to:
  /// **'You\'re a supporter. Thank you for keeping mitlist running.'**
  String get supporterCardActiveBody;

  /// Button that buys the supporter pack
  ///
  /// In en, this message translates to:
  /// **'Become a supporter'**
  String get supporterBuy;

  /// Buy button with the localized one-time price
  ///
  /// In en, this message translates to:
  /// **'Become a supporter · {price}'**
  String supporterBuyWithPrice(String price);

  /// Caption under the supporter buy button
  ///
  /// In en, this message translates to:
  /// **'One-time purchase. No subscription, nothing to cancel.'**
  String get supporterOnce;

  /// Supporter perk
  ///
  /// In en, this message translates to:
  /// **'A supporter badge next to your name, visible to your household'**
  String get supporterPerkBadge;

  /// Supporter perk
  ///
  /// In en, this message translates to:
  /// **'Accent colours to make the app yours'**
  String get supporterPerkAccent;

  /// Supporter perk
  ///
  /// In en, this message translates to:
  /// **'Pays for the servers the hosted service runs on'**
  String get supporterPerkHosting;

  /// Tooltip and accessibility label of the supporter badge
  ///
  /// In en, this message translates to:
  /// **'Supporter'**
  String get supporterBadgeLabel;

  /// Toast after a successful supporter purchase
  ///
  /// In en, this message translates to:
  /// **'You\'re a supporter now. Thank you.'**
  String get supporterPurchased;

  /// Headline of the supporter sheet
  ///
  /// In en, this message translates to:
  /// **'Keep mitlist running'**
  String get supporterSheetHeadline;

  /// Preferences row and picker title for the accent colour
  ///
  /// In en, this message translates to:
  /// **'Accent colour'**
  String get accountAccent;

  /// Accent colour name (the default orange)
  ///
  /// In en, this message translates to:
  /// **'Clementine'**
  String get accentClementine;

  /// Accent colour name (teal-green)
  ///
  /// In en, this message translates to:
  /// **'Moss'**
  String get accentMoss;

  /// Accent colour name (blue)
  ///
  /// In en, this message translates to:
  /// **'Sky'**
  String get accentSky;

  /// Accent colour name (pink)
  ///
  /// In en, this message translates to:
  /// **'Berry'**
  String get accentBerry;

  /// Accent colour name (purple)
  ///
  /// In en, this message translates to:
  /// **'Violet'**
  String get accentViolet;

  /// Shown in the accent picker when the pack is not bought
  ///
  /// In en, this message translates to:
  /// **'Colours other than Clementine are part of the supporter pack.'**
  String get accentLockedHint;

  /// Button in the accent picker leading to the supporter sheet
  ///
  /// In en, this message translates to:
  /// **'Unlock with the supporter pack'**
  String get accentUnlock;

  /// Toast shown when the OS refused notification permission
  ///
  /// In en, this message translates to:
  /// **'Notifications are off for mitlist. You can turn them on in your phone\'s settings.'**
  String get pushPromptDeniedHint;

  /// Toast shown when the web browser refused notification permission
  ///
  /// In en, this message translates to:
  /// **'Notifications are blocked for mitlist. You can allow them in your browser\'s settings.'**
  String get pushPromptDeniedHintBrowser;

  /// Card body on the notification preferences screen in a browser without notifications, as a Safari tab on an iPhone is
  ///
  /// In en, this message translates to:
  /// **'This browser can\'t show notifications. On an iPhone or iPad, add mitlist to your Home Screen (Share, then Add to Home Screen) and open it from there.'**
  String get notifPrefBrowserCannot;

  /// Card title on the notification preferences screen when the device cannot show notifications
  ///
  /// In en, this message translates to:
  /// **'Notifications are off on this device'**
  String get notifPrefDeviceOffTitle;

  /// Card body on the notification preferences screen when the device cannot show notifications
  ///
  /// In en, this message translates to:
  /// **'The household settings below only take effect once this device is allowed to show notifications.'**
  String get notifPrefDeviceOffBody;

  /// Button on the device-off card that asks the OS for notification permission
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get notifPrefDeviceOffAction;

  /// Filter chip on the chores screen that clears the zone filter
  ///
  /// In en, this message translates to:
  /// **'All zones'**
  String get choreZoneAll;

  /// Outbox op label: add quantity to an existing list item
  ///
  /// In en, this message translates to:
  /// **'Add more'**
  String get outboxOpAddItemAmount;

  /// Outbox op label: remove all items from a list
  ///
  /// In en, this message translates to:
  /// **'Clear list'**
  String get outboxOpClearItems;

  /// Outbox op label: remove checked items from a list
  ///
  /// In en, this message translates to:
  /// **'Clear checked items'**
  String get outboxOpClearCheckedItems;

  /// A queued change in the sync list: a grocery word the household corrected
  ///
  /// In en, this message translates to:
  /// **'Remember a correction'**
  String get outboxOpLearn;

  /// Outbox op label: record grocery purchase history
  ///
  /// In en, this message translates to:
  /// **'Record purchase'**
  String get outboxOpRecordPurchase;

  /// Outbox op label: create chore
  ///
  /// In en, this message translates to:
  /// **'Add chore'**
  String get outboxOpCreateChore;

  /// Outbox op label: create settlement
  ///
  /// In en, this message translates to:
  /// **'Record settlement'**
  String get outboxOpCreateSettlement;

  /// Outbox op label: move a pinwall note
  ///
  /// In en, this message translates to:
  /// **'Move pinwall post'**
  String get outboxOpMovePinwallPost;

  /// Outbox op label: report the app language to the server so emails use it
  ///
  /// In en, this message translates to:
  /// **'Update email language'**
  String get outboxOpSetLanguage;

  /// Outbox op label: mark a list item as checked
  ///
  /// In en, this message translates to:
  /// **'Check off'**
  String get outboxOpCheckItem;

  /// Outbox op label: mark a list item as unchecked
  ///
  /// In en, this message translates to:
  /// **'Uncheck'**
  String get outboxOpUncheckItem;

  /// Outbox op label: create a list
  ///
  /// In en, this message translates to:
  /// **'Create list'**
  String get outboxOpCreateList;

  /// Outbox op label: rename or retype a list
  ///
  /// In en, this message translates to:
  /// **'Edit list'**
  String get outboxOpUpdateList;

  /// Outbox op label: archive a list
  ///
  /// In en, this message translates to:
  /// **'Archive list'**
  String get outboxOpArchiveList;

  /// Outbox op label: delete a list
  ///
  /// In en, this message translates to:
  /// **'Delete list'**
  String get outboxOpDeleteList;

  /// Outbox op label: set or clear a list reminder
  ///
  /// In en, this message translates to:
  /// **'Set list reminder'**
  String get outboxOpSetListReminder;

  /// Outbox op label: add a household product
  ///
  /// In en, this message translates to:
  /// **'Add product'**
  String get outboxOpAddProduct;

  /// Outbox op label: add a shopping location (store)
  ///
  /// In en, this message translates to:
  /// **'Add store'**
  String get outboxOpAddShoppingLocation;

  /// Outbox op label: edit a chore
  ///
  /// In en, this message translates to:
  /// **'Edit chore'**
  String get outboxOpUpdateChore;

  /// Outbox op label: delete a chore
  ///
  /// In en, this message translates to:
  /// **'Delete chore'**
  String get outboxOpDeleteChore;

  /// Outbox op label: add a chore subtask
  ///
  /// In en, this message translates to:
  /// **'Add subtask'**
  String get outboxOpAddSubtask;

  /// Outbox op label: update a chore subtask
  ///
  /// In en, this message translates to:
  /// **'Update subtask'**
  String get outboxOpUpdateSubtask;

  /// Outbox op label: delete a chore subtask
  ///
  /// In en, this message translates to:
  /// **'Delete subtask'**
  String get outboxOpDeleteSubtask;

  /// Outbox op label: create a recurring expense
  ///
  /// In en, this message translates to:
  /// **'Add repeating expense'**
  String get outboxOpCreateRecurringExpense;

  /// Outbox op label: edit, pause or resume a recurring expense
  ///
  /// In en, this message translates to:
  /// **'Update repeating expense'**
  String get outboxOpUpdateRecurringExpense;

  /// Outbox op label: delete a recurring expense
  ///
  /// In en, this message translates to:
  /// **'Delete repeating expense'**
  String get outboxOpDeleteRecurringExpense;

  /// Outbox op label: cancel a settlement
  ///
  /// In en, this message translates to:
  /// **'Cancel settlement'**
  String get outboxOpCancelSettlement;

  /// Outbox op label: confirm that a housemate's payment arrived
  ///
  /// In en, this message translates to:
  /// **'Confirm payment'**
  String get outboxOpConfirmSettlement;

  /// Outbox op label: say that a housemate's payment did not arrive
  ///
  /// In en, this message translates to:
  /// **'Decline payment'**
  String get outboxOpDeclineSettlement;

  /// Outbox op label: plan a meal
  ///
  /// In en, this message translates to:
  /// **'Plan meal'**
  String get outboxOpAddMeal;

  /// Outbox op label: change a planned meal
  ///
  /// In en, this message translates to:
  /// **'Update meal'**
  String get outboxOpUpdateMeal;

  /// Outbox op label: remove a planned meal
  ///
  /// In en, this message translates to:
  /// **'Remove meal'**
  String get outboxOpRemoveMeal;

  /// Outbox op label: record that a recipe was cooked
  ///
  /// In en, this message translates to:
  /// **'Mark as cooked'**
  String get outboxOpRecordCook;

  /// Outbox op label: take back that a recipe was cooked
  ///
  /// In en, this message translates to:
  /// **'Mark as not cooked'**
  String get outboxOpUndoCook;

  /// Outbox op label: create a cookbook
  ///
  /// In en, this message translates to:
  /// **'Create cookbook'**
  String get outboxOpCreateCookbook;

  /// Outbox op label: rename or share a cookbook
  ///
  /// In en, this message translates to:
  /// **'Edit cookbook'**
  String get outboxOpUpdateCookbook;

  /// Outbox op label: delete a cookbook
  ///
  /// In en, this message translates to:
  /// **'Delete cookbook'**
  String get outboxOpDeleteCookbook;

  /// Outbox op label: file a recipe into a cookbook
  ///
  /// In en, this message translates to:
  /// **'Add to cookbook'**
  String get outboxOpAddToCookbook;

  /// Outbox op label: remove a recipe from a cookbook
  ///
  /// In en, this message translates to:
  /// **'Remove from cookbook'**
  String get outboxOpRemoveFromCookbook;

  /// Outbox op label: edit household settings
  ///
  /// In en, this message translates to:
  /// **'Update household'**
  String get outboxOpUpdateHousehold;

  /// Outbox op label: edit the user's profile
  ///
  /// In en, this message translates to:
  /// **'Update profile'**
  String get outboxOpUpdateProfile;

  /// Outbox op label: mark one notification as read
  ///
  /// In en, this message translates to:
  /// **'Mark notification read'**
  String get outboxOpMarkNotificationRead;

  /// Outbox op label: mark all notifications as read
  ///
  /// In en, this message translates to:
  /// **'Mark all notifications read'**
  String get outboxOpMarkAllNotificationsRead;

  /// Outbox op label: delete a notification
  ///
  /// In en, this message translates to:
  /// **'Delete notification'**
  String get outboxOpDeleteNotification;

  /// Outbox op label: change a notification preference
  ///
  /// In en, this message translates to:
  /// **'Update notification setting'**
  String get outboxOpUpdateNotificationPreference;

  /// Sync status sheet: heading above the list of queued changes
  ///
  /// In en, this message translates to:
  /// **'Waiting to sync'**
  String get offlineBannerQueueHeading;

  /// Sync status sheet: shown when no changes are queued
  ///
  /// In en, this message translates to:
  /// **'Nothing waiting'**
  String get offlineBannerQueueEmpty;

  /// Sync status sheet: footer when the queued list is truncated
  ///
  /// In en, this message translates to:
  /// **'and {count} more'**
  String offlineBannerQueueMore(int count);

  /// Sync status sheet: how many times a queued change has been tried
  ///
  /// In en, this message translates to:
  /// **'attempt {count}'**
  String offlineBannerQueueAttempt(int count);

  /// App icon long-press shortcut: open the default shopping list with the item composer focused.
  ///
  /// In en, this message translates to:
  /// **'Add item'**
  String get shortcutAddItem;

  /// App icon long-press shortcut: open the scanner.
  ///
  /// In en, this message translates to:
  /// **'Scan'**
  String get shortcutScan;

  /// App icon long-press shortcut: open the new expense sheet.
  ///
  /// In en, this message translates to:
  /// **'Log expense'**
  String get shortcutLogExpense;

  /// App icon long-press shortcut: open the chores tab.
  ///
  /// In en, this message translates to:
  /// **'Chores today'**
  String get shortcutChoresToday;

  /// Home at-a-glance chores row: the caller has no chore due today or overdue
  ///
  /// In en, this message translates to:
  /// **'Nothing on you'**
  String get hubStatsNothingOnYou;

  /// Home at-a-glance balance row: the caller's net position is negative. amount is formatted in the household currency
  ///
  /// In en, this message translates to:
  /// **'You owe {amount}'**
  String hubBalanceYouOwe(String amount);

  /// Home at-a-glance balance row: the household has expenses and the caller's net position is zero
  ///
  /// In en, this message translates to:
  /// **'Settled up'**
  String get hubBalanceSettledUp;

  /// Home at-a-glance balance row: the household has not recorded any expense
  ///
  /// In en, this message translates to:
  /// **'No expenses yet'**
  String get hubBalanceNoExpenses;

  /// Pinwall board index card: caption under the amount the caller owes
  ///
  /// In en, this message translates to:
  /// **'You owe'**
  String get hubBalanceYouOweLabel;

  /// Pinwall board index card: caption under the amount owed to the caller
  ///
  /// In en, this message translates to:
  /// **'Owed to you'**
  String get hubBalanceOwedToYouLabel;

  /// Home at-a-glance lists row: unchecked items across the household's lists
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} item left} other{{count} items left}}'**
  String hubStatsItemsLeft(num count);

  /// Pinwall board index card: caption under the unchecked item count
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{item left} other{items left}}'**
  String hubStatsItemsLeftLabel(num count);

  /// Home at-a-glance lists row: the household's lists have no items at all
  ///
  /// In en, this message translates to:
  /// **'Lists are empty'**
  String get hubStatsListsEmpty;

  /// Record-settlement dialog: payer and payee are the same person
  ///
  /// In en, this message translates to:
  /// **'{name} already settled'**
  String settlementAlreadySettled(String name);

  /// Record-settlement dialog: confirm button while the settlement is being recorded
  ///
  /// In en, this message translates to:
  /// **'Confirming…'**
  String get settlementConfirming;

  /// List item row: someone has said they will get this item (shown after a dot separator)
  ///
  /// In en, this message translates to:
  /// **'claimed'**
  String get listItemClaimed;

  /// Quick add on Home: open the camera scanner
  ///
  /// In en, this message translates to:
  /// **'Scan a receipt or list'**
  String get hubQuickAddScan;

  /// Shopping trip with no lists: button that opens the create-list sheet
  ///
  /// In en, this message translates to:
  /// **'Create a shopping list'**
  String get shoppingTripCreateList;

  /// Meal plan recipe picker with no recipes: primary button, write a recipe by hand
  ///
  /// In en, this message translates to:
  /// **'Add a recipe'**
  String get mealPlanAddRecipe;

  /// Meal plan recipe picker with no recipes: secondary button, import a recipe from a web link
  ///
  /// In en, this message translates to:
  /// **'Import from a link'**
  String get mealPlanImportRecipe;

  /// Calendar empty state: hint that long-pressing a day in the month view adds an item on that day
  ///
  /// In en, this message translates to:
  /// **'In Month view, long-press a day to add something on it.'**
  String get calendarLongPressHint;

  /// Empty state: caption above tappable suggestion chips (common chores, common lists)
  ///
  /// In en, this message translates to:
  /// **'Or start with one of these'**
  String get emptyStateSuggestionsTitle;

  /// Under the chore name: what the app filled in from the name (e.g. "Every month · Kitchen"); the person can change it below
  ///
  /// In en, this message translates to:
  /// **'From the name: {what}'**
  String choreGuessedFromName(String what);

  /// Chore sheet: label of the row choosing how big a job the chore is
  ///
  /// In en, this message translates to:
  /// **'Effort'**
  String get choreEffortLabel;

  /// Chore effort chip: a quick job (1 point)
  ///
  /// In en, this message translates to:
  /// **'Quick'**
  String get choreEffortQuick;

  /// Chore effort chip: a proper job (2 points)
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get choreEffortMedium;

  /// Chore effort chip: a big job (3 points)
  ///
  /// In en, this message translates to:
  /// **'Big'**
  String get choreEffortBig;

  /// The rest of a list of people too long to name, e.g. 'Aylin 14 · Theo 9 · Sam 7 · 12 more'
  ///
  /// In en, this message translates to:
  /// **'{count} more'**
  String choreMorePeople(int count);

  /// Chores options menu: say you will be away from home
  ///
  /// In en, this message translates to:
  /// **'I’m away…'**
  String get choreAwayMenu;

  /// Date range picker title when setting time away
  ///
  /// In en, this message translates to:
  /// **'When are you away?'**
  String get choreAwayPickerTitle;

  /// Toast after setting time away
  ///
  /// In en, this message translates to:
  /// **'Your turns while you’re away go to housemates'**
  String get choreAwaySaved;

  /// Toast when setting time away without a connection
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet to set time away'**
  String get choreAwayOffline;

  /// Chores tab: you are away now, until a date
  ///
  /// In en, this message translates to:
  /// **'You’re away until {date}'**
  String choreAwayYouUntil(String date);

  /// Chores tab: you will be away, from one date to another
  ///
  /// In en, this message translates to:
  /// **'You’re away {start} – {end}'**
  String choreAwayYouFrom(String start, String end);

  /// Chores tab: end your time away now
  ///
  /// In en, this message translates to:
  /// **'I’m back'**
  String get choreAwayBack;

  /// Chores tab: one housemate is away until a date
  ///
  /// In en, this message translates to:
  /// **'{name} is away until {date}'**
  String choreAwayOne(String name, String date);

  /// Chores tab: housemates away right now, e.g. "Away: Aylin, Theo"
  ///
  /// In en, this message translates to:
  /// **'Away: {names}'**
  String choreAwayMany(String names);

  /// Lists empty state suggestion chip; opens the new-list sheet with this name (shopping list)
  ///
  /// In en, this message translates to:
  /// **'Groceries'**
  String get listSuggestionGroceries;

  /// Lists empty state suggestion chip; opens the new-list sheet with this name (shopping list)
  ///
  /// In en, this message translates to:
  /// **'Household supplies'**
  String get listSuggestionSupplies;

  /// Lists empty state suggestion chip; opens the new-list sheet with this name (to-do list)
  ///
  /// In en, this message translates to:
  /// **'To do'**
  String get listSuggestionTodo;

  /// Home: title of the card at the top listing what needs the signed-in member (their chores, what they owe, today's reminders, open lists, tonight's meal)
  ///
  /// In en, this message translates to:
  /// **'Needs you'**
  String get needsYouTitle;

  /// Needs you card: small feature label above a chore row
  ///
  /// In en, this message translates to:
  /// **'Chore'**
  String get needsYouKindChore;

  /// Needs you card: small feature label above a payment row
  ///
  /// In en, this message translates to:
  /// **'Money'**
  String get needsYouKindMoney;

  /// Needs you card: small feature label above a shopping/to-do list row
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get needsYouKindList;

  /// Needs you card: small feature label above a pinwall reminder row
  ///
  /// In en, this message translates to:
  /// **'Reminder'**
  String get needsYouKindReminder;

  /// Needs you card: a chore of the caller's that is due today
  ///
  /// In en, this message translates to:
  /// **'Due today'**
  String get needsYouDueToday;

  /// Needs you card: when a pinwall reminder goes off later today. time is a localised clock time
  ///
  /// In en, this message translates to:
  /// **'Today at {time}'**
  String needsYouReminderAt(String time);

  /// Needs you card: button on a 'you owe' row that records paying the person back
  ///
  /// In en, this message translates to:
  /// **'Settle'**
  String get needsYouSettle;

  /// Needs you card: button that opens the list, the meal plan or the pinwall note the row is about
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get needsYouOpen;

  /// Needs you card: the household is in use but nothing is on the caller right now
  ///
  /// In en, this message translates to:
  /// **'All caught up'**
  String get needsYouAllCaughtUp;

  /// Needs you card: line under 'All caught up'
  ///
  /// In en, this message translates to:
  /// **'Nothing is on you right now.'**
  String get needsYouAllCaughtUpDesc;

  /// Needs you card: the household data could not be read
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load what needs you.'**
  String get needsYouLoadError;

  /// First run, naming the household: the currency guessed from the device, e.g. 'Currency: EUR'
  ///
  /// In en, this message translates to:
  /// **'Currency: {code}'**
  String authOnboardingCurrency(String code);

  /// Onboarding: the household name suggested from the person's first name
  ///
  /// In en, this message translates to:
  /// **'{name}\'s home'**
  String authOnboardingNameSuggestion(String name);

  /// First run, naming the household: button that reveals the currency picker
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get authOnboardingCurrencyChange;

  /// First run, invite step: skip inviting for now (Home's checklist asks again)
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get authOnboardingInviteLater;

  /// Tooltip on the eye button of a password field
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get authShowPassword;

  /// Tooltip on the eye button of a password field while the password is shown
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get authHidePassword;

  /// Needs you card for someone who just joined a household and has nothing assigned
  ///
  /// In en, this message translates to:
  /// **'Nothing on you yet'**
  String get needsYouNothingYet;

  /// Needs you card: line under 'Nothing on you yet', above the household's open things
  ///
  /// In en, this message translates to:
  /// **'Here\'s what the house is working on.'**
  String get needsYouNothingYetDesc;

  /// Invite landing after joining: button that opens the household. name is the household
  ///
  /// In en, this message translates to:
  /// **'Open {name}'**
  String joinLandingOpen(String name);

  /// Welcome screen opened from an invite link: who sent it (first name)
  ///
  /// In en, this message translates to:
  /// **'{name} invited you'**
  String welcomeInviteFrom(String name);

  /// Welcome screen from an invite link: the household and how many live in it
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{to {household} · {count} person} other{to {household} · {count} people}}'**
  String welcomeInviteTo(String household, num count);

  /// Welcome screen from an invite link when the sender is unknown
  ///
  /// In en, this message translates to:
  /// **'Join {household} to share lists, chores and money.'**
  String welcomeInviteJoin(String household);

  /// Welcome screen from an invite link whose code has expired
  ///
  /// In en, this message translates to:
  /// **'This invite has expired'**
  String get welcomeInviteExpiredTitle;

  /// Welcome screen from an expired invite link
  ///
  /// In en, this message translates to:
  /// **'Ask whoever sent it for a new link.'**
  String get welcomeInviteExpiredBody;

  /// On an expired invite whose sender is known
  ///
  /// In en, this message translates to:
  /// **'Ask {name} for a new link.'**
  String welcomeInviteExpiredAsk(String name);

  /// What a chat shows for an invite link: its title. Sent by the server (GET /invites/{code}/card).
  ///
  /// In en, this message translates to:
  /// **'{name} invited you to {household}'**
  String inviteLinkTitle(String name, String household);

  /// The same, when nobody can be named.
  ///
  /// In en, this message translates to:
  /// **'You’re invited to {household}'**
  String inviteLinkTitlePlain(String household);

  /// Invite page: label of the one field an invitee fills in to join as a guest
  ///
  /// In en, this message translates to:
  /// **'Your name'**
  String get inviteJoinNameLabel;

  /// Invite page: hint inside the name field
  ///
  /// In en, this message translates to:
  /// **'What the house calls you'**
  String get inviteJoinNameHint;

  /// Invite page: the solid button that makes a guest with the typed name and joins the household. household is its name
  ///
  /// In en, this message translates to:
  /// **'Join {household}'**
  String inviteJoinHousehold(String household);

  /// Invite page: line under the Join button, saying no account is needed now
  ///
  /// In en, this message translates to:
  /// **'No email or password needed. You can add them later.'**
  String get inviteJoinGuestNote;

  /// Activity feed on Home: a member joined the household, under their name (or "You"); when is a relative day such as 'today'
  ///
  /// In en, this message translates to:
  /// **'Joined the household · {when}'**
  String activityMemberJoined(String when);

  /// Home feed: a former member joined the household again.
  ///
  /// In en, this message translates to:
  /// **'Back in the household · {when}'**
  String activityMemberRejoined(String when);

  /// Home feed: a member left the household or was removed.
  ///
  /// In en, this message translates to:
  /// **'Left the household · {when}'**
  String activityMemberLeft(String when);

  /// You screen row and sheet title: which parts of the app (tabs) this person sees
  ///
  /// In en, this message translates to:
  /// **'What you use'**
  String get appAreasTitle;

  /// Sheet explaining that hidden tabs keep their data and come back when something involves you
  ///
  /// In en, this message translates to:
  /// **'Hiding a part keeps everything in it. If someone adds an expense with you or it\'s your turn for a chore, that part shows up for you anyway.'**
  String get appAreasBody;

  /// You screen row value when every part of the app is shown
  ///
  /// In en, this message translates to:
  /// **'Everything'**
  String get appAreasAll;

  /// Title of the Widgets page (You > Home screen widgets)
  ///
  /// In en, this message translates to:
  /// **'Home screen widgets'**
  String get widgetsPageTitle;

  /// You screen: subtitle of the row that opens the Widgets page
  ///
  /// In en, this message translates to:
  /// **'The list and chores at a glance'**
  String get widgetsPageAccountRowValue;

  /// Widgets page: intro under the title
  ///
  /// In en, this message translates to:
  /// **'See the shopping list and today\'s chores without opening the app, and tick things off right from your home screen.'**
  String get widgetsPageIntro;

  /// Widgets page: heading of the numbered how-to steps
  ///
  /// In en, this message translates to:
  /// **'How to add a widget'**
  String get widgetsPageStepsTitle;

  /// iOS how-to step 1
  ///
  /// In en, this message translates to:
  /// **'Touch and hold an empty spot on your Home Screen, then tap Edit and Add Widget.'**
  String get widgetsPageIosStep1;

  /// iOS how-to step 2
  ///
  /// In en, this message translates to:
  /// **'Search for “mitlist”.'**
  String get widgetsPageIosStep2;

  /// iOS how-to step 3
  ///
  /// In en, this message translates to:
  /// **'Pick a widget, swipe to the size you want and tap Add Widget.'**
  String get widgetsPageIosStep3;

  /// iOS how-to step 4
  ///
  /// In en, this message translates to:
  /// **'To choose the household or list, touch and hold the widget and tap Edit Widget.'**
  String get widgetsPageIosStep4;

  /// Android how-to step 1
  ///
  /// In en, this message translates to:
  /// **'Touch and hold an empty spot on your home screen.'**
  String get widgetsPageAndroidStep1;

  /// Android how-to step 2
  ///
  /// In en, this message translates to:
  /// **'Tap Widgets and find mitlist.'**
  String get widgetsPageAndroidStep2;

  /// Android how-to step 3
  ///
  /// In en, this message translates to:
  /// **'Touch and hold a widget and drag it where you want it.'**
  String get widgetsPageAndroidStep3;

  /// Android button under a widget preview: asks the launcher to pin it
  ///
  /// In en, this message translates to:
  /// **'Add to home screen'**
  String get widgetsPageAdd;

  /// Badge on a widget that is already on the home screen
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get widgetsPageAdded;

  /// Toast when the launcher could not pin a widget in one tap
  ///
  /// In en, this message translates to:
  /// **'Your home screen couldn\'t add it directly. Follow the steps below.'**
  String get widgetsPagePinFailed;

  /// Name of the shopping list widget
  ///
  /// In en, this message translates to:
  /// **'Shopping list'**
  String get widgetsPageShoppingListName;

  /// What the shopping list widget does
  ///
  /// In en, this message translates to:
  /// **'Tick items off in the shop and add new ones with +.'**
  String get widgetsPageShoppingListDesc;

  /// Name of the chores widget
  ///
  /// In en, this message translates to:
  /// **'Chores today'**
  String get widgetsPageChoresName;

  /// What the chores widget does
  ///
  /// In en, this message translates to:
  /// **'What\'s due today and whose turn it is. Mark a chore done in one tap.'**
  String get widgetsPageChoresDesc;

  /// Name of the quick add widget (Android)
  ///
  /// In en, this message translates to:
  /// **'Quick add'**
  String get widgetsPageQuickAddName;

  /// What the quick add widget does
  ///
  /// In en, this message translates to:
  /// **'One tap to put something on the list.'**
  String get widgetsPageQuickAddDesc;

  /// Name of the household today widget
  ///
  /// In en, this message translates to:
  /// **'Household today'**
  String get widgetsPageHouseholdName;

  /// What the household today widget does
  ///
  /// In en, this message translates to:
  /// **'Today\'s chores, the shopping list and tonight\'s meal in one place.'**
  String get widgetsPageHouseholdDesc;

  /// Screen reader label of a widget preview
  ///
  /// In en, this message translates to:
  /// **'Preview of the {name} widget'**
  String widgetsPagePreviewLabel(String name);

  /// Sample household name in widget previews when the real one is unknown
  ///
  /// In en, this message translates to:
  /// **'Our home'**
  String get widgetsPageSampleHousehold;

  /// Sample list name in widget previews
  ///
  /// In en, this message translates to:
  /// **'Groceries'**
  String get widgetsPageSampleListName;

  /// Sample list item in widget previews
  ///
  /// In en, this message translates to:
  /// **'Oat milk'**
  String get widgetsPageSampleItem1;

  /// Sample list item in widget previews
  ///
  /// In en, this message translates to:
  /// **'Bananas'**
  String get widgetsPageSampleItem2;

  /// Sample list item in widget previews
  ///
  /// In en, this message translates to:
  /// **'Coffee beans'**
  String get widgetsPageSampleItem3;

  /// Sample list item in widget previews
  ///
  /// In en, this message translates to:
  /// **'Rice'**
  String get widgetsPageSampleItem4;

  /// Sample chore in widget previews
  ///
  /// In en, this message translates to:
  /// **'Take out the bins'**
  String get widgetsPageSampleChore1;

  /// Sample chore in widget previews
  ///
  /// In en, this message translates to:
  /// **'Water the plants'**
  String get widgetsPageSampleChore2;

  /// Sample tonight's meal line in the household widget preview
  ///
  /// In en, this message translates to:
  /// **'Tonight: pasta bake'**
  String get widgetsPageSampleMeal;

  /// Placeholder text in the quick add widget preview
  ///
  /// In en, this message translates to:
  /// **'Add to the list'**
  String get widgetsPageSampleAddHint;

  /// Caption above the list name in the iOS quick add widget preview ("Add to" / "Groceries")
  ///
  /// In en, this message translates to:
  /// **'Add to'**
  String get widgetsPageSampleAddTo;

  /// Widget preview: how many list items are still open
  ///
  /// In en, this message translates to:
  /// **'{count} left'**
  String widgetsPageSampleLeft(int count);

  /// Widget preview: how many chores are due
  ///
  /// In en, this message translates to:
  /// **'{count} due'**
  String widgetsPageSampleDue(int count);

  /// Home promo sheet headline for home screen widgets (household benefit, not the feature)
  ///
  /// In en, this message translates to:
  /// **'Your shopping list, on your home screen'**
  String get widgetPromoHeadline;

  /// Home promo sheet body for home screen widgets
  ///
  /// In en, this message translates to:
  /// **'Tick things off in the shop without opening the app. Everyone at home sees it straight away.'**
  String get widgetPromoBody;

  /// Home promo sheet primary button on Android: pins the shopping list widget
  ///
  /// In en, this message translates to:
  /// **'Add to home screen'**
  String get widgetPromoAdd;

  /// Home promo sheet primary button on iOS: opens the Widgets page
  ///
  /// In en, this message translates to:
  /// **'Show me how'**
  String get widgetPromoShowMe;

  /// Home promo sheet: dismiss button
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get widgetPromoNotNow;

  /// List screen app bar: undo the last change of this visit
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get listUndoUndoTooltip;

  /// Toast when an undo was skipped because a household member changed or removed the item meanwhile
  ///
  /// In en, this message translates to:
  /// **'Someone else changed this, so it wasn\'t undone'**
  String get listUndoChangedElsewhere;

  /// Toast when a redo was skipped because a household member changed or removed the item meanwhile
  ///
  /// In en, this message translates to:
  /// **'Someone else changed this, so it wasn\'t redone'**
  String get listUndoRedoChangedElsewhere;

  /// Toast after an undo put several removed list items back
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Restored {count} item} other{Restored {count} items}}'**
  String listUndoRestoredItems(num count);

  /// Toast when an undo could not be saved
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t undo that. Try again.'**
  String get listUndoCouldNotUndo;

  /// Toast when a redo could not be saved
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t redo that. Try again.'**
  String get listUndoCouldNotRedo;

  /// Sync status: a queued op putting a deleted list item back
  ///
  /// In en, this message translates to:
  /// **'Restore item'**
  String get listUndoOutboxRestoreItem;

  /// A housemate's shared calendar event whose title is not shared
  ///
  /// In en, this message translates to:
  /// **'Busy'**
  String get calendarExternalBusy;

  /// Shared calendar event lasting the whole day
  ///
  /// In en, this message translates to:
  /// **'All day'**
  String get calendarExternalAllDay;

  /// Time range of a shared calendar event
  ///
  /// In en, this message translates to:
  /// **'{start} – {end}'**
  String calendarExternalTimeRange(String start, String end);

  /// First day of an event that continues past midnight
  ///
  /// In en, this message translates to:
  /// **'from {time}'**
  String calendarExternalFrom(String time);

  /// Last day of an event that began on an earlier day
  ///
  /// In en, this message translates to:
  /// **'until {time}'**
  String calendarExternalUntil(String time);

  /// Marker for an event marked free (transparent) in its calendar
  ///
  /// In en, this message translates to:
  /// **'free'**
  String get calendarExternalFree;

  /// The viewer, in place of their own name
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get calendarExternalYou;

  /// A member whose name is not known yet
  ///
  /// In en, this message translates to:
  /// **'A housemate'**
  String get calendarExternalSomeone;

  /// Screen reader label of a shared event
  ///
  /// In en, this message translates to:
  /// **'{person}: {what}, {when}'**
  String calendarExternalSemantics(String person, String what, String when);

  /// Screen reader label of a shared event marked free
  ///
  /// In en, this message translates to:
  /// **'{person}: {what}, {when}, marked free'**
  String calendarExternalSemanticsFree(String person, String what, String when);

  /// Heading of the who's-around summary for a day
  ///
  /// In en, this message translates to:
  /// **'Who\'s around · {day}'**
  String calendarWhosAroundTitle(String day);

  /// Member has an all-day event
  ///
  /// In en, this message translates to:
  /// **'Away all day'**
  String get calendarWhosAroundAway;

  /// Member is busy at these times
  ///
  /// In en, this message translates to:
  /// **'Busy {times}'**
  String calendarWhosAroundBusy(String times);

  /// Screen reader hint on a day header
  ///
  /// In en, this message translates to:
  /// **'Show who\'s around this day'**
  String get calendarWhosAroundSelectDay;

  /// Button to the shared calendars page
  ///
  /// In en, this message translates to:
  /// **'Share my calendar'**
  String get calendarShareHintAction;

  /// Shared calendars page title
  ///
  /// In en, this message translates to:
  /// **'Shared calendars'**
  String get sharedCalendarsTitle;

  /// Subtitle of the You screen row
  ///
  /// In en, this message translates to:
  /// **'Show the household when you\'re busy'**
  String get sharedCalendarsAccountRowValue;

  /// Intro on the shared calendars page
  ///
  /// In en, this message translates to:
  /// **'Connect your calendars so your household can see when you\'re busy or away. Nothing is shared until you choose it for a household below.'**
  String get sharedCalendarsIntro;

  /// Shown when the person has no household
  ///
  /// In en, this message translates to:
  /// **'Join or create a household to share a calendar with it.'**
  String get sharedCalendarsNoHouseholds;

  /// Empty state
  ///
  /// In en, this message translates to:
  /// **'No calendars connected yet.'**
  String get sharedCalendarsEmpty;

  /// Connection kind: this phone's calendars
  ///
  /// In en, this message translates to:
  /// **'On this phone'**
  String get sharedCalendarsKindThisPhone;

  /// Connection kind: another phone's calendars
  ///
  /// In en, this message translates to:
  /// **'On another phone'**
  String get sharedCalendarsKindOtherPhone;

  /// Connection kind: iCal link
  ///
  /// In en, this message translates to:
  /// **'Calendar link'**
  String get sharedCalendarsKindLink;

  /// Sync in progress
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get sharedCalendarsSyncing;

  /// Never synced
  ///
  /// In en, this message translates to:
  /// **'Not synced yet'**
  String get sharedCalendarsNeverSynced;

  /// Last sync time
  ///
  /// In en, this message translates to:
  /// **'Synced {time}'**
  String sharedCalendarsSyncedAt(String time);

  /// Tooltip of the sync button
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get sharedCalendarsSyncNow;

  /// Sync refused because the last one was under a minute ago
  ///
  /// In en, this message translates to:
  /// **'Already up to date. Try again in a minute.'**
  String get sharedCalendarsSyncTooSoon;

  /// Device upload failed
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update this phone\'s calendars. We\'ll try again later.'**
  String get sharedCalendarsSyncFailed;

  /// Note on another phone's connection
  ///
  /// In en, this message translates to:
  /// **'Read on another phone. Your choices here apply right away; its events update when that phone opens mitlist.'**
  String get sharedCalendarsOtherPhoneNote;

  /// Connection without calendars
  ///
  /// In en, this message translates to:
  /// **'No calendars found yet.'**
  String get sharedCalendarsNoCalendars;

  /// Fallback name for an unnamed calendar
  ///
  /// In en, this message translates to:
  /// **'Calendar'**
  String get sharedCalendarsUnnamed;

  /// Share choice: time blocks only
  ///
  /// In en, this message translates to:
  /// **'Busy only'**
  String get sharedCalendarsShareBusy;

  /// Share choice: titles too
  ///
  /// In en, this message translates to:
  /// **'With titles'**
  String get sharedCalendarsShareDetails;

  /// Share choice: nothing
  ///
  /// In en, this message translates to:
  /// **'Not shared'**
  String get sharedCalendarsShareNone;

  /// Plain explanation of busy-only sharing
  ///
  /// In en, this message translates to:
  /// **'{household} sees when you\'re busy, never what it is.'**
  String sharedCalendarsExplainBusy(String household);

  /// Plain explanation of sharing with titles
  ///
  /// In en, this message translates to:
  /// **'{household} sees your events\' titles and times. Events marked private still show as busy.'**
  String sharedCalendarsExplainDetails(String household);

  /// Plain explanation of not sharing
  ///
  /// In en, this message translates to:
  /// **'{household} sees nothing from this calendar.'**
  String sharedCalendarsExplainNone(String household);

  /// Add section heading
  ///
  /// In en, this message translates to:
  /// **'Add a calendar'**
  String get sharedCalendarsAdd;

  /// Add the phone's calendars
  ///
  /// In en, this message translates to:
  /// **'Calendars on this phone'**
  String get sharedCalendarsAddPhone;

  /// Description of the phone option
  ///
  /// In en, this message translates to:
  /// **'Every account on this phone: Google, iCloud, Outlook and more. Read on the phone; only what you share leaves it.'**
  String get sharedCalendarsAddPhoneDesc;

  /// Description of the link option
  ///
  /// In en, this message translates to:
  /// **'Paste a private iCal link from Google, iCloud or Outlook. Works on every device.'**
  String get sharedCalendarsAddLinkDesc;

  /// After adding a link: it is not shared yet
  ///
  /// In en, this message translates to:
  /// **'Calendar added. Choose below what each household sees.'**
  String get sharedCalendarsAddedNotShared;

  /// Default name of the phone connection
  ///
  /// In en, this message translates to:
  /// **'This phone'**
  String get sharedCalendarsPhoneDefaultName;

  /// Dialog title when permission is missing
  ///
  /// In en, this message translates to:
  /// **'Calendar access is off'**
  String get sharedCalendarsPermissionDeniedTitle;

  /// Dialog body when permission was denied
  ///
  /// In en, this message translates to:
  /// **'To share calendars from this phone, allow mitlist to read your calendars in Settings. Or add a calendar link instead.'**
  String get sharedCalendarsPermissionDeniedBody;

  /// Dialog body when access is restricted
  ///
  /// In en, this message translates to:
  /// **'Calendar access is blocked on this phone (for example by Screen Time or device management). You can add a calendar link instead.'**
  String get sharedCalendarsPermissionRestricted;

  /// Open system settings
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get sharedCalendarsOpenSettings;

  /// Rename dialog title
  ///
  /// In en, this message translates to:
  /// **'Rename calendar'**
  String get sharedCalendarsRenameTitle;

  /// Remove dialog title
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String sharedCalendarsRemoveTitle(String name);

  /// Remove dialog body
  ///
  /// In en, this message translates to:
  /// **'Its events disappear from every household calendar. Your calendar itself is not changed.'**
  String get sharedCalendarsRemoveBody;

  /// Upcoming section title
  ///
  /// In en, this message translates to:
  /// **'Upcoming events'**
  String get sharedCalendarsUpcomingTitle;

  /// Upcoming section intro
  ///
  /// In en, this message translates to:
  /// **'What housemates see of your next two weeks. Tap an event to hide it or show more or less of it. A repeating event counts as one.'**
  String get sharedCalendarsUpcomingIntro;

  /// Upcoming events failed to load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load upcoming events.'**
  String get sharedCalendarsUpcomingFailed;

  /// No upcoming events
  ///
  /// In en, this message translates to:
  /// **'No upcoming events in your shared calendars.'**
  String get sharedCalendarsUpcomingEmpty;

  /// Which households see an event with its title
  ///
  /// In en, this message translates to:
  /// **'{households}: title and time'**
  String sharedCalendarsSeesDetails(String households);

  /// Which households see an event as busy
  ///
  /// In en, this message translates to:
  /// **'{households}: busy only'**
  String sharedCalendarsSeesBusy(String households);

  /// Nobody sees this event
  ///
  /// In en, this message translates to:
  /// **'Housemates don\'t see this'**
  String get sharedCalendarsSeesNothing;

  /// Event follows its calendar's sharing
  ///
  /// In en, this message translates to:
  /// **'Calendar\'s setting'**
  String get sharedCalendarsOverrideCalendar;

  /// Event hidden from everyone
  ///
  /// In en, this message translates to:
  /// **'Hidden'**
  String get sharedCalendarsOverrideHidden;

  /// Event shown as busy
  ///
  /// In en, this message translates to:
  /// **'Busy'**
  String get sharedCalendarsOverrideBusy;

  /// Event shown with its title
  ///
  /// In en, this message translates to:
  /// **'With title'**
  String get sharedCalendarsOverrideDetails;

  /// Override option description
  ///
  /// In en, this message translates to:
  /// **'Shown as this calendar is shared with each household.'**
  String get sharedCalendarsOverrideCalendarDesc;

  /// Override option description
  ///
  /// In en, this message translates to:
  /// **'No household sees it at all.'**
  String get sharedCalendarsOverrideHiddenDesc;

  /// Override option description
  ///
  /// In en, this message translates to:
  /// **'Households that see this calendar see a busy block, no title.'**
  String get sharedCalendarsOverrideBusyDesc;

  /// Override option description
  ///
  /// In en, this message translates to:
  /// **'Households that see this calendar see the title, even if it\'s private in your calendar.'**
  String get sharedCalendarsOverrideDetailsDesc;

  /// Event without a title
  ///
  /// In en, this message translates to:
  /// **'(No title)'**
  String get sharedCalendarsEventNoTitle;

  /// Screen reader: the event's current choice
  ///
  /// In en, this message translates to:
  /// **'Setting: {choice}'**
  String sharedCalendarsEventChoice(String choice);

  /// last_error fetch_failed
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this calendar on the last try. We\'ll keep trying.'**
  String get calendarConnectionErrorFetchFailed;

  /// last_error not_calendar
  ///
  /// In en, this message translates to:
  /// **'This link no longer returns a calendar. Remove it and add the current link.'**
  String get calendarConnectionErrorNotCalendar;

  /// last_error too_large
  ///
  /// In en, this message translates to:
  /// **'This calendar is too big to sync. Try a link to a smaller calendar.'**
  String get calendarConnectionErrorTooLarge;

  /// last_error unauthorized
  ///
  /// In en, this message translates to:
  /// **'This link no longer works. It may have been reset or removed; add the new link.'**
  String get calendarConnectionErrorUnauthorized;

  /// Unknown last_error
  ///
  /// In en, this message translates to:
  /// **'This calendar couldn\'t sync.'**
  String get calendarConnectionErrorOther;

  /// Add link sheet title
  ///
  /// In en, this message translates to:
  /// **'Add a calendar link'**
  String get calendarLinkSheetTitle;

  /// Button: add a calendar link
  ///
  /// In en, this message translates to:
  /// **'Calendar link'**
  String get calendarLinkAddAction;

  /// Name field hint
  ///
  /// In en, this message translates to:
  /// **'Optional, e.g. Work'**
  String get calendarLinkNameHint;

  /// URL field label
  ///
  /// In en, this message translates to:
  /// **'Private iCal link'**
  String get calendarLinkUrlLabel;

  /// URL field hint
  ///
  /// In en, this message translates to:
  /// **'https:// or webcal://'**
  String get calendarLinkUrlHint;

  /// Privacy note under the URL field
  ///
  /// In en, this message translates to:
  /// **'Treat this link like a password: anyone with it can read the calendar. mitlist keeps it encrypted and never shows it again.'**
  String get calendarLinkPrivacyNote;

  /// Invalid URL
  ///
  /// In en, this message translates to:
  /// **'Enter a link that starts with https:// or webcal://.'**
  String get calendarLinkErrorUrl;

  /// Server said not_calendar
  ///
  /// In en, this message translates to:
  /// **'That link isn\'t a calendar. Copy the iCal (.ics) address, not the link to the calendar\'s web page.'**
  String get calendarLinkErrorNotCalendar;

  /// Server could not fetch the link
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t load that calendar. Check the link and that the calendar is still shared or published.'**
  String get calendarLinkErrorFetch;

  /// Steps heading
  ///
  /// In en, this message translates to:
  /// **'Where to find the link'**
  String get calendarLinkStepsTitle;

  /// Provider name
  ///
  /// In en, this message translates to:
  /// **'Google Calendar'**
  String get calendarLinkStepsGoogleTitle;

  /// Google steps
  ///
  /// In en, this message translates to:
  /// **'On a computer, open Settings, pick your calendar under \"Settings for my calendars\", then copy \"Secret address in iCal format\" under Integrate calendar.'**
  String get calendarLinkStepsGoogle;

  /// Provider name
  ///
  /// In en, this message translates to:
  /// **'Apple iCloud Calendar'**
  String get calendarLinkStepsAppleTitle;

  /// Apple steps
  ///
  /// In en, this message translates to:
  /// **'In the Calendar app, tap Calendars, then the info button next to the calendar. Turn on Public Calendar and copy the link. Anyone with the link can see it; on this phone, \"Calendars on this phone\" is more private.'**
  String get calendarLinkStepsApple;

  /// Provider name
  ///
  /// In en, this message translates to:
  /// **'Outlook'**
  String get calendarLinkStepsOutlookTitle;

  /// Outlook steps
  ///
  /// In en, this message translates to:
  /// **'In Outlook on the web, open Settings > Calendar > Shared calendars, publish the calendar (\"Can view all details\" or \"Can view when I\'m busy\") and copy the ICS link.'**
  String get calendarLinkStepsOutlook;

  /// Shown at the 10-connection limit
  ///
  /// In en, this message translates to:
  /// **'You\'ve connected 10 calendars, the most there can be. Remove one to add another.'**
  String get sharedCalendarsLimitReached;

  /// Who's around: nothing busy that day
  ///
  /// In en, this message translates to:
  /// **'Free all day'**
  String get calendarWhosAroundFreeAllDay;

  /// Who's around: free after their last busy stretch
  ///
  /// In en, this message translates to:
  /// **'Free from {time}'**
  String calendarWhosAroundFreeFrom(String time);

  /// Who's around, today: busy right now until
  ///
  /// In en, this message translates to:
  /// **'Busy until {time}'**
  String calendarWhosAroundBusyUntil(String time);

  /// Who's around: busy from this time until midnight
  ///
  /// In en, this message translates to:
  /// **'Busy from {time}'**
  String calendarWhosAroundBusyFrom(String time);

  /// Who's around: member who shares no calendar
  ///
  /// In en, this message translates to:
  /// **'Doesn\'t share a calendar'**
  String get calendarWhosAroundNotSharing;

  /// Household summary: everyone free 18-23h
  ///
  /// In en, this message translates to:
  /// **'Everyone\'s free all evening'**
  String get calendarWhosAroundEveningAll;

  /// Household summary when some members share nothing
  ///
  /// In en, this message translates to:
  /// **'Everyone who shares is free all evening'**
  String get calendarWhosAroundSharersEveningAll;

  /// Household summary: everyone free from a time
  ///
  /// In en, this message translates to:
  /// **'Everyone\'s free from {time}'**
  String calendarWhosAroundEveningFrom(String time);

  /// Household summary (sharers only): free from
  ///
  /// In en, this message translates to:
  /// **'Everyone who shares is free from {time}'**
  String calendarWhosAroundSharersEveningFrom(String time);

  /// Household summary: everyone free during a stretch
  ///
  /// In en, this message translates to:
  /// **'Everyone\'s free {start} – {end}'**
  String calendarWhosAroundEveningBetween(String start, String end);

  /// Household summary (sharers only): free during a stretch
  ///
  /// In en, this message translates to:
  /// **'Everyone who shares is free {start} – {end}'**
  String calendarWhosAroundSharersEveningBetween(String start, String end);

  /// Household summary: no common free evening
  ///
  /// In en, this message translates to:
  /// **'Not everyone\'s free in the evening'**
  String get calendarWhosAroundEveningNone;

  /// Household summary (sharers only): no common free evening
  ///
  /// In en, this message translates to:
  /// **'Not everyone who shares is free in the evening'**
  String get calendarWhosAroundSharersEveningNone;

  /// Hint under the who's around card
  ///
  /// In en, this message translates to:
  /// **'Tap a day to check another one.'**
  String get calendarWhosAroundTapHint;

  /// Tour step 1, pointing at Home's calendar button
  ///
  /// In en, this message translates to:
  /// **'New: see when everyone\'s around. Open the calendar.'**
  String get calendarTourHome;

  /// Tour step on the calendar, pointing at the shared calendars button
  ///
  /// In en, this message translates to:
  /// **'Share your calendar here, so the household knows when you\'re busy.'**
  String get calendarTourShare;

  /// Tour step pointing at the add-a-calendar buttons
  ///
  /// In en, this message translates to:
  /// **'Add your phone\'s calendars or a calendar link. Nothing is shared until you choose.'**
  String get calendarTourAdd;

  /// Tour step pointing at the per-household choice
  ///
  /// In en, this message translates to:
  /// **'Choose what each household sees: busy only, or with titles.'**
  String get calendarTourChoices;

  /// Tour step pointing at Upcoming events
  ///
  /// In en, this message translates to:
  /// **'Hide anything private, one event at a time.'**
  String get calendarTourUpcoming;

  /// Coach mark: next tip
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get coachMarkNext;

  /// Coach mark: end the tour
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get coachMarkSkip;

  /// Coach mark: last tip
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get coachMarkDone;

  /// Replays the shared calendars tour
  ///
  /// In en, this message translates to:
  /// **'Show me how'**
  String get sharedCalendarsShowMeHow;

  /// iOS: no private flag on phone calendars
  ///
  /// In en, this message translates to:
  /// **'iPhone can\'t tell which events are private, so events can show with titles. Hide any event below.'**
  String get sharedCalendarsIosPrivateNote;

  /// Tooltip: one tap hides an event
  ///
  /// In en, this message translates to:
  /// **'Hide from housemates'**
  String get sharedCalendarsHideEvent;

  /// Tooltip: undo hiding an event
  ///
  /// In en, this message translates to:
  /// **'Show again'**
  String get sharedCalendarsShowAgain;

  /// Upcoming: event is private at source
  ///
  /// In en, this message translates to:
  /// **'Private in your calendar'**
  String get sharedCalendarsEventPrivateNote;

  /// Upcoming: event is marked free
  ///
  /// In en, this message translates to:
  /// **'Marked free in your calendar'**
  String get sharedCalendarsEventFreeNote;

  /// Calendar shared with nobody
  ///
  /// In en, this message translates to:
  /// **'No household sees this calendar.'**
  String get sharedCalendarsNotSharedAnywhere;

  /// Last sync under a minute ago
  ///
  /// In en, this message translates to:
  /// **'Synced just now'**
  String get sharedCalendarsSyncedJustNow;

  /// Last sync yesterday
  ///
  /// In en, this message translates to:
  /// **'Synced yesterday'**
  String get sharedCalendarsSyncedYesterday;

  /// Screen reader name of a coach mark
  ///
  /// In en, this message translates to:
  /// **'Tip {step} of {total}'**
  String coachMarkStepLabel(int step, int total);

  /// Last sync minutes ago
  ///
  /// In en, this message translates to:
  /// **'Synced {minutes} min ago'**
  String sharedCalendarsSyncedMinutes(int minutes);

  /// Last sync hours ago
  ///
  /// In en, this message translates to:
  /// **'Synced {hours} h ago'**
  String sharedCalendarsSyncedHours(int hours);

  /// With titles, for iPhone calendars (no private flag)
  ///
  /// In en, this message translates to:
  /// **'{household} sees your events\' titles and times.'**
  String sharedCalendarsExplainDetailsNoPrivate(String household);

  /// Tooltip: expand who's around
  ///
  /// In en, this message translates to:
  /// **'Show everyone\'s times'**
  String get calendarWhosAroundExpand;

  /// Tooltip: collapse who's around
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get calendarWhosAroundCollapse;

  /// Calendar summary row
  ///
  /// In en, this message translates to:
  /// **'{household}: busy only'**
  String sharedCalendarsSummaryBusy(String household);

  /// Calendar summary row
  ///
  /// In en, this message translates to:
  /// **'{household}: with titles'**
  String sharedCalendarsSummaryDetails(String household);

  /// Calendar summary row
  ///
  /// In en, this message translates to:
  /// **'{household}: not shared'**
  String sharedCalendarsSummaryNone(String household);

  /// Calendar shared with no household
  ///
  /// In en, this message translates to:
  /// **'Not shared'**
  String get sharedCalendarsSummaryNotShared;

  /// Expand a calendar's choices
  ///
  /// In en, this message translates to:
  /// **'Show sharing choices'**
  String get sharedCalendarsShowChoices;

  /// Collapse a calendar's choices
  ///
  /// In en, this message translates to:
  /// **'Hide sharing choices'**
  String get sharedCalendarsHideChoices;

  /// Accessibility label of a pinwall note photo still uploading from this device
  ///
  /// In en, this message translates to:
  /// **'Uploading photo…'**
  String get pinwallPhotoUploading;

  /// Accessibility label of a pinwall note photo whose upload failed; tapping it retries
  ///
  /// In en, this message translates to:
  /// **'Photo didn\'t upload. Tap to retry.'**
  String get pinwallPhotoUploadFailed;

  /// On an expense row while its scanned receipt uploads in the background
  ///
  /// In en, this message translates to:
  /// **'Uploading receipt…'**
  String get expenseReceiptUploading;

  /// On an expense row when its scanned receipt failed to upload, next to Retry
  ///
  /// In en, this message translates to:
  /// **'Receipt didn\'t upload'**
  String get expenseReceiptUploadFailed;

  /// Home Needs you row: a housemate says they paid the caller; the caller confirms it
  ///
  /// In en, this message translates to:
  /// **'{name} paid you {amount}'**
  String needsYouPaidYou(String name, String amount);

  /// Detail line under needsYouPaidYou
  ///
  /// In en, this message translates to:
  /// **'Confirm once it has arrived'**
  String get needsYouPaidYouDetail;

  /// Toast after confirming a settlement from Home
  ///
  /// In en, this message translates to:
  /// **'Confirmed: {name} paid you {amount}'**
  String needsYouPaidYouConfirmed(String name, String amount);

  /// Toast after finishing a shopping trip whose items had no prices
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Trip done, {count} item} other{Trip done, {count} items}}'**
  String shoppingTripItemsDone(int count);

  /// Scan review button that adds the reviewed items to the list it was opened from
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Add {count} item} other{Add {count} items}}'**
  String scanReviewAddItems(int count);

  /// Scan review button when no list was chosen yet; asks which list next
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Add {count} item to a list} other{Add {count} items to a list}}'**
  String scanReviewAddItemsToList(int count);

  /// Delete account refused because local changes are still waiting to sync
  ///
  /// In en, this message translates to:
  /// **'Some changes haven’t synced yet. Go online, let them sync, then delete your account.'**
  String get accountDeleteNeedsSync;

  /// Log out refused because local changes are still waiting to sync
  ///
  /// In en, this message translates to:
  /// **'Some changes haven’t synced yet. Go online, let them sync, then log out.'**
  String get accountLogoutNeedsSync;

  /// Title of the dialog shown on Log out or Delete account when changes the server refused for good are still on the device
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 change couldn’t be saved} other{{count} changes couldn’t be saved}}'**
  String accountFailedChangesTitle(int count);

  /// Body of the failed-changes dialog on Log out
  ///
  /// In en, this message translates to:
  /// **'Logging out now loses what couldn’t be saved. Review it to try again or discard it.'**
  String get accountLogoutFailedChangesBody;

  /// Body of the failed-changes dialog on Delete account
  ///
  /// In en, this message translates to:
  /// **'Deleting your account now loses what couldn’t be saved. Review it to try again or discard it.'**
  String get accountDeleteFailedChangesBody;

  /// Opens the failed changes from the Log out or Delete account dialog
  ///
  /// In en, this message translates to:
  /// **'Review changes'**
  String get accountReviewFailedChanges;

  /// Logs out although some changes could not be saved
  ///
  /// In en, this message translates to:
  /// **'Log out anyway'**
  String get accountLogOutAnyway;

  /// Asked when a guest taps Log out: a guest account cannot be signed back into
  ///
  /// In en, this message translates to:
  /// **'Log out of a guest account?'**
  String get accountGuestLogoutTitle;

  /// Body of the dialog a guest sees on Log out; offers Create account and Log out anyway
  ///
  /// In en, this message translates to:
  /// **'You can\'t sign back into a guest account. Create an account first to keep your households and everything in them.'**
  String get accountGuestLogoutBody;

  /// Deletes the account although some changes could not be saved
  ///
  /// In en, this message translates to:
  /// **'Delete anyway'**
  String get accountDeleteAnyway;

  /// Error toast when a note dragged on the board could not be saved in its new place
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t move the note.'**
  String get pinwallCouldNotMoveNote;

  /// Button in the note editor that deletes the note (asks first)
  ///
  /// In en, this message translates to:
  /// **'Delete note'**
  String get pinwallDeleteNote;

  /// Tooltip of the composer's photo button once photos are picked
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} photo added} other{{count} photos added}}'**
  String pinwallPhotosAdded(num count);

  /// A time label mid-sentence, as in 'Jonas · today'
  ///
  /// In en, this message translates to:
  /// **'today'**
  String get relativeToday;

  /// No description provided for @relativeYesterday.
  ///
  /// In en, this message translates to:
  /// **'yesterday'**
  String get relativeYesterday;

  /// No description provided for @relativeDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'{count} days ago'**
  String relativeDaysAgo(int count);

  /// Heading over the push and email switches
  ///
  /// In en, this message translates to:
  /// **'How to reach you'**
  String get notifPrefSectionHow;

  /// Heading over the per-event switches
  ///
  /// In en, this message translates to:
  /// **'What to tell you about'**
  String get notifPrefSectionWhat;

  /// Heading of the sign-in page; the button below says Sign in
  ///
  /// In en, this message translates to:
  /// **'Welcome back'**
  String get authLoginHeading;

  /// Heading of the sign-up page; the button below says Create account
  ///
  /// In en, this message translates to:
  /// **'Create your account'**
  String get authSignupHeading;

  /// Meal plan row menu: swap the planned recipe
  ///
  /// In en, this message translates to:
  /// **'Change recipe'**
  String get mealPlanChangeRecipe;

  /// Scan review button when the scan goes to a known list
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Add {count} item to {list}} other{Add {count} items to {list}}}'**
  String scanReviewAddItemsTo(int count, String list);

  /// Polish round 2 (expenseRowYouPaid)
  ///
  /// In en, this message translates to:
  /// **'You paid'**
  String get expenseRowYouPaid;

  /// Money row: the reader's share of an expense someone else paid (same math as the balance)
  ///
  /// In en, this message translates to:
  /// **'You owe {amount}'**
  String expenseRowYouOwe(String amount);

  /// Money row: what the reader paid for others on this expense
  ///
  /// In en, this message translates to:
  /// **'You lent {amount}'**
  String expenseRowYouLent(String amount);

  /// Polish round 2 (expenseSettlementPaidYou)
  ///
  /// In en, this message translates to:
  /// **'{name} paid you'**
  String expenseSettlementPaidYou(String name);

  /// Polish round 2 (expenseSettlementYouPaid)
  ///
  /// In en, this message translates to:
  /// **'You paid {name}'**
  String expenseSettlementYouPaid(String name);

  /// Polish round 2 (expenseSuggestYouPay)
  ///
  /// In en, this message translates to:
  /// **'You pay {name}'**
  String expenseSuggestYouPay(String name);

  /// Polish round 2 (expenseSuggestPaysYou)
  ///
  /// In en, this message translates to:
  /// **'{name} pays you'**
  String expenseSuggestPaysYou(String name);

  /// Polish round 2 (expenseSuggestPays)
  ///
  /// In en, this message translates to:
  /// **'{payer} pays {payee}'**
  String expenseSuggestPays(String payer, String payee);

  /// Screen reader label for the ingredient list on a recipe
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} ingredient} other{{count} ingredients}}'**
  String recipeDetailIngredientCount(int count);

  /// Polish round 2 (expenseRecordShort)
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get expenseRecordShort;

  /// Polish round 2 (recurringPaused)
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get recurringPaused;

  /// Polish round 2 (loadErrorExpenses)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load expenses'**
  String get loadErrorExpenses;

  /// Polish round 2 (loadErrorRecurring)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load repeating expenses'**
  String get loadErrorRecurring;

  /// Polish round 2 (loadErrorChores)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load chores'**
  String get loadErrorChores;

  /// Polish round 2 (loadErrorCalendar)
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the calendar'**
  String get loadErrorCalendar;

  /// Sign-in refused: the server answers a wrong address and a wrong password alike
  ///
  /// In en, this message translates to:
  /// **'Wrong email or password.'**
  String get authLoginWrongCredentials;

  /// Sign-in, sign-up or a code refused for too many tries in a short time
  ///
  /// In en, this message translates to:
  /// **'Too many tries. Wait a few minutes, then try again.'**
  String get authTooManyAttempts;

  /// Google or Apple sign-in cancelled by the person at the provider
  ///
  /// In en, this message translates to:
  /// **'Sign-in was cancelled.'**
  String get oauthCancelled;

  /// Google or Apple sign-in failed for any other reason
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t sign in with {provider}. Try again, or sign in another way.'**
  String oauthFailed(String provider);

  /// Google or Apple sign-in refused: an account with that email exists but never confirmed its address
  ///
  /// In en, this message translates to:
  /// **'An account with this email already exists, but its address was never confirmed. Sign in with its email and password instead.'**
  String get oauthEmailUnconfirmed;

  /// Google or Apple sign-in refused: that provider account already signs in to another mitlist account
  ///
  /// In en, this message translates to:
  /// **'That {provider} account already belongs to another mitlist account. Try a different {provider} account.'**
  String oauthAccountTaken(String provider);

  /// Shared calendars page on a server from before shared calendars
  ///
  /// In en, this message translates to:
  /// **'This server doesn\'t offer shared calendars yet.'**
  String get sharedCalendarsUnsupported;

  /// Toast after ticking an item into a folded Checked off section, with Undo
  ///
  /// In en, this message translates to:
  /// **'{name} checked off'**
  String listItemCheckedToast(String name);

  /// Toast after removing a list item (swipe or the edit controls), with Undo
  ///
  /// In en, this message translates to:
  /// **'{name} removed'**
  String listItemRemovedToast(String name);

  /// Folded row at the end of a shopping list; opening it shows what the household will probably need soon
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} thing running low} other{{count} things running low}}'**
  String runningLowCount(int count);

  /// How many items of the list are checked off, beside the list name in the title
  ///
  /// In en, this message translates to:
  /// **'{done} of {total}'**
  String listDetailProgressShort(int done, int total);

  /// Heading over the expenses a note can be linked to
  ///
  /// In en, this message translates to:
  /// **'Expenses'**
  String get pinwallLinkExpenses;

  /// Body of the confirm before a pinwall note is deleted
  ///
  /// In en, this message translates to:
  /// **'Everyone in the household stops seeing it.'**
  String get pinwallDeleteNoteBody;

  /// Toast after swiping a notification away; it carries Undo
  ///
  /// In en, this message translates to:
  /// **'Notification removed'**
  String get notificationsRemoved;

  /// Chores: opens the page of common chores by room (empty state button and menu item)
  ///
  /// In en, this message translates to:
  /// **'Pick from common chores'**
  String get choreStarterOpen;

  /// Title of the page of common chores by room
  ///
  /// In en, this message translates to:
  /// **'Set up your home\'s chores'**
  String get choreStarterTitle;

  /// Line under the title of the common chores page
  ///
  /// In en, this message translates to:
  /// **'Tick what your home needs. Everyone takes turns, spread over the week, and you can change any of it later.'**
  String get choreStarterIntro;

  /// Button on the common chores page: creates the ticked chores
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Add 1 chore} other{Add {count} chores}}'**
  String choreStarterAdd(num count);

  /// Toast after the common chores page created chores
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Added 1 chore} other{Added {count} chores}}'**
  String choreStarterAdded(num count);

  /// Heading over chores that wait for anyone in the household
  ///
  /// In en, this message translates to:
  /// **'Whoever gets to it'**
  String get choreAnyoneTitle;

  /// Heading over who did what in the last seven days
  ///
  /// In en, this message translates to:
  /// **'Done lately'**
  String get choreDoneLatelyTitle;

  /// Heading over chores of the days ahead, anybody's
  ///
  /// In en, this message translates to:
  /// **'Coming up'**
  String get choreComingTitle;

  /// On a chore without a day, done when it is needed
  ///
  /// In en, this message translates to:
  /// **'When it’s needed'**
  String get choreWhenNeeded;

  /// Heading over chores that are not planned now
  ///
  /// In en, this message translates to:
  /// **'Put away'**
  String get chorePutAwayTitle;

  /// The Chores tab when nothing is the reader's today
  ///
  /// In en, this message translates to:
  /// **'Nothing for you today'**
  String get choreNothingToday;

  /// Under choreNothingToday: the reader's next chore and its day, in words
  ///
  /// In en, this message translates to:
  /// **'Next for you: {chore}, {day}'**
  String choreNothingTodayNext(String chore, String day);

  /// When a chore was last done and by whom
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =0{{name} did it today} =1{{name} did it yesterday} other{{name} did it {days} days ago}}'**
  String choreLastDoneBy(String name, num days);

  /// As choreLastDoneBy, in weeks (3 or more)
  ///
  /// In en, this message translates to:
  /// **'{weeks, plural, =1{{name} did it a week ago} other{{name} did it {weeks} weeks ago}}'**
  String choreLastDoneByWeeks(String name, num weeks);

  /// As choreLastDoneBy, longer than two months ago
  ///
  /// In en, this message translates to:
  /// **'{name} did it a while ago'**
  String choreLastDoneByLong(String name);

  /// As choreLastDoneBy, when it was the reader
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =0{You did it today} =1{You did it yesterday} other{You did it {days} days ago}}'**
  String choreLastDoneYou(num days);

  /// As choreLastDoneYou, in weeks (3 or more)
  ///
  /// In en, this message translates to:
  /// **'{weeks, plural, =1{You did it a week ago} other{You did it {weeks} weeks ago}}'**
  String choreLastDoneYouWeeks(num weeks);

  /// As choreLastDoneYou, longer than two months ago
  ///
  /// In en, this message translates to:
  /// **'You did it a while ago'**
  String get choreLastDoneYouLong;

  /// On a chore nobody has done so far
  ///
  /// In en, this message translates to:
  /// **'Not done yet'**
  String get choreNotDoneYet;

  /// Why a turn is the reader's: the chore has one person
  ///
  /// In en, this message translates to:
  /// **'This one is always yours.'**
  String get choreWhyAlwaysYou;

  /// Why a turn is someone's: the chore has one person
  ///
  /// In en, this message translates to:
  /// **'{name} always does this one.'**
  String choreWhyAlways(String name);

  /// Why a turn is someone's: it goes round
  ///
  /// In en, this message translates to:
  /// **'It goes round, and now it’s {name}.'**
  String choreWhyRound(String name);

  /// Why a turn is the reader's: by how much everyone had to do lately
  ///
  /// In en, this message translates to:
  /// **'It goes to whoever had the least to do lately. This time that’s you.'**
  String get choreWhyLeastYou;

  /// Why a turn is someone's: by how much everyone had to do lately
  ///
  /// In en, this message translates to:
  /// **'It goes to whoever had the least to do lately. This time that’s {name}.'**
  String choreWhyLeast(String name);

  /// Why a turn is the reader's: drawn at random
  ///
  /// In en, this message translates to:
  /// **'It’s drawn by lot, and it fell to you.'**
  String get choreWhyLotYou;

  /// Why a turn is someone's: drawn at random
  ///
  /// In en, this message translates to:
  /// **'It’s drawn by lot, and it fell to {name}.'**
  String choreWhyLot(String name);

  /// Why a turn is the reader's: it was name's and was passed on
  ///
  /// In en, this message translates to:
  /// **'It was {name}’s turn and was passed to you.'**
  String choreWhyGivenYou(String name);

  /// Why a turn is name's: it was from's and was passed on
  ///
  /// In en, this message translates to:
  /// **'It was {from}’s turn, now it’s {name}’s.'**
  String choreWhyGiven(String name, String from);

  /// Why a turn is the reader's: they took it over from name
  ///
  /// In en, this message translates to:
  /// **'You took this turn over from {name}.'**
  String choreWhyTakenYou(String name);

  /// On a chore that is nobody's in particular
  ///
  /// In en, this message translates to:
  /// **'Nobody’s in particular. Whoever has a moment.'**
  String get choreWhyNobody;

  /// On a turn that has waited so long that anyone may do it
  ///
  /// In en, this message translates to:
  /// **'It has waited a while, so it’s for whoever gets to it.'**
  String get choreWhyWaiting;

  /// Over the choices to put a turn off
  ///
  /// In en, this message translates to:
  /// **'Not today?'**
  String get choreTurnNotToday;

  /// A choice: the turn moves to tomorrow
  ///
  /// In en, this message translates to:
  /// **'Tomorrow'**
  String get choreTurnTomorrow;

  /// A choice: this occasion falls out, the turn stays with the same person
  ///
  /// In en, this message translates to:
  /// **'Not this time'**
  String get choreTurnNextTime;

  /// Screen reader words for choreTurnDidIt
  ///
  /// In en, this message translates to:
  /// **'{name} did it'**
  String choreTurnDidItBy(String name);

  /// Screen reader words for choreTurnTakes
  ///
  /// In en, this message translates to:
  /// **'{name} takes it'**
  String choreTurnTakesBy(String name);

  /// Button on a housemate's turn: the reader takes it over
  ///
  /// In en, this message translates to:
  /// **'I’ll take it'**
  String get choreTurnTake;

  /// Label of a chore's plan: how often and who
  ///
  /// In en, this message translates to:
  /// **'Plan'**
  String get choreTurnPlanLabel;

  /// Button: the chore is no longer planned but kept
  ///
  /// In en, this message translates to:
  /// **'Put it away'**
  String get chorePutAwayAction;

  /// Button: a chore that was put away is planned again
  ///
  /// In en, this message translates to:
  /// **'Take it up again'**
  String get choreTakeUpAction;

  /// On a chore that is put away
  ///
  /// In en, this message translates to:
  /// **'Put away for now. Nobody’s turn until you take it up again.'**
  String get chorePutAwayWhy;

  /// Toast: a housemate has the turn now
  ///
  /// In en, this message translates to:
  /// **'{chore}: {name} takes it'**
  String choreToastGiven(String chore, String name);

  /// Toast: the reader took a housemate's turn
  ///
  /// In en, this message translates to:
  /// **'{chore}: you take it'**
  String choreToastTaken(String chore);

  /// Toast: the turn is due on another day, in words
  ///
  /// In en, this message translates to:
  /// **'{chore}: {day}'**
  String choreToastMoved(String chore, String day);

  /// Toast: the chore is no longer planned
  ///
  /// In en, this message translates to:
  /// **'{chore} is put away'**
  String choreToastPutAway(String chore);

  /// Toast: the chore is planned again
  ///
  /// In en, this message translates to:
  /// **'{chore} is back in the plan'**
  String choreToastTakenUp(String chore);

  /// Toast: a housemate did it, said by the reader
  ///
  /// In en, this message translates to:
  /// **'{chore}: done by {name}'**
  String choreToastDoneBy(String chore, String name);

  /// Over a chore's supplies: a tap puts one on the shopping list
  ///
  /// In en, this message translates to:
  /// **'Something run out? Tap it and it’s on the list.'**
  String get choreSuppliesRunOut;

  /// Toast: one of a chore's supplies was put on a list
  ///
  /// In en, this message translates to:
  /// **'{supply} is on {list}'**
  String choreSupplyAdded(String supply, String list);

  /// Line on the Chores tab when several chores have waited
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 chore has waited a while.} other{{count} chores have waited a while.}}'**
  String chorePiledUp(num count);

  /// Button: spreads what waited over the next days
  ///
  /// In en, this message translates to:
  /// **'Start again from today'**
  String get choreStartAgain;

  /// Toast after choreStartAgain
  ///
  /// In en, this message translates to:
  /// **'Spread over the next few days'**
  String get choreStartedAgain;

  /// One quiet offer: the chore is done in another rhythm than planned
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{{chore}: done about every day lately.} other{{chore}: done about every {days} days lately.}}'**
  String choreOfferRhythm(String chore, num days);

  /// One quiet offer: the chore is always done on another weekday than planned
  ///
  /// In en, this message translates to:
  /// **'{times, plural, =1{{chore}: done on a {day} last time.} other{{chore}: done on a {day} the last {times} times.}}'**
  String choreOfferWeekday(String chore, String day, num times);

  /// Yes to choreOfferWeekday
  ///
  /// In en, this message translates to:
  /// **'Move it to {day}'**
  String choreOfferWeekdayYes(String day);

  /// One quiet offer: the reader does the chore every time
  ///
  /// In en, this message translates to:
  /// **'{times, plural, =1{{chore}: you did it last time.} other{{chore}: you did it the last {times} times.}}'**
  String choreOfferMine(String chore, num times);

  /// Yes to choreOfferMine
  ///
  /// In en, this message translates to:
  /// **'Always me'**
  String get choreOfferMineYes;

  /// One quiet offer: nobody has done the chore for weeks
  ///
  /// In en, this message translates to:
  /// **'{weeks, plural, =1{{chore}: nobody has needed it for a week.} other{{chore}: nobody has needed it for {weeks} weeks.}}'**
  String choreOfferPutAway(String chore, num weeks);

  /// Waves an offer about a chore's plan away for good
  ///
  /// In en, this message translates to:
  /// **'Keep it as it is'**
  String get choreOfferNo;

  /// Toast: the chore's plan was changed as offered
  ///
  /// In en, this message translates to:
  /// **'{chore}: plan changed'**
  String choreOfferTaken(String chore);

  /// Title of the sheet with who did what, week by week
  ///
  /// In en, this message translates to:
  /// **'The last four weeks'**
  String get choreWeeksTitle;

  /// Column of the week that is not over
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get choreWeeksThis;

  /// The four weeks when nothing was done yet
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet. What gets done shows up with who did it.'**
  String get choreWeeksEmpty;

  /// Over the choices of how often a chore comes round
  ///
  /// In en, this message translates to:
  /// **'How often'**
  String get choreHowOften;

  /// A choice: another rhythm than the ones offered
  ///
  /// In en, this message translates to:
  /// **'Another rhythm'**
  String get choreOtherRhythm;

  /// Over the weekdays a weekly chore is due on
  ///
  /// In en, this message translates to:
  /// **'Day'**
  String get choreWhichDay;

  /// Over the weekdays when the bins are collected
  ///
  /// In en, this message translates to:
  /// **'Put out on'**
  String get choreCollectionDay;

  /// In a line of what somebody did: a chore done more than once
  ///
  /// In en, this message translates to:
  /// **'{chore} ×{times}'**
  String choreDidTimes(String chore, num times);

  /// Why a turn is whose: the reader passed it on to this housemate.
  ///
  /// In en, this message translates to:
  /// **'It was your turn, now it’s {name}’s.'**
  String choreWhyGivenAway(String name);

  /// Over the chores, at the left end of the days that are drawn: how far back they reach. Very short.
  ///
  /// In en, this message translates to:
  /// **'{weeks, plural, =1{a week ago} other{{weeks} weeks ago}}'**
  String choreAxisWeeks(int weeks);

  /// Over the chores, above the line that stands for today.
  ///
  /// In en, this message translates to:
  /// **'today'**
  String get choreAxisToday;

  /// Button under the first few coming chores: shows every one of them.
  ///
  /// In en, this message translates to:
  /// **'Show all {count}'**
  String choreShowAll(int count);

  /// Sheet of a turn that is not due yet: over the buttons that move it to another day.
  ///
  /// In en, this message translates to:
  /// **'Another day?'**
  String get choreTurnOtherDay;

  /// Heading over the chores that are not the reader’s today: a housemate’s turns and what comes up next
  ///
  /// In en, this message translates to:
  /// **'Around the house'**
  String get choreAroundTitle;

  /// Heading over one button per housemate: press a name to pass this turn on
  ///
  /// In en, this message translates to:
  /// **'Give it to'**
  String get choreGiveTo;

  /// Heading over one button per housemate: press a name when they already did it
  ///
  /// In en, this message translates to:
  /// **'Already done by'**
  String get choreDoneByOther;

  /// Screen reader name of the field for the number in "Every 3 weeks"
  ///
  /// In en, this message translates to:
  /// **'Every how many'**
  String get choreEveryHowMany;

  /// Title of the expense sheet opened on a saved expense
  ///
  /// In en, this message translates to:
  /// **'Edit expense'**
  String get expenseEditTitle;

  /// Button in the expense details that opens the edit form
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get expenseEditAction;

  /// Toast after saving changes to an expense
  ///
  /// In en, this message translates to:
  /// **'Expense updated'**
  String get expenseEditSaved;

  /// In the expense edit sheet, under the payer, where the split editor would be: the server is too old to take a changed split, currency or rate
  ///
  /// In en, this message translates to:
  /// **'The split can be changed once this server is updated.'**
  String get expenseEditSplitNeedsServerUpdate;

  /// Title of the sheet listing every expense and payment behind the reader's balance
  ///
  /// In en, this message translates to:
  /// **'How your balance adds up'**
  String get balanceExplainTitle;

  /// Line under the Money balance that opens the breakdown of the balance
  ///
  /// In en, this message translates to:
  /// **'See how it adds up'**
  String get balanceExplainLink;

  /// One line summing everything older than the listed expenses and payments
  ///
  /// In en, this message translates to:
  /// **'Earlier expenses and payments'**
  String get balanceExplainEarlier;

  /// Under an expense saved only on this phone so far: not yet in the balance
  ///
  /// In en, this message translates to:
  /// **'Not counted until it syncs'**
  String get balanceExplainWaiting;

  /// Under an expense the reader paid, with its day
  ///
  /// In en, this message translates to:
  /// **'You paid · {date}'**
  String balanceExplainYouPaidOn(String date);

  /// Under an expense a housemate paid, with its day
  ///
  /// In en, this message translates to:
  /// **'{name} paid · {date}'**
  String balanceExplainPaidOn(String name, String date);

  /// The balance breakdown when no expense or payment involves the reader
  ///
  /// In en, this message translates to:
  /// **'Nothing has moved your balance yet.'**
  String get balanceExplainEmpty;

  /// Explains why a suggested payment goes to someone the reader shared no expense with
  ///
  /// In en, this message translates to:
  /// **'Balances are pooled in the household, so the fewest payments can send your money to someone you never shared a cost with. Everyone still ends up even.'**
  String get balanceExplainPooled;

  /// Under the split line when the split was copied from the household's last expense with the same description
  ///
  /// In en, this message translates to:
  /// **'Split like last time'**
  String get expenseCreationSplitLikeLastTime;

  /// Title of the page that says who each line of a receipt is for
  ///
  /// In en, this message translates to:
  /// **'Split by item'**
  String get splitByItemTitle;

  /// Row in the expense sheet when the notes hold receipt lines; opens the split by item page
  ///
  /// In en, this message translates to:
  /// **'Split by item · {count, plural, =1{1 item} other{{count} items}}'**
  String splitByItemLine(int count);

  /// The same row once split by item; parts is like "Mo €31.80, Ana €4.20"
  ///
  /// In en, this message translates to:
  /// **'Split by item · {parts}'**
  String splitByItemLineParts(String parts);

  /// Explanation at the top of the split by item page
  ///
  /// In en, this message translates to:
  /// **'Tap names to say who each line is for. A line is shared by everyone unless you change it.'**
  String get splitByItemHint;

  /// Title of the month overview by category
  ///
  /// In en, this message translates to:
  /// **'Spending'**
  String get monthSpendingTitle;

  /// Row at the top of the Money timeline that opens the month overview
  ///
  /// In en, this message translates to:
  /// **'Spent this month · {amount}'**
  String monthSpendingLink(String amount);

  /// The same row when the month total is not known yet
  ///
  /// In en, this message translates to:
  /// **'Spending this month'**
  String get monthSpendingLinkPlain;

  /// Under a total: the same figure for the month before
  ///
  /// In en, this message translates to:
  /// **'{amount} the month before'**
  String monthSpendingLastMonth(String amount);

  /// Empty month in the overview
  ///
  /// In en, this message translates to:
  /// **'Nothing spent in {month}'**
  String monthSpendingNothing(String month);

  /// Tooltip
  ///
  /// In en, this message translates to:
  /// **'Previous month'**
  String get monthSpendingPrevious;

  /// Tooltip
  ///
  /// In en, this message translates to:
  /// **'Next month'**
  String get monthSpendingNext;

  /// Row at the top of the Money timeline that opens the repeating expenses
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Repeating · 1 bill} other{Repeating · {count} bills}}'**
  String repeatingRow(int count);

  /// A receipt line shared by everyone in the split (large households)
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get splitByItemEveryone;

  /// Who a receipt line is for when more than two people: two names and how many more
  ///
  /// In en, this message translates to:
  /// **'{names} +{more}'**
  String splitByItemSomeMore(String names, int more);

  /// Quiet line in the add expense sheet when the same bill was added a month apart
  ///
  /// In en, this message translates to:
  /// **'Added every month lately'**
  String get repeatOfferMonthly;

  /// Same line for a weekly bill
  ///
  /// In en, this message translates to:
  /// **'Added every week lately'**
  String get repeatOfferWeekly;

  /// Button: makes a repeating expense of this bill in one tap
  ///
  /// In en, this message translates to:
  /// **'Make it repeat'**
  String get repeatOfferAction;

  /// Tooltip: never offer repeating this bill again
  ///
  /// In en, this message translates to:
  /// **'Don\'t suggest for this'**
  String get repeatOfferDismiss;

  /// Toast after Make it repeat
  ///
  /// In en, this message translates to:
  /// **'Repeats every month from {date}'**
  String repeatOfferDoneMonthly(String date);

  /// Toast after Make it repeat, weekly
  ///
  /// In en, this message translates to:
  /// **'Repeats every week from {date}'**
  String repeatOfferDoneWeekly(String date);

  /// Hint on the split by item page when the split has more than six people
  ///
  /// In en, this message translates to:
  /// **'Tap a line to choose who it is for. A line is shared by everyone unless you change it.'**
  String get splitByItemHintMany;

  /// Solid button at the foot of a shopping list with open items; opens the shopping trip
  ///
  /// In en, this message translates to:
  /// **'Start shopping'**
  String get listDetailStartShopping;

  /// Quiet line on a list (and its card) while a housemate is on a shopping trip with it
  ///
  /// In en, this message translates to:
  /// **'{name} is shopping now'**
  String listShoppingNow(String name);

  /// Same line when more than one housemate is shopping the list
  ///
  /// In en, this message translates to:
  /// **'{name} and {count, plural, =1{1 other} other{{count} others}} are shopping now'**
  String listShoppingNowMore(String name, int count);

  /// Grocery catalog category "pantry", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Pantry'**
  String get groceryCategoryPantry;

  /// Grocery catalog category "meat", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Meat'**
  String get groceryCategoryMeat;

  /// Grocery catalog category "dairy", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Dairy'**
  String get groceryCategoryDairy;

  /// Grocery catalog category "beverages", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Drinks'**
  String get groceryCategoryBeverages;

  /// Grocery catalog category "international", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'International'**
  String get groceryCategoryInternational;

  /// Grocery catalog category "bakery", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Bakery'**
  String get groceryCategoryBakery;

  /// Grocery catalog category "produce", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Fruit and veg'**
  String get groceryCategoryProduce;

  /// Grocery catalog category "spreads", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Spreads'**
  String get groceryCategorySpreads;

  /// Grocery catalog category "health", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Health'**
  String get groceryCategoryHealth;

  /// Grocery catalog category "flowers", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Flowers'**
  String get groceryCategoryFlowers;

  /// Grocery catalog category "personal care", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Personal care'**
  String get groceryCategoryPersonalCare;

  /// Grocery catalog category "frozen", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Frozen'**
  String get groceryCategoryFrozen;

  /// Grocery catalog category "baby", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Baby'**
  String get groceryCategoryBaby;

  /// Grocery catalog category "household", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Household'**
  String get groceryCategoryHousehold;

  /// Grocery catalog category "fish", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Fish'**
  String get groceryCategoryFish;

  /// Grocery catalog category "snacks", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Snacks'**
  String get groceryCategorySnacks;

  /// Grocery catalog category "pet", shown beside a suggestion while adding to a list
  ///
  /// In en, this message translates to:
  /// **'Pet'**
  String get groceryCategoryPet;

  /// Button under the meal plan week: puts the week's ingredients on the shopping list
  ///
  /// In en, this message translates to:
  /// **'Shop for this week'**
  String get mealPlanShopForWeek;

  /// Name of the shopping list made from the meal plan when the household has none
  ///
  /// In en, this message translates to:
  /// **'Groceries'**
  String get mealPlanNewListName;

  /// Review sheet: how many lines go onto which list
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 item into {list}} other{{count} items into {list}}}'**
  String listPlanItemsInto(int count, String list);

  /// Review sheet: open lines that already cover a planned ingredient
  ///
  /// In en, this message translates to:
  /// **'{count} already on it'**
  String listPlanAlreadyOn(int count);

  /// Review sheet heading: ingredients left off the list unless added anyway
  ///
  /// In en, this message translates to:
  /// **'Probably have'**
  String get listPlanProbablyHave;

  /// Why an ingredient is probably at home
  ///
  /// In en, this message translates to:
  /// **'Bought today'**
  String get listPlanBoughtToday;

  /// Why an ingredient is probably at home
  ///
  /// In en, this message translates to:
  /// **'Bought yesterday'**
  String get listPlanBoughtYesterday;

  /// Why an ingredient is probably at home; weekday name
  ///
  /// In en, this message translates to:
  /// **'Bought {weekday}'**
  String listPlanBoughtOn(String weekday);

  /// Why salt, pepper or oil without an amount is left off
  ///
  /// In en, this message translates to:
  /// **'Usually in the cupboard'**
  String get listPlanStaple;

  /// Review sheet: recipes whose ingredients could not be loaded
  ///
  /// In en, this message translates to:
  /// **'Not read on this device, so left out: {recipes}'**
  String listPlanSkipped(String recipes);

  /// Solid button of the review sheet
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Nothing to add} =1{Add 1 item} other{Add {count} items}}'**
  String listPlanAddButton(int count);

  /// Toast after adding planned ingredients to a list
  ///
  /// In en, this message translates to:
  /// **'{count} added to {list}'**
  String listPlanAdded(int count, String list);

  /// Toast after adding planned ingredients to a list, some already on it
  ///
  /// In en, this message translates to:
  /// **'{count} added to {list}, {already} already there'**
  String listPlanAddedAlready(int count, String list, int already);

  /// Toast when the planned ingredients are all on the list already
  ///
  /// In en, this message translates to:
  /// **'Everything is already on {list}'**
  String listPlanAllThere(String list);

  /// Action that opens the thing a toast is about
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get commonOpen;

  /// Recipe page: opens the sheet that plans this recipe for dinner on one of the next seven days; also that sheet's title
  ///
  /// In en, this message translates to:
  /// **'Plan for dinner'**
  String get recipePlanForDinner;

  /// Plan-for-dinner sheet: what tapping a free day does, read out by screen readers
  ///
  /// In en, this message translates to:
  /// **'Plan for {day}'**
  String recipePlanOn(String day);

  /// Plan-for-dinner sheet: a day whose dinner is planned, when the planned recipe's name is not known
  ///
  /// In en, this message translates to:
  /// **'Dinner planned'**
  String get recipePlanDinnerPlanned;

  /// Toast after planning a recipe for dinner from its page; day is a short date such as "Tue, Dec 15"
  ///
  /// In en, this message translates to:
  /// **'Planned for {day}'**
  String recipePlannedFor(String day);

  /// Name of the phone's notification channel for cook mode timers that end while the app is in the background, shown in the system's notification settings
  ///
  /// In en, this message translates to:
  /// **'Cook mode timers'**
  String get cookModeTimerAlarmChannel;

  /// Cook mode: toast when one step's timer has run out; time is the timer's length such as "10 min"
  ///
  /// In en, this message translates to:
  /// **'Step {step}: {time} timer done'**
  String cookModeTimerDoneStep(int step, String time);

  /// Under the tags the app suggested for an imported recipe: the words of the recipe that suggested them
  ///
  /// In en, this message translates to:
  /// **'Suggested from {words}'**
  String recipeSuggestedTagsFrom(String words);

  /// Screen reader label of a suggested tag chip on the new recipe form; tapping it removes the tag
  ///
  /// In en, this message translates to:
  /// **'Suggested tag {tag}, from {words}'**
  String recipeSuggestedTagSemantics(String tag, String words);

  /// Screen reader hint on a suggested tag chip: tapping removes it
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get recipeSuggestedTagRemove;

  /// One line on the new recipe form when the household library already holds this recipe (same link, or same name and mostly the same ingredients)
  ///
  /// In en, this message translates to:
  /// **'“{title}” is already in your recipes.'**
  String recipeDuplicateFound(String title);

  /// Button next to the already-saved line: opens the saved recipe
  ///
  /// In en, this message translates to:
  /// **'Open it'**
  String get recipeDuplicateOpen;

  /// Home's Needs you: a chore of the reader's due tomorrow, shown in the evening.
  ///
  /// In en, this message translates to:
  /// **'Due tomorrow'**
  String get needsYouDueTomorrow;

  /// Home's Needs you: the meal row after dinner, which shows tomorrow's meal.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow'**
  String get needsYouTomorrow;

  /// Home's Needs you: label of a repeating bill due in the next days.
  ///
  /// In en, this message translates to:
  /// **'Bill'**
  String get needsYouKindBill;

  /// No description provided for @needsYouBillDueToday.
  ///
  /// In en, this message translates to:
  /// **'{amount} · due today'**
  String needsYouBillDueToday(String amount);

  /// No description provided for @needsYouBillDueTomorrow.
  ///
  /// In en, this message translates to:
  /// **'{amount} · due tomorrow'**
  String needsYouBillDueTomorrow(String amount);

  /// weekday is the day name, e.g. Friday
  ///
  /// In en, this message translates to:
  /// **'{amount} · due {weekday}'**
  String needsYouBillDueOn(String amount, String weekday);

  /// Morning push listing the reader's chores for the day.
  ///
  /// In en, this message translates to:
  /// **'Your chores today'**
  String get notificationChoresTodayTitle;

  /// The chores' names, comma separated, as the server sends them.
  ///
  /// In en, this message translates to:
  /// **'{chores}'**
  String notificationChoresTodayBody(String chores);

  /// A store aisle with vegetables (shopping trip heading)
  ///
  /// In en, this message translates to:
  /// **'Vegetables'**
  String get aisleVegetables;

  /// A store aisle with fruit (shopping trip heading)
  ///
  /// In en, this message translates to:
  /// **'Fruit'**
  String get aisleFruit;

  /// A store aisle with fresh herbs (shopping trip heading)
  ///
  /// In en, this message translates to:
  /// **'Herbs'**
  String get aisleHerbs;

  /// A store aisle with the meat and fish counters (shopping trip heading)
  ///
  /// In en, this message translates to:
  /// **'Meat and fish'**
  String get aisleMeatAndFish;

  /// Hint of the search field over a big household's list of people
  ///
  /// In en, this message translates to:
  /// **'Find a person'**
  String get memberSearchHint;

  /// Shown when a search of a big household's people matched nobody
  ///
  /// In en, this message translates to:
  /// **'No one by that name'**
  String get memberSearchNoMatch;

  /// Button under a big household's shortened list of people; count is everyone
  ///
  /// In en, this message translates to:
  /// **'Show all {count}'**
  String memberListShowAll(int count);

  /// Button that shortens a big household's list of people again
  ///
  /// In en, this message translates to:
  /// **'Show fewer'**
  String get memberListShowFewer;

  /// Folded heading of a big household's former members, with how many
  ///
  /// In en, this message translates to:
  /// **'Former members ({count})'**
  String sheetGroupSettingsFormerMembersCount(int count);

  /// Chip in a big household's expense split that includes every member
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get expenseCreationSplitEveryone;

  /// Chip in a big household's expense split that clears it, to pick a few people
  ///
  /// In en, this message translates to:
  /// **'No one'**
  String get expenseCreationSplitNoOne;

  /// Line under a big household's who's around card, in place of a row for each person who shares no calendar
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 more doesn\'t share a calendar} other{{count} more don\'t share a calendar}}'**
  String calendarWhosAroundOthersNotSharing(int count);

  /// Weekly summary in words (plans/067)
  ///
  /// In en, this message translates to:
  /// **'Your week at home'**
  String get weekStoryTitle;

  /// Weekly summary in words (plans/067)
  ///
  /// In en, this message translates to:
  /// **'Last week: {parts}.'**
  String weekStoryLastWeek(String parts);

  /// Weekly summary in words (plans/067)
  ///
  /// In en, this message translates to:
  /// **'This week: {parts}.'**
  String weekStoryThisWeek(String parts);

  /// Weekly summary in words (plans/067)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 chore done} other{{count} chores done}}'**
  String weekStoryChoresDone(int count);

  /// Weekly summary in words (plans/067)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 thing bought} other{{count} things bought}}'**
  String weekStoryItemsBought(int count);

  /// Weekly summary in words (plans/067)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 meal on the plan} other{{count} meals on the plan}}'**
  String weekStoryMealsHad(int count);

  /// Weekly summary in words (plans/067)
  ///
  /// In en, this message translates to:
  /// **'{name} due today'**
  String weekStoryBillToday(String name);

  /// Weekly summary in words (plans/067)
  ///
  /// In en, this message translates to:
  /// **'{name} due tomorrow'**
  String weekStoryBillTomorrow(String name);

  /// Weekly summary in words (plans/067)
  ///
  /// In en, this message translates to:
  /// **'{name} due {day}'**
  String weekStoryBillOn(String name, String day);

  /// Weekly summary in words (plans/067)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 chore due} other{{count} chores due}}'**
  String weekStoryChoresAhead(int count);

  /// Weekly summary in words (plans/067)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 meal planned} other{{count} meals planned}}'**
  String weekStoryMealsAhead(int count);

  /// Weekly summary in words (plans/067)
  ///
  /// In en, this message translates to:
  /// **'Last week'**
  String get weekStoryLastWeekHeader;

  /// Weekly summary in words (plans/067)
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get weekStoryThisWeekHeader;

  /// Weekly summary in words (plans/067)
  ///
  /// In en, this message translates to:
  /// **'A quiet week.'**
  String get weekStoryQuietWeek;

  /// Weekly summary in words (plans/067)
  ///
  /// In en, this message translates to:
  /// **'Nothing planned yet.'**
  String get weekStoryNothingAhead;

  /// List menu switch in a household of more than eight: whether the reader is told when someone adds to this list
  ///
  /// In en, this message translates to:
  /// **'Notify me'**
  String get listNotifyMe;

  /// Toast after turning Notify me on
  ///
  /// In en, this message translates to:
  /// **'You\'ll hear when someone adds to {listName}'**
  String listNotifyMeOn(String listName);

  /// Toast after turning Notify me off
  ///
  /// In en, this message translates to:
  /// **'No more notifications from {listName}'**
  String listNotifyMeOff(String listName);

  /// Toast when Notify me could not be changed
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t change that. Try again.'**
  String get listNotifyMeFailed;

  /// A big household's hourly list digest: several people added items
  ///
  /// In en, this message translates to:
  /// **'{actorName} and {others, plural, =1{1 other} other{{others} others}} added {count} items to {listName} in {groupName}.'**
  String notificationListUpdatedSeveralBody(String actorName, int others,
      int count, String listName, String groupName);

  /// Title of the Monday push and email, naming the household (plans/067)
  ///
  /// In en, this message translates to:
  /// **'Your week in {groupName}'**
  String weekStoryGroupTitle(String groupName);

  /// Household settings: tooltip of the button that sets a member's last day
  ///
  /// In en, this message translates to:
  /// **'When {name} leaves'**
  String memberStayTooltip(String name);

  /// Household settings: title of the dialog and date picker for a temporary member's last day
  ///
  /// In en, this message translates to:
  /// **'Staying until'**
  String get memberStayTitle;

  /// Household settings: what a last day does
  ///
  /// In en, this message translates to:
  /// **'For a guest or someone subletting. After their last day they leave the household like anyone who leaves: what they owe or are owed stays and can be settled, and their chores pass on.'**
  String get memberStayExplain;

  /// Household settings: button that opens the date picker for a last day
  ///
  /// In en, this message translates to:
  /// **'Pick a day'**
  String get memberStayPick;

  /// Household settings: button that changes a member's last day
  ///
  /// In en, this message translates to:
  /// **'Change day'**
  String get memberStayChange;

  /// Household settings: button that clears a member's last day (they stay)
  ///
  /// In en, this message translates to:
  /// **'Not leaving'**
  String get memberStayKeep;

  /// Household settings: under a member's name, their last day
  ///
  /// In en, this message translates to:
  /// **'Leaves on {date}'**
  String memberLeavesOn(String date);

  /// A housemate's last day (toast, and the quiet line on Chores)
  ///
  /// In en, this message translates to:
  /// **'{name} leaves on {date}'**
  String memberStaySet(String name, String date);

  /// The reader's own last day in the household
  ///
  /// In en, this message translates to:
  /// **'You leave on {date}'**
  String memberStaySetYou(String date);

  /// Toast: a member's last day was cleared
  ///
  /// In en, this message translates to:
  /// **'{name} is staying'**
  String memberStayCleared(String name);

  /// Toast: the reader cleared their own last day
  ///
  /// In en, this message translates to:
  /// **'You’re staying'**
  String get memberStayClearedYou;

  /// Chores tab: several housemates leave in the next two weeks; names is a comma-separated list
  ///
  /// In en, this message translates to:
  /// **'Leaving soon: {names}'**
  String memberStayMany(String names);

  /// Money, settle up: the reader leaves the household soon
  ///
  /// In en, this message translates to:
  /// **'You leave on {date}. Settle up before you go.'**
  String moneyStaySettleYou(String date);

  /// Money, settle up: a housemate leaves the household soon
  ///
  /// In en, this message translates to:
  /// **'{name} leaves on {date}. Settle up before they go.'**
  String moneyStaySettleOne(String name, String date);

  /// Notification title: the reader's stay in a household ends in a few days and they have a balance
  ///
  /// In en, this message translates to:
  /// **'Settle up before you go'**
  String get notificationStayEndingYouTitle;

  /// Notification body: the reader's stay ends soon
  ///
  /// In en, this message translates to:
  /// **'Your stay in {groupName} ends soon. Check your balance and settle up.'**
  String notificationStayEndingYouBody(String groupName);

  /// Notification title: a housemate the reader would settle with leaves soon
  ///
  /// In en, this message translates to:
  /// **'Settle up with {actorName}'**
  String notificationStayEndingHousemateTitle(String actorName);

  /// Notification body: a housemate leaves the household soon
  ///
  /// In en, this message translates to:
  /// **'{actorName} leaves {groupName} soon. Settle up before they go.'**
  String notificationStayEndingHousemateBody(
      String actorName, String groupName);

  /// Notification title: a housemate says the reader moved out of the household (D-82)
  ///
  /// In en, this message translates to:
  /// **'Moved out of {groupName}?'**
  String notificationMovedOutTitle(String groupName);

  /// Notification body: a housemate says the reader moved out; date is their last day (a short date such as 25 Dec), unless they answer that they still live here
  ///
  /// In en, this message translates to:
  /// **'{actorName} says you moved out of {groupName}. You leave on {date} unless you still live here.'**
  String notificationMovedOutBody(
      String actorName, String groupName, String date);

  /// Notification title: a housemate says a guest account in the household was theirs, on another phone ("That was me", D-83); guestName is the guest's shown name
  ///
  /// In en, this message translates to:
  /// **'Is {actorName} here twice?'**
  String notificationMemberClaimTitle(String actorName);

  /// Notification body to the other housemates: they confirm or refuse the claim in the household settings
  ///
  /// In en, this message translates to:
  /// **'{actorName} says the guest account {guestName} in {groupName} was theirs, on another phone. Say whether that\'s right in the household settings.'**
  String notificationMemberClaimBody(
      String actorName, String guestName, String groupName);

  /// Notification title to the guest account someone says was theirs
  ///
  /// In en, this message translates to:
  /// **'Is this still you?'**
  String get notificationMemberClaimYouTitle;

  /// Notification body to that guest: opening the app keeps the account theirs (it cancels the claim)
  ///
  /// In en, this message translates to:
  /// **'{actorName} says this guest account in {groupName} was theirs. If it\'s yours, open mitlist and it stays yours.'**
  String notificationMemberClaimYouBody(String actorName, String groupName);

  /// Under a repeating expense split equally between whoever lives in the household when it runs; people who move in join it, people who move out leave it
  ///
  /// In en, this message translates to:
  /// **'Split among everyone living here'**
  String get recurringSplitEveryone;

  /// Home feed: one person added several things to a list in a row, shown as one line
  ///
  /// In en, this message translates to:
  /// **'Added {count, plural, =1{1 thing} other{{count} things}} to {list} · {when}'**
  String activityAddedManyToList(int count, String list, String when);

  /// Home feed: an item ticked off a list
  ///
  /// In en, this message translates to:
  /// **'Ticked off {name} on {list} · {when}'**
  String activityTickedOff(String name, String list, String when);

  /// Home feed: one person ticked off several things in a row (a shopping trip), one line
  ///
  /// In en, this message translates to:
  /// **'Ticked off {count, plural, =1{1 thing} other{{count} things}} on {list} · {when}'**
  String activityTickedOffMany(int count, String list, String when);

  /// Home feed: an expense was deleted; amount is formatted money
  ///
  /// In en, this message translates to:
  /// **'Deleted {name} ({amount}) · {when}'**
  String activityDeletedExpense(String name, String amount, String when);

  /// Home feed: an expense without a name was deleted
  ///
  /// In en, this message translates to:
  /// **'Deleted an expense · {when}'**
  String activityDeletedExpenseGeneric(String when);

  /// Home feed: the person paid name (a housemate, or activityYouObject) back; amount is formatted money
  ///
  /// In en, this message translates to:
  /// **'Paid {name} {amount} · {when}'**
  String activityPaid(String name, String amount, String when);

  /// Home feed: the person confirmed a payment name made to them
  ///
  /// In en, this message translates to:
  /// **'Confirmed {amount} from {name} · {when}'**
  String activityConfirmedPaymentFrom(String amount, String name, String when);

  /// Home feed: the person confirmed that they paid name
  ///
  /// In en, this message translates to:
  /// **'Confirmed paying {name} {amount} · {when}'**
  String activityConfirmedPaymentTo(String name, String amount, String when);

  /// Home feed: the person declined a payment name says they made
  ///
  /// In en, this message translates to:
  /// **'Declined {amount} from {name} · {when}'**
  String activityDeclinedPaymentFrom(String amount, String name, String when);

  /// Home feed: the person declined a payment name recorded from them
  ///
  /// In en, this message translates to:
  /// **'Declined paying {name} {amount} · {when}'**
  String activityDeclinedPaymentTo(String name, String amount, String when);

  /// The reader as the object in a feed line ('Paid you €20', 'from you'); German dative, French 'toi'
  ///
  /// In en, this message translates to:
  /// **'you'**
  String get activityYouObject;

  /// Home feed: a chore turn was skipped
  ///
  /// In en, this message translates to:
  /// **'Skipped {name} · {when}'**
  String activitySkippedChore(String name, String when);

  /// Home feed: a chore turn was moved to another day; day is a short date such as 'Fri, Dec 19'
  ///
  /// In en, this message translates to:
  /// **'Moved {name} to {day} · {when}'**
  String activityMovedChore(String name, String day, String when);

  /// Home feed: a chore turn was handed to person
  ///
  /// In en, this message translates to:
  /// **'Handed {name} to {person} · {when}'**
  String activityHandedOnChore(String name, String person, String when);

  /// Home feed: a chore turn was handed to the reader
  ///
  /// In en, this message translates to:
  /// **'Handed {name} to you · {when}'**
  String activityHandedOnChoreToYou(String name, String when);

  /// Home feed: a note was pinned to the household board; text is its start
  ///
  /// In en, this message translates to:
  /// **'Pinned a note: {text} · {when}'**
  String activityPinnedNote(String text, String when);

  /// Home feed: a note without text (a photo) was pinned
  ///
  /// In en, this message translates to:
  /// **'Pinned a note · {when}'**
  String activityPinnedNoteGeneric(String when);

  /// Home: link from the activity section to the whole feed
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get hubActivitySeeAll;

  /// The whole activity feed: loading the next page failed
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load more.'**
  String get activityFeedLoadMoreError;

  /// Chores tab, first visit with no chores: one sentence above one-tap choices of the household's members; choosing one adds a weekly bins chore that rotates, starting with them
  ///
  /// In en, this message translates to:
  /// **'Turns rotate. Whose turn is it to take out the bins?'**
  String get tabIntroChoresTurns;

  /// Chores tab, first visit with no chores, alone in the household: one sentence above a button that adds a weekly bins chore
  ///
  /// In en, this message translates to:
  /// **'Chores come round on their own. Start with the bins?'**
  String get tabIntroChoresSolo;

  /// Chores tab first-visit line: button that adds a weekly bins chore
  ///
  /// In en, this message translates to:
  /// **'Bins every week'**
  String get tabIntroChoresSoloAction;

  /// Toast after the Chores first-visit line added a rotating chore; name is the member who goes first
  ///
  /// In en, this message translates to:
  /// **'Chore added: {chore}. {name} goes first.'**
  String tabIntroChoresAdded(String chore, String name);

  /// Toast after the Chores first-visit line added a rotating chore that starts with the reader
  ///
  /// In en, this message translates to:
  /// **'Chore added: {chore}. You go first.'**
  String tabIntroChoresAddedYou(String chore);

  /// Money tab, first visit with no expenses: one sentence above the Add expense button
  ///
  /// In en, this message translates to:
  /// **'Paid for something for the house? Add it and it splits itself.'**
  String get tabIntroMoney;

  /// Kitchen tab, first visit with no recipes: one sentence above the Add recipe button
  ///
  /// In en, this message translates to:
  /// **'Start with a dinner you often cook: the week\'s plan and the shopping list follow from it.'**
  String get tabIntroKitchen;

  /// Calendar, first run with housemates and no shared calendar: one sentence above the Share my calendar button
  ///
  /// In en, this message translates to:
  /// **'Share your calendar to see when everyone\'s around. You choose what they see.'**
  String get tabIntroCalendar;

  /// The household a first launch makes on its own (D-79).
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get coldStartHouseholdName;

  /// The shopping list a first launch makes and opens.
  ///
  /// In en, this message translates to:
  /// **'Groceries'**
  String get coldStartListName;

  /// Placeholder of the add line on an empty shopping list.
  ///
  /// In en, this message translates to:
  /// **'What do you need?'**
  String get coldStartComposerHint;

  /// Small corner button on the first screen: join with an invite code instead.
  ///
  /// In en, this message translates to:
  /// **'Invite code'**
  String get coldStartHaveInvite;

  /// Small corner button on the first screen: sign in to an existing account.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get coldStartSignIn;

  /// Under the first list while the server cannot be reached yet.
  ///
  /// In en, this message translates to:
  /// **'Saved on this phone. It reaches your household once you\'re online.'**
  String get coldStartOffline;

  /// Under the first list when this device cannot start without an account; a Create account button follows.
  ///
  /// In en, this message translates to:
  /// **'This list is only on this phone. With an account you keep it and can share it.'**
  String get coldStartRefused;

  /// A staple offered on an empty shopping list.
  ///
  /// In en, this message translates to:
  /// **'Milk'**
  String get stapleMilk;

  /// A staple offered on an empty shopping list.
  ///
  /// In en, this message translates to:
  /// **'Bread'**
  String get stapleBread;

  /// A staple offered on an empty shopping list.
  ///
  /// In en, this message translates to:
  /// **'Eggs'**
  String get stapleEggs;

  /// A staple offered on an empty shopping list.
  ///
  /// In en, this message translates to:
  /// **'Butter'**
  String get stapleButter;

  /// A staple offered on an empty shopping list.
  ///
  /// In en, this message translates to:
  /// **'Bananas'**
  String get stapleBananas;

  /// A staple offered on an empty shopping list.
  ///
  /// In en, this message translates to:
  /// **'Coffee'**
  String get stapleCoffee;

  /// Screen reader label of a staple chip.
  ///
  /// In en, this message translates to:
  /// **'Add {item}'**
  String listStapleAdd(String item);

  /// Title of the code sheet opened from the first screen.
  ///
  /// In en, this message translates to:
  /// **'I have an invite'**
  String get haveInviteTitle;

  /// Button of the code sheet on the first screen: on to the invite page.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get haveInviteContinue;

  /// Line above Join once a typed code is recognised (no inviter name known).
  ///
  /// In en, this message translates to:
  /// **'You\'re about to join {household} · {count, plural, =1{1 person} other{{count} people}}'**
  String joinPreviewHousehold(String household, int count);

  /// Line above Join once a typed code is recognised: who sent it and how many live there.
  ///
  /// In en, this message translates to:
  /// **'You\'re about to join {inviter}\'s household · {count, plural, =1{1 person} other{{count} people}}'**
  String joinPreviewInviter(String inviter, int count);

  /// Toast after sharing in a browser that has no share menu: the message with the link is on the clipboard
  ///
  /// In en, this message translates to:
  /// **'Copied. Paste it into a message.'**
  String get shareCopied;

  /// Title over the message to copy by hand, in a browser with neither a share menu nor clipboard access
  ///
  /// In en, this message translates to:
  /// **'Copy this and send it'**
  String get shareCopyByHand;

  /// First line of the message that shares a list.
  ///
  /// In en, this message translates to:
  /// **'On our {list} list:'**
  String listShareHeader(String list);

  /// After the first items of a shared list.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{…and 1 more} other{…and {count} more}}'**
  String listShareMore(int count);

  /// The invite link line of a shared list.
  ///
  /// In en, this message translates to:
  /// **'Add to it with me on mitlist: {link}'**
  String listShareJoin(String link);

  /// The short spoken code in a shared list message.
  ///
  /// In en, this message translates to:
  /// **'Or open mitlist and type the code {code}.'**
  String listShareSpokenCode(String code);

  /// Asked once, right before a guest first shares the household.
  ///
  /// In en, this message translates to:
  /// **'What should they call you?'**
  String get yourNameTitle;

  /// Under the name question.
  ///
  /// In en, this message translates to:
  /// **'Your housemates see this name next to what you add.'**
  String get yourNameBody;

  /// Saves the name and goes on sharing.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get yourNameSave;

  /// Title of the big invite code page.
  ///
  /// In en, this message translates to:
  /// **'Join {household}'**
  String inviteCodeScreenTitle(String household);

  /// Above the four-letter spoken code.
  ///
  /// In en, this message translates to:
  /// **'Scan this, or type these letters in mitlist:'**
  String get inviteCodeScreenSay;

  /// Above the invite code when the server has no spoken codes.
  ///
  /// In en, this message translates to:
  /// **'Scan this, or type this code in mitlist:'**
  String get inviteCodeScreenType;

  /// Under the spoken code.
  ///
  /// In en, this message translates to:
  /// **'Good for 48 hours.'**
  String get inviteCodeScreenValid;

  /// Title of the sheet where a guest saves the account.
  ///
  /// In en, this message translates to:
  /// **'Keep {household} safe'**
  String saveAccountTitle(String household);

  /// Body of the save-account sheet.
  ///
  /// In en, this message translates to:
  /// **'Save your account so you can get back in on a new phone. Your lists stay as they are.'**
  String get saveAccountBody;

  /// You: row and page title. The page shows a code that lets this person go on as themselves in the app or in another browser.
  ///
  /// In en, this message translates to:
  /// **'mitlist on another device'**
  String get handoverTitle;

  /// Title of the page behind handoverTitle, short enough for a narrow bar
  ///
  /// In en, this message translates to:
  /// **'Another device'**
  String get handoverPageTitle;

  /// You: line under that row.
  ///
  /// In en, this message translates to:
  /// **'Your phone or computer, and you stay {name}'**
  String handoverRowValue(String name);

  /// In a phone browser: how to go on in the app on this phone. Two buttons follow, get the app and open the app.
  ///
  /// In en, this message translates to:
  /// **'Get the app, then come back here and open it. You go on as {name}, with everything you have here.'**
  String handoverIntroPhoneBrowser(String name);

  /// Above a code to scan with the other device.
  ///
  /// In en, this message translates to:
  /// **'Scan this with your phone’s camera. You go on there as {name}, with everything you have here.'**
  String handoverIntroScan(String name);

  /// In the phone app, above the code. Address is the web app, signIn the Sign in button there, device the button for this code there.
  ///
  /// In en, this message translates to:
  /// **'On a computer, open {address}, choose “{signIn}” and then “{device}”, and type this code.'**
  String handoverIntroApp(String address, String signIn, String device);

  /// In the phone app, above the same code to scan.
  ///
  /// In en, this message translates to:
  /// **'On another phone, scan it with the camera.'**
  String get handoverOtherPhone;

  /// Button to the page with the apps.
  ///
  /// In en, this message translates to:
  /// **'Get the app'**
  String get handoverGetApp;

  /// Button in a phone browser: opens the app as this person.
  ///
  /// In en, this message translates to:
  /// **'Open the app as {name}'**
  String handoverOpenApp(String name);

  /// Above the code; signIn and device are the names of buttons in the app.
  ///
  /// In en, this message translates to:
  /// **'Or open the app, choose “{signIn}” and then “{device}”, and type this code:'**
  String handoverTypeCode(String signIn, String device);

  /// Under the code; time is a clock time.
  ///
  /// In en, this message translates to:
  /// **'It works once, until {time}. Show it to nobody else: whoever uses it is you.'**
  String handoverOnce(String time);

  /// The code on this page can no longer be used.
  ///
  /// In en, this message translates to:
  /// **'This code has run out.'**
  String get handoverRanOut;

  /// Button: make a new code.
  ///
  /// In en, this message translates to:
  /// **'New code'**
  String get handoverNewCode;

  /// The code was used on the other device.
  ///
  /// In en, this message translates to:
  /// **'You are {name} on your other device too.'**
  String handoverTaken(String name);

  /// Under that; button is the name of the button below.
  ///
  /// In en, this message translates to:
  /// **'Was that not you? Choose “{button}”.'**
  String handoverNotYou(String button);

  /// Button: ends the sessions of all other devices of this person.
  ///
  /// In en, this message translates to:
  /// **'Sign out everywhere else'**
  String get signOutOthers;

  /// Question before it.
  ///
  /// In en, this message translates to:
  /// **'Every other phone and browser you use mitlist in is signed out at once. This one stays signed in.'**
  String get signOutOthersBody;

  /// Added for a guest, who can only come back with a new code from here.
  ///
  /// In en, this message translates to:
  /// **'To come back there, you need a new code from here.'**
  String get signOutOthersGuest;

  /// Toast after it.
  ///
  /// In en, this message translates to:
  /// **'Signed out everywhere else'**
  String get signOutOthersDone;

  /// Page on the device that got the code, before it signs in.
  ///
  /// In en, this message translates to:
  /// **'Go on as {name}?'**
  String handoverAskTitle(String name);

  /// The same, when the person has no name.
  ///
  /// In en, this message translates to:
  /// **'Go on here?'**
  String get handoverAskTitlePlain;

  /// Under it: the names of this person’s households.
  ///
  /// In en, this message translates to:
  /// **'With {households}, just as on your other device.'**
  String handoverAskWith(String households);

  /// Button: sign in here as this person.
  ///
  /// In en, this message translates to:
  /// **'Go on as {name}'**
  String handoverAskButton(String name);

  /// The same, when the person has no name.
  ///
  /// In en, this message translates to:
  /// **'Go on here'**
  String get handoverAskButtonPlain;

  /// For someone who got this link from this person by mistake.
  ///
  /// In en, this message translates to:
  /// **'Not {name}? Then don’t go on: ask {name} for an invite.'**
  String handoverNotYours(String name);

  /// Warning: this device holds a guest’s own list that nobody can get back to.
  ///
  /// In en, this message translates to:
  /// **'The list you started on this device goes. It was never saved to an account.'**
  String get handoverLeavesList;

  /// Someone else is signed in on this device.
  ///
  /// In en, this message translates to:
  /// **'{other} is signed in here now and will be signed out.'**
  String handoverLeavesAccount(String other);

  /// The same person is already signed in here.
  ///
  /// In en, this message translates to:
  /// **'You are {name} here already.'**
  String handoverAlready(String name);

  /// Button that goes to Home.
  ///
  /// In en, this message translates to:
  /// **'Open mitlist'**
  String get handoverOpen;

  /// The code was used, ran out or never existed.
  ///
  /// In en, this message translates to:
  /// **'This code no longer works'**
  String get handoverGoneTitle;

  /// Under it; page is the name of the page that makes codes, on the You tab.
  ///
  /// In en, this message translates to:
  /// **'A code works once, for ten minutes. Get a new one on the other device: open You there, then “{page}”.'**
  String handoverGoneBody(String page);

  /// Button on the sign-in page, and title of the sheet it opens: type the code from another device.
  ///
  /// In en, this message translates to:
  /// **'Code from your other device'**
  String get handoverUseCode;

  /// Under the field; page is the name of the page that makes codes.
  ///
  /// In en, this message translates to:
  /// **'On the device where you use mitlist, open You, then “{page}”.'**
  String handoverUseCodeHint(String page);

  /// First button of “Keep Home safe” in a phone browser: go on in the app.
  ///
  /// In en, this message translates to:
  /// **'Go on in the app'**
  String get saveAccountInApp;

  /// Quiet line for a guest once someone else lives in the household.
  ///
  /// In en, this message translates to:
  /// **'Keep {household} safe: save your account'**
  String saveAccountLine(String household);

  /// Button on the save-account line.
  ///
  /// In en, this message translates to:
  /// **'Save account'**
  String get saveAccountAction;

  /// On an expired invite: opens the field for a newer code or link
  ///
  /// In en, this message translates to:
  /// **'I have a newer code'**
  String get inviteExpiredNewCode;

  /// On an expired invite: starts mitlist without it
  ///
  /// In en, this message translates to:
  /// **'Start a list of my own'**
  String get inviteExpiredOwnList;

  /// A guest whose session is over opens mitlist again on the device they used
  ///
  /// In en, this message translates to:
  /// **'Welcome back, {name}'**
  String guestBackTitle(String name);

  /// Why they are not signed in, and the two ways back
  ///
  /// In en, this message translates to:
  /// **'You were here without an account, so this device can’t sign you in again. Open an invite from your household, or type a code from another device where you use mitlist.'**
  String get guestBackBody;

  /// Opens the field for an invite code or a code from another device
  ///
  /// In en, this message translates to:
  /// **'Enter a code'**
  String get guestBackEnterCode;

  /// Under a list, for someone who just joined a household where a guest of the same first name lives already
  ///
  /// In en, this message translates to:
  /// **'There’s already a {name} here. Was that you, on another device?'**
  String sameNameAsk(String name);

  /// Answer to sameNameAsk: another person with the same name
  ///
  /// In en, this message translates to:
  /// **'No, someone else'**
  String get sameNameNo;

  /// saveAccountLine in a browser, which can forget who someone is
  ///
  /// In en, this message translates to:
  /// **'Only this browser knows you’re {name}. Save your account so you can always get back in.'**
  String saveAccountLineBrowser(String name);

  /// saveAccountBody in a browser
  ///
  /// In en, this message translates to:
  /// **'A browser can forget you, for example when its data is cleared. With a saved account you always get back in. Your lists stay as they are.'**
  String get saveAccountBodyBrowser;

  /// Under the list of someone living alone in the household, from the day after they shared an invite
  ///
  /// In en, this message translates to:
  /// **'Nobody has joined yet. The link you sent works until {day}.'**
  String listShareWaiting(String day);

  /// The same once the link has run out
  ///
  /// In en, this message translates to:
  /// **'Nobody joined, and the link you sent has run out. Send a new one?'**
  String get listShareRanOut;

  /// Shares the list with an invite again
  ///
  /// In en, this message translates to:
  /// **'Share again'**
  String get listShareAgain;

  /// People line of a list with no items yet.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Just you here} other{{count} people share this list}}'**
  String listPeopleCount(int count);

  /// When a list was started: under a minute ago.
  ///
  /// In en, this message translates to:
  /// **'just now'**
  String get listStartedJustNow;

  /// When a list was started: minutes ago.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 min ago} other{{count} min ago}}'**
  String listStartedMinutesAgo(int count);

  /// When a list was started: hours ago.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 hour ago} other{{count} hours ago}}'**
  String listStartedHoursAgo(int count);

  /// When a list was started: days ago.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{yesterday} other{{count} days ago}}'**
  String listStartedDaysAgo(int count);

  /// People line when the list was started by someone unknown.
  ///
  /// In en, this message translates to:
  /// **'Started {when}'**
  String listStartedWhen(String when);

  /// People line: who started the list and when.
  ///
  /// In en, this message translates to:
  /// **'{name} started this list · {when}'**
  String listStartedBy(String name, String when);

  /// People line when the reader started the list.
  ///
  /// In en, this message translates to:
  /// **'You started this list · {when}'**
  String listStartedByYou(String when);

  /// A member whose name is not known yet.
  ///
  /// In en, this message translates to:
  /// **'Someone'**
  String get listSomeone;

  /// Live line when a member joins while the list is open.
  ///
  /// In en, this message translates to:
  /// **'{name} joined'**
  String listMemberJoined(String name);

  /// Live line once the new member added something.
  ///
  /// In en, this message translates to:
  /// **'{name} joined · added {item}'**
  String listMemberJoinedAdded(String name, String item);

  /// The in-context notification ask the first time a housemate changes the list.
  ///
  /// In en, this message translates to:
  /// **'{name} added {item}. Hear about changes like this?'**
  String listNotifyAsk(String name, String item);

  /// Same, when the name is not known yet.
  ///
  /// In en, this message translates to:
  /// **'Someone added {item}. Hear about changes like this?'**
  String listNotifyAskSomeone(String item);

  /// Button of the notification ask.
  ///
  /// In en, this message translates to:
  /// **'Turn on notifications'**
  String get listNotifyAskYes;

  /// Quiet line under a list once it has two items in a household of one.
  ///
  /// In en, this message translates to:
  /// **'Who do you live with? Share this list with them.'**
  String get listShareLine;

  /// Opens the share sheet with the list and the invite.
  ///
  /// In en, this message translates to:
  /// **'Share this list'**
  String get listShareAction;

  /// Opens the big invite code page.
  ///
  /// In en, this message translates to:
  /// **'Show a code'**
  String get listShowCodeAction;

  /// Answer on the list's "Who do you live with?" line for someone who lives alone: the line goes away for good for this person and household.
  ///
  /// In en, this message translates to:
  /// **'Just me'**
  String get listShareJustMe;

  /// Toast after "Just me": where sharing the list still is.
  ///
  /// In en, this message translates to:
  /// **'Got it. To share it later, open the list menu.'**
  String get listShareJustMeDone;

  /// A guest with a list chose Sign in.
  ///
  /// In en, this message translates to:
  /// **'Sign in to another account?'**
  String get listSignInInsteadTitle;

  /// Body of that question.
  ///
  /// In en, this message translates to:
  /// **'This list belongs to the guest account you\'re using now. Signing in leaves it behind.'**
  String get listSignInInsteadBody;

  /// Quiet line once the last priced item is ticked.
  ///
  /// In en, this message translates to:
  /// **'Split this shop with the household?'**
  String get listSplitShopLine;

  /// Records the shop as an expense shared equally.
  ///
  /// In en, this message translates to:
  /// **'Split it'**
  String get listSplitShopAction;

  /// A guest still under the placeholder name, once someone else lives there.
  ///
  /// In en, this message translates to:
  /// **'Your housemates see you as {name}.'**
  String listNameAsk(String name);

  /// Opens the name sheet.
  ///
  /// In en, this message translates to:
  /// **'Add your name'**
  String get listNameAskAction;

  /// Home and household settings: someone else said the reader moved out (D-82)
  ///
  /// In en, this message translates to:
  /// **'{name} says you moved out. You leave on {date}'**
  String movedOutAskLine(String name, String date);

  /// Answer to the moved-out line: cancels it
  ///
  /// In en, this message translates to:
  /// **'I still live here'**
  String get movedOutAskStillHere;

  /// Answer to the moved-out line: the day stands
  ///
  /// In en, this message translates to:
  /// **'That\'s right'**
  String get movedOutAskConfirm;

  /// Toast after I still live here
  ///
  /// In en, this message translates to:
  /// **'Got it: you still live here'**
  String get movedOutStillHereDone;

  /// Title of the Moved out sheet about a housemate
  ///
  /// In en, this message translates to:
  /// **'Did {name} move out?'**
  String movedOutSheetTitle(String name);

  /// Moved out sheet: what happens, with the last day a week from now
  ///
  /// In en, this message translates to:
  /// **'{name} is told and has 7 days to answer “I still live here”. Without an answer, {date} is their last day.'**
  String movedOutSheetBody(String name, String date);

  /// Moved out sheet: their money stays theirs
  ///
  /// In en, this message translates to:
  /// **'What they owe or are owed stays with them, and they can still settle up.'**
  String get movedOutSheetMoney;

  /// Moved out sheet's button
  ///
  /// In en, this message translates to:
  /// **'Yes, moved out'**
  String get movedOutSheetConfirm;

  /// Toast after Moved out
  ///
  /// In en, this message translates to:
  /// **'{name} has until {date} to answer'**
  String movedOutAskedToast(String name, String date);

  /// The one who said Moved out takes it back (member row)
  ///
  /// In en, this message translates to:
  /// **'Take back'**
  String get movedOutWithdraw;

  /// Toast after taking a Moved out back
  ///
  /// In en, this message translates to:
  /// **'{name} stays'**
  String movedOutWithdrawnToast(String name);

  /// Former member row: put someone removed in the last day back
  ///
  /// In en, this message translates to:
  /// **'Put back'**
  String get memberRestoreAction;

  /// Toast after putting a removed member back
  ///
  /// In en, this message translates to:
  /// **'{name} is back'**
  String memberRestoredToast(String name);

  /// Member row: a guest nobody has seen for a week or more
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Last here yesterday} other{Last here {count} days ago}}'**
  String memberLastHere(int count);

  /// Member row: when they first moved in, a month and year (March 2025)
  ///
  /// In en, this message translates to:
  /// **'Moved in {month}'**
  String memberMovedIn(String month);

  /// Member row: someone said they moved out; their last day unless they answer
  ///
  /// In en, this message translates to:
  /// **'Moved out? Leaves on {date}'**
  String memberAskedMovedOut(String date);

  /// Member row button for someone who moved in before the reader
  ///
  /// In en, this message translates to:
  /// **'Moved out'**
  String get memberMovedOutAction;

  /// A former member's money with a household they left (title and You row)
  ///
  /// In en, this message translates to:
  /// **'Your money with {name}'**
  String formerMoneyTitle(String name);

  /// Top of a former member's money page
  ///
  /// In en, this message translates to:
  /// **'You no longer live here. You still see what you owe and are owed, and can settle up.'**
  String get formerMoneyIntro;

  /// Former member's money page: payments section
  ///
  /// In en, this message translates to:
  /// **'Payments'**
  String get formerMoneyPayments;

  /// Former member's money page: the expenses they are in
  ///
  /// In en, this message translates to:
  /// **'Expenses you\'re in'**
  String get formerMoneyExpenses;

  /// You screen: households left with money still in them
  ///
  /// In en, this message translates to:
  /// **'Households you left'**
  String get formerHouseholdsSection;

  /// Home feed: the actor removed a member (D-82)
  ///
  /// In en, this message translates to:
  /// **'Removed {person} · {when}'**
  String activityRemovedMember(String person, String when);

  /// Home feed: the actor undid a member's removal
  ///
  /// In en, this message translates to:
  /// **'Put {person} back · {when}'**
  String activityRestoredMember(String person, String when);

  /// Home feed: the actor said a housemate moved out
  ///
  /// In en, this message translates to:
  /// **'Said {person} moved out · {when}'**
  String activityAskedMovedOut(String person, String when);

  /// Home feed: the actor said the reader moved out
  ///
  /// In en, this message translates to:
  /// **'Said you moved out · {when}'**
  String activityAskedMovedOutYou(String when);

  /// Home feed: the actor answered I still live here
  ///
  /// In en, this message translates to:
  /// **'Still living here · {when}'**
  String activityStillLivesHere(String when);

  /// Home feed: the actor took back their Moved out about person
  ///
  /// In en, this message translates to:
  /// **'{person} stays after all · {when}'**
  String activityMovedOutWithdrawn(String person, String when);

  /// Home feed: the actor renamed the household
  ///
  /// In en, this message translates to:
  /// **'Renamed the household to {name} · {when}'**
  String activityHouseholdRenamed(String name, String when);

  /// Home feed: the actor changed the household's description, currency or time zone
  ///
  /// In en, this message translates to:
  /// **'Changed the household\'s settings · {when}'**
  String activityHouseholdEdited(String when);

  /// Home feed: the actor changed a section of a big household
  ///
  /// In en, this message translates to:
  /// **'Changed the section {name} · {when}'**
  String activitySectionEdited(String name, String when);

  /// Household settings: on a guest's row, say that guest account was you, on another phone ("That was me", D-83)
  ///
  /// In en, this message translates to:
  /// **'That was me'**
  String get memberClaimAction;

  /// Household settings: withdraw your own "That was me"
  ///
  /// In en, this message translates to:
  /// **'Take back'**
  String get memberClaimTakeBack;

  /// Household settings and Home: open a housemate's "That was me" to say yes or no
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get memberClaimReview;

  /// Under a guest's row: the reader said this guest was them; another housemate has to confirm
  ///
  /// In en, this message translates to:
  /// **'You said this was you, a housemate confirms it'**
  String get memberClaimMineWaiting;

  /// Under a guest's row in a household of only the two: the guest becomes the reader on that date and time unless the guest uses the app
  ///
  /// In en, this message translates to:
  /// **'You said this was you, yours on {date}'**
  String memberClaimMineOn(String date);

  /// Under a guest's row: a housemate says this guest account was theirs
  ///
  /// In en, this message translates to:
  /// **'{person} says this was them'**
  String memberClaimTheirs(String person);

  /// Home and household settings: a housemate says a guest account was them on another phone; the reader can review it
  ///
  /// In en, this message translates to:
  /// **'{person} says the guest account {guest} was theirs, on another phone.'**
  String memberClaimLine(String person, String guest);

  /// Review sheet title: the reader is about to say a guest account was theirs
  ///
  /// In en, this message translates to:
  /// **'Was {guest} you?'**
  String thatWasMeTitle(String guest);

  /// Review sheet title for a housemate confirming someone's "That was me"
  ///
  /// In en, this message translates to:
  /// **'Is {person} here twice?'**
  String thatWasMeConfirmTitle(String person);

  /// Review sheet: what saying "That was me" does
  ///
  /// In en, this message translates to:
  /// **'If you used mitlist as {guest} on another phone, everything {guest} did here becomes yours.'**
  String thatWasMeIntro(String guest);

  /// Review sheet for a housemate: what saying yes does
  ///
  /// In en, this message translates to:
  /// **'{person} says the guest account {guest} was theirs, on another phone. If that’s right, everything done with it here becomes {person}’s.'**
  String thatWasMeConfirmIntro(String person, String guest);

  /// Review sheet: heading over the list of what moves from the guest
  ///
  /// In en, this message translates to:
  /// **'What moves'**
  String get thatWasMeMovesLabel;

  /// Review sheet: list items the guest added
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 thing on a list} other{{count} things on lists}}'**
  String thatWasMeItems(int count);

  /// Review sheet: expenses the guest paid, added or shares
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 expense} other{{count} expenses}}'**
  String thatWasMeExpenses(int count);

  /// Review sheet: open chore turns of the guest
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 chore to do} other{{count} chores to do}}'**
  String thatWasMeChores(int count);

  /// Review sheet: recipes the guest saved in the household
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 recipe} other{{count} recipes}}'**
  String thatWasMeRecipes(int count);

  /// Review sheet: pinwall notes the guest wrote
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 note} other{{count} notes}}'**
  String thatWasMeNotes(int count);

  /// Review sheet: the guest did nothing that moves
  ///
  /// In en, this message translates to:
  /// **'Nothing yet besides their place here'**
  String get thatWasMeNothing;

  /// Review sheet: the guest's balance, owed money
  ///
  /// In en, this message translates to:
  /// **'{guest} is owed {amount}'**
  String thatWasMeBalanceOwed(String guest, String amount);

  /// Review sheet: the guest's balance, owes money
  ///
  /// In en, this message translates to:
  /// **'{guest} owes {amount}'**
  String thatWasMeBalanceOwes(String guest, String amount);

  /// Review sheet: the guest's balance is even
  ///
  /// In en, this message translates to:
  /// **'{guest} is settled up'**
  String thatWasMeBalanceEven(String guest);

  /// Review sheet: the guest's balance joins the reader's
  ///
  /// In en, this message translates to:
  /// **'That is added to your balance. Payments between you two are dropped.'**
  String get thatWasMeBalanceNoteYou;

  /// Review sheet for a housemate: the guest's balance joins the claimer's
  ///
  /// In en, this message translates to:
  /// **'That is added to {person}’s balance. Payments between the two are dropped.'**
  String thatWasMeBalanceNoteThem(String person);

  /// Review sheet: the move-in date the reader keeps (the earlier of the two; seniority, D-82)
  ///
  /// In en, this message translates to:
  /// **'You count as moved in since {date}.'**
  String thatWasMeMovedInYou(String date);

  /// Review sheet for a housemate: the move-in date the claimer keeps
  ///
  /// In en, this message translates to:
  /// **'{person} counts as moved in since {date}.'**
  String thatWasMeMovedInThem(String person, String date);

  /// Review sheet: another housemate has to confirm; the guest using the app cancels it
  ///
  /// In en, this message translates to:
  /// **'A housemate confirms it. If {guest} uses mitlist again, it is cancelled.'**
  String thatWasMeWaits(String guest);

  /// Review sheet in a household of only the two: when it happens on its own
  ///
  /// In en, this message translates to:
  /// **'It happens on {date} unless {guest} uses mitlist again.'**
  String thatWasMeCompletesOn(String date, String guest);

  /// The guest account in the review of 'That was me', when both go by the same name
  ///
  /// In en, this message translates to:
  /// **'{name} (before)'**
  String thatWasMeEarlier(String name);

  /// Review sheet: a merge has no undo
  ///
  /// In en, this message translates to:
  /// **'This can’t be undone.'**
  String get thatWasMeNoUndo;

  /// Review sheet: the solid button to say the guest was the reader
  ///
  /// In en, this message translates to:
  /// **'Yes, that was me'**
  String get thatWasMeYes;

  /// Review sheet: a housemate says yes
  ///
  /// In en, this message translates to:
  /// **'Yes, it was {person}'**
  String thatWasMeConfirmYes(String person);

  /// Review sheet: a housemate says no
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get thatWasMeConfirmNo;

  /// Toast after "That was me": the other housemates are asked
  ///
  /// In en, this message translates to:
  /// **'Your housemates are asked'**
  String get thatWasMeAskedToast;

  /// Toast after "That was me" in a household of only the two: when it happens
  ///
  /// In en, this message translates to:
  /// **'It happens on {date}'**
  String thatWasMePairToast(String date);

  /// Toast after a housemate said yes: the guest is now that person
  ///
  /// In en, this message translates to:
  /// **'Now one account: {person}'**
  String thatWasMeMergedToast(String person);

  /// Toast after saying no
  ///
  /// In en, this message translates to:
  /// **'Nothing changes'**
  String get thatWasMeRefusedToast;

  /// Toast after withdrawing your own "That was me"
  ///
  /// In en, this message translates to:
  /// **'Taken back'**
  String get thatWasMeTakenBackToast;

  /// Refusal: the guest used the app in the last hour
  ///
  /// In en, this message translates to:
  /// **'{guest} used mitlist in the last hour, so it is still in use.'**
  String thatWasMeSeenRecently(String guest);

  /// Refusal: the guest used the app after the claim, so it was not the claimer
  ///
  /// In en, this message translates to:
  /// **'{guest} used mitlist since, so it is someone else.'**
  String thatWasMeReturned(String guest);

  /// Refusal: a housemate said no in the last 30 days
  ///
  /// In en, this message translates to:
  /// **'A housemate said no about {guest} recently. You can ask again in a month.'**
  String thatWasMeRefusedRecently(String guest);

  /// Home feed: the actor said a guest account was them (D-83)
  ///
  /// In en, this message translates to:
  /// **'“That was me”: {person} · {when}'**
  String activityClaimedMember(String person, String when);

  /// Home feed: the guest became the actor (D-83)
  ///
  /// In en, this message translates to:
  /// **'The same person as {person} · {when}'**
  String activityMergedMember(String person, String when);

  /// You: a guest's one line that opens the save-account sheet
  ///
  /// In en, this message translates to:
  /// **'Save your account'**
  String get accountGuestSaveRow;

  /// You: row (2+ households) and sheet title for picking the household in use
  ///
  /// In en, this message translates to:
  /// **'Switch household'**
  String get accountSwitchHousehold;

  /// You: row opening notification preferences
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get accountNotificationsRow;

  /// You: row and sheet title for shared calendars, home screen widgets and Home Assistant
  ///
  /// In en, this message translates to:
  /// **'Connections'**
  String get accountConnectionsRow;

  /// You: heading over password and your data
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get accountAccountSection;

  /// You: row opening the Your data page
  ///
  /// In en, this message translates to:
  /// **'Your data'**
  String get accountYourDataRow;

  /// You: what the Your data page holds
  ///
  /// In en, this message translates to:
  /// **'Export, privacy, delete account'**
  String get accountYourDataRowValue;

  /// Title of the Your data page
  ///
  /// In en, this message translates to:
  /// **'Your data'**
  String get accountYourDataTitle;

  /// You: row and page title for premium, feedback, terms and version
  ///
  /// In en, this message translates to:
  /// **'About and support'**
  String get accountAboutSupportRow;

  /// Household settings: how many chore zones the household has
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{None yet} =1{1 zone} other{{count} zones}}'**
  String householdChoreZonesCount(int count);

  /// Household settings: how many sections a big household has
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{None yet} =1{1 section} other{{count} sections}}'**
  String householdSectionsCount(int count);

  /// Plan 072 Closed line under a list whose last item was just ticked, by the person alone. Past tense, no praise.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{That was the last one.} =2{Both done.} other{All {count} done.}}'**
  String momentListFinished(num count);

  /// Plan 072 Closed line under a finished list that the person and one housemate (first name) ticked together.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Done, between you and {name}.} =2{Both done, between you and {name}.} other{All {count} done, between you and {name}.}}'**
  String momentListFinishedWith(num count, String name);

  /// Plan 072 Closed line under a finished list that three or more people ticked.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Done, between you all.} =2{Both done, between you all.} other{All {count} done, between you all.}}'**
  String momentListFinishedTogether(num count);

  /// Plan 072 Closed line when a shopping trip is finished: how many things were got and what they cost (formatted money).
  ///
  /// In en, this message translates to:
  /// **'That\'s the shop: {count, plural, =1{one thing} other{{count} things}}, {total}.'**
  String momentTripFinished(num count, String total);

  /// Plan 072 Closed line when a shopping trip is finished and nothing had a price.
  ///
  /// In en, this message translates to:
  /// **'That\'s the shop: {count, plural, =1{one thing} other{{count} things}}.'**
  String momentTripFinishedNoTotal(num count);

  /// Plan 072 Closed line after scanned lines were added to a list (the list name).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{One thing went on {list}.} other{{count} things went on {list}.}}'**
  String momentScanAdded(num count, String list);

  /// Plan 072: what a screen reader hears when a housemate's tick arrives on an open list (item name, their first name).
  ///
  /// In en, this message translates to:
  /// **'{item}, ticked by {name}'**
  String momentTickedBy(String item, String name);

  /// Plan 072: the day word in the chore's next line, lowercase as inside a sentence.
  ///
  /// In en, this message translates to:
  /// **'today'**
  String get momentDayToday;

  /// Plan 072: the day word in the chore's next line, lowercase as inside a sentence.
  ///
  /// In en, this message translates to:
  /// **'tomorrow'**
  String get momentDayTomorrow;

  /// Plan 072 Closed line on Chores: every turn due this week is done.
  ///
  /// In en, this message translates to:
  /// **'Everything done this week.'**
  String get momentChoresWeekDone;

  /// Plan 072: what a screen reader hears when a housemate's chore arrives done (chore name, their first name).
  ///
  /// In en, this message translates to:
  /// **'{chore}, done by {name}'**
  String momentChoreDoneBy(String chore, String name);

  /// Plan 072 Closed line on Money: the reader's balance reached zero with one housemate (their first name).
  ///
  /// In en, this message translates to:
  /// **'You and {name} are even.'**
  String momentBalanceEven(String name);

  /// Plan 072 Closed line on Money: the reader's balance reached zero, with several housemates.
  ///
  /// In en, this message translates to:
  /// **'You’re even with everyone.'**
  String get momentBalanceEvenAll;

  /// Plan 072: what a screen reader hears when a housemate's payment to the reader arrives (their first name, the amount with its currency).
  ///
  /// In en, this message translates to:
  /// **'{name} paid you {amount}'**
  String momentPaidYou(String name, String amount);

  /// Plan 072 memory line in cook mode's finish: nobody in the household had cooked this recipe before. About the recipe, never the cook.
  ///
  /// In en, this message translates to:
  /// **'First time anyone made this here.'**
  String get momentCookFirst;

  /// Plan 072 memory line in cook mode's finish: the household has now cooked this recipe a round number of times (5, 10, 20...). nth is the ordinal as written in the language (5th, 5., 5e, 5.ª).
  ///
  /// In en, this message translates to:
  /// **'Cooked here for the {nth} time.'**
  String momentCookTimes(String nth);

  /// Plan 072: the dated cooked mark under the drawn tick when cook mode finishes (date like 'Sunday, 20 December').
  ///
  /// In en, this message translates to:
  /// **'Cooked {date}'**
  String momentCookedOn(String date);

  /// Plan 072 Closed line on the meal plan: every dinner from today to the week's last day is planned. day is that weekday's name as the language writes it (Sunday, Sonntag, dimanche, domingo, zondag).
  ///
  /// In en, this message translates to:
  /// **'Dinners planned to {day}.'**
  String momentDinnersPlanned(String day);

  /// Plan 072 keepsake note on the pinwall board, under the household's name: the household is one month old.
  ///
  /// In en, this message translates to:
  /// **'One month here.'**
  String get momentKeepsakeMonth;

  /// Plan 072 keepsake note on the pinwall board, under the household's name: years since the household began.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{A year here.} other{{count} years here.}}'**
  String momentKeepsakeYears(int count);

  /// Plan 072 keepsake note on the pinwall board, under a recipe's title: the household has cooked it this many times (10, 25, 50, 100).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Cooked here once.} other{Cooked here {count} times.}}'**
  String momentKeepsakeCooks(int count);

  /// Plan 072: tooltip of the button that takes a keepsake note off the pinwall board.
  ///
  /// In en, this message translates to:
  /// **'Take it down'**
  String get momentKeepsakeTakeDown;

  /// Plan 072: shown for a moment at the foot of a note the person just pinned, as it lands on the pinwall (and what a screen reader hears). Past tense, about the note.
  ///
  /// In en, this message translates to:
  /// **'Pinned.'**
  String get momentPinned;

  /// Plan 072: shown for a moment at the foot of a note a housemate pinned while the board is open, in their colour (and what a screen reader hears). Their first name.
  ///
  /// In en, this message translates to:
  /// **'{name} pinned this.'**
  String momentPinnedBy(String name);

  /// Plan 072: shown for a moment at the foot of a note a housemate moved on the board while it is open, in their colour (and what a screen reader hears). Their first name.
  ///
  /// In en, this message translates to:
  /// **'{name} moved this.'**
  String momentMovedBy(String name);

  /// Plan 072 thread: the faint mark on a list line bought for a planned meal within the next six days: the weekday and the recipe's title.
  ///
  /// In en, this message translates to:
  /// **'for {day}’s {recipe}'**
  String momentLineForMeal(String day, String recipe);

  /// Plan 072 thread: the faint mark on a list line bought for a meal planned today.
  ///
  /// In en, this message translates to:
  /// **'for today’s {recipe}'**
  String momentLineForMealToday(String recipe);

  /// Plan 072 thread end on the meal plan, said once: every list line for this planned meal is ticked. The weekday and the recipe's title.
  ///
  /// In en, this message translates to:
  /// **'Everything for {day}’s {recipe} is in.'**
  String momentMealAllIn(String day, String recipe);

  /// Plan 072 thread end on the meal plan, said once: every list line for a meal planned today is ticked.
  ///
  /// In en, this message translates to:
  /// **'Everything for today’s {recipe} is in.'**
  String momentMealAllInToday(String recipe);

  /// Plan 072: what a screen reader hears for the ink check on a planned meal whose list lines are all ticked.
  ///
  /// In en, this message translates to:
  /// **'Everything for it is in'**
  String get momentMealAllInLabel;

  /// Plan 072 thread: the morning after a recipe was cooked for more people than were home, the plan offers its leftovers for today's lunch, once. The recipe's title.
  ///
  /// In en, this message translates to:
  /// **'{recipe} leftovers for lunch?'**
  String momentLeftoversOffer(String recipe);

  /// Plan 072: the button that plans yesterday's leftovers for today's lunch.
  ///
  /// In en, this message translates to:
  /// **'Plan for lunch'**
  String get momentLeftoversPlan;

  /// Plan 072 thread, under the balance on Money the first time it is opened after a shop's expense: the list's name and the weekday of the shop.
  ///
  /// In en, this message translates to:
  /// **'+ {list}, {day}'**
  String momentShopInBalance(String list, String day);

  /// Plan 072 thread on Money after a scanned receipt was saved: how many list lines it ticked on one list (the list's name) and the expense's amount with its currency.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{The receipt ticked one thing on {list} and split {amount}.} other{The receipt ticked {count} things on {list} and split {amount}.}}'**
  String momentReceiptTicked(num count, String list, String amount);

  /// Plan 072 thread on Money after a scanned receipt was saved: how many lines it ticked across several lists and the expense's amount with its currency.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{The receipt ticked one thing off the lists and split {amount}.} other{The receipt ticked {count} things off the lists and split {amount}.}}'**
  String momentReceiptTickedLists(num count, String amount);

  /// Plan 072 thread on a chore's row: every list line added as this chore's supplies is ticked. Part of the row's one line, after the day.
  ///
  /// In en, this message translates to:
  /// **'Supplies are in'**
  String get momentSuppliesIn;

  /// Plan 072 ripple on Chores, told once: someone who moved in has their first turn on this weekday. Their first name.
  ///
  /// In en, this message translates to:
  /// **'{name}’s on the rota from {day}.'**
  String momentRippleRotaFrom(String name, String day);

  /// Plan 072 ripple on Chores, told once: someone who moved in has a turn today or later than this week. Their first name.
  ///
  /// In en, this message translates to:
  /// **'{name}’s on the rota now.'**
  String momentRippleRotaNow(String name);

  /// Plan 072 ripple on Chores, told once: someone moved out and their turns went to the others. Their first name.
  ///
  /// In en, this message translates to:
  /// **'{name}’s turns go to the rest of you now.'**
  String momentRippleTurnsPassed(String name);

  /// Like momentRippleAway, for time away that has not started: first and last day (short dates)
  ///
  /// In en, this message translates to:
  /// **'{name}’s away {start} – {end}. Their turns go to the rest of you.'**
  String momentRippleAwayLater(String name, String start, String end);

  /// Plan 072 ripple on Chores, told once: a housemate set time away and their turns then pass to the others. Their first name and their last day away (a short date).
  ///
  /// In en, this message translates to:
  /// **'{name}’s away till {date}. Their turns go to the rest of you.'**
  String momentRippleAway(String name, String date);

  /// Plan 072 ripple on Money, told once: someone moved in and the household's repeating bills split between everyone include them from the next one. Their first name.
  ///
  /// In en, this message translates to:
  /// **'Repeating bills include {name} from the next one.'**
  String momentRippleBillsJoin(String name);

  /// Plan 072 ripple on Money, told once: someone moved out and the household's repeating bills go on without them from the next one. Their first name.
  ///
  /// In en, this message translates to:
  /// **'Repeating bills go on without {name} from the next one.'**
  String momentRippleBillsLeave(String name);

  /// Plan 072 thread 3, receipt ink: under a list line a receipt scan ticked off, faint; tapping it opens the receipt's expense.
  ///
  /// In en, this message translates to:
  /// **'Ticked by the receipt'**
  String get listItemTickedByReceipt;

  /// Screen reader hint on the 'Ticked by the receipt' line: what a tap does.
  ///
  /// In en, this message translates to:
  /// **'Open the expense'**
  String get listItemReceiptOpen;

  /// Plan 072 thread 6: under a chore turn passed to the reader because a housemate is away; {day} is the weekday of their last day away (within the week).
  ///
  /// In en, this message translates to:
  /// **'{name}’s away, this one’s yours till {day}.'**
  String momentAwayHandedDay(String name, String day);

  /// As momentAwayHandedDay, when the last day away is more than a week ahead: {date} is a short date ("12 Dec").
  ///
  /// In en, this message translates to:
  /// **'{name}’s away, this one’s yours till {date}.'**
  String momentAwayHandedDate(String name, String date);

  /// Plan 072 thread 6: said once on Chores to someone back from time away during which their turns were passed on.
  ///
  /// In en, this message translates to:
  /// **'Your turns are yours again.'**
  String get momentAwayBack;

  /// Error text: the app asked the server for something it does not know because the server is older.
  ///
  /// In en, this message translates to:
  /// **'This server runs an older mitlist than the app. Ask whoever runs it to update it.'**
  String get errorServerOlder;

  /// Error text: the server refused something because the app is older than it.
  ///
  /// In en, this message translates to:
  /// **'This server runs a newer mitlist than the app. Update the app.'**
  String get errorAppOlder;

  /// About page, under the server's name.
  ///
  /// In en, this message translates to:
  /// **'Older than this app, so some things are missing until it is updated'**
  String get serverOlderNote;

  /// About page, under the server's name.
  ///
  /// In en, this message translates to:
  /// **'Newer than this app: update the app'**
  String get serverAppOlderNote;

  /// Page opened by a link or QR code of another mitlist server.
  ///
  /// In en, this message translates to:
  /// **'Use {host}?'**
  String connectTitle(String host);

  /// Connect page: the link was an invite.
  ///
  /// In en, this message translates to:
  /// **'You’re invited to a household there.'**
  String get connectInvite;

  /// Connect page: {current} is the server the app uses now.
  ///
  /// In en, this message translates to:
  /// **'This is a mitlist server. The app will use it instead of {current}.'**
  String connectBody(String current);

  /// Connect page, when the app has no server yet.
  ///
  /// In en, this message translates to:
  /// **'This is a mitlist server. The app will use it.'**
  String get connectBodyFirst;

  /// Connect page, for someone signed in with an account.
  ///
  /// In en, this message translates to:
  /// **'You are signed out of {current} on this phone. What you have there stays there.'**
  String connectSignedIn(String current);

  /// Connect page, for a guest.
  ///
  /// In en, this message translates to:
  /// **'You use {current} without an account, so you can’t get back to your lists there afterwards.'**
  String connectGuest(String current);

  /// Connect page: the server has no https.
  ///
  /// In en, this message translates to:
  /// **'The phone app only uses addresses that start with https://. Open {url} in your phone’s browser instead.'**
  String connectNeedsHttps(String url);

  /// Connect page: the one solid button.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get connectButton;

  /// Page on a self-hosted server's web app with a QR code for the phone app; also its row on About.
  ///
  /// In en, this message translates to:
  /// **'mitlist on your phone'**
  String get connectPhoneTitle;

  /// Above the QR code.
  ///
  /// In en, this message translates to:
  /// **'Get the mitlist app from the App Store or Google Play. Then scan this with your phone’s camera.'**
  String get connectPhoneScan;

  /// Above the QR code, on a server without https.
  ///
  /// In en, this message translates to:
  /// **'Scan this with your phone’s camera to open mitlist in its browser. The phone app needs an address that starts with https://.'**
  String get connectPhoneScanHttp;

  /// The same page opened on the phone itself.
  ///
  /// In en, this message translates to:
  /// **'Get the mitlist app from the App Store or Google Play, then come back here and open it. It will use this server.'**
  String get connectPhoneHere;

  /// The quiet way on from the page above.
  ///
  /// In en, this message translates to:
  /// **'Continue in the browser'**
  String get connectStayInBrowser;

  /// Server picker: scan the QR code of a server.
  ///
  /// In en, this message translates to:
  /// **'Scan a code'**
  String get serverScanButton;

  /// Page for the person who runs the server.
  ///
  /// In en, this message translates to:
  /// **'Your server'**
  String get serverStatusTitle;

  /// Server page, top line.
  ///
  /// In en, this message translates to:
  /// **'All is well.'**
  String get serverStatusAllWell;

  /// Server page, top line.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{One thing needs you.} other{{count} things need you.}}'**
  String serverStatusToLookAt(int count);

  /// Server page, under the top line.
  ///
  /// In en, this message translates to:
  /// **'Only you see this page.'**
  String get serverStatusOnlyYou;

  /// Server page: loading failed.
  ///
  /// In en, this message translates to:
  /// **'Could not ask the server.'**
  String get serverStatusFailed;

  /// Server page button.
  ///
  /// In en, this message translates to:
  /// **'Back up now'**
  String get serverBackupNow;

  /// Toast.
  ///
  /// In en, this message translates to:
  /// **'Backup started.'**
  String get serverBackupStarted;

  /// Toast.
  ///
  /// In en, this message translates to:
  /// **'The backup could not start. Run ./mitlist backup on the server: it says why.'**
  String get serverBackupRefused;

  /// Server page row.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get serverCheckAddress;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'People open mitlist at {url}.'**
  String serverAddressOk(String url);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'The server cannot open {url} itself. If it opens on a phone without Wi-Fi, all is well. If not, check MITLIST_URL.'**
  String serverAddressUnreachable(String url);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Something else answers at {url}. Check MITLIST_URL and where the address points.'**
  String serverAddressOther(String url);

  /// Server page row.
  ///
  /// In en, this message translates to:
  /// **'HTTPS'**
  String get serverCheckHttps;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Off. The phone app, the camera and notifications need it. Tailscale is the quickest way.'**
  String get serverHttpsNone;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'The certificate is not valid. Look at the proxy or tunnel that makes it.'**
  String get serverHttpsBad;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{The certificate ends tomorrow and was not renewed. Look at what makes it.} other{The certificate ends in {days} days and was not renewed. Look at what makes it.}}'**
  String serverHttpsSoon(int days);

  /// Server page row.
  ///
  /// In en, this message translates to:
  /// **'Live updates'**
  String get serverCheckLive;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Changes reach other phones at once.'**
  String get serverLiveOk;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'The proxy in front holds changes back. Turn its response buffering off.'**
  String get serverLiveBuffered;

  /// Server page row.
  ///
  /// In en, this message translates to:
  /// **'Database'**
  String get serverCheckDatabase;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Working, {size}.'**
  String serverDatabaseOk(String size);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Not working. Run ./mitlist doctor on the server.'**
  String get serverDatabaseDown;

  /// Server page row.
  ///
  /// In en, this message translates to:
  /// **'Photos and disk'**
  String get serverCheckStorage;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'{size} free.'**
  String serverStorageOk(String size);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Only {size} free. Make some room on the server.'**
  String serverStorageLow(String size);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'In your S3 storage.'**
  String get serverStorageS3;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Photos cannot be saved. Run ./mitlist doctor on the server.'**
  String get serverStorageOff;

  /// Server page row.
  ///
  /// In en, this message translates to:
  /// **'Backups'**
  String get serverCheckBackup;

  /// {when} is a date and time.
  ///
  /// In en, this message translates to:
  /// **'Last one {when}, {size}. Copy the backups folder to another machine now and then.'**
  String serverBackupOk(String when, String size);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Being made now.'**
  String get serverBackupRunning;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'None yet. The first is made tonight.'**
  String get serverBackupNone;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'The last one is from {when}. Make one now to see what is wrong.'**
  String serverBackupOld(String when);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'The last one failed. Run ./mitlist backup on the server: it says why.'**
  String get serverBackupFailed;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Off. Nothing would be left if the disk broke.'**
  String get serverBackupOff;

  /// Server page row.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get serverCheckVersion;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'{version}, the newest.'**
  String serverVersionCurrent(String version);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'{version}. {latest} is out: run ./mitlist update on the server.'**
  String serverVersionNewer(String version, String latest);

  /// Server page row.
  ///
  /// In en, this message translates to:
  /// **'Clock'**
  String get serverCheckClock;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'{minutes, plural, =1{One minute off, so sign-ins and reminders go wrong. Turn on automatic time on the server.} other{{minutes} minutes off, so sign-ins and reminders go wrong. Turn on automatic time on the server.}}'**
  String serverClockWrong(int minutes);

  /// Server page row.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get serverCheckMail;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Off. A forgotten password can only be reset on the server.'**
  String get serverMailOff;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'The mail server refuses. Check the SMTP lines in .env.'**
  String get serverMailFailed;

  /// Server page row.
  ///
  /// In en, this message translates to:
  /// **'Phone notifications'**
  String get serverCheckPhonePush;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Off. PUSH_RELAY_URL in .env turns them on, the guide says how.'**
  String get serverPhonePushOff;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'The relay does not answer right now. Nothing to do unless it lasts.'**
  String get serverPhonePushDown;

  /// Server page row.
  ///
  /// In en, this message translates to:
  /// **'Browser notifications'**
  String get serverCheckWebPush;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Off until there is HTTPS.'**
  String get serverNeedsHttps;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'No email has gone out since {when}. {why}'**
  String serverMailDown(String when, String why);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Notifications have not gone out since {when}. {why}'**
  String serverPushDown(String when, String why);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Photos have not been saved since {when}. {why}'**
  String serverStorageDown(String when, String why);

  /// Server page row.
  ///
  /// In en, this message translates to:
  /// **'Google and Apple'**
  String get serverCheckSignin;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Nobody can sign in with {provider} since {when}. {why}'**
  String serverSigninDown(String provider, String when, String why);

  /// Server page row: whether people get into the app.
  ///
  /// In en, this message translates to:
  /// **'Getting in'**
  String get serverCheckPeople;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Since {when} hardly anyone gets in as a guest. Try it on a phone.'**
  String serverPeopleGuests(String when);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Since {when} hardly anyone gets signed in. Try it yourself.'**
  String serverPeopleSignin(String when);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Since {when} hardly anyone gets through with an emailed code. Check that email arrives, also under spam.'**
  String serverPeopleCodes(String when);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Since {when} hardly any photo arrives. Try adding one.'**
  String serverPeoplePhotos(String when);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Since {when} hardly any notification reaches a phone. Run ./mitlist doctor on the server.'**
  String serverPeoplePushes(String when);

  /// Server page row: work the server does by itself (reminders, clean-up).
  ///
  /// In en, this message translates to:
  /// **'Work it does by itself'**
  String get serverCheckJobs;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code). {job} is a technical name such as chore-reminder.
  ///
  /// In en, this message translates to:
  /// **'{job} has not worked since {when}. The server\'s log says why.'**
  String serverJobFailing(String job, String when);

  /// Server page row: smaller outside services.
  ///
  /// In en, this message translates to:
  /// **'Other services'**
  String get serverCheckHelpers;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'New guests cannot be checked since {when}, so none can start. {why}'**
  String serverHelperGuestCheck(String when, String why);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Some recipe links cannot be read since {when}. {why}'**
  String serverHelperRecipes(String when, String why);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'No exchange rates since {when}. {why}'**
  String serverHelperRates(String when, String why);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Error reports have not arrived since {when}. {why}'**
  String serverHelperReports(String when, String why);

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'iPhone widgets are not refreshed since {when}. {why}'**
  String serverHelperWidgets(String when, String why);

  /// Server page, after "since {when}.": why and what to do.
  ///
  /// In en, this message translates to:
  /// **'Its key or password is not accepted: put a new one in .env.'**
  String get serverWhyKey;

  /// Server page, after "since {when}.": why and what to do.
  ///
  /// In en, this message translates to:
  /// **'The account there is paused or not allowed to do this: look at it.'**
  String get serverWhyAccount;

  /// Server page, after "since {when}.": why.
  ///
  /// In en, this message translates to:
  /// **'Its limit is used up, or the disk is full.'**
  String get serverWhyLimit;

  /// Server page, after "since {when}.": why.
  ///
  /// In en, this message translates to:
  /// **'It does not answer. Nothing to do unless it lasts.'**
  String get serverWhySilent;

  /// Server page, after "since {when}.": what to do.
  ///
  /// In en, this message translates to:
  /// **'Run ./mitlist doctor on the server.'**
  String get serverWhyDoctor;

  /// Server page row.
  ///
  /// In en, this message translates to:
  /// **'New accounts'**
  String get serverCheckSignup;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Anyone who can open the address can make one.'**
  String get serverSignupOpen;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Only for people someone invited.'**
  String get serverSignupInvite;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Nobody new can make one.'**
  String get serverSignupClosed;

  /// Server page: the thing in this row works.
  ///
  /// In en, this message translates to:
  /// **'On.'**
  String get serverCheckOn;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Off.'**
  String get serverCheckOff;

  /// Server page: a row's line (backend/internal/selfhost/checks.go names the code).
  ///
  /// In en, this message translates to:
  /// **'Could not be checked right now.'**
  String get serverCheckUnknown;

  /// Outbox op label: thank a housemate for a chore they did
  ///
  /// In en, this message translates to:
  /// **'Say thanks'**
  String get outboxOpThankForChore;

  /// The note on the Chores tab of a household without chores; common chores to press stand under it.
  ///
  /// In en, this message translates to:
  /// **'What needs doing at your place?'**
  String get choreNoteEmpty;

  /// The note on the Chores tab: what is the reader’s today. {chores} is one or more chores by name ("Take out the bins and Clean the kitchen"), each a name somebody typed: keep a sentence that fits any name.
  ///
  /// In en, this message translates to:
  /// **'You’ve got {chores} today.'**
  String choreNoteMine(String chores);

  /// The same once the reader has done something today and more than one chore is left.
  ///
  /// In en, this message translates to:
  /// **'You’ve still got {chores}.'**
  String choreNoteStill(String chores);

  /// The same once the reader has done something today and one chore is left.
  ///
  /// In en, this message translates to:
  /// **'Just {chores} left.'**
  String choreNoteJust(String chores);

  /// The note once the reader has done everything that was theirs today.
  ///
  /// In en, this message translates to:
  /// **'That’s you done for today.'**
  String get choreNoteFinished;

  /// The note when nothing is the reader’s today, but something is a housemate’s or anyone’s.
  ///
  /// In en, this message translates to:
  /// **'Nothing for you today.'**
  String get choreNoteNothing;

  /// The note when nobody has anything to do today.
  ///
  /// In en, this message translates to:
  /// **'Nothing to do today.'**
  String get choreNoteCalm;

  /// What a housemate has today.
  ///
  /// In en, this message translates to:
  /// **'{name}’s got {chores}.'**
  String choreNoteHas(String name, String chores);

  /// A housemate is doing this chore right now (they have ticked the first of its subtasks).
  ///
  /// In en, this message translates to:
  /// **'{name}’s on {chores} now.'**
  String choreNoteOn(String name, String chores);

  /// What a housemate has done today. A "Thanks" button stands after it.
  ///
  /// In en, this message translates to:
  /// **'{name} did {chores}.'**
  String choreNoteDid(String name, String chores);

  /// A housemate has no chore today.
  ///
  /// In en, this message translates to:
  /// **'{name}’s got nothing today.'**
  String choreNoteFree(String name);

  /// Chores that are nobody’s in particular, today.
  ///
  /// In en, this message translates to:
  /// **'Anyone can take {chores}.'**
  String choreNoteAnyone(String chores);

  /// A housemate’s chores that are the reader’s while they are away. {day} is a weekday name.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{name}’s away till {day}, so {chores} is with you.} other{{name}’s away till {day}, so {chores} are with you.}}'**
  String choreNoteAwayDay(int count, String name, String day, String chores);

  /// The same with a date ("30 Dec") when it is a week or more away.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{name}’s away till {date}, so {chores} is with you.} other{{name}’s away till {date}, so {chores} are with you.}}'**
  String choreNoteAwayDate(int count, String name, String date, String chores);

  /// A big household: how many of the housemates’ chores of today are still to do and how many are done.
  ///
  /// In en, this message translates to:
  /// **'Everyone else: {open} to do, {done} done.'**
  String choreNoteOthers(int open, int done);

  /// The same while none of them is done yet.
  ///
  /// In en, this message translates to:
  /// **'Everyone else: {open} to do.'**
  String choreNoteOthersOpen(int open);

  /// The same once all of them are done.
  ///
  /// In en, this message translates to:
  /// **'Everyone else is done.'**
  String get choreNoteOthersDone;

  /// The same when none of them has a chore today.
  ///
  /// In en, this message translates to:
  /// **'Everyone else has nothing today.'**
  String get choreNoteOthersFree;

  /// A housemate has thanked the reader for a chore they did; a small drawn heart stands after it, so no full stop.
  ///
  /// In en, this message translates to:
  /// **'{name} says thanks for {chores}'**
  String choreNoteThanks(String name, String chores);

  /// Joins the last two chores of a list; those before are joined with commas ("A, B and C"). {sound} is "i" when {last} begins with an i sound, which Spanish needs ("y" becomes "e"); other languages leave it out.
  ///
  /// In en, this message translates to:
  /// **'{first} and {last}'**
  String choreNoteAnd(String first, String last, String sound);

  /// The end of a long list of chores in the note, pressed to see the rest: "A, B, C and 4 more". {count} is at least 2.
  ///
  /// In en, this message translates to:
  /// **'{count} more'**
  String choreNoteMore(int count);

  /// Under the note until the person has crossed off their first chore.
  ///
  /// In en, this message translates to:
  /// **'Tap to cross off. Drag to hand over. Hold for more.'**
  String get choreNoteHint;

  /// The same for somebody who lives alone.
  ///
  /// In en, this message translates to:
  /// **'Tap to cross off. Hold for more.'**
  String get choreNoteHintAlone;

  /// Button after "Ana did Clean the bathroom.": thanks her for it.
  ///
  /// In en, this message translates to:
  /// **'Thanks'**
  String get choreThanks;

  /// What a screen reader calls the heart of a done chore.
  ///
  /// In en, this message translates to:
  /// **'Thank {name} for {chore}'**
  String choreThanksFor(String name, String chore);

  /// What a screen reader says after a chore whose subtasks are partly ticked ("1/3" beside its name).
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} subtasks done'**
  String choreNoteParts(int done, int total);

  /// A screen reader’s way of dragging a chore onto a housemate.
  ///
  /// In en, this message translates to:
  /// **'Give it to {name}'**
  String choreNoteGive(String name);

  /// Button under the subtasks of a chore on the note: opens everything about its turn. Also what a long press does.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get choreNoteOpen;

  /// Chores note, under the sentences: several chores have waited a while. A button beside it starts again from today.
  ///
  /// In en, this message translates to:
  /// **'It’s piled up a bit.'**
  String get chorePiled;

  /// Done lately: a housemate did it although it was somebody else’s turn. “Ana, for Jonas”.
  ///
  /// In en, this message translates to:
  /// **'{name}, for {other}'**
  String choreDidFor(String name, String other);

  /// Done lately: a housemate did it although it was the reader’s turn.
  ///
  /// In en, this message translates to:
  /// **'{name}, for you'**
  String choreDidForYou(String name);

  /// Done lately: the reader did it although it was a housemate’s turn.
  ///
  /// In en, this message translates to:
  /// **'You, for {other}'**
  String choreYouDidFor(String other);

  /// For a screen reader: the hearts on a chore the reader did. {names} is a list of first names.
  ///
  /// In en, this message translates to:
  /// **'Thanks from {names}'**
  String choreThanksFrom(String names);

  /// Done lately, before anything was done.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet.'**
  String get choreLatelyEmpty;

  /// Why a turn is the reader's: it goes round
  ///
  /// In en, this message translates to:
  /// **'It goes round, and now it’s you.'**
  String get choreWhyRoundYou;

  /// Under Coming up on the Chores tab, when no other chore is planned
  ///
  /// In en, this message translates to:
  /// **'Nothing else coming up.'**
  String get choreComingEmpty;

  /// Who does a chore, when it is one person's and that is the reader. See choreWhoAlways.
  ///
  /// In en, this message translates to:
  /// **'Always you'**
  String get choreWhoAlwaysYou;

  /// The day of the bins, in the sheet a chore is written down in; {day} is a weekday ("Thursday"), or short ones joined ("Mon and Thu").
  ///
  /// In en, this message translates to:
  /// **'Put out on {day}'**
  String chorePutOutOn(String day);

  /// Starts the line of a chore's supplies: "Supplies: Sponges, Bin bags".
  ///
  /// In en, this message translates to:
  /// **'Supplies:'**
  String get choreSuppliesLead;

  /// The plus at the end of a chore's supplies, for screen readers.
  ///
  /// In en, this message translates to:
  /// **'Add a supply'**
  String get choreAddSupply;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['de', 'en', 'es', 'fr', 'nl'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
    case 'es':
      return AppLocalizationsEs();
    case 'fr':
      return AppLocalizationsFr();
    case 'nl':
      return AppLocalizationsNl();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
