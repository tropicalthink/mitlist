package repositories

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/choreschedule"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// UserRepo is the interface for user repository operations.
type UserRepo interface {
	// UpdateProfile saves how a person is shown and what they chose.
	UpdateProfile(ctx context.Context, user *models.User, with ProfileEdit) error
	CreateGuest(ctx context.Context, user *models.User, timeZone string, session ...trip.Statement) error
	Create(ctx context.Context, user *models.User) error
	GetByID(ctx context.Context, id uuid.UUID) (*models.User, error)
	GetByAccessToken(ctx context.Context, id uuid.UUID, jti string, issuedAt time.Time) (*models.User, bool, error)
	ProvesAccess(id uuid.UUID, jti string, issuedAt time.Time) trip.Statement
	GetByEmail(ctx context.Context, email string) (*models.User, error)
	GetByOAuth(ctx context.Context, provider, providerUserID string) (*models.User, error)
	Update(ctx context.Context, user *models.User) error
	SoftDelete(ctx context.Context, id uuid.UUID) ([]EndedMembership, error)
	TouchGuestActivity(ctx context.Context, id uuid.UUID) error
	TouchActivity(ctx context.Context, id uuid.UUID) error
	SetLanguage(ctx context.Context, id uuid.UUID, language *string) error
	// HouseholdIDs lists the households the user lives in now.
	HouseholdIDs(ctx context.Context, id uuid.UUID) ([]uuid.UUID, error)
	// SetTimeZone stores the IANA zone the user's device reported.
	SetTimeZone(ctx context.Context, id uuid.UUID, zone string) error
	ReactivateGuest(ctx context.Context, id uuid.UUID) error
	List(ctx context.Context, limit, offset int) ([]models.User, error)
}

// AuthRepo is the interface for auth repository operations.
type AuthRepo interface {
	CreateOAuthAccount(ctx context.Context, account *models.OAuthAccount) error
	GetOAuthByProviderID(ctx context.Context, provider, providerUserID string) (*models.OAuthAccount, error)
	GetPasswordResetToken(ctx context.Context, token string) (*models.PasswordResetToken, error)
	ConsumeToken(ctx context.Context, id uuid.UUID) error
	ConsumePasswordReset(ctx context.Context, tokenHash, passwordHash string) (uuid.UUID, error)
	UpdatePasswordAndRevokeSessions(ctx context.Context, userID uuid.UUID, passwordHash string) error
	CreateUnprovenUser(ctx context.Context, user *models.User) error
	UpgradeGuestUnproven(ctx context.Context, guestID uuid.UUID, email, passwordHash, firstName, lastName string) (*models.User, error)
	IsEmailUnproven(ctx context.Context, userID uuid.UUID) (bool, error)
	PendingClaims(ctx context.Context, email string) ([]models.EmailClaim, error)
	ConsumeEmailVerification(ctx context.Context, tokenHash string, claimID uuid.UUID) (uuid.UUID, error)
	ReserveLoginAttempt(ctx context.Context, identifier string, limit int, window time.Duration) (bool, error)
	ReserveLoginAttempts(ctx context.Context, limits ...LoginLimit) (bool, error)
	ClearLoginAttempts(ctx context.Context, identifiers ...string) error
	CreatePushSubscription(ctx context.Context, sub *models.PushSubscription) error
	ListPushSubscriptionsByUser(ctx context.Context, userID uuid.UUID) ([]models.PushSubscription, error)
	ListPushSubscriptionsByUserIDs(ctx context.Context, userIDs []uuid.UUID) (map[uuid.UUID][]models.PushSubscription, error)
	DeletePushSubscription(ctx context.Context, id uuid.UUID) error
	SaveDeviceToken(ctx context.Context, userID uuid.UUID, platform, token string, relayKey []byte) (*models.DeviceToken, error)
	ListDeviceTokensByUser(ctx context.Context, userID uuid.UUID) ([]models.DeviceToken, error)
	ListDeviceTokensByUserIDs(ctx context.Context, userIDs []uuid.UUID) (map[uuid.UUID][]models.DeviceToken, error)
	DeleteDeviceToken(ctx context.Context, userID, id uuid.UUID) error
	CreateOAuthHandoff(ctx context.Context, codeHash string, userID uuid.UUID, expiresAt time.Time) error
	ConsumeOAuthHandoff(ctx context.Context, codeHash string) (uuid.UUID, error)
}

