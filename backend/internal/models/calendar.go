package models

import (
	"time"

	"github.com/google/uuid"
)

// CalendarEventType identifies the source of a calendar event.
type CalendarEventType string

const (
	EventTypeMealPlan         CalendarEventType = "meal_plan"
	EventTypeChore            CalendarEventType = "chore"
	EventTypeRecurringExpense CalendarEventType = "recurring_expense"
	EventTypeExpense          CalendarEventType = "expense"
	EventTypePinwallReminder  CalendarEventType = "pinwall_reminder"
	EventTypeListReminder     CalendarEventType = "list_reminder"
	// EventTypeExternalEvent is a housemate's synced calendar event. Only
	// sent to clients that ask for it (GET /calendar?include=external).
	EventTypeExternalEvent CalendarEventType = "external_event"
)

// CalendarEvent is a unified event for the household calendar.
type CalendarEvent struct {
	ID      string            `json:"id"`
	Type    CalendarEventType `json:"type"`
	Title   string            `json:"title"`
	Date    time.Time         `json:"date"`
	GroupID uuid.UUID         `json:"group_id"`
	// Type-specific fields (omitempty)
	MealPlan         *CalendarMealPlan         `json:"meal_plan,omitempty"`
	Chore            *CalendarChore            `json:"chore,omitempty"`
	RecurringExpense *CalendarRecurringExpense `json:"recurring_expense,omitempty"`
	Expense          *CalendarExpense          `json:"expense,omitempty"`
	PinwallReminder  *CalendarPinwallReminder  `json:"pinwall_reminder,omitempty"`
	ListReminder     *CalendarListReminder     `json:"list_reminder,omitempty"`
	External         *CalendarExternal         `json:"external,omitempty"`
}

// CalendarExternal is what a household sees of a member's synced calendar
// event. BusyOnly events carry no title (the event's Title is empty).
type CalendarExternal struct {
	UserID   uuid.UUID `json:"user_id"`
	StartsAt time.Time `json:"starts_at"`
	EndsAt   time.Time `json:"ends_at"`
	// AllDay and Free are left out when false, which every app build reads
	// as false. BusyOnly is always sent: an app reads a missing one as busy.
	AllDay   bool `json:"all_day,omitempty"`
	BusyOnly bool `json:"busy_only"`
	Free     bool `json:"free,omitempty"`
}

// CalendarMealPlan holds meal-plan-specific calendar data. Kind, RecipeID
// and Note are the meal's (see MealPlan): only a client that asked for
// include=entries gets a meal that is not a recipe.
type CalendarMealPlan struct {
	MealPlanID uuid.UUID  `json:"meal_plan_id"`
	Slot       string     `json:"slot"`
	Kind       MealKind   `json:"kind"`
	RecipeID   *uuid.UUID `json:"recipe_id"`
	Note       *string    `json:"note,omitempty"`
	Servings   int        `json:"servings"`
	CookUserID *uuid.UUID `json:"cook_user_id,omitempty"`
}

// WithoutMealEntries drops the meal events that are not a recipe, for
// clients that read every meal as a recipe to cook.
func WithoutMealEntries(events []CalendarEvent) []CalendarEvent {
	out := events[:0:0]
	for _, e := range events {
		if e.Type == EventTypeMealPlan && e.MealPlan != nil &&
			e.MealPlan.Kind != MealKindRecipe && e.MealPlan.Kind != "" {
			continue
		}
		out = append(out, e)
	}
	return out
}

// CalendarChore holds chore-specific calendar data.
type CalendarChore struct {
	ChoreID      uuid.UUID `json:"chore_id"`
	AssignmentID uuid.UUID `json:"assignment_id"`
	UserID       uuid.UUID `json:"user_id"`
	Status       string    `json:"status"`
	// CleaningPlanID marks the reader's areas of the cleaning plan, on the day
	// their week begins (plans/076); ChoreID is the first of them.
	CleaningPlanID *uuid.UUID `json:"cleaning_plan_id,omitempty"`
}

// CalendarRecurringExpense holds recurring-expense-specific calendar data.
type CalendarRecurringExpense struct {
	RecurringExpenseID uuid.UUID `json:"recurring_expense_id"`
	PayerID            uuid.UUID `json:"payer_id"`
	Amount             int64     `json:"amount"`
	Currency           string    `json:"currency"`
	Frequency          string    `json:"frequency"`
}

// CalendarPinwallReminder holds pinwall-reminder-specific calendar data.
type CalendarPinwallReminder struct {
	PostID  uuid.UUID `json:"post_id"`
	UserID  uuid.UUID `json:"user_id"`
	Content string    `json:"content"`
	Sent    bool      `json:"sent"`
}

// CalendarListReminder holds list-reminder-specific calendar data: the
// one-time household reminder scheduled on a list.
type CalendarListReminder struct {
	ListID   uuid.UUID `json:"list_id"`
	ListName string    `json:"list_name"`
	ListType string    `json:"list_type"`
	Sent     bool      `json:"sent"`
}

// CalendarExpense holds expense-specific calendar data.
type CalendarExpense struct {
	ExpenseID uuid.UUID `json:"expense_id"`
	PayerID   uuid.UUID `json:"payer_id"`
	Amount    int64     `json:"amount"`
	Currency  string    `json:"currency"`
	Category  string    `json:"category"`
}

// IsMoney reports whether the event is about the household's money, which a
// connection without the finance right does not get.
func (t CalendarEventType) IsMoney() bool {
	return t == EventTypeExpense || t == EventTypeRecurringExpense
}
