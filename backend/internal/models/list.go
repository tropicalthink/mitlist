package models

import (
	"time"

	"github.com/google/uuid"
)

// List represents a list within a group.
type List struct {
	ID         uuid.UUID  `json:"id"`
	GroupID    uuid.UUID  `json:"group_id"`
	Name       string     `json:"name"`
	Type       string     `json:"type"`
	ArchivedAt *time.Time `json:"archived_at,omitempty"`
	// RemindAt schedules a one-time household reminder about this list.
	// ReminderSentAt is set once the reminder job delivered it; changing
	// RemindAt clears it so the new time fires again.
	RemindAt       *time.Time `json:"remind_at,omitempty"`
	ReminderSentAt *time.Time `json:"reminder_sent_at,omitempty"`
	CreatedAt      time.Time  `json:"created_at"`
	UpdatedAt      time.Time  `json:"updated_at"`
	ItemPreview    []string   `json:"item_preview,omitempty"`
	// ItemCount is how many items the list has, ticked ones included; only the
	// household's lists (GET /lists) carry it. The app shows it on the card of a
	// list it has not opened yet.
	ItemCount *int `json:"item_count,omitempty"`
}

// ListCard is what a list shows on its card before it is opened.
type ListCard struct {
	Preview []string
	Items   int
}

// DefaultListType is the kind of a list created without one.
const DefaultListType = "shopping"

// IsListType reports whether t is a kind of list the apps know. New lists are
// shopping or todo lists; "custom" lists made by older apps stay valid.
func IsListType(t string) bool {
	switch t {
	case "shopping", "todo", "custom":
		return true
	}
	return false
}

// ListItem represents an item within a list.
type ListItem struct {
	ID              uuid.UUID  `json:"id"`
	ListID          uuid.UUID  `json:"list_id"`
	Name            string     `json:"name"`
	Quantity        float64    `json:"quantity"`
	Unit            string     `json:"unit"`
	Note            string     `json:"note,omitempty"`
	PriceCents      *int       `json:"price_cents,omitempty"`
	ProductID       *uuid.UUID `json:"product_id,omitempty"`
	StoreID         *uuid.UUID `json:"store_id,omitempty"`
	CanonicalItemID *uuid.UUID `json:"canonical_item_id,omitempty"`
	AddedBy         *uuid.UUID `json:"added_by,omitempty"`
	ClaimedBy       *uuid.UUID `json:"claimed_by,omitempty"`
	ClaimedAt       *time.Time `json:"claimed_at,omitempty"`
	Checked         bool       `json:"checked"`
	Position        int        `json:"position"`
	CreatedAt       time.Time  `json:"created_at"`
	UpdatedAt       time.Time  `json:"updated_at"`
	// ForMealPlanID is the planned meal the line was put on the list for, and
	// ForChoreID the chore whose supplies it is (plans/072 threads). Each is
	// nil when the line is for nothing in particular, or the meal or chore
	// has since been deleted.
	ForMealPlanID *uuid.UUID `json:"for_meal_plan_id,omitempty"`
	ForChoreID    *uuid.UUID `json:"for_chore_id,omitempty"`

	// CheckedBy is who ticked the item: written by a tick, for the
	// household feed, and read back so the app draws each tick in its
	// maker's ink (plan 072). Absent while the item is open.
	CheckedBy *uuid.UUID `json:"checked_by,omitempty"`

	// TickedByExpenseID is the expense whose receipt ticked the item
	// (plans/072 thread 3, receipt ink): set by the receipt's tick, cleared by
	// an untick or a tick by hand, dropped when the expense is deleted.
	TickedByExpenseID *uuid.UUID `json:"ticked_by_expense_id,omitempty"`

	// GeneratedExpenseID is the expense that already covers the item's price:
	// "Generate expense" or a shopping trip's own. Absent while none does, or
	// once that expense was deleted.
	GeneratedExpenseID *uuid.UUID `json:"generated_expense_id,omitempty"`

	// Tag stands for all of the line as it is stored (repositories.itemTag);
	// 0 where it was not read. Two of the same line are the same only when
	// nothing at all changed.
	Tag int64 `json:"tag,omitempty"`
}

// GoneItem is a line that is no longer on its list, and since when: no time
// when nothing of it is left.
type GoneItem struct {
	ID        uuid.UUID `json:"id"`
	UpdatedAt time.Time `json:"updated_at,omitzero"`
}

// SyncedList is a list with its items. Items is nil when the reader holds
// them as they are; Later says that there were too many to send at once, and
// they are to be read on their own.
type SyncedList struct {
	List
	Items *[]ListItem `json:"items,omitempty"`
	Later bool        `json:"later,omitempty"`
}

// ListItemLinks are what a line is for, in another feature (plans/072
// threads): a planned meal, a chore's supplies. Empty for a plain line.
type ListItemLinks struct {
	ForMealPlanID *uuid.UUID
	ForChoreID    *uuid.UUID
}

// OpenListItems is the start of a list's open items and how many open items
// it has.
type OpenListItems struct {
	Items     []ListItem
	OpenCount int
}

type ShoppingLocation struct {
	ID        uuid.UUID `json:"id"`
	GroupID   uuid.UUID `json:"group_id"`
	Name      string    `json:"name"`
	SortOrder int       `json:"sort_order"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`
}

type Product struct {
	ID        uuid.UUID  `json:"id"`
	GroupID   uuid.UUID  `json:"group_id"`
	Name      string     `json:"name"`
	Barcode   string     `json:"barcode,omitempty"`
	Unit      string     `json:"unit,omitempty"`
	StoreID   *uuid.UUID `json:"store_id,omitempty"`
	MinStock  float64    `json:"min_stock"`
	InStock   float64    `json:"in_stock"`
	CreatedAt time.Time  `json:"created_at"`
	UpdatedAt time.Time  `json:"updated_at"`
}