// IntegrationCredentialRepo is the persistence contract for revocable,
// group-scoped bearer credentials.
type IntegrationCredentialRepo interface {
	Create(ctx context.Context, credential *models.IntegrationCredential, tokenHash string) error
	ListByUser(ctx context.Context, userID uuid.UUID) ([]models.IntegrationCredential, error)
	GetActiveByHash(ctx context.Context, tokenHash string) (*models.IntegrationCredential, error)
	TouchLastUsed(ctx context.Context, id uuid.UUID, ip, userAgent string) error
	Revoke(ctx context.Context, userID, id uuid.UUID) error
	GetByID(ctx context.Context, userID, id uuid.UUID) (*models.IntegrationCredential, error)
	ReplaceWidgetCredential(ctx context.Context, credential *models.IntegrationCredential, tokenHash string) error
	RevokeWidgetCredential(ctx context.Context, userID uuid.UUID, deviceID string) error
}

// BillingRepo is the interface for premium subscription operations.
type BillingRepo interface {
	UpsertSubscription(ctx context.Context, s *models.BillingSubscription) (*models.BillingSubscription, error)
	SupersedeSubscription(ctx context.Context, provider, providerSubscriptionID string, supersededAt time.Time) error
	GetSubscriptionByProviderID(ctx context.Context, provider, providerSubscriptionID string) (*models.BillingSubscription, error)
	ListRenewingPolarSubscriptionsOfDeletedOwners(ctx context.Context) ([]string, error)
	MarkCancelAtPeriodEnd(ctx context.Context, provider, providerSubscriptionID string) error
	GetLiveSubscriptionForUser(ctx context.Context, userID uuid.UUID) (*models.BillingSubscription, error)
	SetPrimaryGroupForUser(ctx context.Context, userID, groupID uuid.UUID) (*models.BillingSubscription, error)
	GetGroupCoverage(ctx context.Context, groupID uuid.UUID) (bool, *string, error)
	CountGroupMembers(ctx context.Context, groupID uuid.UUID) (int, error)
	MarkWebhookEventProcessed(ctx context.Context, id, provider, eventType string) (bool, error)
	DeleteWebhookEventsBefore(ctx context.Context, cutoff time.Time) (int64, error)
	UpsertSupporterPurchase(ctx context.Context, p *models.SupporterPurchase) (*models.SupporterPurchase, error)
	GetSupporterPurchaseByProviderID(ctx context.Context, provider, providerOrderID string) (*models.SupporterPurchase, error)
	GetPaidSupporterPurchaseForUser(ctx context.Context, userID uuid.UUID) (*models.SupporterPurchase, error)
}

// GroupRepo is the interface for group repository operations.
type GroupRepo interface {
	CreateGroup(ctx context.Context, group *models.Group) error
	GetGroupByID(ctx context.Context, id uuid.UUID) (*models.Group, error)
	GetGroupByIDForUser(ctx context.Context, id, userID uuid.UUID) (*models.Group, error)
	ListGroupsByUser(ctx context.Context, userID uuid.UUID, limit, offset int) ([]models.Group, error)
	UpdateGroup(ctx context.Context, group *models.Group) error
	// SetTimeZone gives a household its own IANA time zone.
	SetTimeZone(ctx context.Context, groupID uuid.UUID, zone string) error
	// HouseholdTimeZone is the IANA zone a household's days are counted in:
	// its own, else the one most members' devices report, else UTC.
	HouseholdTimeZone(ctx context.Context, groupID uuid.UUID) (string, error)
	// HasMoneyRecords reports whether a household has recorded any expense,
	// settlement or recurring expense, all of which count in its currency.
	HasMoneyRecords(ctx context.Context, groupID uuid.UUID) (bool, error)
	// DeleteGroup deletes a household whose last member is lastMember, and
	// answers its files; ErrOthersLiveHere while anyone else lives there.
	DeleteGroup(ctx context.Context, id, lastMember uuid.UUID) ([]string, error)
	CreateMembership(ctx context.Context, m *models.GroupMembership) error
	GetMembership(ctx context.Context, groupID, userID uuid.UUID) (*models.GroupMembership, error)
	UpdateMembership(ctx context.Context, m *models.GroupMembership) error
	// ChangeMember decides about someone's place in a household, held while
	// it does, and saves it with everything that goes with it.
	ChangeMember(ctx context.Context, q MemberQuestion, decide func(HouseholdNow) (MemberChange, error)) (passed []uuid.UUID, err error)
	// Join lets someone into the household an invite code opens.
	Join(ctx context.Context, code string, userID uuid.UUID, may func(InvitedInto) error) (*Joined, error)
	// ViewInvite is what an invite code opens, as its preview shows it.
	ViewInvite(ctx context.Context, code string, reader *uuid.UUID) (*InviteView, error)
	// ListMemberStanding is the active members in move-in order (D-82).
	ListMemberStanding(ctx context.Context, groupID uuid.UUID) ([]models.MemberStanding, error)
	// GetPastMembership is a former member's ended membership; pgx.ErrNoRows
	// for someone who never lived there or still does.
	GetPastMembership(ctx context.Context, groupID, userID uuid.UUID) (*models.PastMembership, error)
	// RecordHouseholdChange keeps a change to the household for the feed.
	RecordHouseholdChange(ctx context.Context, c models.HouseholdChange) error
	// CreateHousehold saves a new group with its first member, both or neither.
	CreateHousehold(ctx context.Context, group *models.Group, first *models.GroupMembership) error
	// SaveGroup is UpdateGroup with what goes with it, all or nothing.
	SaveGroup(ctx context.Context, group *models.Group, with GroupEdit) error
	// ListFormerHouseholds is where a person used to live and has money.
	ListFormerHouseholds(ctx context.Context, userID uuid.UUID) ([]models.FormerHousehold, error)
	// ListMoneyPeople names who a person has money with in a household.
	ListMoneyPeople(ctx context.Context, groupID, userID uuid.UUID) ([]models.MoneyPerson, error)
	CreateInvite(ctx context.Context, invite *models.GroupInvite) error
	GetInviteByCode(ctx context.Context, code string) (*models.GroupInvite, error)
	ListMembershipsByGroup(ctx context.Context, groupID uuid.UUID) ([]models.GroupMembership, error)
	ListMemberProfilesByGroup(ctx context.Context, groupID uuid.UUID) ([]models.GroupMemberProfile, error)
	// ListMemberEmailsByGroup returns, by user, the address and app language
	// of the members of a group whose address is confirmed. Used by the email
	// notification channel.
	ListMemberEmailsByGroup(ctx context.Context, groupID uuid.UUID) (map[uuid.UUID]models.MemberEmail, error)
}

