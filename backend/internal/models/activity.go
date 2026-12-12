package models

import (
	"time"

	"github.com/google/uuid"
)

// ActivityType identifies the kind of household activity.
type ActivityType string

const (
	ActivityTypeListItemAdded   ActivityType = "list_item_added"
	ActivityTypeExpenseCreated  ActivityType = "expense_created"
	ActivityTypeChoreCompleted  ActivityType = "chore_completed"
	ActivityTypeMealPlanCreated ActivityType = "meal_plan_created"
	ActivityTypeRecipeAdded     ActivityType = "recipe_added"
	// ActivityTypeMemberJoined is someone joining the household (plans/048
	// stage 7). Title is the joiner's first name, EntityType "member" and
	// EntityId their user id.
	ActivityTypeMemberJoined ActivityType = "member_joined"
	// ActivityTypeExpenseEdited is a change to an expense (D-22). Title is the
	// expense's description now, UserID the editor, EntityType "expense", and
	// Change says what changed.
	ActivityTypeExpenseEdited ActivityType = "expense_edited"
	// ActivityTypeMemberLeft is someone leaving or being removed (D-55), at
	// the time they went. Shaped like member_joined. Sent only to a reader
	// that asks for it (GET /activity?include=member_left): older apps print
	// an unknown type as it is.
	ActivityTypeMemberLeft ActivityType = "member_left"
)

// ActivityContextRejoined is a member_joined's Context for someone who had
// lived in the household before.
const ActivityContextRejoined = "rejoined"

// WithoutMemberLeft drops the member_left events, for a reader that did not
// ask for them.
func WithoutMemberLeft(events []ActivityEvent) []ActivityEvent {
	kept := events[:0:0]
	for _, e := range events {
		if e.Type != ActivityTypeMemberLeft {
			kept = append(kept, e)
		}
	}
	return kept
}

// ExpenseChange is what one expense edit changed. Changed names the fields
// ("amount", "description", "payer", "date", "category", "notes"); the amounts
// are minor units of Currency, the expense's currency after the edit (an edit
// that changed currency lists "amount" and carries CurrencyBefore).
type ExpenseChange struct {
	Changed        []string `json:"changed"`
	AmountBefore   int64    `json:"amount_before"`
	AmountAfter    int64    `json:"amount_after"`
	Currency       string   `json:"currency"`
	CurrencyBefore string   `json:"currency_before,omitempty"`
}

// ExpenseEdit is one recorded change to an expense, written with the update.
type ExpenseEdit struct {
	ExpenseID uuid.UUID
	GroupID   uuid.UUID
	EditedBy  uuid.UUID
	ExpenseChange
}

// ActivityEvent is a recent household event for the pinwall strip.
type ActivityEvent struct {
	ID         string       `json:"id"`
	Type       ActivityType `json:"type"`
	Title      string       `json:"title,omitempty"`
	CreatedAt  time.Time    `json:"created_at"`
	UserID     *uuid.UUID   `json:"user_id,omitempty"`
	UserName   *string      `json:"user_name,omitempty"`
	GroupID    uuid.UUID    `json:"group_id"`
	EntityType string       `json:"entity_type"`
	EntityId   string       `json:"entity_id"`
	// Context is a secondary label for the event, e.g. the list an item was added to.
	Context *string `json:"context,omitempty"`
	// Change is set on expense_edited events only.
	Change *ExpenseChange `json:"change,omitempty"`
}
