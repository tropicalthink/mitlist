package models

import (
	"strconv"

	"github.com/google/uuid"
)

// NotificationPayload is a typed deep-link schema stored in Notification.Data.
type NotificationPayload struct {
	Screen     string `json:"screen"`      // e.g. choreDetail, expenseDetail, listDetail, recipeDetail, mealPlan, householdHub, recurringExpense
	EntityType string `json:"entity_type"` // e.g. chore, expense, list, recipe, meal_plan, recurring_expense
	ID         string `json:"id"`          // primary entity UUID
	GroupID    string `json:"group_id,omitempty"`
	ActorName  string `json:"actor_name,omitempty"`
	EntityName string `json:"entity_name,omitempty"`
	ItemName   string `json:"item_name,omitempty"`
	// DedupeKey is an optional server-side idempotency key. Scheduled reminders
	// set it so a provider retry cannot create another inbox row for the same
	// reminder. It is not used for interactive notifications.
	DedupeKey string            `json:"dedupe_key,omitempty"`
	Copy      *NotificationCopy `json:"copy,omitempty"`
	// Recipients, when set, narrows a household notification to these
	// people: still only current members, never the actor. Not sent.
	Recipients []uuid.UUID `json:"-"`
	// ItemNames are the names when several items were added at once, ItemName
	// the last of them. Not sent.
	ItemNames []string `json:"-"`
	// ActorID is the housemate whose action this is, for news that waits out
	// the household's night (heldOvernightTypes). Not sent.
	ActorID uuid.UUID `json:"-"`
	// Except are people a household notification leaves out: they know. Not
	// sent.
	Except []uuid.UUID `json:"-"`
	// InboxOnly keeps it to the inbox: no push, no email.
	InboxOnly bool `json:"quiet,omitempty"`
	// Quiet are the people for whom it is InboxOnly. Not sent.
	Quiet []uuid.UUID `json:"-"`
	// Each adds copy params for one recipient alone, such as their own share
	// of an expense. Only that person's copy carries them.
	Each map[uuid.UUID]map[string]string `json:"-"`
}

// NotificationCopy is a versioned, language-neutral instruction for clients.
// Title and body remain persisted as fallbacks for older clients and channels.
type NotificationCopy struct {
	Version  int               `json:"version"`
	Template string            `json:"template"`
	Params   map[string]string `json:"params,omitempty"`
}

const (
	NotificationTemplateChoreDueSoon  = "chore_due_soon"
	NotificationTemplateChoreDueToday = "chore_due_today"
	NotificationTemplateChoresToday   = "chores_today"
	NotificationTemplateChoreOverdue  = "chore_overdue"
	// The morning a cleaning plan swaps (plans/076): the area that is somebody's
	// from today, alone or with the chores of that day. The latter's name begins
	// like chores_today, which apps that do not know it open as such.
	NotificationTemplateAreaToday               = "area_today"
	NotificationTemplateChoresAndAreaToday      = "chores_today_area"
	NotificationTemplateListItemsAdded          = "list_items_added"
	NotificationTemplateExpenseCreated          = "expense_created"
	NotificationTemplateRecurringExpenseCreated = "recurring_expense_created"
	NotificationTemplateRecurringExpensePaused  = "recurring_expense_paused"
	NotificationTemplateSettlementPaidYou       = "settlement_requested_paid_you"
	NotificationTemplateSettlementYouPaid       = "settlement_requested_you_paid"
	NotificationTemplateSettlementConfirmed     = "settlement_confirmed"
	NotificationTemplateSettlementDeclined      = "settlement_declined"
	NotificationTemplateSettlementMemberLeft    = "settlement_counterparty_left"
	NotificationTemplateMealPlanChanged         = "meal_plan_changed"
	NotificationTemplateMealPlanChangedDigest   = "meal_plan_changed_digest"
	NotificationTemplateExpensesCreatedDigest   = "expenses_created_digest"
	NotificationTemplateWeeklyDigest            = "weekly_digest"
	// NotificationTemplateWeeklyWeek is the Monday push in words (plans/067):
	// what got done and what is coming. Replaces weekly_digest's count.
	NotificationTemplateWeeklyWeek          = "weekly_week"
	NotificationTemplatePinwallReminder     = "pinwall_reminder"
	NotificationTemplateListReminder        = "list_reminder"
	NotificationTemplateStayEndingYou       = "stay_ending_you"
	NotificationTemplateStayEndingHousemate = "stay_ending_housemate"
	// NotificationTemplateMovedOutAsked tells someone a housemate said they
	// moved out (D-82): actor_name, group_name, leaves_on (YYYY-MM-DD).
	NotificationTemplateMovedOutAsked = "moved_out_asked"
	// NotificationTemplateMemberClaimAsked asks the other housemates whether
	// a guest account was the claimer's ("That was me", D-83): actor_name
	// (the claimer), guest_name, group_name.
	NotificationTemplateMemberClaimAsked = "member_claim_asked"
	// NotificationTemplateMemberClaimYou tells the guest someone says their
	// account was theirs: actor_name, group_name.
	NotificationTemplateMemberClaimYou = "member_claim_you"
	// NotificationTemplateMemberJoined tells the household someone moved in:
	// actor_name (who joined), group_name.
	NotificationTemplateMemberJoined = "member_joined"
)

func NewNotificationCopy(template string, params map[string]string) *NotificationCopy {
	return &NotificationCopy{Version: 1, Template: template, Params: params}
}

const (
	ScreenChoreDetail       = "choreDetail"
	ScreenExpenseDetail     = "expenseDetail"
	ScreenListDetail        = "listDetail"
	ScreenRecipeDetail      = "recipeDetail"
	ScreenMealPlan          = "mealPlan"
	ScreenHouseholdHub      = "householdHub"
	ScreenRecurringExpenses = "recurringExpenses"
	ScreenSettlements       = "settlements"
	ScreenWeeklySummary     = "weeklySummary"
)

const (
	EntityTypeChore            = "chore"
	EntityTypeExpense          = "expense"
	EntityTypeList             = "list"
	EntityTypeRecipe           = "recipe"
	EntityTypeMealPlan         = "meal_plan"
	EntityTypeRecurringExpense = "recurring_expense"
	EntityTypePinwallPost      = "pinwall_post"
	EntityTypeSettlement       = "settlement"
	EntityTypeMember           = "member"
)

// ShareParams are the copy params that say what an expense or bill means to
// one person: who paid how much and their share of it, or, for who paid, what
// the others owe them. Nil when nothing is owed either way.
func ShareParams(reader, payer uuid.UUID, payerName string, amount int64, shares map[uuid.UUID]int64, currency string) map[string]string {
	params := map[string]string{"amount_minor": strconv.FormatInt(amount, 10), "currency": currency}
	if reader == payer {
		owed := amount - shares[payer]
		if owed <= 0 {
			return nil
		}
		params["owed_minor"] = strconv.FormatInt(owed, 10)
		return params
	}
	if shares[reader] <= 0 {
		return nil
	}
	params["payer_name"] = payerName
	params["share_minor"] = strconv.FormatInt(shares[reader], 10)
	return params
}