// CheckedItemRef is a list item BulkMarkItemsChecked ticked, with the list
// and household it belongs to.
type CheckedItemRef struct {
	ItemID  uuid.UUID
	ListID  uuid.UUID
	GroupID uuid.UUID
}

// ListRepo is the interface for list repository operations.
type ListRepo interface {
	CreateList(ctx context.Context, list *models.List) error
	GetListByID(ctx context.Context, id uuid.UUID) (*models.List, error)
	GetListsByIDs(ctx context.Context, ids []uuid.UUID) ([]models.List, error)
	ListListsByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.List, error)
	ListCardsByListIDs(ctx context.Context, listIDs []uuid.UUID, perList int) (map[uuid.UUID]models.ListCard, error)
	UpdateList(ctx context.Context, list *models.List) error
	// SetListReminder sets (or clears, with nil) the list's one-time reminder
	// and resets its delivery state so a new time fires again.
	SetListReminder(ctx context.Context, id uuid.UUID, remindAt *time.Time) error
	HardDeleteList(ctx context.Context, id uuid.UUID) ([]uuid.UUID, error)
	SetListArchived(ctx context.Context, id, actorID uuid.UUID, archived bool) error
	CreateItem(ctx context.Context, item *models.ListItem) error
	CreateItems(ctx context.Context, items []models.ListItem) error
	// CreateListWithItems saves a new list and what is on it, all or nothing.
	CreateListWithItems(ctx context.Context, list *models.List, items []models.ListItem) error
	BulkMarkItemsChecked(ctx context.Context, userID uuid.UUID, itemIDs []uuid.UUID) ([]CheckedItemRef, error)
	GetItemByID(ctx context.Context, id uuid.UUID) (*models.ListItem, error)
	GetItemEvenDeleted(ctx context.Context, id uuid.UUID) (*models.ListItem, error)
	GetOpenItemByListNameUnit(ctx context.Context, listID uuid.UUID, name, unit string) (*models.ListItem, error)
	ListItemsByList(ctx context.Context, listID uuid.UUID, limit, offset int) ([]models.ListItem, error)
	ListItemsByListIDs(ctx context.Context, listIDs []uuid.UUID) (map[uuid.UUID][]models.ListItem, error)
	ListStates(ctx context.Context, groupID uuid.UUID, limit int) (map[uuid.UUID]ListState, error)
	OpenItemsOfNewestLists(ctx context.Context, groupID uuid.UUID, newest, window, show int) (map[uuid.UUID]models.OpenListItems, error)
	UpdateItem(ctx context.Context, item *models.ListItem) error
	UpdateItemFields(ctx context.Context, before, after *models.ListItem) error
	ChangeItemsAhead(ctx context.Context, by uuid.UUID, changes []*ItemChange, first ...trip.Statement) (map[uuid.UUID]models.List, error)
	AddAmountByName(ctx context.Context, add *models.ListItem, check func(*models.ListItem) error) (*models.ListItem, bool, error)
	AddAmounts(ctx context.Context, batch, userID, listID uuid.UUID, adds []models.ListItem, words GroceryWords, check func(*models.ListItem) error) (added []AddedAmount, again bool, err error)
	RemoveAmountByName(ctx context.Context, listID uuid.UUID, name, unit string, amount float64, may func(*models.List) error) (*models.ListItem, bool, error)
	HardDeleteItem(ctx context.Context, id uuid.UUID) error
	SoftDeleteItem(ctx context.Context, id uuid.UUID) error
	SoftDeleteItemsByList(ctx context.Context, listID uuid.UUID, onlyChecked bool) ([]uuid.UUID, error)
	// RestoreItem undoes a soft delete of an item of listID. restored is false
	// when the item was not deleted (idempotent repeat); pgx.ErrNoRows when the
	// list has no such item.
	RestoreItem(ctx context.Context, listID, id uuid.UUID) (item *models.ListItem, restored bool, err error)
	BatchUpdateItemPositions(ctx context.Context, items []models.ListItem) error
	ClaimItem(ctx context.Context, listID, id, userID uuid.UUID) error
	UnclaimItem(ctx context.Context, listID, id, actorID uuid.UUID) error
	CreateShoppingLocation(ctx context.Context, location *models.ShoppingLocation) error
	ListShoppingLocationsByGroup(ctx context.Context, groupID uuid.UUID) ([]models.ShoppingLocation, error)
	CreateProduct(ctx context.Context, product *models.Product) error
	ListProductsByGroup(ctx context.Context, groupID uuid.UUID) ([]models.Product, error)
	SearchProducts(ctx context.Context, groupID uuid.UUID, query string, limit int) ([]models.Product, error)
	CostSummary(ctx context.Context, listID uuid.UUID) (totalCents int, equalShareCents int, userContributions map[uuid.UUID]int, err error)
}

