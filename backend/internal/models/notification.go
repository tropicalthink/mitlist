package models

import (
	"encoding/json"
	"errors"
	"time"

	"github.com/google/uuid"
)

// BigHouseholdMembers is the household size past which a list's notification
// digests merge into one an hour and reach only the members who follow the
// list (plans/067, D-59); smaller households keep notifying everyone.
const BigHouseholdMembers = 8

// ErrPushUndelivered means the inbox entry was saved but its push reached nobody
// (the push service down, or every recipient's phone refusing it).
var ErrPushUndelivered = errors.New("push reached nobody")

const (
	NotificationTypeChoreDue                = "chore_due"
	NotificationTypeChoreDueDayOf           = "chore_due_day_of"
	NotificationTypeListItemAdded           = "list_item_added"
	NotificationTypeListItemsAddedDigest    = "list_items_added_digest"
	NotificationTypeExpenseCreated          = "expense_created"
	NotificationTypeRecurringExpenseCreated = "recurring_expense_created"
	NotificationTypeRecurringExpensePaused  = "recurring_expense_paused"
	NotificationTypeSettlementRequested     = "settlement_requested"
	NotificationTypeSettlementConfirmed     = "settlement_confirmed"
	NotificationTypeSettlementDeclined      = "settlement_declined"
	NotificationTypeMealPlanChanged         = "meal_plan_changed"
	NotificationTypeWeeklyDigest            = "weekly_digest"
	NotificationTypePinwallReminder         = "pinwall_reminder"
	NotificationTypeListReminder            = "list_reminder"
	// NotificationTypeStayEnding reminds a temporary member, and those they
	// would settle with, to settle up before their last day (D-62).
	NotificationTypeStayEnding = "stay_ending"
	// NotificationTypeMovedOut tells someone a housemate said they moved out
	// and when they leave unless they still live there (D-82).
	NotificationTypeMovedOut = "moved_out"
	// NotificationTypeMemberClaim asks housemates whether a guest account
	// was the claimer's (D-83).
	NotificationTypeMemberClaim = "member_claim"
	// NotificationTypeMemberClaimYou tells a guest someone says their
	// account was theirs; opening the app keeps it (D-83).
	NotificationTypeMemberClaimYou = "member_claim_you"
	// NotificationTypeMemberJoined tells a household that someone joined it.
	NotificationTypeMemberJoined = "member_joined"
)

// IsMoneyNotification reports whether a notification of this type is about
// the household's money, which a connection without the finance right does not
// get.
func IsMoneyNotification(kind string) bool {
	switch kind {
	case NotificationTypeExpenseCreated, NotificationTypeRecurringExpenseCreated, NotificationTypeRecurringExpensePaused,
		NotificationTypeSettlementRequested, NotificationTypeSettlementConfirmed, NotificationTypeSettlementDeclined,
		NotificationTypeStayEnding:
		return true
	}
	return false
}

// ActivityNotificationBatch is one interactive event queued for coalescing.
// Events by the same actor, of the same type, in the same scope, are merged
// into a single notification when the burst ends (see
// NotificationRepo.QueueActivityNotification). Title, Body, and Payload are the
// notification that would have been sent immediately; they are replayed as-is
// when the burst turns out to contain a single event.
type ActivityNotificationBatch struct {
	GroupID   uuid.UUID
	ActorID   uuid.UUID
	Type      string
	ScopeKey  string
	ActorName string
	ItemName  string
	Title     string
	Body      string
	Payload   json.RawMessage
	// RecipientIDs narrows the digest to these members; nil is the whole
	// household.
	RecipientIDs []uuid.UUID
}

type Notification struct {
	ID        uuid.UUID       `json:"id"`
	UserID    uuid.UUID       `json:"user_id"`
	GroupID   uuid.UUID       `json:"group_id,omitempty"`
	Type      string          `json:"type"`
	Title     string          `json:"title"`
	Body      string          `json:"body"`
	Data      json.RawMessage `json:"data"`
	IsRead    bool            `json:"is_read"`
	ReadAt    *time.Time      `json:"read_at,omitempty"`
	CreatedAt time.Time       `json:"created_at"`
}

// NotificationPreference controls which push/in-app notifications a user receives for a group.
type NotificationPreference struct {
	ID              uuid.UUID `json:"id"`
	UserID          uuid.UUID `json:"user_id"`
	GroupID         uuid.UUID `json:"group_id"`
	ChoreDue        bool      `json:"chore_due"`
	ChoreDueDayOf   bool      `json:"chore_due_day_of"`
	ListItemAdded   bool      `json:"list_item_added"`
	ExpenseCreated  bool      `json:"expense_created"`
	MealPlanChanged bool      `json:"meal_plan_changed"`
	WeeklyDigest    bool      `json:"weekly_digest"`
	PinwallReminder bool      `json:"pinwall_reminder"`
	PushEnabled     bool      `json:"push_enabled"`
	EmailEnabled    bool      `json:"email_enabled"`
	CreatedAt       time.Time `json:"created_at"`
	UpdatedAt       time.Time `json:"updated_at"`
}

// DefaultNotificationPreference returns the default preference for a user/group
// that has no saved row. All categories default ON; PushEnabled ON. EmailEnabled
// defaults OFF — email is opt-in (plan 024).
func DefaultNotificationPreference(userID, groupID uuid.UUID) *NotificationPreference {
	return &NotificationPreference{
		UserID: userID, GroupID: groupID,
		ChoreDue: true, ChoreDueDayOf: true, ListItemAdded: true,
		ExpenseCreated: true, MealPlanChanged: true, WeeklyDigest: true,
		PinwallReminder: true, PushEnabled: true,
		EmailEnabled: false, // opt-in; never default on
	}
}
