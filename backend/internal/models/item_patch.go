package models

import (
	"strings"
	"time"

	"github.com/google/uuid"
)

// ItemPatch is an edit of a list item: what is nil stays as it is.
type ItemPatch struct {
	Name       *string    `json:"name,omitempty"`
	Quantity   *float64   `json:"quantity,omitempty"`
	Unit       *string    `json:"unit,omitempty"`
	Note       *string    `json:"note,omitempty"`
	PriceCents *int       `json:"price_cents,omitempty"`
	ProductID  *uuid.UUID `json:"product_id,omitempty"`
	StoreID    *uuid.UUID `json:"store_id,omitempty"`
	Checked    *bool      `json:"checked,omitempty"`
	Position   *int       `json:"position,omitempty"`
	// CanonicalItemID is the grocery link the edited words have, when the
	// app knows it.
	CanonicalItemID *uuid.UUID `json:"canonical_item_id,omitempty"`
	// ForMealPlanID and ForChoreID set what the line is for (plans/072
	// threads); left out, they stay.
	ForMealPlanID *uuid.UUID `json:"for_meal_plan_id,omitempty"`
	ForChoreID    *uuid.UUID `json:"for_chore_id,omitempty"`
	// TickedByExpenseID is the expense whose receipt ticks the item
	// (plans/072 thread 3): with the tick, or alone on an item already
	// ticked that has none (the receipt's expense synced after the tick).
	TickedByExpenseID *uuid.UUID `json:"ticked_by_expense_id,omitempty"`
	// ExpectedUpdatedAt enables optimistic concurrency: the client sends the
	// updated_at it based its edit on. If the server's row has moved on since
	// (another member edited it), we return 409 with the current item instead
	// of silently clobbering their change.
	ExpectedUpdatedAt *time.Time `json:"expected_updated_at,omitempty"`
}

// Outdated reports whether item changed since the edit was begun. Compared
// at second granularity: the client stores updated_at in Drift, whose default
// DateTime storage is unix SECONDS, so the round-tripped base loses
// sub-second precision. Truncating both sides to the second avoids a false
// conflict on every edit while still catching genuine concurrent edits (which
// differ by seconds).
func (p *ItemPatch) Outdated(item *ListItem) bool {
	return p.ExpectedUpdatedAt != nil &&
		item.UpdatedAt.Truncate(time.Second).After(p.ExpectedUpdatedAt.Truncate(time.Second))
}

// Apply makes the edit to item. repositories.ListRepository.ChangeItemsAhead
// says the same in SQL.
func (p *ItemPatch) Apply(item *ListItem) {
	if p.Name != nil {
		// Other words name another thing: the old grocery link would tick
		// this row off a receipt and count its purchases as the old item.
		if !sameItemWords(item.Name, *p.Name) {
			item.CanonicalItemID = nil
		}
		item.Name = *p.Name
	}
	if p.CanonicalItemID != nil {
		item.CanonicalItemID = p.CanonicalItemID
	}
	if p.Quantity != nil {
		item.Quantity = *p.Quantity
	}
	if p.Unit != nil {
		item.Unit = *p.Unit
	}
	if p.Note != nil {
		item.Note = *p.Note
	}
	if p.PriceCents != nil {
		item.PriceCents = p.PriceCents
	}
	if p.ProductID != nil {
		item.ProductID = p.ProductID
	}
	if p.StoreID != nil {
		item.StoreID = p.StoreID
	}
	// A tick or untick clears the receipt that ticked it; the receipt's
	// own tick names it again below.
	ticks := false
	if p.Checked != nil {
		if *p.Checked != item.Checked {
			item.TickedByExpenseID = nil
			ticks = *p.Checked
		}
		item.Checked = *p.Checked
	}
	if p.TickedByExpenseID != nil &&
		(ticks || (p.Checked == nil && item.Checked && item.TickedByExpenseID == nil)) {
		item.TickedByExpenseID = p.TickedByExpenseID
	}
	if p.Position != nil {
		item.Position = *p.Position
	}
	if p.ForMealPlanID != nil {
		item.ForMealPlanID = p.ForMealPlanID
	}
	if p.ForChoreID != nil {
		item.ForChoreID = p.ForChoreID
	}
}

// sameItemWords reports whether two item names are the same words, ignoring
// case and spacing, as the app compares them.
func sameItemWords(a, b string) bool {
	return strings.EqualFold(strings.Join(strings.Fields(a), " "), strings.Join(strings.Fields(b), " "))
}