// MealPlanRepo is the interface for meal plan repository operations.
type MealPlanRepoIface interface {
	CreateMealPlan(ctx context.Context, mp *models.MealPlan) error
	GetMealPlanByID(ctx context.Context, id uuid.UUID) (*models.MealPlan, error)
	ListMealPlansByGroup(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.MealPlan, error)
	UpdateMealPlan(ctx context.Context, mp *models.MealPlan) error
	DeleteMealPlan(ctx context.Context, id uuid.UUID) error
	CreateMealPlanAhead(ctx context.Context, by uuid.UUID, mp *models.MealPlan) error
	UpdateMealPlanAhead(ctx context.Context, by, id uuid.UUID, patch models.MealPlanPatch) (*models.MealPlan, error)
	DeleteMealPlanAhead(ctx context.Context, by, id uuid.UUID) (*models.MealPlan, error)
}

// TemplateRepo is the interface for template repository operations.
type TemplateRepo interface {
	CreateChoreTemplate(ctx context.Context, ct *models.ChoreTemplate) error
	GetChoreTemplateByID(ctx context.Context, id uuid.UUID) (*models.ChoreTemplate, error)
	ListChoreTemplates(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.ChoreTemplate, error)
	UpdateChoreTemplate(ctx context.Context, ct *models.ChoreTemplate) error
	DeleteChoreTemplate(ctx context.Context, id uuid.UUID) error
}

