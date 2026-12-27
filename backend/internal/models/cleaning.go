package models

import (
	"time"

	"github.com/google/uuid"
)

// CleaningPlan is a household's cleaning plan (plans/076) as the app is told
// it. Its areas are chores (Chore.PlanID), listed beside it.
type CleaningPlan struct {
	ID         uuid.UUID `json:"id"`
	GroupID    uuid.UUID `json:"group_id"`
	EveryWeeks int       `json:"every_weeks"`
	// Share: two people share an area where there are fewer areas than people;
	// else some have the week off.
	Share    bool `json:"share"`
	Everyone bool `json:"everyone"`
	// People is the order for the weeks from SwapsOn on, which starts with week
	// number NextNo (choreschedule.Holders): whoever moved in since is in it,
	// whoever left is not.
	People []uuid.UUID `json:"people"`
	NextNo int         `json:"next_no"`
	// The open week, from WeekOn up to, not including, SwapsOn (YYYY-MM-DD in
	// the household's zone).
	WeekOn  string `json:"week_on"`
	SwapsOn string `json:"swaps_on"`
	// SwapsAt is the moment SwapsOn begins in the household, for a phone in
	// another zone or without a connection.
	SwapsAt time.Time      `json:"swaps_at"`
	Areas   []CleaningArea `json:"areas"`
	Swaps   []CleaningSwap `json:"swaps"`
	// Away is who of the household is away when, from the open week on; a
	// temporary member from the day after their last one.
	Away []MemberAway `json:"away"`
}

// CleaningArea is an area of the plan, in its order.
type CleaningArea struct {
	ID uuid.UUID `json:"id"`
	// Undone: whoever had it last week did not do it, and Left are the parts
	// they left.
	Undone bool        `json:"undone,omitempty"`
	Left   []uuid.UUID `json:"left,omitempty"`
}

// CleaningSwap is two people who change places in the week that starts on
// WeekOn.
type CleaningSwap struct {
	ID     uuid.UUID `json:"id"`
	WeekOn string    `json:"week_on"`
	A      uuid.UUID `json:"a"`
	B      uuid.UUID `json:"b"`
}

// CleaningPlanChanges is what a member changes about a plan, or makes it with:
// what is nil stays as it is.
type CleaningPlanChanges struct {
	EveryWeeks *int
	Share      *bool
	Everyone   *bool
	People     []uuid.UUID
	NextNo     *int
	WeekOn     *time.Time // only of a new plan: the open week stays
	SwapsOn    *time.Time
	Areas      []CleaningAreaChanges
	// Taken out: areas, and parts of areas.
	RemovedAreas []uuid.UUID
	RemovedParts []uuid.UUID
	// Chores that rest from now on because the plan says the same.
	Takes []uuid.UUID
}

// CleaningAreaChanges is an area as it is to be: new, or known by its id.
type CleaningAreaChanges struct {
	ID       uuid.UUID
	Name     string
	Category *string
	Position int
	Parts    []CleaningPart // new or renamed ones
}

// CleaningPart is a part of an area.
type CleaningPart struct {
	ID       uuid.UUID
	Title    string
	Position int
}
