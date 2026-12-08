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
)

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
}