// ChoreRepo is the interface for chore repository operations.
type ChoreRepo interface {
	CreateChore(ctx context.Context, chore *models.Chore) error
	GetChoreByID(ctx context.Context, id uuid.UUID) (*models.Chore, error)
	ListChoresByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.Chore, error)
	ListCurrentChoresByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.CurrentChore, string, error)
	GetChoreStats(ctx context.Context, choreID uuid.UUID) (*models.ChoreStats, error)
	GetChoreLoadByGroup(ctx context.Context, groupID uuid.UUID, since time.Time) ([]models.ChoreLoadEntry, error)
	RotationOf(ctx context.Context, groupID uuid.UUID) (*choreschedule.Household, error)
	RotationOfChore(ctx context.Context, choreID uuid.UUID) (*choreschedule.Household, error)
	ListMemberAway(ctx context.Context, groupID uuid.UUID, from time.Time) ([]models.MemberAway, error)
	ListAbsences(ctx context.Context, groupID uuid.UUID, from time.Time) (map[uuid.UUID][]choreschedule.DateRange, error)
	WhereaboutsOfChore(ctx context.Context, choreID uuid.UUID, from time.Time) (zone string, absences map[uuid.UUID][]choreschedule.DateRange, err error)
	ListEndedAwayOf(ctx context.Context, groupID, userID uuid.UUID, from, today time.Time) ([]models.MemberAway, error)
	SetMemberAway(ctx context.Context, groupID, userID uuid.UUID, days choreschedule.DateRange, news models.HouseholdChange, pick PickTurns) ([]uuid.UUID, error)
	ClearMemberAway(ctx context.Context, groupID, userID uuid.UUID) error
	UpdateChore(ctx context.Context, chore *models.Chore) error
	DeleteChore(ctx context.Context, id uuid.UUID) error
	SaveNewChore(ctx context.Context, chore *models.Chore, state *models.ChoreRotationState, first *models.ChoreAssignment) error
	GetRotationState(ctx context.Context, choreID uuid.UUID) (*models.ChoreRotationState, error)
	GetRotationStatesByChoreIDs(ctx context.Context, choreIDs []uuid.UUID) ([]models.ChoreRotationState, error)
	BulkUpdateRotationStates(ctx context.Context, states []models.ChoreRotationState) error
	GiveTurn(ctx context.Context, state *models.ChoreRotationState, turn *models.ChoreAssignment) error
	RecordExecution(ctx context.Context, turn *models.ChoreAssignment, completion *models.ChoreCompletion) error
	ListAssignments(ctx context.Context, choreID uuid.UUID, limit, offset int) ([]models.ChoreAssignment, error)
	UpdateAssignment(ctx context.Context, assignment *models.ChoreAssignment, change *models.ChoreTurnChange) error
	HandTurnOn(ctx context.Context, assignment *models.ChoreAssignment, state *models.ChoreRotationState, change *models.ChoreTurnChange) error
	UndoTurn(ctx context.Context, finished, successor *models.ChoreAssignment, state *models.ChoreRotationState) error
	CompleteAssignmentAndAdvance(ctx context.Context, assignmentID uuid.UUID, status string, completedAt time.Time, skipReason *string, completion *models.ChoreCompletion, nextState *models.ChoreRotationState, nextAssignment *models.ChoreAssignment, change *models.ChoreTurnChange) (bool, error)
	DeleteAssignment(ctx context.Context, id uuid.UUID) error
	TakeBackExecution(ctx context.Context, id uuid.UUID) error
	GetTurnOf(ctx context.Context, choreID, turnID uuid.UUID) (*models.ChoreAssignment, error)
	GiveThanks(ctx context.Context, choreID, turnID, from uuid.UUID) error
	TakeThanksBack(ctx context.Context, turnID, from uuid.UUID) error
	GetPendingAssignmentByChore(ctx context.Context, choreID uuid.UUID) (*models.ChoreAssignment, error)
	ListDueAssignmentsByGroup(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.ChoreAssignment, error)
	CreateSubtask(ctx context.Context, subtask *models.ChoreSubtask) error
	GetSubtaskByID(ctx context.Context, id uuid.UUID) (*models.ChoreSubtask, error)
	GetChoreOfSubtask(ctx context.Context, subtaskID uuid.UUID) (*models.Chore, error)
	ReorderSubtasks(ctx context.Context, choreID uuid.UUID, ids []uuid.UUID) error
	ListSubtasksByChore(ctx context.Context, choreID uuid.UUID) ([]models.ChoreSubtask, error)
	UpdateSubtask(ctx context.Context, id uuid.UUID, changes models.SubtaskChanges) (*models.ChoreSubtask, error)
	DeleteSubtask(ctx context.Context, id uuid.UUID) error
}

// FinanceRepoIface is the interface for finance repository operations.
type FinanceRepoIface interface {
	CreateExpense(ctx context.Context, e *models.Expense) error
	GetExpenseByID(ctx context.Context, id uuid.UUID) (*models.Expense, error)
	ExpenseHousehold(ctx context.Context, expenseID uuid.UUID) (*models.Group, []models.GroupMembership, error)
	ListExpensesByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.Expense, error)
	// ListExpensesInvolving is ListExpensesByGroup kept to what userID paid
	// or shares (a former member's own money, D-82).
	ListExpensesInvolving(ctx context.Context, groupID, userID uuid.UUID, limit, offset int) ([]models.Expense, error)
	ListAllExpensesByGroup(ctx context.Context, groupID uuid.UUID) ([]models.Expense, error)
	UpdateExpense(ctx context.Context, e *models.Expense, edit *models.ExpenseEdit) error
	DeleteExpense(ctx context.Context, id, deletedBy uuid.UUID) ([]uuid.UUID, error)
	CreateSplit(ctx context.Context, s *models.Split) error
	ListSplitsByExpense(ctx context.Context, expenseID uuid.UUID) ([]models.Split, error)
	ListSplitsByExpenseIDs(ctx context.Context, expenseIDs []uuid.UUID) ([]models.Split, error)
	UpdateSplit(ctx context.Context, s *models.Split) error
	DeleteSplit(ctx context.Context, expenseID, id uuid.UUID) error
	CreateSettlement(ctx context.Context, s *models.Settlement) error
	ListSettlementsByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.Settlement, error)
	// ListSettlementsInvolving is ListSettlementsByGroup kept to userID's own.
	ListSettlementsInvolving(ctx context.Context, groupID, userID uuid.UUID, limit, offset int) ([]models.Settlement, error)
	UpdateSettlementStatus(ctx context.Context, id uuid.UUID, status models.SettlementStatus, respondedAt time.Time) error
	DeleteSettlement(ctx context.Context, id uuid.UUID, status models.SettlementStatus) error
	CreateRecurringExpense(ctx context.Context, re *models.RecurringExpense) error
	GetRecurringExpenseByID(ctx context.Context, id uuid.UUID) (*models.RecurringExpense, error)
	RecurringExpenseHousehold(ctx context.Context, id uuid.UUID) (*models.Group, []models.GroupMembership, error)
	ListRecurringExpenses(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.RecurringExpense, error)
	ListRecurringExpensesByDateRange(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.RecurringExpense, error)
	ListExpensesByDateRange(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.Expense, error)
	UpdateRecurringExpense(ctx context.Context, re *models.RecurringExpense) error
	DeleteRecurringExpense(ctx context.Context, id uuid.UUID) error
	GetSplitByID(ctx context.Context, id uuid.UUID) (*models.Split, error)
	GetSettlementByID(ctx context.Context, id uuid.UUID) (*models.Settlement, error)
	CreateExpenseWithSplits(ctx context.Context, e *models.Expense, splits []models.Split) error
	CreateExpenseAhead(ctx context.Context, by uuid.UUID, e *models.Expense, splits []models.Split) error
	DeleteExpenseAhead(ctx context.Context, by, id uuid.UUID) (groupID uuid.UUID, freed []uuid.UUID, err error)
	UpdateExpenseWithSplits(ctx context.Context, e *models.Expense, splits []models.Split, edit *models.ExpenseEdit) error
	GetGroupBalanceAggregates(ctx context.Context, groupID uuid.UUID) ([]models.BalanceAggregate, error)
}

// RecipeRepoIface is the interface for recipe repository operations.
type RecipeRepoIface interface {
	CreateRecipe(ctx context.Context, rec *models.Recipe) error
	CreateRecipeWithContent(ctx context.Context, rec *models.Recipe, ingredients []models.RecipeIngredient, steps []models.RecipeStep) error
	GetRecipeByID(ctx context.Context, id uuid.UUID) (*models.Recipe, error)
	GetRecipesByIDs(ctx context.Context, ids []uuid.UUID) (map[uuid.UUID]*models.Recipe, error)
	GetReadableRecipesOfMeals(ctx context.Context, userID, groupID uuid.UUID, from, to time.Time) (map[uuid.UUID]*models.Recipe, error)
	ListRecipes(ctx context.Context, userID uuid.UUID, filter RecipeFilter) ([]models.Recipe, error)
	ListDistinctTags(ctx context.Context, userID uuid.UUID, groupID *uuid.UUID, limit int) ([]models.RecipeTagCount, error)
	GetSharedRecipe(ctx context.Context, token string) (*models.Recipe, []models.RecipeIngredient, []models.RecipeStep, error)
	SetShareToken(ctx context.Context, recipeID uuid.UUID, token *string) error
	ListRecipesByCollection(ctx context.Context, collectionID uuid.UUID, limit, offset int) ([]models.Recipe, error)
	UpdateRecipe(ctx context.Context, rec *models.Recipe) error
	UpdateRecipeWithContent(ctx context.Context, rec *models.Recipe, ingredients *[]models.RecipeIngredient, steps *[]models.RecipeStep) error
	DeleteRecipe(ctx context.Context, id uuid.UUID) ([]models.MealPlan, error)
	CreateIngredient(ctx context.Context, ing *models.RecipeIngredient) error
	ListIngredients(ctx context.Context, recipeID uuid.UUID) ([]models.RecipeIngredient, error)
	ListIngredientsByRecipeIDs(ctx context.Context, recipeIDs []uuid.UUID) (map[uuid.UUID][]models.RecipeIngredient, error)
	ListIngredientsOfMeals(ctx context.Context, groupID uuid.UUID, from, to time.Time) (map[uuid.UUID][]models.RecipeIngredient, error)
	UpdateIngredient(ctx context.Context, ing *models.RecipeIngredient) error
	DeleteIngredient(ctx context.Context, id uuid.UUID) error
	CreateStep(ctx context.Context, step *models.RecipeStep) error
	ListSteps(ctx context.Context, recipeID uuid.UUID) ([]models.RecipeStep, error)
	UpdateStep(ctx context.Context, step *models.RecipeStep) error
	DeleteStep(ctx context.Context, id uuid.UUID) error
	CreateCollection(ctx context.Context, c *models.Collection) error
	GetCollectionByID(ctx context.Context, id uuid.UUID) (*models.Collection, error)
	ListCollections(ctx context.Context, userID uuid.UUID, groupID *uuid.UUID, limit, offset int) ([]models.Collection, error)
	UpdateCollection(ctx context.Context, c *models.Collection) error
	DeleteCollection(ctx context.Context, id uuid.UUID) error
	CreateRecipeShare(ctx context.Context, share *models.RecipeShare) error
	GetRecipeShareByUser(ctx context.Context, recipeID, userID uuid.UUID) (*models.RecipeShare, error)
	CreateCollectionRecipe(ctx context.Context, cr *models.CollectionRecipe) error
	DeleteCollectionRecipe(ctx context.Context, collectionID, recipeID uuid.UUID) error
}

// NotificationRepo is the interface for notification repository operations.
type NotificationRepo interface {
	CreateNotification(ctx context.Context, n *models.Notification) error
	GetNotificationByID(ctx context.Context, id uuid.UUID) (*models.Notification, error)
	ListNotificationsByUser(ctx context.Context, userID uuid.UUID, limit, offset int) ([]models.Notification, error)
	ListNotificationsByUserAndGroups(ctx context.Context, userID uuid.UUID, groupIDs []uuid.UUID, limit, offset int) ([]models.Notification, error)
	ListNotificationsByUserBefore(ctx context.Context, userID uuid.UUID, before time.Time, beforeID uuid.UUID, limit int) ([]models.Notification, error)
	ListNotificationsByUserAndGroupsBefore(ctx context.Context, userID uuid.UUID, groupIDs []uuid.UUID, before time.Time, beforeID uuid.UUID, limit int) ([]models.Notification, error)
	CountUnreadNotifications(ctx context.Context, userID uuid.UUID) (int, error)
	CountUnreadNotificationsByGroups(ctx context.Context, userID uuid.UUID, groupIDs []uuid.UUID) (int, error)
	MarkAsRead(ctx context.Context, id uuid.UUID) error
	MarkAllAsRead(ctx context.Context, userID uuid.UUID, before *time.Time) error
	MarkAllAsReadByGroups(ctx context.Context, userID uuid.UUID, groupIDs []uuid.UUID, before *time.Time) error
	DeleteNotification(ctx context.Context, id uuid.UUID) error
	GetPreference(ctx context.Context, userID, groupID uuid.UUID) (*models.NotificationPreference, error)
	GetPreferencesByUser(ctx context.Context, userID uuid.UUID) ([]models.NotificationPreference, error)
	GetPreferencesByGroup(ctx context.Context, groupID uuid.UUID) (map[uuid.UUID]*models.NotificationPreference, error)
	CreateNotificationsBatch(ctx context.Context, notifications []models.Notification) error
	QueueListItemNotification(ctx context.Context, groupID, actorID, listID uuid.UUID, actorName, listName string, itemNames []string) error
	FlushListNotificationBatches(ctx context.Context, actorID, listID uuid.UUID) error
	QueueActivityNotification(ctx context.Context, batch models.ActivityNotificationBatch) error
	FlushActivityNotificationBatches(ctx context.Context, actorID, groupID uuid.UUID, nType string) error
	FlushAllNotificationBatches(ctx context.Context, actorID uuid.UUID) error
	UpsertPreference(ctx context.Context, pref *models.NotificationPreference, changed ...string) error
}

// ActivityRepo is the interface for activity repository operations.
type ActivityRepo interface {
	ListActivity(ctx context.Context, groupID uuid.UUID, q models.ActivityQuery) ([]models.ActivityEvent, error)
	CountWeeklyActivity(ctx context.Context, groupID uuid.UUID) (map[string]int, error)
}

// PinwallRepo is the interface for pinwall repository operations.
type PinwallRepo interface {
	CreatePost(ctx context.Context, p *models.PinwallPost) error
	ListPostsByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.PinwallPost, error)
	GetPostByID(ctx context.Context, id uuid.UUID) (*models.PinwallPost, error)
	DeletePost(ctx context.Context, id uuid.UUID) ([]uuid.UUID, error)
	UpdatePostPosition(ctx context.Context, id uuid.UUID, x, y float64) error
	UpdatePost(ctx context.Context, id uuid.UUID, content string, color, size *string, reminder *models.PinwallReminderEdit) error
	CreatePostAhead(ctx context.Context, p *models.PinwallPost) error
	UpdatePostAhead(ctx context.Context, by, groupID, id uuid.UUID, edit models.PinwallPostEdit) (*models.PinwallPost, error)
	UpdatePostPositionAhead(ctx context.Context, by, groupID, id uuid.UUID, x, y float64) (*models.PinwallPost, error)
	DeletePostAhead(ctx context.Context, by, groupID, id uuid.UUID) error
}

// CalendarPinwallRepo lists pinwall reminders for calendar aggregation.
type CalendarPinwallRepo interface {
	ListPostsByGroupAndRemindAtRange(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.PinwallPost, error)
}

// CalendarListRepo lists list reminders for calendar aggregation.
type CalendarListRepo interface {
	// ListListsByGroupAndRemindAtRange returns the group's unarchived lists
	// whose reminder falls in [from, to), ordered by remind_at.
	ListListsByGroupAndRemindAtRange(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.List, error)
}

// ExternalCalendarRepo stores members' synced calendars, their household
// shares, events and per-event overrides.
type ExternalCalendarRepo interface {
	CountConnections(ctx context.Context, userID uuid.UUID) (int, error)
	GetConnection(ctx context.Context, id, userID uuid.UUID) (*models.CalendarConnection, error)
	GetDeviceConnection(ctx context.Context, userID uuid.UUID, deviceID string) (*models.CalendarConnection, error)
	ListConnections(ctx context.Context, userID uuid.UUID) ([]models.CalendarConnection, error)
	CreateICSConnection(ctx context.Context, c *models.CalendarConnection, cal *models.ExternalCalendar, events []models.ExternalEvent) error
	CreateDeviceConnection(ctx context.Context, c *models.CalendarConnection) error
	RenameConnection(ctx context.Context, id, userID uuid.UUID, name string) (*models.CalendarConnection, error)
	DeleteConnection(ctx context.Context, id, userID uuid.UUID) ([]uuid.UUID, error)
	GetCalendar(ctx context.Context, id, userID uuid.UUID) (*models.ExternalCalendar, error)
	ListCalendarIDs(ctx context.Context, connID uuid.UUID) ([]uuid.UUID, error)
	ListShareGroupsForConnection(ctx context.Context, connID uuid.UUID) ([]uuid.UUID, error)
	ListShareGroupsForCalendar(ctx context.Context, calendarID uuid.UUID) ([]uuid.UUID, error)
	ReplaceShares(ctx context.Context, calendarID, userID uuid.UUID, shares []models.CalendarShare) (*models.ExternalCalendar, error)
	SetOverride(ctx context.Context, userID, calendarID uuid.UUID, externalUID string, visibility *string) ([]uuid.UUID, error)
	ListOverrides(ctx context.Context, userID uuid.UUID) ([]models.EventOverride, error)
	ReplaceCalendarEvents(ctx context.Context, connID, calendarID uuid.UUID, events []models.ExternalEvent, hash *string) error
	DeviceSync(ctx context.Context, connID, userID uuid.UUID, calendars []models.ExternalCalendar, events []DeviceSyncEvent, hash string, syncedAt time.Time) (*models.CalendarConnection, []uuid.UUID, error)
	RecordSyncResult(ctx context.Context, id uuid.UUID, rec ICSSyncRecord) error
	ClaimAttempt(ctx context.Context, id uuid.UUID, now time.Time, minGap time.Duration) (bool, error)
	ListDueICSConnections(ctx context.Context, now time.Time, limit int) ([]models.CalendarConnection, error)
	ListOwnEvents(ctx context.Context, userID uuid.UUID, from, to time.Time) ([]models.OwnEvent, error)
	ListHouseholdEvents(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.HouseholdExternalEvent, error)
	TrimEvents(ctx context.Context, before, after time.Time) (int64, error)
}

var _ ExternalCalendarRepo = (*ExternalCalendarRepository)(nil)

// AttachmentRepo is the interface for attachment repository operations.
type AttachmentRepo interface {
	Reserve(ctx context.Context, a *models.Attachment, limitBytes int64) error
	GetStorageUsage(ctx context.Context, groupID uuid.UUID) (*models.AttachmentStorageUsage, error)
	GetByID(ctx context.Context, id uuid.UUID) (*models.Attachment, error)
	UpdateContentType(ctx context.Context, id uuid.UUID, contentType string) error
	FinalizeReservation(ctx context.Context, id uuid.UUID, byteSize, limitBytes int64) error
	MarkFailed(ctx context.Context, id uuid.UUID) error
	ListCleanupCandidates(ctx context.Context, expiredBefore, unattachedBefore time.Time, limit int) ([]models.Attachment, error)
	RetireUnattached(ctx context.Context, id uuid.UUID) (bool, error)
	Delete(ctx context.Context, id uuid.UUID) error
	DueFileDeletions(ctx context.Context, now time.Time, limit int) ([]string, error)
	ForgetFileDeletion(ctx context.Context, objectKey string) error
}
